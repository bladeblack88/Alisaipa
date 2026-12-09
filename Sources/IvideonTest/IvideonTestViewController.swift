import UIKit

final class IvideonTestViewController: UIViewController {
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()

    private let playerModes: [(String, IvideonPlayerEngine, IvideonPlaybackMode, Int?)] = [
        ("1 · БЕЗ ОГРАНИЧЕНИЯ", .sampleBufferPaced, .pace090, nil),
        ("2 · ЛИМИТ 120 КАДРОВ", .sampleBufferPaced, .pace090, 120),
        ("3 · ЛИМИТ 60 КАДРОВ", .sampleBufferPaced, .pace090, 60),
        ("4 · ЛИМИТ 30 КАДРОВ", .sampleBufferPaced, .pace090, 30)
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.055, blue: 0.10, alpha: 1)

        titleLabel.text = "IVIDEON · ОЧЕРЕДЬ КАДРОВ"
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 25, weight: .bold)
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true

        statusLabel.text = "Во всех четырёх кнопках один и тот же стабильный Apple-плеер 0,90×. Меняется только лимит очереди. Старые кадры удаляются лишь целыми группами от ключевого кадра до следующего ключевого кадра. Проверь каждый режим 1–2 минуты."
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
                let (title, engine, mode, queueLimit) = playerModes[index]
                let button = UIButton(type: .system)
                button.setTitle(title, for: .normal)
                button.setTitleColor(.white, for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
                button.titleLabel?.numberOfLines = 2
                button.titleLabel?.textAlignment = .center
                button.backgroundColor = UIColor(red: 0.10, green: 0.42, blue: 0.34, alpha: 1)
                button.layer.cornerRadius = 10
                button.accessibilityIdentifier = engine.rawValue + "|" + mode.rawValue + "|" + (queueLimit.map(String.init) ?? "none")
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
            ? (IvideonPlaybackMode.allCases.first(where: { $0.rawValue == parts[1] }) ?? .pace090)
            : .pace090
        let queueLimit = parts.count > 2 && parts[2] != "none" ? Int(parts[2]) : nil
        statusLabel.text = "Запущен: \(sender.title(for: .normal) ?? "") · наблюдай 30–60 секунд"
        let player = IvideonFullscreenViewController(videoCodec: "h264", playbackMode: mode, playerEngine: engine, queueLimit: queueLimit)
        player.modalPresentationStyle = .fullScreen
        present(player, animated: true)
    }

    func showLaunchMessage() {
        loadViewIfNeeded()
        statusLabel.text = "Выбери режим воспроизведения для сравнения."
    }
}
