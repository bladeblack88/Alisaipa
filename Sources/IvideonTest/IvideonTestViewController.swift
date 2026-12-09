import UIKit

final class IvideonTestViewController: UIViewController {
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()

    private let playerModes: [(String, IvideonPlayerEngine, IvideonPlaybackMode)] = [
        ("1 · ТЕКУЩИЙ 0,90×", .sampleBufferPaced, .pace090),
        ("2 · APPLE БЕЗ ОЖИДАНИЯ", .sampleBufferImmediate, .immediate),
        ("3 · VIDEOTOOLBOX + METAL", .videoToolboxMetal, .original),
        ("4 · METAL · ТОЛЬКО СВЕЖИЙ КАДР", .videoToolboxMetalLatest, .original)
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.055, blue: 0.10, alpha: 1)

        titleLabel.text = "IVIDEON · 4 ВАРИАНТА ПЛЕЕРА"
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 25, weight: .bold)
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true

        statusLabel.text = "Проверь каждый плеер 30–60 секунд. Первые два используют Apple SampleBuffer, третьий и четвёртый — отдельный VideoToolbox + Metal. В четвёртом выводится только самый свежий кадр."
        statusLabel.textColor = UIColor(white: 0.85, alpha: 1)
        statusLabel.font = .systemFont(ofSize: 14, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 8
        rows.distribution = .fillEqually

        for start in stride(from: 0, to: playerModes.count, by: 3) {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 8
            row.distribution = .fillEqually

            for index in start..<min(start + 3, playerModes.count) {
                let (title, engine, mode) = playerModes[index]
                let button = UIButton(type: .system)
                button.setTitle(title, for: .normal)
                button.setTitleColor(.white, for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
                button.titleLabel?.numberOfLines = 2
                button.titleLabel?.textAlignment = .center
                button.backgroundColor = engine == .sampleBufferPaced
                    ? UIColor(red: 0.10, green: 0.48, blue: 0.34, alpha: 1)
                    : UIColor(red: 0.12, green: 0.32, blue: 0.62, alpha: 1)
                button.layer.cornerRadius = 10
                button.accessibilityIdentifier = engine.rawValue + "|" + mode.rawValue
                button.addTarget(self, action: #selector(openPlaybackMode(_:)), for: .touchUpInside)
                button.heightAnchor.constraint(equalToConstant: 54).isActive = true
                row.addArrangedSubview(button)
            }

            while row.arrangedSubviews.count < 3 {
                let spacer = UIView()
                row.addArrangedSubview(spacer)
            }
            rows.addArrangedSubview(row)
        }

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

        let stack = UIStackView(arrangedSubviews: [titleLabel, statusLabel, scroll])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -18),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 220)
        ])
    }

    @objc private func openPlaybackMode(_ sender: UIButton) {
        let parts = (sender.accessibilityIdentifier ?? "").components(separatedBy: "|")
        let engine = IvideonPlayerEngine(rawValue: parts.first ?? "") ?? .sampleBufferPaced
        let mode = parts.count > 1
            ? (IvideonPlaybackMode.allCases.first(where: { $0.rawValue == parts[1] }) ?? .original)
            : .original
        statusLabel.text = "Запущен: \(sender.title(for: .normal) ?? "") · наблюдай 30–60 секунд"
        let player = IvideonFullscreenViewController(videoCodec: "h264", playbackMode: mode, playerEngine: engine)
        player.modalPresentationStyle = .fullScreen
        present(player, animated: true)
    }

    func showLaunchMessage() {
        loadViewIfNeeded()
        statusLabel.text = "Выбери режим воспроизведения для сравнения."
    }
}
