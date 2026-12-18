import UIKit
import CoreImage

final class QuasarQRViewController: UIViewController {
    var onDevicesLoaded: (([YandexDevice]) -> Void)?
    private let imageView = UIImageView()
    private let statusLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private let activity = UIActivityIndicatorView(style: .whiteLarge)
    private var backgroundGradient: CAGradientLayer?
    private var timer: Timer?
    private var isChecking = false
    private var isStarting = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.006, green: 0.018, blue: 0.055, alpha: 1)
        title = "Подключение Яндекса"
        buildUI()
        begin()
    }
    override var prefersStatusBarHidden: Bool { return true }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        backgroundGradient?.frame = view.bounds
    }
    deinit { timer?.invalidate() }

    private func buildUI() {
        let glow = CAGradientLayer()
        glow.colors = [
            UIColor(red: 0.025, green: 0.19, blue: 0.34, alpha: 1).cgColor,
            UIColor(red: 0.008, green: 0.045, blue: 0.13, alpha: 1).cgColor,
            UIColor(red: 0.004, green: 0.012, blue: 0.045, alpha: 1).cgColor
        ]
        glow.startPoint = CGPoint(x: 0, y: 0)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.frame = view.bounds
        backgroundGradient = glow
        view.layer.insertSublayer(glow, at: 0)

        let titleLabel = UILabel()
        titleLabel.text = "ПОДКЛЮЧЕНИЕ ЯНДЕКСА"
        titleLabel.textColor = UIColor(red: 0.88, green: 0.97, blue: 1, alpha: 1)
        titleLabel.font = UIFont.systemFont(ofSize: 24, weight: .heavy)
        titleLabel.textAlignment = .center
        titleLabel.layer.shadowColor = UIColor(red: 0.12, green: 0.68, blue: 1, alpha: 1).cgColor
        titleLabel.layer.shadowOpacity = 0.8
        titleLabel.layer.shadowRadius = 12

        let hint = UILabel()
        hint.text = "Откройте камеру телефона, на котором выполнен вход в нужный аккаунт Яндекса, и отсканируйте код."
        hint.textColor = UIColor(red: 0.62, green: 0.79, blue: 0.91, alpha: 1)
        hint.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        hint.textAlignment = .center
        hint.numberOfLines = 0

        let qrFrame = UIView()
        qrFrame.backgroundColor = .white
        qrFrame.layer.cornerRadius = 22
        qrFrame.layer.borderWidth = 3
        qrFrame.layer.borderColor = UIColor(red: 0.28, green: 0.84, blue: 1, alpha: 1).cgColor
        qrFrame.layer.shadowColor = UIColor(red: 0.04, green: 0.62, blue: 1, alpha: 1).cgColor
        qrFrame.layer.shadowOpacity = 0.65
        qrFrame.layer.shadowRadius = 24
        qrFrame.layer.shadowOffset = .zero
        qrFrame.translatesAutoresizingMaskIntoConstraints = false

        imageView.backgroundColor = .white
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        qrFrame.addSubview(imageView)

        statusLabel.text = "СОЗДАЁМ ЗАЩИЩЁННЫЙ QR-КОД…"
        statusLabel.textColor = UIColor(red: 0.45, green: 0.82, blue: 1, alpha: 1)
        statusLabel.font = UIFont.systemFont(ofSize: 13, weight: .bold)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        activity.hidesWhenStopped = true
        activity.color = UIColor(red: 0.30, green: 0.82, blue: 1, alpha: 1)
        activity.startAnimating()

        retryButton.setTitle("↻  ОБНОВИТЬ QR-КОД", for: .normal)
        retryButton.setTitleColor(UIColor(red: 0.72, green: 0.94, blue: 1, alpha: 1), for: .normal)
        retryButton.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .heavy)
        retryButton.backgroundColor = UIColor(red: 0.025, green: 0.20, blue: 0.34, alpha: 1)
        retryButton.layer.cornerRadius = 14
        retryButton.layer.borderWidth = 1
        retryButton.layer.borderColor = UIColor(red: 0.22, green: 0.72, blue: 1, alpha: 0.85).cgColor
        retryButton.contentEdgeInsets = UIEdgeInsets(top: 13, left: 18, bottom: 13, right: 18)
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        retryButton.isHidden = false

        closeButton.setTitle("ЗАКРЫТЬ", for: .normal)
        closeButton.setTitleColor(UIColor(red: 0.48, green: 0.70, blue: 0.83, alpha: 1), for: .normal)
        closeButton.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        let statusStack = UIStackView(arrangedSubviews: [activity, statusLabel])
        statusStack.axis = .vertical
        statusStack.alignment = .center
        statusStack.spacing = 8
        let stack = UIStackView(arrangedSubviews: [titleLabel, hint, qrFrame, statusStack, retryButton, closeButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 15
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 34),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -34),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            hint.widthAnchor.constraint(lessThanOrEqualToConstant: 540),
            qrFrame.widthAnchor.constraint(equalToConstant: 258),
            qrFrame.heightAnchor.constraint(equalToConstant: 258),
            imageView.leadingAnchor.constraint(equalTo: qrFrame.leadingAnchor, constant: 12),
            imageView.trailingAnchor.constraint(equalTo: qrFrame.trailingAnchor, constant: -12),
            imageView.topAnchor.constraint(equalTo: qrFrame.topAnchor, constant: 12),
            imageView.bottomAnchor.constraint(equalTo: qrFrame.bottomAnchor, constant: -12),
            retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
    }

    private func begin() {
        guard !isStarting else { return }
        isStarting = true
        timer?.invalidate()
        imageView.image = nil
        retryButton.isHidden = false
        retryButton.setTitle("↻  ОБНОВИТЬ QR-КОД", for: .normal)
        activity.startAnimating()
        statusLabel.textColor = UIColor(red: 0.45, green: 0.82, blue: 1, alpha: 1)
        statusLabel.text = "СОЗДАЁМ ЗАЩИЩЁННЫЙ QR-КОД…"
        QuasarAPI.shared.startQR { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isStarting = false
                self.activity.stopAnimating()
                switch result {
                case .failure(let error):
                    self.statusLabel.text = "НЕ УДАЛОСЬ ПОЛУЧИТЬ QR-КОД\n\(error.localizedDescription)"
                    self.statusLabel.textColor = UIColor(red: 1, green: 0.48, blue: 0.48, alpha: 1)
                    self.retryButton.isHidden = false
                    self.retryButton.setTitle("↻  ПОВТОРИТЬ ПОДКЛЮЧЕНИЕ", for: .normal)
                case .success(let link):
                    guard let qr = self.makeQR(link) else {
                        self.statusLabel.text = "НЕ УДАЛОСЬ СОЗДАТЬ ИЗОБРАЖЕНИЕ QR-КОДА."
                        self.statusLabel.textColor = UIColor(red: 1, green: 0.48, blue: 0.48, alpha: 1)
                        self.retryButton.isHidden = false
                        self.retryButton.setTitle("↻  ПОВТОРИТЬ ПОДКЛЮЧЕНИЕ", for: .normal)
                        return
                    }
                    self.imageView.image = qr
                    self.statusLabel.text = "ОЖИДАЕМ ПОДТВЕРЖДЕНИЕ НА ТЕЛЕФОНЕ…"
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
        filter.setValue("H", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent.integral) else { return nil }
        return UIImage(cgImage: cgImage, scale: UIScreen.main.scale, orientation: .up)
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
                    self.activity.stopAnimating()
                    self.statusLabel.text = "ПОДКЛЮЧЕНО · УСТРОЙСТВ: \(devices.count)"
                    self.statusLabel.textColor = UIColor(red: 0.35, green: 0.92, blue: 0.68, alpha: 1)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        self.dismiss(animated: true) {
                            self.onDevicesLoaded?(devices)
                        }
                    }
                case .failure(let error):
                    if error.localizedDescription != "Ожидается подтверждение QR-кода." {
                        self.timer?.invalidate()
                        self.statusLabel.text = "ОШИБКА АВТОРИЗАЦИИ\n\(error.localizedDescription)"
                        self.statusLabel.textColor = UIColor(red: 1, green: 0.48, blue: 0.48, alpha: 1)
                        self.retryButton.isHidden = false
                        self.retryButton.setTitle("↻  ПОВТОРИТЬ ПОДКЛЮЧЕНИЕ", for: .normal)
                    }
                }
            }
        }
    }
    @objc private func retryTapped() { begin() }
    @objc private func closeTapped() {
        timer?.invalidate()
        dismiss(animated: true)
    }
}
