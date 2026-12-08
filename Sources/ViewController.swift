import UIKit

final class ViewController: UIViewController {
    private let sections: [(String, String, String)] = [
        ("☀", "Свет", "Управление освещением"),
        ("▣", "Розетки", "Умные розетки"),
        ("♨", "Климат", "Температура и климат"),
        ("▤", "Шторы", "Управление шторами"),
        ("⌑", "Охрана", "Охранные устройства"),
        ("▧", "Камеры", "Видеонаблюдение"),
        ("◉", "Вода", "Защита от протечек"),
        ("✦", "Сценарии", "Автоматизация дома")
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        UIApplication.shared.isIdleTimerDisabled = true
        buildInterface()
    }

    override var prefersStatusBarHidden: Bool { return true }

    private func buildInterface() {
        view.backgroundColor = UIColor(red: 0.035, green: 0.047, blue: 0.09, alpha: 1)

        let root = UIStackView()
        root.axis = .vertical
        root.spacing = 16
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 18),
            root.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            root.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28),
            root.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20)
        ])

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing

        let title = UILabel()
        title.text = "MY HOME"
        title.textColor = .white
        title.font = UIFont.systemFont(ofSize: 30, weight: .bold)

        let subtitle = UILabel()
        subtitle.text = "УПРАВЛЕНИЕ УМНЫМ ДОМОМ"
        subtitle.textColor = UIColor(red: 0.48, green: 0.68, blue: 1, alpha: 1)
        subtitle.font = UIFont.systemFont(ofSize: 11, weight: .bold)

        let heading = UIStackView(arrangedSubviews: [title, subtitle])
        heading.axis = .vertical
        heading.spacing = 2
        header.addArrangedSubview(heading)

        let clock = UILabel()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "HH:mm"
        clock.text = formatter.string(from: Date())
        clock.textColor = UIColor(white: 0.8, alpha: 1)
        clock.font = UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .light)
        header.addArrangedSubview(clock)
        root.addArrangedSubview(header)

        let grid = UIStackView()
        grid.axis = .vertical
        grid.distribution = .fillEqually
        grid.spacing = 12

        for rowIndex in 0..<2 {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = 12

            for columnIndex in 0..<4 {
                let item = sections[rowIndex * 4 + columnIndex]
                row.addArrangedSubview(makeButton(symbol: item.0, title: item.1, detail: item.2))
            }
            grid.addArrangedSubview(row)
        }
        root.addArrangedSubview(grid)
    }

    private func makeButton(symbol: String, title: String, detail: String) -> UIButton {
        let button = UIButton(type: .custom)
        button.backgroundColor = UIColor(red: 0.075, green: 0.105, blue: 0.19, alpha: 1)
        button.layer.cornerRadius = 18
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor(red: 0.16, green: 0.23, blue: 0.39, alpha: 1).cgColor
        button.tag = sections.firstIndex(where: { $0.1 == title }) ?? 0
        button.addTarget(self, action: #selector(sectionTapped(_:)), for: .touchUpInside)

        let icon = UILabel()
        icon.text = symbol
        icon.textAlignment = .center
        icon.font = UIFont.systemFont(ofSize: 34, weight: .light)
        icon.textColor = UIColor(red: 0.48, green: 0.68, blue: 1, alpha: 1)

        let name = UILabel()
        name.text = title
        name.textAlignment = .center
        name.font = UIFont.systemFont(ofSize: 19, weight: .semibold)
        name.textColor = .white

        let caption = UILabel()
        caption.text = detail
        caption.textAlignment = .center
        caption.font = UIFont.systemFont(ofSize: 10, weight: .regular)
        caption.textColor = UIColor(white: 0.58, alpha: 1)
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.8

        let stack = UIStackView(arrangedSubviews: [icon, name, caption])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .equalCentering
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            icon.heightAnchor.constraint(equalToConstant: 42)
        ])
        return button
    }

    @objc private func sectionTapped(_ sender: UIButton) {
        let section = sections[sender.tag]
        let alert = UIAlertController(
            title: section.1,
            message: "Раздел создан. Подключение устройств добавим следующим этапом.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Понятно", style: .default, handler: nil))
        present(alert, animated: true, completion: nil)
    }
}
