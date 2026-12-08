import UIKit

final class IvideonTestViewController: UIViewController {
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let checkButton = UIButton(type: .system)
    private let streamButton = UIButton(type: .system)
    private let detailsLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.055, blue: 0.10, alpha: 1)

        titleLabel.text = "IVIDEON · ТЕСТ КАМЕРЫ"
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 28, weight: .bold)
        titleLabel.textAlignment = .center

        statusLabel.text = "Готово к проверке. Нажмите «Проверить API»."
        statusLabel.textColor = UIColor(white: 0.88, alpha: 1)
        statusLabel.font = .systemFont(ofSize: 18, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        detailsLabel.text = "Отдельное тестовое приложение. MY HOME не затрагивается."
        detailsLabel.textColor = UIColor(white: 0.58, alpha: 1)
        detailsLabel.font = .systemFont(ofSize: 13)
        detailsLabel.textAlignment = .center
        detailsLabel.numberOfLines = 0

        style(checkButton, title: "ПРОВЕРИТЬ ДОСТУП К IVIDEON", color: UIColor(red: 0.25, green: 0.42, blue: 1, alpha: 1))
        style(streamButton, title: "ОТКРЫТЬ ВИДЕОПОТОК", color: UIColor(red: 0.08, green: 0.62, blue: 0.43, alpha: 1))
        streamButton.isEnabled = true

        checkButton.addTarget(self, action: #selector(checkAPI), for: .touchUpInside)
        streamButton.addTarget(self, action: #selector(openStream), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [titleLabel, statusLabel, checkButton, streamButton, detailsLabel])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .equalSpacing
        stack.spacing = 22
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 36),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -36),
            checkButton.heightAnchor.constraint(equalToConstant: 58),
            streamButton.heightAnchor.constraint(equalToConstant: 58)
        ])
    }

    private func style(_ button: UIButton, title: String, color: UIColor) {
        button.setTitle(title, for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .bold)
        button.backgroundColor = color
        button.layer.cornerRadius = 13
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
                    self.statusLabel.text = "API отвечает успешно.\nАдрес видеопотока получен.\nСервер: \(url.host ?? "неизвестен")"
                case .failure(let error):
                    self.statusLabel.text = "ОШИБКА IVIDEON\n\(error.localizedDescription)"
                }
            }
        }
    }

    @objc func openStream() {
        let player = IvideonFullscreenViewController()
        player.modalPresentationStyle = .fullScreen
        present(player, animated: true)
    }

    func showLaunchMessage() {
        loadViewIfNeeded()
        statusLabel.text = "Тестовое приложение открыто по кнопке на странице MY HOME."
    }
}
