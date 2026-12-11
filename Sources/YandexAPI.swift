import Foundation

struct YandexHomeInfo {
    let devices: [YandexDevice]
    let households: [String]
    let scenarios: [YandexScenario]
    let requestID: String
}

struct YandexScenario {
    let id: String
    let name: String
    let isActive: Bool
}

struct YandexDevice {
    let id: String
    let name: String
    let type: String
    let itemType: String
    let isOn: Bool?
    let supportsOnOff: Bool
    let metrics: [String]
    let isAvailable: Bool?

    init(id: String, name: String, type: String, itemType: String = "device",
         isOn: Bool?, supportsOnOff: Bool, metrics: [String] = [], isAvailable: Bool? = nil) {
        self.id = id
        self.name = name
        self.type = type
        self.itemType = itemType
        self.isOn = isOn
        self.supportsOnOff = supportsOnOff
        self.metrics = metrics
        self.isAvailable = isAvailable
    }
}

final class DiagnosticsLogger {
    static let shared = DiagnosticsLogger()
    private let queue = DispatchQueue(label: "myhome.diagnostics")
    private let formatter: ISO8601DateFormatter = ISO8601DateFormatter()

    private var logURL: URL {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("MYHOME-diagnostics.log")
    }

    func write(_ message: String) {
        queue.async {
            let line = "[\(self.formatter.string(from: Date()))] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if FileManager.default.fileExists(atPath: self.logURL.path),
               let handle = try? FileHandle(forWritingTo: self.logURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            } else {
                try? data.write(to: self.logURL, options: .atomic)
            }
        }
    }

    func url() -> URL { return logURL }

    func contents(completion: @escaping (String) -> Void) {
        queue.async {
            let text = (try? String(contentsOf: self.logURL, encoding: .utf8)) ?? ""
            completion(text)
        }
    }

    func clear() {
        queue.sync { try? FileManager.default.removeItem(at: logURL) }
        write("=== ЛОГ ОЧИЩЕН ===")
    }
}

final class YandexAPI {
    static let shared = YandexAPI()
    private let base = URL(string: "https://api.iot.yandex.net/v1.0")!

    var token: String? {
        let value = Bundle.main.object(forInfoDictionaryKey: "YandexOAuthToken") as? String
        guard let token = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty, !token.contains("$(") else { return nil }
        return token
    }

    func fetchDevices(completion: @escaping (Result<YandexHomeInfo, Error>) -> Void) {
        DiagnosticsLogger.shared.write("Запрос списка: GET /user/info")
        request(path: "user/info", method: "GET", body: nil) { result in
            switch result {
            case .failure(let error):
                DiagnosticsLogger.shared.write("ОШИБКА получения списка: \(error.localizedDescription)")
                completion(.failure(error))
            case .success(let object):
                let rawDevices = object["devices"] as? [[String: Any]] ?? []
                let devices = rawDevices.compactMap { raw -> YandexDevice? in
                    guard let id = raw["id"] as? String,
                          let name = raw["name"] as? String else { return nil }
                    let type = raw["type"] as? String ?? ""
                    let capabilities = raw["capabilities"] as? [[String: Any]] ?? []
                    let onOff = capabilities.first {
                        ($0["type"] as? String) == "devices.capabilities.on_off"
                    }
                    let retrievable = onOff?["retrievable"] as? Bool ?? false
                    let state = onOff?["state"] as? [String: Any]
                    let value = state?["value"] as? Bool
                    let metrics = Self.readMetrics(raw["properties"] as? [[String: Any]] ?? [])
                    let availability = (raw["available"] as? Bool) ?? (raw["is_online"] as? Bool)
                    return YandexDevice(id: id, name: name, type: type,
                                        isOn: retrievable ? value : nil,
                                        supportsOnOff: onOff != nil, metrics: metrics, isAvailable: availability)
                }
                let households = (object["households"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
                let scenarios = (object["scenarios"] as? [[String: Any]] ?? []).compactMap { raw -> YandexScenario? in
                    guard let id = raw["id"] as? String, let name = raw["name"] as? String else { return nil }
                    return YandexScenario(id: id, name: name, isActive: raw["is_active"] as? Bool ?? true)
                }
                let requestID = object["request_id"] as? String ?? "нет"
                let keys = object.keys.sorted().joined(separator: ",")
                DiagnosticsLogger.shared.write("ОТВЕТ user/info: ключи=[\(keys)], домов=\(households.count), устройств в JSON=\(rawDevices.count), распознано=\(devices.count), сценариев=\(scenarios.count), request_id=\(requestID)")
                if rawDevices.count != devices.count {
                    DiagnosticsLogger.shared.write("ПРЕДУПРЕЖДЕНИЕ: часть записей устройств не распознана (нет id или name)")
                }
                if !object.keys.contains("devices") {
                    DiagnosticsLogger.shared.write("ПРЕДУПРЕЖДЕНИЕ: в ответе отсутствует ключ devices")
                }
                completion(.success(YandexHomeInfo(devices: devices, households: households, scenarios: scenarios, requestID: requestID)))
            }
        }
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
            let instance = state?["instance"] as? String ?? property["instance"] as? String ?? ""
            guard let title = titles[instance], let value = state?["value"] ?? property["value"] else { return nil }
            let suffix = instance == "temperature" ? "°" : (instance == "humidity" ? "%" : (instance == "pressure" ? " мм" : (instance == "battery_level" ? "%" : "")))
            return "\(title): \(value)\(suffix)"
        }
    }

    func setPower(device: YandexDevice, on: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        DiagnosticsLogger.shared.write("Команда устройства: имя=\(device.name), тип=\(device.type), действие=\(on ? "ВКЛ" : "ВЫКЛ")")
        let body: [String: Any] = [
            "devices": [[
                "id": device.id,
                "actions": [[
                    "type": "devices.capabilities.on_off",
                    "state": ["instance": "on", "value": on]
                ]]
            ]]
        ]
        request(path: "devices/actions", method: "POST", body: body) { result in
            switch result {
            case .failure(let error):
                DiagnosticsLogger.shared.write("ОШИБКА команды: \(error.localizedDescription)")
                completion(.failure(error))
            case .success(let object):
                let status = object["status"] as? String ?? "не указан"
                DiagnosticsLogger.shared.write("Ответ команды: status=\(status), ключи=[\(object.keys.sorted().joined(separator: ","))]")
                if status == "ok" {
                    completion(.success(()))
                } else {
                    completion(.failure(NSError(domain: "YandexAPI", code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "Яндекс не подтвердил выполнение команды."])))
                }
            }
        }
    }

    func runScenario(_ scenario: YandexScenario, completion: @escaping (Result<Void, Error>) -> Void) {
        guard scenario.isActive else {
            completion(.failure(NSError(domain: "YandexAPI", code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Этот сценарий сейчас неактивен."])))
            return
        }
        DiagnosticsLogger.shared.write("Запуск сценария: \(scenario.name)")
        request(path: "scenarios/\(scenario.id)/actions", method: "POST", body: nil) { result in
            switch result {
            case .failure(let error):
                DiagnosticsLogger.shared.write("ОШИБКА запуска сценария: \(error.localizedDescription)")
                completion(.failure(error))
            case .success(let object):
                let status = object["status"] as? String ?? "не указан"
                let requestID = object["request_id"] as? String ?? "нет"
                DiagnosticsLogger.shared.write("Ответ сценария: status=\(status), request_id=\(requestID)")
                if status == "ok" {
                    completion(.success(()))
                } else {
                    completion(.failure(NSError(domain: "YandexAPI", code: 4,
                        userInfo: [NSLocalizedDescriptionKey: object["message"] as? String ?? "Яндекс не подтвердил запуск сценария."])))
                }
            }
        }
    }

    private func request(path: String, method: String, body: [String: Any]?,
                         completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let token = token else {
            DiagnosticsLogger.shared.write("ОШИБКА: OAuth-токен отсутствует в сборке")
            completion(.failure(NSError(domain: "YandexAPI", code: 401,
                userInfo: [NSLocalizedDescriptionKey: "OAuth-токен не добавлен в сборку."])))
            return
        }
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 6
        if let body = body {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        }
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                DiagnosticsLogger.shared.write("СЕТЕВАЯ ОШИБКА \(method) /\(path): \(error.localizedDescription)")
                completion(.failure(error))
                return
            }
            guard let http = response as? HTTPURLResponse, let data = data else {
                DiagnosticsLogger.shared.write("ОШИБКА: пустой или некорректный HTTP-ответ для /\(path)")
                completion(.failure(NSError(domain: "YandexAPI", code: 0,
                    userInfo: [NSLocalizedDescriptionKey: "Нет ответа от Яндекса."])))
                return
            }
            DiagnosticsLogger.shared.write("HTTP \(http.statusCode) для \(method) /\(path), байт=\(data.count)")
            guard (200...299).contains(http.statusCode) else {
                let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                let safeMessage = message.replacingOccurrences(of: token, with: "[СКРЫТО]")
                DiagnosticsLogger.shared.write("ТЕЛО ОШИБКИ HTTP: \(safeMessage)")
                completion(.failure(NSError(domain: "YandexAPI", code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: safeMessage])))
                return
            }
            do {
                let object = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] ?? [:]
                completion(.success(object))
            } catch {
                DiagnosticsLogger.shared.write("ОШИБКА JSON для /\(path): \(error.localizedDescription)")
                completion(.failure(error))
            }
        }.resume()
    }
}
