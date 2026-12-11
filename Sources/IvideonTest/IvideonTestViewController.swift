import UIKit

final class IvideonTestViewController: UIViewController {
    private let titleLabel = UILabel()
    private let versionLabel = UILabel()
    private let statusLabel = UILabel()

    private let tests: [(String, Bool)] = [
        ("1 · ВИДЕО + РЕАЛЬНОЕ ВОСПРОИЗВЕДЕНИЕ ЗВУКА", true),
        ("2 · ТОЛЬКО ВИДЕО · КОНТРОЛЬ", false)
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.055, blue: 0.10, alpha: 1)

        titleLabel.text = "IVIDEON · АНАЛИЗ АУДИОДОРОЖКИ"
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 25, weight: .bold)
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true

        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "неизвестно"
        versionLabel.text = "АУДИОПЛЕЕР · BUILD \(build)"
        versionLabel.textColor = UIColor(red: 0.45, green: 0.95, blue: 0.70, alpha: 1)
        versionLabel.font = .systemFont(ofSize: 13, weight: .heavy)
        versionLabel.textAlignment = .center

        statusLabel.text = "Режим 1 разбирает аудиодорожку MP4 и передаёт аудиосэмплы в системный аудиорендерер iOS. Поддерживаются AAC, MP3 и G.711, если сервер передаёт корректную конфигурацию. Режим 2 — контроль без аудио. В диагностике будет видно, распознан ли кодек и поступают ли аудиосэмплы."
        statusLabel.textColor = UIColor(white: 0.85, alpha: 1)
        statusLabel.font = .systemFont(ofSize: 14, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 12
        rows.distribution = .fill
        for (title, audioEnabled) in tests {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.setTitleColor(.white, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
            button.titleLabel?.numberOfLines = 2
            button.titleLabel?.textAlignment = .center
            button.backgroundColor = UIColor(red: 0.10, green: 0.42, blue: 0.34, alpha: 1)
            button.layer.cornerRadius = 10
            button.accessibilityIdentifier = audioEnabled ? "audio-on" : "audio-off"
            button.addTarget(self, action: #selector(openTest(_:)), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 64).isActive = true
            rows.addArrangedSubview(button)
        }

        let hlsButton = UIButton(type: .system)
        hlsButton.setTitle("3 · HLS + AVPLAYER · ВИДЕО И ЗВУК", for: .normal)
        hlsButton.setTitleColor(.white, for: .normal)
        hlsButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
        hlsButton.titleLabel?.numberOfLines = 2
        hlsButton.titleLabel?.textAlignment = .center
        hlsButton.backgroundColor = UIColor(red: 0.12, green: 0.32, blue: 0.55, alpha: 1)
        hlsButton.layer.cornerRadius = 10
        hlsButton.accessibilityIdentifier = "hls"
        hlsButton.addTarget(self, action: #selector(openTest(_:)), for: .touchUpInside)
        hlsButton.heightAnchor.constraint(equalToConstant: 64).isActive = true
        rows.addArrangedSubview(hlsButton)

        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(rows)
        rows.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            rows.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            rows.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            rows.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])

        let stack = UIStackView(arrangedSubviews: [titleLabel, versionLabel, statusLabel, scroll])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -18),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 180)
        ])
    }

    @objc private func openTest(_ sender: UIButton) {
        if sender.accessibilityIdentifier == "hls" {
            statusLabel.text = "Запущен HLS + AVPlayer · наблюдай 1–2 минуты"
            let player = IvideonHLSViewController()
            player.modalPresentationStyle = .fullScreen
            present(player, animated: true)
            return
        }
        let audioEnabled = sender.accessibilityIdentifier == "audio-on"
        statusLabel.text = "Запущен тест: \(sender.title(for: .normal) ?? "") · наблюдай 1–2 минуты"
        let player = IvideonFullscreenViewController(
            videoCodec: "h264",
            playbackMode: .pace100,
            playerEngine: .sampleBufferPaced,
            queueLimit: nil,
            audioEnabled: audioEnabled
        )
        player.modalPresentationStyle = .fullScreen
        present(player, animated: true)
    }

    func showLaunchMessage() {
        loadViewIfNeeded()
        statusLabel.text = "Выбери один из двух режимов для сравнения."
    }
}
