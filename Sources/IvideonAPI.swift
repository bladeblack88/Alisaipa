import UIKit

final class IvideonAPI {
    static let shared = IvideonAPI()
    private let base = URL(string: "https://openapi-alpha-eu01.ivideon.com")!
    private let cameraID = "100-y4iXBgzCDn0C8Jv08JcXDr:0"
    private let session: URLSession
    private var cachedToken: String?

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration: config)
    }

    func fetchPreview(completion: @escaping (Result<UIImage, Error>) -> Void) {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "IvideonAPIKey") as? String,
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(.failure(error("Не задан ключ Ivideon. Добавьте IVIDEON_API_KEY в Secrets репозитория Alisaipa.")))
            return
        }
        if let token = cachedToken {
            requestPreview(token: token) { [weak self] result in
                if case .failure = result { self?.cachedToken = nil }
                completion(result)
            }
        } else {
            cloneAccessToken(apiKey: key) { [weak self] result in
                switch result {
                case .success(let token):
                    self?.cachedToken = token
                    self?.requestPreview(token: token, completion: completion)
                case .failure(let failure): completion(.failure(failure))
                }
            }
        }
    }

    private func cloneAccessToken(apiKey: String, completion: @escaping (Result<String, Error>) -> Void) {
        var request = URLRequest(url: base.appendingPathComponent("api_keys").queryURL("op", "FIND"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        session.dataTask(with: request) { [weak self] data, response, networkError in
            if let networkError = networkError { completion(.failure(networkError)); return }
            guard let self = self, let data = data,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                completion(.failure(self?.apiError(data: data, response: response, label: "APIKey FIND") ?? NSError(domain: "Ivideon", code: 11)))
                return
            }
            do {
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let items = (json?["result"] as? [String: Any])?["items"] as? [[String: Any]]
                guard let keyID = items?.compactMap({ $0["id"] as? String }).first else {
                    throw self.error("Ivideon не вернул идентификатор API-ключа")
                }
                self.cloneKey(id: keyID, apiKey: apiKey, completion: completion)
            } catch { completion(.failure(error)) }
        }.resume()
    }

    private func cloneKey(id: String, apiKey: String, completion: @escaping (Result<String, Error>) -> Void) {
        var request = URLRequest(url: base.appendingPathComponent("api_keys").appendingPathComponent(id).queryURL("op", "CLONE"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        session.dataTask(with: request) { [weak self] data, response, networkError in
            if let networkError = networkError { completion(.failure(networkError)); return }
            guard let self = self, let data = data,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                completion(.failure(self?.apiError(data: data, response: response, label: "APIKey CLONE") ?? NSError(domain: "Ivideon", code: 12)))
                return
            }
            do {
                let json = try JSONSerialization.jsonObject(with: data)
                guard let token = self.findToken(in: json) else { throw self.error("Ivideon не вернул временный токен") }
                completion(.success(token))
            } catch { completion(.failure(error)) }
        }.resume()
    }

    private func findToken(in value: Any) -> String? {
        if let object = value as? [String: Any] {
            for key in ["access_token", "token", "id"] {
                if let candidate = object[key] as? String, candidate.hasPrefix("xtok-") { return candidate }
            }
            for child in object.values { if let found = findToken(in: child) { return found } }
        } else if let array = value as? [Any] {
            for child in array { if let found = findToken(in: child) { return found } }
        }
        return nil
    }

    private func requestPreview(token: String, completion: @escaping (Result<UIImage, Error>) -> Void) {
        var components = URLComponents(url: base.appendingPathComponent("cameras").appendingPathComponent(cameraID).appendingPathComponent("live_preview"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "op", value: "GET"),
            URLQueryItem(name: "q", value: "2"),
            URLQueryItem(name: "access_token", value: token)
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("image/jpeg, application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        session.dataTask(with: request) { [weak self] data, response, networkError in
            if let networkError = networkError { completion(.failure(networkError)); return }
            guard let self = self, let data = data, let http = response as? HTTPURLResponse else {
                completion(.failure(self?.error("Пустой ответ Ivideon") ?? NSError(domain: "Ivideon", code: 13)))
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                completion(.failure(self.apiError(data: data, response: response, label: "live_preview")))
                return
            }
            if let image = UIImage(data: data) { completion(.success(image)); return }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let result = json["result"] as? [String: Any]
                if let encoded = (result?["image"] as? String) ?? (result?["data"] as? String),
                   let decoded = Data(base64Encoded: encoded), let image = UIImage(data: decoded) {
                    completion(.success(image)); return
                }
                if let text = (result?["url"] as? String) ?? (result?["img_url"] as? String),
                   let url = URL(string: text) {
                    self.session.dataTask(with: url) { imageData, _, fetchError in
                        if let fetchError = fetchError { completion(.failure(fetchError)); return }
                        if let imageData = imageData, let image = UIImage(data: imageData) {
                            completion(.success(image))
                        } else { completion(.failure(self.error("Ivideon вернул ссылку без изображения"))) }
                    }.resume()
                    return
                }
                completion(.failure(self.error(json["message"] as? String ?? "Неизвестный ответ live_preview")))
                return
            }
            completion(.failure(self.error("Ответ Ivideon не является изображением")))
        }.resume()
    }

    private func apiError(data: Data?, response: URLResponse?, label: String) -> Error {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        var message = "Ivideon \(label), HTTP \(status)"
        if let data = data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let detail = json["message"] as? String { message += ": " + detail }
        return error(message)
    }

    private func error(_ message: String) -> Error {
        NSError(domain: "Ivideon", code: 10, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private extension URL {
    func queryURL(_ name: String, _ value: String) -> URL {
        var parts = URLComponents(url: self, resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: name, value: value)]
        return parts.url!
    }
}

final class IvideonFullscreenViewController: UIViewController {
    private let imageView = UIImageView()
    private let status = UILabel()
    private var timer: Timer?
    private var requestInFlight = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(imageView)
        status.text = "Подключение к Ivideon…"
        status.textColor = .white
        status.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        status.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(status)
        let close = UIButton(type: .system)
        close.setTitle("✕", for: .normal)
        close.setTitleColor(.white, for: .normal)
        close.titleLabel?.font = UIFont.systemFont(ofSize: 28, weight: .bold)
        close.backgroundColor = UIColor(white: 0.15, alpha: 0.8)
        close.layer.cornerRadius = 22
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        view.addSubview(close)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            status.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            status.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            close.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            close.widthAnchor.constraint(equalToConstant: 44),
            close.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in self?.refresh() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    private func refresh() {
        guard !requestInFlight else { return }
        requestInFlight = true
        IvideonAPI.shared.fetchPreview { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.requestInFlight = false
                switch result {
                case .success(let image):
                    self.imageView.image = image
                    self.status.text = "IVIDEON · LIVE"
                case .failure(let failure):
                    self.status.text = failure.localizedDescription
                }
            }
        }
    }
}
