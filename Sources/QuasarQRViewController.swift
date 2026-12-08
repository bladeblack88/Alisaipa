import UIKit
import CoreImage

final class QuasarQRViewController: UIViewController {
    var onDevicesLoaded: (([YandexDevice]) -> Void)?

    private let imageView = UIImageView()
    private let statusLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private var timer: Timer?
    private var isChecking = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.047, blue: 0.09, alpha: 1)
        title = "Подключение Яндекса"
        buildUI()
        begin()
    }

    deinit { timer?.invalidate() }

    private func buildUI() {
        let titleLabel = UILabel()
        titleLabel.text = "ОТСКАНИРУЙТЕ QR-КОД"
        titleLabel.textColor = .white
        titleLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textAlignment = .center

        let hint = UILabel()
        hint.text = "Откройте камерой телефона, где выполнен вход в нужный аккаунт Яндекса. Подтвердите вход на телефоне."
        hint.textColor = UIColor(white: 0.78, alpha: 1)
        hint.font = UIFont.systemFont(ofSize: 15)
        hint.textAlignment = .center
        hint.numberOfLines = 0

        imageView.backgroundColor = .white
        imageView.contentMode = .scaleAspectFit
        imageView.layer.cornerRadius = 12
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.text = "Получаем QR-код…"
        statusLabel.textColor = UIColor(red: 0.55, green: 0.76, blue: 1, alpha: 1)
        statusLabel.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        closeButton.setTitle("Закрыть", for: .normal)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [titleLabel, hint, imageView, statusLabel, closeButton])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 230),
            imageView.heightAnchor.constraint(equalToConstant: 230),
            imageView.centerXAnchor.constraint(equalTo: stack.centerXAnchor)
        ])
    }

    private func begin() {
        QuasarAPI.shared.startQR { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .failure(let error):
                    self.statusLabel.text = "Не удалось создать QR-код: \(error.localizedDescription)"
                    self.statusLabel.textColor = UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1)
                case .success(let link):
                    self.imageView.image = self.makeQR(link)
                    self.statusLabel.text = "Ожидаем подтверждение на телефоне…"
                    self.timer = Timer.scheduledTimer(timeInterval: 3, target: self,
                                                      selector: #selector(self.checkStatus),
                                                      userInfo: nil, repeats: true)
                }
            }
        }
    }

    private func makeQR(_ value: String) -> UIImage? {
        guard let data = value.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        return UIImage(ciImage: scaled)
    }

    @objc private func checkStatus() {
        guard !isChecking else { return }
        isChecking = true
        QuasarAPI.shared.pollQR { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isChecking = false
                switch result {
                case .success(let devices):
                    self.timer?.invalidate()
                    self.statusLabel.text = "Подключено. Найдено устройств: \(devices.count)"
                    self.statusLabel.textColor = UIColor(red: 0.35, green: 0.85, blue: 0.62, alpha: 1)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        self.dismiss(animated: true) {
                            self.onDevicesLoaded?(devices)
                        }
                    }
                case .failure(let error):
                    if error.localizedDescription != "Ожидается подтверждение QR-кода." {
                        self.timer?.invalidate()
                        self.statusLabel.text = "Ошибка авторизации: \(error.localizedDescription)"
                        self.statusLabel.textColor = UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1)
                    }
                }
            }
        }
    }

    @objc private func closeTapped() {
        timer?.invalidate()
        dismiss(animated: true)
    }
}
