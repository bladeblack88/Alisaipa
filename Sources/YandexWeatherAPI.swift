import Foundation

struct YandexWeatherSnapshot {
    let temperature: Int
    let feelsLike: Int
    let humidity: Int
    let condition: String
}

final class YandexWeatherAPI {
    static let shared = YandexWeatherAPI()
    private init() {}

    // Центр Донецка
    private let latitude = 48.0159
    private let longitude = 37.8029

    func fetchCurrent(completion: @escaping (Result<YandexWeatherSnapshot, Error>) -> Void) {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "YandexWeatherAPIKey") as? String,
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(.failure(NSError(domain: "MYHOME.Weather", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Не найден ключ Яндекс Погоды в сборке."])))
            return
        }

        var components = URLComponents(string: "https://api.weather.yandex.ru/v2/forecast")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(latitude)),
            URLQueryItem(name: "lon", value: String(longitude)),
            URLQueryItem(name: "lang", value: "ru_RU"),
            URLQueryItem(name: "hours", value: "false"),
            URLQueryItem(name: "limit", value: "1")
        ]
        guard let url = components.url else {
            completion(.failure(NSError(domain: "MYHOME.Weather", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось сформировать запрос погоды."])))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue(key, forHTTPHeaderField: "X-Yandex-Weather-Key")

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(NSError(domain: "MYHOME.Weather", code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "Пустой ответ сервера погоды."])))
                return
            }
            guard http.statusCode == 200 else {
                let message = http.statusCode == 403
                    ? "Яндекс отклонил ключ или тариф API. Проверьте настройки ключа."
                    : "Сервис погоды ответил кодом HTTP \(http.statusCode)."
                completion(.failure(NSError(domain: "MYHOME.Weather", code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: message])))
                return
            }
            do {
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let fact = json?["fact"] as? [String: Any]
                guard let temperature = fact?["temp"] as? NSNumber,
                      let feelsLike = fact?["feels_like"] as? NSNumber,
                      let humidity = fact?["humidity"] as? NSNumber,
                      let rawCondition = fact?["condition"] as? String else {
                    throw NSError(domain: "MYHOME.Weather", code: 4,
                        userInfo: [NSLocalizedDescriptionKey: "В ответе Яндекс Погоды нет текущих погодных данных."])
                }
                let names: [String: String] = [
                    "clear": "ясно", "partly-cloudy": "малооблачно", "cloudy": "облачно",
                    "overcast": "пасмурно", "drizzle": "морось", "light-rain": "небольшой дождь",
                    "rain": "дождь", "moderate-rain": "дождь", "heavy-rain": "сильный дождь",
                    "continuous-heavy-rain": "ливень", "showers": "ливень",
                    "wet-snow": "мокрый снег", "light-snow": "небольшой снег",
                    "snow": "снег", "snow-showers": "снегопад", "hail": "град",
                    "thunderstorm": "гроза", "thunderstorm-with-rain": "гроза с дождём",
                    "thunderstorm-with-hail": "гроза с градом"
                ]
                let result = YandexWeatherSnapshot(
                    temperature: temperature.intValue,
                    feelsLike: feelsLike.intValue,
                    humidity: humidity.intValue,
                    condition: names[rawCondition] ?? "погода"
                )
                completion(.success(result))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}
