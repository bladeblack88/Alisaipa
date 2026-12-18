import Foundation
import Security

// Неофициальный интерфейс Яндекса. Секреты и ответы авторизации не пишутся в лог.
final class QuasarAPI {
    static let shared = QuasarAPI()
    private let base = "https://iot.quasar.yandex.ru"
    private let session = URLSession.shared
    private var authJSON: [String: Any] = [:]
    private var authHeaders: [String: String] = [:]
    private var xToken: String?
    private var sessionReady = false
    private var cachedCSRFToken: String?
    private var csrfRequestInFlight = false
    private var csrfWaiters: [(Result<String, Error>) -> Void] = []

    private init() {}

    func startQR(completion: @escaping (Result<String, Error>) -> Void) {
        request("GET", "https://passport.yandex.ru/pwl-yandex", headers: [:], body: nil) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let data):
                guard let html = String(data: data, encoding: .utf8),
                      let csrf = self.extractCSRF(from: html) else {
                    DiagnosticsLogger.shared.write("QR: страница паспорта Яндекса не содержит распознанный CSRF-токен.")
                    completion(.failure(self.error("Яндекс не вернул токен страницы входа. Нажмите «Обновить QR-код» и попробуйте ещё раз.")))
                    return
                }
                self.authHeaders = [
                    "X-CSRF-Token": csrf,
                    "Referer": "https://passport.yandex.ru/pwl-yandex",
                    "Origin": "https://passport.yandex.ru"
                ]
                self.postJSON("https://passport.yandex.ru/pwl-yandex/api/passport/auth/password/submit",
                              json: ["retpath": "https://passport.yandex.ru/"], headers: self.authHeaders) { submit in
                    switch submit {
                    case .failure(let error): completion(.failure(error))
                    case .success(let object):
                        self.authJSON = object
                        let track = object["track_id"] as? String ?? ""
                        guard !track.isEmpty else {
                            completion(.failure(self.error("Яндекс не выдал идентификатор QR-сеанса.")))
                            return
                        }
                        self.postForm("https://passport.yandex.ru/pwl-yandex/api/passport/auth/magic/code",
                                      fields: ["location_id": "0", "magic_track_id": track, "track_id": ""],
                                      headers: self.authHeaders) { qr in
                            switch qr {
                            case .failure(let error): completion(.failure(error))
                            case .success(let value):
                                guard let link = value["link"] as? String, !link.isEmpty else {
                                    completion(.failure(self.error("Яндекс не вернул ссылку QR-кода.")))
                                    return
                                }
                                completion(.success(link))
                            }
                        }
                    }
                }
            }
        }
    }

    private func extractCSRF(from html: String) -> String? {
        let patterns = [
            #"__CSRF__\s*=\s*["']([^"']+)["']"#,
            #""csrfToken2"\s*:\s*"([^"]+)""#,
            #"name=["']csrf_token["']\s+value=["']([^"']+)["']"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
                  let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: html) else { continue }
            let value = String(html[range])
            if !value.isEmpty { return value }
        }
        return nil
    }

    // Вызывается повторно таймером, пока пользователь сканирует QR.
    func pollQR(completion: @escaping (Result<[YandexDevice], Error>) -> Void) {
        postJSON("https://passport.yandex.ru/pwl-yandex/api/passport/auth/magic/code/status",
                 json: authJSON, headers: authHeaders) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let status):
                let state = status["state"] as? String ?? status["status"] as? String ?? ""
                let trackID = status["trackId"] as? String ?? status["track_id"] as? String
                guard state == "otp_auth_finished", let trackID = trackID, !trackID.isEmpty else {
                    DiagnosticsLogger.shared.write("QR: ожидание подтверждения, состояние=\(state.isEmpty ? "unknown" : state).")
                    completion(.failure(self.pendingError()))
                    return
                }
                let body = "track_id=\(self.escape(trackID))".data(using: .utf8)
                var headers = self.authHeaders
                headers["Content-Type"] = "application/x-www-form-urlencoded"
                self.request("POST", "https://passport.yandex.ru/pwl-yandex/api/passport/sessions/get_session",
                             headers: headers, body: body) { sessionResult in
                    switch sessionResult {
                    case .failure(let error): completion(.failure(error))
                    case .success:
                        self.exchangeCookiesForToken(completion: completion)
                    }
                }
            }
        }
    }

    private func exchangeCookiesForToken(completion: @escaping (Result<[YandexDevice], Error>) -> Void) {
        let cookies = HTTPCookieStorage.shared.cookies?.filter {
            ($0.domain.hasSuffix("yandex.ru") || $0.domain.hasSuffix(".yandex.ru"))
        } ?? []
        let cookieHeader = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        guard !cookieHeader.isEmpty else {
            completion(.failure(error("QR подтверждён, но сессионные cookies не получены.")))
            return
        }
        let url = "https://mobileproxy.passport.yandex.net/1/bundle/oauth/token_by_sessionid"
        let fields = [
            "client_id": "c0ebe342af7d48fbbbfcf2d2eedb8f9e",
            "client_secret": "ad0a908f0aa341a182a37ecd75bc319e"
        ]
        postForm(url, fields: fields,
                 headers: ["Ya-Client-Host": "passport.yandex.ru", "Ya-Client-Cookie": cookieHeader]) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let object):
                guard let token = object["access_token"] as? String, !token.isEmpty else {
                    completion(.failure(self.error("Яндекс не выдал токен сессии.")))
                    return
                }
                self.xToken = token
                self.saveToken(token)
                self.fetchDevices(completion: completion)
            }
        }
    }

    func fetchDevices(completion: @escaping (Result<[YandexDevice], Error>) -> Void) {
        guard let token = xToken ?? loadToken() else {
            completion(.failure(error("Сначала подключите Яндекс через QR-код.")))
            return
        }
        xToken = token
        if sessionReady {
            getQuasarDevices(completion: completion)
            return
        }
        // Восстанавливаем cookie-сессию после запуска приложения.
        postForm("https://mobileproxy.passport.yandex.net/1/bundle/auth/x_token/",
                 fields: ["type": "x-token", "retpath": "https://www.yandex.ru"],
                 headers: ["Ya-Consumer-Authorization": "OAuth \(token)"]) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let object):
                guard object["status"] as? String == "ok" else {
                    completion(.failure(self.error("Не удалось восстановить сессию Яндекса по сохранённому токену.")))
                    return
                }
                self.sessionReady = true
                self.getQuasarDevices(completion: completion)
            }
        }
    }

    private func getQuasarDevices(completion: @escaping (Result<[YandexDevice], Error>) -> Void) {
        request("GET", base + "/m/v3/user/devices", headers: [:], body: nil) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let data):
                do {
                    let object = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] ?? [:]
                    guard object["status"] as? String == "ok" else {
                        completion(.failure(self.error("Quasar не подтвердил получение списка устройств.")))
                        return
                    }
                    let houses = object["households"] as? [[String: Any]] ?? []
                    var devices: [YandexDevice] = []
                    for house in houses {
                        let rawDevices = house["all"] as? [[String: Any]] ?? []
                        for raw in rawDevices {
                            guard let id = raw["id"] as? String,
                                  let name = raw["name"] as? String else { continue }
                            let type = raw["type"] as? String ?? raw["item_type"] as? String ?? ""
                            let itemType = raw["item_type"] as? String ?? "device"
                            let capabilities = raw["capabilities"] as? [[String: Any]] ?? []
                            let metrics = Self.readMetrics(raw["properties"] as? [[String: Any]] ?? [])
                            let availability = Self.readAvailability(raw)
                            let onOff = capabilities.first {
                                ($0["type"] as? String) == "devices.capabilities.on_off"
                            }
                            let state = onOff?["state"] as? [String: Any]
                            let value = state?["value"] as? Bool
                            devices.append(YandexDevice(id: id, name: name, type: type, itemType: itemType,
                                                        isOn: value, supportsOnOff: onOff != nil, metrics: metrics, isAvailable: availability))
                        }
                    }
                    DiagnosticsLogger.shared.write("QUASAR: домов=\(houses.count), устройств=\(devices.count)")
                    self.enrichClimateMetrics(devices, completion: completion)
                } catch {
                    completion(.failure(error))
                }
            }
        }
    }



    // В кратком списке Quasar свойства датчиков могут отсутствовать.
    // Для климатических/температурных датчиков запрашиваем карточку устройства отдельно.
    private func enrichClimateMetrics(_ devices: [YandexDevice],
                                      completion: @escaping (Result<[YandexDevice], Error>) -> Void) {
        var enriched = devices
        let candidates = devices.indices.filter { index in
            let device = devices[index]
            let identity = (device.name + " " + device.type).lowercased()
            let isClimateSensor = ["датчик", "sensor", "climate", "термом", "temperature", "humidity", "климат"]
                .contains(where: { identity.contains($0) })
            guard isClimateSensor else { return false }
            let metrics = device.metrics.map { $0.lowercased() }
            let hasTemperature = metrics.contains {
                $0.contains("температура:") || $0.contains("temperature:")
            }
            let hasHumidity = metrics.contains {
                $0.contains("влажность:") || $0.contains("humidity:")
            }
            // Подробные карточки загружаем только для климатических датчиков.
            return !(hasTemperature && hasHumidity)
        }
        guard !candidates.isEmpty else {
            completion(.success(enriched))
            return
        }

        let group = DispatchGroup()
        let lock = NSLock()
        for index in candidates {
            let device = devices[index]
            let pluralType = device.itemType.hasSuffix("s") ? device.itemType : device.itemType + "s"
            let url = base + "/m/user/\(pluralType)/\(device.id)"
            group.enter()
            request("GET", url, headers: [:], body: nil) { result in
                defer { group.leave() }
                guard case .success(let data) = result,
                      let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
                    return
                }
                let metrics = Self.findMetrics(in: object)
                guard !metrics.isEmpty else {
                    DiagnosticsLogger.shared.write("QUASAR: подробности «\(device.name)» получены, но распознанных показаний нет; ключи ответа=[\(object.keys.sorted().joined(separator: ","))].")
                    return
                }
                lock.lock()
                var seenMetrics = Set<String>()
                let mergedMetrics = (device.metrics + metrics).filter { seenMetrics.insert($0).inserted }
                enriched[index] = YandexDevice(id: device.id, name: device.name, type: device.type,
                    itemType: device.itemType, isOn: device.isOn, supportsOnOff: device.supportsOnOff,
                    metrics: mergedMetrics, isAvailable: device.isAvailable)
                lock.unlock()
                let metricNames = metrics.map { $0.components(separatedBy: ":").first ?? $0 }.joined(separator: ", ")
                DiagnosticsLogger.shared.write("QUASAR: «\(device.name)» — получены свойства: \(metricNames).")
            }
        }
        group.notify(queue: .global(qos: .userInitiated)) {
            completion(.success(enriched))
        }
    }

    // В ответах Quasar свойства могут находиться на разных уровнях дерева.
    // Не прекращаем поиск после первого массива properties: у него могут быть,
    // например, только влажность/батарея, а температура — во вложенном объекте.
    private static func findMetrics(in object: [String: Any]) -> [String] {
        var found: [String] = []
        func walk(_ value: Any) {
            if let dictionary = value as? [String: Any] {
                if let properties = dictionary["properties"] as? [[String: Any]] {
                    found.append(contentsOf: readMetrics(properties))
                }
                // Некоторые ответы возвращают само свойство, а не массив properties.
                found.append(contentsOf: readMetrics([dictionary]))
                for nested in dictionary.values { walk(nested) }
            } else if let array = value as? [Any] {
                for item in array { walk(item) }
            }
        }
        walk(object)
        var seen = Set<String>()
        return found.filter { seen.insert($0).inserted }
    }

    private static func readAvailability(_ raw: [String: Any]) -> Bool? {
        for key in ["is_available", "available", "is_online", "online", "is_connected", "connected"] {
            if let value = raw[key] as? Bool { return value }
        }
        if let state = raw["state"] as? [String: Any] {
            for key in ["is_available", "available", "is_online", "online", "is_connected", "connected"] {
                if let value = state[key] as? Bool { return value }
            }
        }
        return nil
    }

    private static func readMetrics(_ properties: [[String: Any]]) -> [String] {
        let titles: [String: String] = [
            "temperature": "Температура", "humidity": "Влажность",
            "pressure": "Давление", "co2_level": "CO₂",
            "pm1_density": "PM1", "pm2.5_density": "PM2.5",
            "pm10_density": "PM10", "battery_level": "Батарея"
        ]
        return properties.compactMap { property in
            let state = property["state"] as? [String: Any]
            let parameters = property["parameters"] as? [String: Any]
            let stateParameters = state?["parameters"] as? [String: Any]
            let instance = state?["instance"] as? String
                ?? property["instance"] as? String
                ?? parameters?["instance"] as? String
                ?? stateParameters?["instance"] as? String
                ?? (property["type"] as? String)?.components(separatedBy: ".").last
                ?? ""
            guard let title = titles[instance] else { return nil }
            let rawValue = state?["value"] ?? property["value"] ?? stateParameters?["value"]
            guard let value = rawValue, !(value is NSNull) else { return nil }
            let suffix = instance == "temperature" ? "°" : (instance == "humidity" ? "%" : (instance == "pressure" ? " мм" : (instance == "battery_level" ? "%" : "")))
            return "\(title): \(value)\(suffix)"
        }
    }

    private func fetchCSRF(completion: @escaping (Result<String, Error>) -> Void) {
        if let cached = cachedCSRFToken {
            completion(.success(cached))
            return
        }
        csrfWaiters.append(completion)
        guard !csrfRequestInFlight else { return }
        csrfRequestInFlight = true
        request("GET", "https://yandex.ru/iot", headers: [:], body: nil) { result in
            DispatchQueue.main.async {
            let tokenResult: Result<String, Error>
            switch result {
            case .failure(let error):
                tokenResult = .failure(error)
            case .success(let data):
                guard let html = String(data: data, encoding: .utf8),
                      let range = html.range(of: #"\"csrfToken2\":\"([^\"]+)\""#, options: .regularExpression) else {
                    tokenResult = .failure(self.error("Не удалось получить CSRF-токен Яндекса."))
                    break
                }
                let match = String(html[range])
                let token = match.replacingOccurrences(of: #"\"csrfToken2\":\""#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"\"$"#, with: "", options: .regularExpression)
                self.cachedCSRFToken = token
                tokenResult = .success(token)
            }
            let waiters = self.csrfWaiters
            self.csrfWaiters.removeAll()
            self.csrfRequestInFlight = false
            waiters.forEach { $0(tokenResult) }
            }
        }
    }

    func prepareForActions() { fetchCSRF { _ in } }

    func setPower(device: YandexDevice, on: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        // Quasar returns both singular and plural item_type values in device records.
        let collection = device.itemType.hasSuffix("s") ? device.itemType : device.itemType + "s"
        let path = "/m/user/\(collection)/\(device.id)/actions"
        fetchCSRF { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let csrf):
                self.performPowerAction(device: device, on: on, path: path,
                                        csrf: csrf, retryAfterAuthFailure: true,
                                        completion: completion)
            }
        }
    }

    private func performPowerAction(device: YandexDevice, on: Bool, path: String, csrf: String,
                                    retryAfterAuthFailure: Bool,
                                    completion: @escaping (Result<Void, Error>) -> Void) {
        let body: [String: Any] = [
            "actions": [[
                "type": "devices.capabilities.on_off",
                "state": ["instance": "on", "value": on]
            ]]
        ]
        let data = try? JSONSerialization.data(withJSONObject: body, options: [])
        DiagnosticsLogger.shared.write("QUASAR: отправка команды \(on ? "ВКЛ" : "ВЫКЛ") устройству «\(device.name)»")
        request("POST", base + path,
                headers: ["Content-Type": "application/json", "x-csrf-token": csrf],
                body: data) { result in
            switch result {
            case .failure(let error):
                let httpError = error as NSError
                if retryAfterAuthFailure && httpError.domain == "QuasarHTTP" &&
                    (httpError.code == 401 || httpError.code == 403) {
                    DiagnosticsLogger.shared.write("QUASAR: CSRF отклонён HTTP \(httpError.code), обновляю токен и повторяю команду один раз")
                    self.cachedCSRFToken = nil
                    self.fetchCSRF { refreshed in
                        switch refreshed {
                        case .failure(let refreshError): completion(.failure(refreshError))
                        case .success(let newCSRF):
                            self.performPowerAction(device: device, on: on, path: path,
                                                    csrf: newCSRF, retryAfterAuthFailure: false,
                                                    completion: completion)
                        }
                    }
                } else {
                    DiagnosticsLogger.shared.write("QUASAR: ошибка команды устройству «\(device.name)»: \(error.localizedDescription)")
                    completion(.failure(error))
                }
            case .success(let responseData):
                do {
                    let object = try JSONSerialization.jsonObject(with: responseData, options: []) as? [String: Any] ?? [:]
                    guard object["status"] as? String == "ok" else {
                        completion(.failure(self.error("Яндекс не подтвердил команду устройству.")))
                        return
                    }
                    DiagnosticsLogger.shared.write("QUASAR: команда \(on ? "ВКЛ" : "ВЫКЛ") принята устройством «\(device.name)»")
                    completion(.success(()))
                } catch { completion(.failure(error)) }
            }
        }
    }

    private func postJSON(_ url: String, json: [String: Any], headers: [String: String],
                          completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let data = try? JSONSerialization.data(withJSONObject: json, options: [])
        request("POST", url, headers: headers.merging(["Content-Type": "application/json"]) { $1 }, body: data) {
            completion(self.decode($0))
        }
    }

    private func postForm(_ url: String, fields: [String: String], headers: [String: String],
                          completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let body = fields.map {
            "\(self.escape($0.key))=\(self.escape($0.value))"
        }.joined(separator: "&").data(using: .utf8)
        var merged = headers
        merged["Content-Type"] = "application/x-www-form-urlencoded"
        request("POST", url, headers: merged, body: body) { completion(self.decode($0)) }
    }

    private func decode(_ result: Result<Data, Error>) -> Result<[String: Any], Error> {
        switch result {
        case .failure(let error): return .failure(error)
        case .success(let data):
            do {
                return .success(try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] ?? [:])
            } catch { return .failure(error) }
        }
    }

    private func request(_ method: String, _ url: String, headers: [String: String],
                         body: Data?, completion: @escaping (Result<Data, Error>) -> Void) {
        guard let requestURL = URL(string: url) else {
            completion(.failure(error("Некорректный адрес запроса.")))
            return
        }
        var req = URLRequest(url: requestURL)
        req.httpMethod = method
        req.httpBody = body
        // Команды устройствам не держим на сетевом тайм-ауте QR/служебных запросов:
        // при зависшем Quasar быстрее переключаемся на резервный официальный API.
        req.timeoutInterval = url.contains("/actions") ? 8 : 20
        req.httpShouldHandleCookies = true
        req.setValue("Mozilla/5.0 (iPad; CPU OS 12_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        for (key, value) in headers { req.setValue(value, forHTTPHeaderField: key) }
        session.dataTask(with: req) { data, response, networkError in
            if let networkError = networkError {
                completion(.failure(networkError))
                return
            }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(self.error("Пустой ответ сервера Яндекса.")))
                return
            }
            guard (200...299).contains(http.statusCode) else {
                completion(.failure(NSError(domain: "QuasarHTTP", code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "Яндекс вернул HTTP \(http.statusCode)."])))
                return
            }
            completion(.success(data))
        }.resume()
    }

    private func sessionFileURL() -> URL? {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("myhome-quasar-session.dat")
    }

    private func saveToken(_ token: String) {
        guard let data = token.data(using: .utf8) else { return }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "com.bladeblack88.myhome.quasar",
                                    kSecAttrAccount as String: "x-token"]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)

        // Резервные хранилища нужны для jailbreak-сборок, где Keychain может быть недоступен.
        UserDefaults.standard.set(token, forKey: "myhome.quasar.x-token")
        UserDefaults.standard.synchronize()
        var fileSaved = false
        if let url = sessionFileURL() {
            do {
                try data.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes(
                    [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                    ofItemAtPath: url.path
                )
                fileSaved = true
            } catch {
                DiagnosticsLogger.shared.write("СЕССИЯ: резервная запись в файл не удалась.")
            }
        }
        let keychainToken = readKeychainToken()
        let defaultsSaved = UserDefaults.standard.string(forKey: "myhome.quasar.x-token") == token
        let saved = keychainToken == token || defaultsSaved || fileSaved
        DiagnosticsLogger.shared.write("СЕССИЯ: сохранение Keychain=\(status), UserDefaults=\(defaultsSaved), файл=\(fileSaved), итог=\(saved)")
    }

    func hasSavedSession() -> Bool {
        let found = loadToken() != nil
        DiagnosticsLogger.shared.write("СЕССИЯ: сохранённый токен=\(found ? "ЕСТЬ" : "НЕТ")")
        return found
    }

    private func readKeychainToken() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "com.bladeblack88.myhome.quasar",
                                    kSecAttrAccount as String: "x-token",
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func loadToken() -> String? {
        if let token = readKeychainToken(), !token.isEmpty { return token }
        if let url = sessionFileURL(), let data = try? Data(contentsOf: url),
           let token = String(data: data, encoding: .utf8), !token.isEmpty { return token }
        let token = UserDefaults.standard.string(forKey: "myhome.quasar.x-token")
        return (token?.isEmpty == false) ? token : nil
    }

    private func escape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func pendingError() -> Error {
        NSError(domain: "QuasarAPI", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Ожидается подтверждение QR-кода."])
    }

    private func error(_ message: String) -> Error {
        NSError(domain: "QuasarAPI", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
