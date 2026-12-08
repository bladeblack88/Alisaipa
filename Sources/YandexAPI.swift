import Foundation

struct YandexHomeInfo {
    let devices: [YandexDevice]
    let households: [String]
    let requestID: String
}

struct YandexDevice {
    let id: String
    let name: String
    let type: String
    let isOn: Bool?
    let supportsOnOff: Bool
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
        request(path: "user/info", method: "GET", body: nil) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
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
                    return YandexDevice(id: id, name: name, type: type,
                                        isOn: retrievable ? value : nil,
                                        supportsOnOff: onOff != nil)
                }
                let households = (object["households"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
                let requestID = object["request_id"] as? String ?? "нет"
                completion(.success(YandexHomeInfo(devices: devices, households: households, requestID: requestID)))
            }
        }
    }

    func setPower(device: YandexDevice, on: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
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
            case .failure(let error): completion(.failure(error))
            case .success(let object):
                if (object["status"] as? String) == "ok" {
                    completion(.success(()))
                } else {
                    completion(.failure(NSError(domain: "YandexAPI", code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "Яндекс не подтвердил выполнение команды."])))
                }
            }
        }
    }

    private func request(path: String, method: String, body: [String: Any]?,
                         completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let token = token else {
            completion(.failure(NSError(domain: "YandexAPI", code: 401,
                userInfo: [NSLocalizedDescriptionKey: "OAuth-токен не добавлен в сборку."])))
            return
        }
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body = body {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        }
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(NSError(domain: "YandexAPI", code: 0,
                    userInfo: [NSLocalizedDescriptionKey: "Нет ответа от Яндекса."])))
                return
            }
            guard (200...299).contains(http.statusCode) else {
                let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                completion(.failure(NSError(domain: "YandexAPI", code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: message])))
                return
            }
            do {
                let object = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] ?? [:]
                completion(.success(object))
            } catch { completion(.failure(error)) }
        }.resume()
    }
}
