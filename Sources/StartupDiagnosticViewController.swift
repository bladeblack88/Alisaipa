import UIKit

final class StartupDiagnosticViewController: UIViewController {
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let launchButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.047, blue: 0.09, alpha: 1)

        titleLabel.text = "MY HOME · ДИАГНОСТИКА ЗАПУСКА"
        titleLabel.textColor = .white
        titleLabel.font = UIFont.systemFont(ofSize: 24, weight: .bold)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        let previousStage = UserDefaults.standard.string(forKey: "MYHOME.StartupCheckpoint") ?? "Предыдущая попытка не записала этап."
        detailLabel.text = "Базовый экран запущен. Основной интерфейс пока не загружен.\n\nПоследний этап основной загрузки: \(previousStage)\n\niOS: \(UIDevice.current.systemVersion)\nУстройство: \(UIDevice.current.model)"
        detailLabel.textColor = .lightGray
        detailLabel.font = UIFont.systemFont(ofSize: 17)
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0

        launchButton.setTitle("ЗАПУСТИТЬ ОСНОВНОЙ MY HOME", for: .normal)
        launchButton.setTitleColor(.white, for: .normal)
        launchButton.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        launchButton.backgroundColor = UIColor(red: 0.08, green: 0.35, blue: 0.42, alpha: 1)
        launchButton.layer.cornerRadius = 12
        launchButton.addTarget(self, action: #selector(launchMain), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel, launchButton])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .equalSpacing
        stack.spacing = 28
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 50),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -50),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            launchButton.heightAnchor.constraint(equalToConstant: 64)
        ])
    }

    @objc private func launchMain() {
        let button = launchButton
        button.isEnabled = false
        button.setTitle("ЗАГРУЗКА ОСНОВНОГО ЭКРАНА…", for: .normal)
        UserDefaults.standard.set("Переход к ViewController", forKey: "MYHOME.StartupCheckpoint")
        UserDefaults.standard.synchronize()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let controller = ViewController()
            let navigationWindow = self.view.window
            navigationWindow?.rootViewController = controller
        }
    }
}
