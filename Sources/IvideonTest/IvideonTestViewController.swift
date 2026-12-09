import UIKit

final class IvideonTestViewController: UIViewController {
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let detailsLabel = UILabel()
    private let checkButton = UIButton(type: .system)
    private let playbackModes: [(String, IvideonPlaybackMode)] = [
        ("ТЕСТ 1 · МЕТКИ ВРЕМЕНИ, БЕЗ БУФЕРА", .original),
        ("ТЕСТ 2 · НОВАЯ ШКАЛА ВРЕМЕНИ", .rebased),
        ("ТЕСТ 3 · ПОКАЗЫВАТЬ СРАЗУ", .immediate),
        ("ТЕСТ 4 · БУФЕР 4 С + ПОДАЧА ПО КАДРУ", .paced)
    ]
    private let codecButtons: [(String, String)] = [
        ("H.264", "h264"),
        ("H.265 / HEVC", "h265"),
        ("MJPEG", "mjpeg"),
        ("MPEG-4", "mpeg4")
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.055, blue: 0.10, alpha: 1)

        titleLabel.text = "IVIDEON · ТЕСТ КОДЕКОВ"
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 27, weight: .bold)
        titleLabel.textAlignment = .center

        statusLabel.text = "Выберите кодек. Для каждого будет создано отдельное подключение."
        statusLabel.textColor = UIColor(white: 0.9, alpha: 1)
        statusLabel.font = .systemFont(ofSize: 17, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        detailsLabel.text = "H.264 использует текущий декодер приложения. Для остальных вариантов приложение покажет, принял ли их сервер и какой кодек реально прислал. MJPEG/MPEG-4 могут не поддерживаться этой камерой."
        detailsLabel.textColor = UIColor(white: 0.62, alpha: 1)
        detailsLabel.font = .systemFont(ofSize: 13)
        detailsLabel.textAlignment = .center
        detailsLabel.numberOfLines = 0

        style(checkButton, title: "ПРОВЕРИТЬ ДОСТУП К API", color: UIColor(red: 0.25, green: 0.42, blue: 1, alpha: 1))
        checkButton.addTarget(self, action: #selector(checkAPI), for: .touchUpInside)

        let modeStack = UIStackView()
        modeStack.axis = .vertical
        modeStack.spacing = 8
        for (title, mode) in playbackModes {
            let button = UIButton(type: .system)
            style(button, title: title, color: UIColor(red: 0.12, green: 0.38, blue: 0.72, alpha: 1))
            button.accessibilityIdentifier = mode.rawValue
            button.addTarget(self, action: #selector(openPlaybackMode(_:)), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 46).isActive = true
            modeStack.addArrangedSubview(button)
        }

        let codecStack = UIStackView()
        codecStack.axis = .vertical
        codecStack.spacing = 10
        for (title, codec) in codecButtons {
            let button = UIButton(type: .system)
            style(button, title: "ПРОВЕРИТЬ " + title, color: UIColor(red: 0.08, green: 0.52, blue: 0.42, alpha: 1))
            button.accessibilityIdentifier = codec
            button.addTarget(self, action: #selector(openCodec(_:)), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
            codecStack.addArrangedSubview(button)
        }

        let modeCaption = UILabel()
        modeCaption.text = "РЕЖИМЫ ВОСПРОИЗВЕДЕНИЯ H.264"
        modeCaption.textColor = UIColor(red: 0.55, green: 0.78, blue: 1, alpha: 1)
        modeCaption.font = .systemFont(ofSize: 13, weight: .bold)
        modeCaption.textAlignment = .center

        let codecCaption = UILabel()
        codecCaption.text = "ДРУГИЕ КОДЕКИ"
        codecCaption.textColor = UIColor(white: 0.72, alpha: 1)
        codecCaption.font = .systemFont(ofSize: 13, weight: .bold)
        codecCaption.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [titleLabel, statusLabel, checkButton, modeCaption, modeStack, codecCaption, codecStack, detailsLabel])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .equalSpacing
        stack.spacing = 13
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 42),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -42),
            checkButton.heightAnchor.constraint(equalToConstant: 50)
        ])
    }

    private func style(_ button: UIButton, title: String, color: UIColor) {
        button.setTitle(title, for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
        button.backgroundColor = color
        button.layer.cornerRadius = 12
    }

    @objc private func checkAPI() {
        checkButton.isEnabled = false
        statusLabel.text = "Проверяю API Ivideon…"
        IvideonAPI.shared.liveStreamURL { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.checkButton.isEnabled = true
                switch result {
                case .success(let url):
                    self.statusLabel.text = "API отвечает. Адрес потока получен.\nСервер: \(url.host ?? "неизвестен")"
                case .failure(let error):
                    self.statusLabel.text = "ОШИБКА IVIDEON\n\(error.localizedDescription)"
                }
            }
        }
    }

    @objc private func openPlaybackMode(_ sender: UIButton) {
        let raw = sender.accessibilityIdentifier ?? IvideonPlaybackMode.original.rawValue
        let mode = IvideonPlaybackMode.allCases.first(where: { $0.rawValue == raw }) ?? .original
        statusLabel.text = "Запускаю H.264: \(mode.rawValue)…"
        let player = IvideonFullscreenViewController(videoCodec: "h264", playbackMode: mode)
        player.modalPresentationStyle = .fullScreen
        present(player, animated: true)
    }

    @objc private func openCodec(_ sender: UIButton) {
        let codec = sender.accessibilityIdentifier ?? "h264"
        statusLabel.text = "Запрашиваю поток: \(codec.uppercased())…"
        let player = IvideonFullscreenViewController(videoCodec: codec)
        player.modalPresentationStyle = .fullScreen
        present(player, animated: true)
    }

    func showLaunchMessage() {
        loadViewIfNeeded()
        statusLabel.text = "Тестовое приложение открыто. Выберите кодек для проверки."
    }
}
