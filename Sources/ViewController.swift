import UIKit

final class ViewController: UIViewController {
    private let sections: [(String, String, String)] = [
        ("☀", "Свет", "Освещение"),
        ("▣", "Розетки", "Умные розетки"),
        ("♨", "Климат", "Климатические устройства"),
        ("▤", "Шторы", "Шторы и жалюзи"),
        ("⌑", "Охрана", "Датчики и охрана"),
        ("▧", "Камеры", "Видеонаблюдение"),
        ("◉", "Вода", "Защита от протечек"),
        ("✦", "Сценарии", "Автоматизация")
    ]

    private var buttons: [UIButton] = []
    private var devices: [YandexDevice] = []
    private var householdNames: [String] = []
    private var scenarios: [YandexScenario] = []
    private var connectionOK = false\n    private var quasarConnected = false
    private var refreshTimer: Timer?
    private let statusLabel = UILabel()
    private let diagnosticsView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        UIApplication.shared.isIdleTimerDisabled = true
        buildInterface()
        DiagnosticsLogger.shared.write("=== ЗАПУСК MY HOME === iOS \(UIDevice.current.systemVersion), модель \(UIDevice.current.model)")
        refreshDevices()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.refreshDevices()
        }
    }

    deinit { refreshTimer?.invalidate() }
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
        let heading = UIStackView()
        heading.axis = .vertical
        heading.spacing = 2
        let title = UILabel()
        title.text = "MY HOME"
        title.textColor = .white
        title.font = UIFont.systemFont(ofSize: 30, weight: .bold)
        let subtitle = UILabel()
        subtitle.text = "УПРАВЛЕНИЕ УМНЫМ ДОМОМ"
        subtitle.textColor = UIColor(red: 0.48, green: 0.68, blue: 1, alpha: 1)
        subtitle.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        heading.addArrangedSubview(title)
        heading.addArrangedSubview(subtitle)
        header.addArrangedSubview(heading)

        statusLabel.text = "ЯНДЕКС: ПРОВЕРКА…"
        statusLabel.textColor = .lightGray
        statusLabel.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        header.addArrangedSubview(statusLabel)

        let qrButton = UIButton(type: .system)
        qrButton.setTitle("QR ЯНДЕКС", for: .normal)
        qrButton.setTitleColor(UIColor(red: 0.48, green: 0.78, blue: 1, alpha: 1), for: .normal)
        qrButton.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .bold)
        qrButton.addTarget(self, action: #selector(connectQuasar), for: .touchUpInside)
        header.addArrangedSubview(qrButton)
        root.addArrangedSubview(header)

        let grid = UIStackView()
        grid.axis = .vertical
        grid.distribution = .fillEqually
        grid.spacing = 18
        for rowIndex in 0..<2 {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = 12
            for columnIndex in 0..<4 {
                let index = rowIndex * 4 + columnIndex
                let item = sections[index]
                let button = makeButton(symbol: item.0, title: item.1, detail: item.2, index: index)
                buttons.append(button)
                row.addArrangedSubview(button)
            }
            grid.addArrangedSubview(row)
        }
        // Add the grid as an arranged subview so UIStackView lays it out reliably on iOS 12.
        grid.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(grid)

        diagnosticsView.translatesAutoresizingMaskIntoConstraints = false
        diagnosticsView.backgroundColor = UIColor(white: 0.10, alpha: 1)
        diagnosticsView.textColor = UIColor(red: 0.72, green: 0.84, blue: 0.95, alpha: 1)
        diagnosticsView.font = UIFont(name: "Menlo", size: 10) ?? UIFont.systemFont(ofSize: 10)
        diagnosticsView.isEditable = false
        diagnosticsView.isSelectable = true
        diagnosticsView.layer.cornerRadius = 10
        diagnosticsView.text = "ДИАГНОСТИКА: запуск…"
        root.addArrangedSubview(diagnosticsView)
        diagnosticsView.heightAnchor.constraint(equalToConstant: 140).isActive = true
        updateDiagnosticsOnScreen()
    }

    private func makeButton(symbol: String, title: String, detail: String, index: Int) -> UIButton {
        let button = UIButton(type: .custom)
        button.backgroundColor = UIColor(white: 0.20, alpha: 1)
        button.layer.cornerRadius = 18
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor(white: 0.34, alpha: 1).cgColor
        button.tag = index
        button.addTarget(self, action: #selector(sectionTapped(_:)), for: .touchUpInside)

        let icon = UILabel()
        icon.text = symbol
        icon.textAlignment = .center
        icon.font = UIFont.systemFont(ofSize: 34, weight: .light)
        icon.tag = 101
        let name = UILabel()
        name.text = title
        name.textAlignment = .center
        name.font = UIFont.systemFont(ofSize: 19, weight: .semibold)
        name.textColor = .white
        let caption = UILabel()
        caption.text = "ОЖИДАНИЕ"
        caption.textAlignment = .center
        caption.font = UIFont.systemFont(ofSize: 10, weight: .regular)
        caption.textColor = .lightGray
        caption.tag = 102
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

    @objc private func connectQuasar() {
        let controller = QuasarQRViewController()
        controller.modalPresentationStyle = .formSheet
        controller.onDevicesLoaded = { [weak self] devices in
            guard let self = self else { return }
            self.quasarConnected = true
            self.devices = devices
            self.connectionOK = true
            self.statusLabel.text = "QUASAR: OK · УСТР. \(devices.count)"
            self.statusLabel.textColor = UIColor(red: 0.35, green: 0.85, blue: 0.62, alpha: 1)
            self.updateTiles()
            self.updateDiagnosticsOnScreen()
            let names = devices.map { $0.name }.joined(separator: "\n")
            self.showMessage(title: "Найдено устройств: \(devices.count)",
                             message: names.isEmpty ? "Яндекс не вернул устройства в этом доме." : names)
        }
        present(controller, animated: true)
    }

    private func refreshDevices() {
        if quasarConnected {
            QuasarAPI.shared.fetchDevices { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch result {
                    case .success(let devices):
                        self.devices = devices
                        self.connectionOK = true
                        self.statusLabel.text = "QUASAR: OK · УСТР. \(devices.count)"
                        self.statusLabel.textColor = UIColor(red: 0.35, green: 0.85, blue: 0.62, alpha: 1)
                        self.updateTiles()
                        DiagnosticsLogger.shared.write("ЭКРАН QUASAR: устройств=\(devices.count)")
                        self.updateDiagnosticsOnScreen()
                    case .failure(let error):
                        self.statusLabel.text = "QUASAR: ОШИБКА"
                        self.statusLabel.textColor = UIColor(red: 1, green: 0.30, blue: 0.30, alpha: 1)
                        DiagnosticsLogger.shared.write("ОШИБКА QUASAR: \(error.localizedDescription)")
                        self.updateDiagnosticsOnScreen()
                    }
                }
            }
            return
        }
        YandexAPI.shared.fetchDevices { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let home):
                    DiagnosticsLogger.shared.write("ЭКРАН: подключение успешно, устройств=\(home.devices.count), домов=\(home.households.count)")
                    self.devices = home.devices
                    self.householdNames = home.households
                    self.scenarios = home.scenarios
                    DiagnosticsLogger.shared.write("СЦЕНАРИИ: получено \(home.scenarios.count), активных \(home.scenarios.filter { $0.isActive }.count)")
                    self.connectionOK = true
                    self.statusLabel.text = "ЯНДЕКС: OK · ДОМОВ \(home.households.count) · УСТР. \(home.devices.count)"
                    self.statusLabel.textColor = UIColor(red: 0.35, green: 0.85, blue: 0.62, alpha: 1)
                    self.updateTiles()
                    self.updateDiagnosticsOnScreen()
                case .failure(let error):
                    DiagnosticsLogger.shared.write("ЭКРАН: ошибка подключения: \(error.localizedDescription)")
                    self.connectionOK = false
                    self.statusLabel.text = "ЯНДЕКС: НЕТ СВЯЗИ"
                    self.statusLabel.textColor = UIColor(red: 1, green: 0.30, blue: 0.30, alpha: 1)
                    self.updateTiles()
                    self.updateDiagnosticsOnScreen()
                    print("Yandex API: \(error.localizedDescription)")
                }
            }
        }
    }

    private func category(for device: YandexDevice) -> Int? {
        let text = (device.name + " " + device.type).lowercased()
        let rules: [[String]] = [
            ["light", "lamp", "освещ", "свет", "люстр", "ламп"],
            ["socket", "outlet", "розет"],
            ["thermostat", "climate", "климат", "кондиц", "обогрев", "термостат"],
            ["curtain", "blind", "штор", "жалюзи"],
            ["sensor", "alarm", "security", "охран", "датчик"],
            ["camera", "камера", "виде"],
            ["water", "leak", "протеч", "вод"],
            ["scenario", "сценар"]
        ]
        for (index, keywords) in rules.enumerated() {
            if keywords.contains(where: { text.contains($0) }) { return index }
        }
        return nil
    }

    private func updateTiles() {
        for (index, button) in buttons.enumerated() {
            let items = devices.filter { category(for: $0) == index }
            let caption = button.viewWithTag(102) as? UILabel
            let icon = button.viewWithTag(101) as? UILabel
            if !connectionOK {
                button.backgroundColor = UIColor(white: 0.20, alpha: 1)
                icon?.textColor = .lightGray
                caption?.text = "НЕТ СВЯЗИ"
                caption?.textColor = UIColor(red: 1, green: 0.30, blue: 0.30, alpha: 1)
            } else if items.isEmpty {
                button.backgroundColor = UIColor(white: 0.20, alpha: 1)
                icon?.textColor = .lightGray
                caption?.text = "НЕТ УСТРОЙСТВ"
                caption?.textColor = .lightGray
            } else {
                let on = items.contains { $0.isOn == true }
                let unknown = items.contains { $0.isOn == nil }
                button.backgroundColor = on ? UIColor(red: 0.08, green: 0.25, blue: 0.39, alpha: 1) : UIColor(white: 0.20, alpha: 1)
                icon?.textColor = on ? UIColor(red: 0.48, green: 0.78, blue: 1, alpha: 1) : .lightGray
                caption?.text = unknown ? "\(items.count) УСТР. · ЧАСТИЧНО" : "\(items.count) УСТР. · \(on ? "ЕСТЬ АКТИВНЫЕ" : "ВЫКЛЮЧЕНО")"
                caption?.textColor = unknown ? UIColor(red: 1, green: 0.65, blue: 0.20, alpha: 1) : (on ? UIColor(red: 0.48, green: 0.78, blue: 1, alpha: 1) : .lightGray)
            }
        }
    }

    @objc private func sectionTapped(_ sender: UIButton) {
        let index = sender.tag
        let items = devices.filter { category(for: $0) == index }
        guard connectionOK else {
            showMessage(title: "Нет связи", message: "Не удалось получить состояние устройств от Яндекса.")
            return
        }
        if index == 7 {
            showScenarios(from: sender)
            return
        }
        guard !items.isEmpty else {
            showMessage(title: sections[index].1, message: "В этой категории пока не найдены устройства. Проверьте названия устройств в приложении «Дом с Алисой».")
            return
        }
        let sheet = UIAlertController(title: sections[index].1, message: "Выберите устройство", preferredStyle: .actionSheet)
        for device in items {
            let state = device.isOn == true ? "Включено" : (device.isOn == false ? "Выключено" : "Состояние неизвестно")
            let action = UIAlertAction(title: "\(device.name) — \(state)", style: .default) { [weak self] _ in
                self?.showDeviceActions(device)
            }
            action.isEnabled = device.supportsOnOff
            sheet.addAction(action)
        }
        sheet.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = sender
            popover.sourceRect = sender.bounds
        }
        present(sheet, animated: true)
    }

    private func showScenarios(from sender: UIButton) {
        guard !scenarios.isEmpty else {
            showMessage(title: "Сценарии", message: "Яндекс не вернул список сценариев.")
            return
        }
        let sheet = UIAlertController(title: "Сценарии", message: "Выберите сценарий для запуска", preferredStyle: .actionSheet)
        for scenario in scenarios {
            let action = UIAlertAction(title: scenario.name + (scenario.isActive ? "" : " — неактивен"), style: .default) { [weak self] _ in
                self?.confirmScenario(scenario)
            }
            action.isEnabled = scenario.isActive
            sheet.addAction(action)
        }
        sheet.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = sender
            popover.sourceRect = sender.bounds
        }
        present(sheet, animated: true)
    }

    private func confirmScenario(_ scenario: YandexScenario) {
        let alert = UIAlertController(title: scenario.name, message: "Запустить этот сценарий в доме?", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Запустить", style: .default) { [weak self] _ in
            YandexAPI.shared.runScenario(scenario) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success:
                        self?.showMessage(title: "Сценарий отправлен", message: "Яндекс подтвердил запуск сценария «\(scenario.name)».")
                    case .failure(let error):
                        self?.showMessage(title: "Не удалось запустить", message: error.localizedDescription)
                    }
                    self?.updateDiagnosticsOnScreen()
                }
            }
        })
        present(alert, animated: true)
    }

    private func showDeviceActions(_ device: YandexDevice) {
        let target = !(device.isOn ?? false)
        let title = target ? "Включить" : "Выключить"
        let alert = UIAlertController(title: device.name, message: "Отправить команду «\(title.lowercased())»?", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
            YandexAPI.shared.setPower(device: device, on: target) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success:
                        self?.refreshDevices()
                    case .failure(let error):
                        self?.showMessage(title: "Ошибка команды", message: error.localizedDescription)
                    }
                }
            }
        })
        present(alert, animated: true)
    }


    private func updateDiagnosticsOnScreen() {
        DiagnosticsLogger.shared.contents { [weak self] text in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.diagnosticsView.text = text.isEmpty ? "ДИАГНОСТИКА: ожидание ответа…" : text
                let length = (self.diagnosticsView.text as NSString).length
                if length > 0 {
                    self.diagnosticsView.scrollRangeToVisible(NSRange(location: length - 1, length: 0))
                }
            }
        }
    }

    private func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .default))
        present(alert, animated: true)
    }
}
