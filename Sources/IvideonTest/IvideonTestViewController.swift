import UIKit

final class IvideonTestViewController: UIViewController {
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()

    private let playbackModes: [(String, IvideonPlaybackMode)] = [
        ("ТЕСТ 1 · ПОДАЧА 0,50×", .pace050),
        ("ТЕСТ 2 · ПОДАЧА 0,65×", .pace065),
        ("ТЕСТ 3 · ПОДАЧА 0,80×", .pace080),
        ("ТЕСТ 4 · ПОДАЧА 0,90×", .pace090),
        ("ТЕСТ 5 · ПОДАЧА 1,00×", .pace100),
        ("ТЕСТ 6 · ПОДАЧА 1,10×", .pace110),
        ("ТЕСТ 7 · ПОДАЧА 1,25×", .pace125),
        ("ТЕСТ 8 · ПОДАЧА 1,50×", .pace150)
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.055, blue: 0.10, alpha: 1)

        titleLabel.text = "IVIDEON · ТЕСТ ВИДЕО"
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 27, weight: .bold)
        titleLabel.textAlignment = .center

        statusLabel.text = "Выбери скорость подачи кадров H.264"
        statusLabel.textColor = UIColor(white: 0.85, alpha: 1)
        statusLabel.font = .systemFont(ofSize: 16, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        let modeStack = UIStackView()
        modeStack.axis = .vertical
        modeStack.spacing = 7

        for (title, mode) in playbackModes {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.setTitleColor(.white, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
            button.backgroundColor = UIColor(red: 0.12, green: 0.38, blue: 0.72, alpha: 1)
            button.layer.cornerRadius = 12
            button.accessibilityIdentifier = mode.rawValue
            button.addTarget(self, action: #selector(openPlaybackMode(_:)), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
            modeStack.addArrangedSubview(button)
        }

        let stack = UIStackView(arrangedSubviews: [titleLabel, statusLabel, modeStack])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 42),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -42)
        ])
    }

    @objc private func openPlaybackMode(_ sender: UIButton) {
        let raw = sender.accessibilityIdentifier ?? IvideonPlaybackMode.original.rawValue
        let mode = IvideonPlaybackMode.allCases.first(where: { $0.rawValue == raw }) ?? .original
        statusLabel.text = "Запускаю режим: \(sender.title(for: .normal) ?? "")"
        let player = IvideonFullscreenViewController(videoCodec: "h264", playbackMode: mode)
        player.modalPresentationStyle = .fullScreen
        present(player, animated: true)
    }

    func showLaunchMessage() {
        loadViewIfNeeded()
        statusLabel.text = "Выбери один из восьми режимов подачи"
    }
}
