import UIKit

final class ViewController: UIViewController, UIGestureRecognizerDelegate {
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
    private let deviceScrollView = UIScrollView()
    private let deviceListStack = UIStackView()
    private var devices: [YandexDevice] = []
    private var householdNames: [String] = []
    private var scenarios: [YandexScenario] = []
    private var connectionOK = false
    private var quasarConnected = false
    private var didStartStartupTasks = false
    private let statusLabel = UILabel()
    private let diagnosticsView = UITextView()
    private let hiddenDevicesKey = "MYHOME.HiddenDeviceIDs"
    private let customDeviceNamesKey = "MYHOME.CustomDeviceNames"
    private let deviceOrderKey = "MYHOME.DeviceOrder"
    private var hiddenDeviceIDs = Set<String>()
    private var deviceOrderIDs: [String] = []
    private var isEditingDevices = false
    private var qrButton: UIButton!
    private var editButton: UIButton!
    private var cameraButton: UIButton!
    private var securityButton: UIButton!
    private var isArmingSecurity = false
    private var embeddedCameraController: IvideonHLSPlayerViewController?
    private var cameraAudioEnabled = true
    private let cameraAudioButton = NeonDeviceButton(frame: .zero)
    private let climateTemperatureLabel = UILabel()
    private let climateHumidityLabel = UILabel()
    private let temperatureChartView = TemperatureHistoryChart()
    private struct TemperatureSample: Codable {
        let timestamp: TimeInterval
        let value: Double
    }
    private var temperatureHistory: [TemperatureSample] = []
    private let temperatureHistoryKey = "MYHOME.TemperatureHistory.v1"
    private let weatherLabel = UILabel()
    private let weatherIconLabel = WeatherSceneView()
    private let weatherTemperatureLabel = UILabel()
    private let weatherFeelsLikeLabel = UILabel()
    private let weatherHumidityLabel = UILabel()
    private var weatherRefreshTimer: Timer?
    private var pendingDeviceActions = Set<String>()
    // Локальное значение нужно только для последовательности команд; индикации состояния нет.
    private var localDevicePowerStates: [String: Bool] = [:]
    private var deviceCommandInFlight = Set<String>()
    private var queuedDeviceTargets: [String: Bool] = [:]
    private var draggingDeviceID: String?
    private var dragStartLocation: CGPoint = .zero
    private var dragStartCenter: CGPoint = .zero

    override func viewDidLoad() {
        super.viewDidLoad()
        UIApplication.shared.isIdleTimerDisabled = true
        startupCheckpoint("viewDidLoad: начало")
        hiddenDeviceIDs = Set(UserDefaults.standard.stringArray(forKey: hiddenDevicesKey) ?? [])
        if let data = UserDefaults.standard.data(forKey: temperatureHistoryKey),
           let saved = try? JSONDecoder().decode([TemperatureSample].self, from: data) {
            temperatureHistory = saved.filter { Date().timeIntervalSince1970 - $0.timestamp <= 24 * 60 * 60 }
        }
        deviceOrderIDs = UserDefaults.standard.stringArray(forKey: deviceOrderKey) ?? []
        startupCheckpoint("viewDidLoad: настройки прочитаны")
        buildInterface()
        startupCheckpoint("viewDidLoad: интерфейс построен")
        DiagnosticsLogger.shared.write("=== ЗАПУСК MY HOME === iOS \(UIDevice.current.systemVersion), модель \(UIDevice.current.model)")
        // Сначала показываем интерфейс. Keychain и сетевые запросы запускаем
        // после появления первого кадра, чтобы сбой восстановления сессии
        // не обрывал сам запуск приложения.
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStartStartupTasks else { return }
        didStartStartupTasks = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self else { return }
            if QuasarAPI.shared.hasSavedSession() {
                self.quasarConnected = true
                self.qrButton.setTitle("ВОССТАНОВЛЕНИЕ…", for: .normal)
                self.qrButton.isEnabled = false
                QuasarAPI.shared.fetchDevices { [weak self] result in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        self.qrButton.isEnabled = true
                        switch result {
                        case .success(let devices):
                            self.applyConnectedDevices(devices)
                        case .failure(let error):
                            self.quasarConnected = false
                            self.qrButton.setTitle("⌁  ВОЙТИ В ЯНДЕКС", for: .normal)
                            self.qrButton.isHidden = false
                            DiagnosticsLogger.shared.write("ВОССТАНОВЛЕНИЕ ЯНДЕКСА: \(error.localizedDescription)")
                            self.updateDiagnosticsOnScreen()
                        }
                    }
                }
            }
            self.refreshWeather()
            self.weatherRefreshTimer = Timer.scheduledTimer(withTimeInterval: 10800, repeats: true) { [weak self] _ in
                self?.refreshWeather()
            }
        }
    }

    deinit { weatherRefreshTimer?.invalidate() }
    override var prefersStatusBarHidden: Bool { return true }

    private func startupCheckpoint(_ value: String) {
        UserDefaults.standard.set(value, forKey: "MYHOME.StartupCheckpoint")
        UserDefaults.standard.synchronize()
    }

    private func buildInterface() {
        startupCheckpoint("buildInterface: начало")
        view.backgroundColor = UIColor(red: 0.004, green: 0.012, blue: 0.045, alpha: 1)
        let wallpaper = NeonWallpaperView()
        wallpaper.translatesAutoresizingMaskIntoConstraints = false
        wallpaper.isUserInteractionEnabled = false
        view.insertSubview(wallpaper, at: 0)
        NSLayoutConstraint.activate([
            wallpaper.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wallpaper.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            wallpaper.topAnchor.constraint(equalTo: view.topAnchor),
            wallpaper.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        let root = UIStackView()
        root.axis = .vertical
        root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 18),
            root.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            root.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28),
            root.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20)
        ])
        startupCheckpoint("buildInterface: корневой контейнер")

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing

        let brandTitle = UILabel()
        brandTitle.text = "MY HOME"
        brandTitle.textColor = UIColor(red: 0.88, green: 0.97, blue: 1, alpha: 1)
        brandTitle.font = UIFont.systemFont(ofSize: 23, weight: .heavy)
        brandTitle.layer.shadowColor = UIColor(red: 0.16, green: 0.72, blue: 1, alpha: 1).cgColor
        brandTitle.layer.shadowOpacity = 0.78
        brandTitle.layer.shadowRadius = 12
        let brandSubtitle = UILabel()
        brandSubtitle.text = "УМНЫЙ ДОМ  ·  NEON EDITION"
        brandSubtitle.textColor = UIColor(red: 0.40, green: 0.76, blue: 0.94, alpha: 1)
        brandSubtitle.font = UIFont.systemFont(ofSize: 8, weight: .bold)
        let brandStack = UIStackView(arrangedSubviews: [brandTitle, brandSubtitle])
        brandStack.axis = .vertical
        brandStack.alignment = .leading
        brandStack.spacing = 1
        header.addArrangedSubview(brandStack)

        qrButton = UIButton(type: .system)
        qrButton.setTitle("⌁  QR ВХОД", for: .normal)
        qrButton.setTitleColor(UIColor(red: 0.62, green: 0.91, blue: 1, alpha: 1), for: .normal)
        qrButton.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .heavy)
        qrButton.backgroundColor = UIColor(red: 0.02, green: 0.16, blue: 0.30, alpha: 0.90)
        qrButton.layer.cornerRadius = 14
        qrButton.layer.borderWidth = 1
        qrButton.layer.borderColor = UIColor(red: 0.30, green: 0.82, blue: 1, alpha: 0.80).cgColor
        qrButton.layer.shadowColor = UIColor(red: 0.04, green: 0.62, blue: 1, alpha: 1).cgColor
        qrButton.layer.shadowOpacity = 0.42
        qrButton.layer.shadowRadius = 10
        qrButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        qrButton.addTarget(self, action: #selector(connectQuasar), for: .touchUpInside)
        header.addArrangedSubview(qrButton)
        root.addArrangedSubview(header)

        editButton = UIButton(type: .custom)
        editButton.setTitle("✎", for: .normal)
        editButton.setTitleColor(UIColor(red: 0.25, green: 0.82, blue: 1, alpha: 1), for: .normal)
        editButton.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        editButton.backgroundColor = UIColor(red: 0.012, green: 0.075, blue: 0.16, alpha: 1)
        editButton.layer.cornerRadius = 12
        editButton.layer.borderWidth = 1.2
        editButton.layer.borderColor = UIColor(red: 0.12, green: 0.72, blue: 1, alpha: 0.95).cgColor
        editButton.layer.shadowColor = UIColor(red: 0.08, green: 0.58, blue: 1, alpha: 1).cgColor
        editButton.layer.shadowOpacity = 0.85
        editButton.layer.shadowRadius = 9
        editButton.layer.shadowOffset = .zero
        editButton.translatesAutoresizingMaskIntoConstraints = false
        editButton.widthAnchor.constraint(equalToConstant: 42).isActive = true
        editButton.heightAnchor.constraint(equalToConstant: 42).isActive = true
        editButton.addTarget(self, action: #selector(editButtonTapped), for: .touchUpInside)

        let sectionSpacer = UIView()
        let sectionBar = UIStackView(arrangedSubviews: [sectionSpacer, editButton])
        sectionBar.axis = .horizontal
        sectionBar.alignment = .center
        sectionBar.distribution = .equalSpacing
        root.addArrangedSubview(sectionBar)
        startupCheckpoint("buildInterface: верхняя панель")

        deviceScrollView.translatesAutoresizingMaskIntoConstraints = false
        deviceScrollView.backgroundColor = UIColor(red: 0.018, green: 0.055, blue: 0.12, alpha: 0.72)
        deviceScrollView.layer.borderWidth = 1.2
        deviceScrollView.layer.borderColor = UIColor(red: 0.12, green: 0.62, blue: 1, alpha: 0.42).cgColor
        deviceScrollView.layer.cornerRadius = 22
        deviceScrollView.layer.shadowColor = UIColor(red: 0.05, green: 0.48, blue: 1, alpha: 1).cgColor
        deviceScrollView.layer.shadowOpacity = 0.18
        deviceScrollView.layer.shadowRadius = 18
        deviceScrollView.layer.shadowOffset = .zero
        deviceScrollView.alwaysBounceHorizontal = false
        deviceScrollView.alwaysBounceVertical = true
        deviceScrollView.isScrollEnabled = true
        deviceListStack.axis = .vertical
        deviceListStack.alignment = .fill
        deviceListStack.distribution = .fill
        deviceListStack.spacing = 12
        deviceListStack.translatesAutoresizingMaskIntoConstraints = false
        deviceScrollView.addSubview(deviceListStack)
        NSLayoutConstraint.activate([
            deviceListStack.leadingAnchor.constraint(equalTo: deviceScrollView.contentLayoutGuide.leadingAnchor, constant: 12),
            deviceListStack.trailingAnchor.constraint(equalTo: deviceScrollView.contentLayoutGuide.trailingAnchor, constant: -12),
            deviceListStack.topAnchor.constraint(equalTo: deviceScrollView.contentLayoutGuide.topAnchor, constant: 12),
            deviceListStack.bottomAnchor.constraint(equalTo: deviceScrollView.contentLayoutGuide.bottomAnchor, constant: -12),
            deviceListStack.widthAnchor.constraint(equalTo: deviceScrollView.frameLayoutGuide.widthAnchor, constant: -24)
        ])
        root.addArrangedSubview(deviceScrollView)
        deviceScrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 190).isActive = true
        startupCheckpoint("buildInterface: список устройств")

        startupCheckpoint("buildInterface: начало карточки климата")
        let climateCard = UIView()
        climateCard.backgroundColor = UIColor(red: 0.012, green: 0.055, blue: 0.13, alpha: 1)
        climateCard.tag = 772
        let climateBackdrop = CAGradientLayer()
        climateBackdrop.name = "MYHOME.climate.gradient"
        climateBackdrop.colors = [
            UIColor(red: 0.045, green: 0.24, blue: 0.42, alpha: 1).cgColor,
            UIColor(red: 0.018, green: 0.095, blue: 0.22, alpha: 1).cgColor,
            UIColor(red: 0.006, green: 0.030, blue: 0.10, alpha: 1).cgColor
        ]
        climateBackdrop.startPoint = CGPoint(x: 0, y: 0)
        climateBackdrop.endPoint = CGPoint(x: 1, y: 1)
        climateCard.layer.insertSublayer(climateBackdrop, at: 0)
        climateCard.layer.cornerRadius = 14
        climateCard.layer.borderWidth = 1.3
        climateCard.layer.borderColor = UIColor(red: 0.32, green: 0.82, blue: 1, alpha: 0.94).cgColor
        climateCard.layer.shadowColor = UIColor(red: 0.08, green: 0.55, blue: 1, alpha: 1).cgColor
        climateCard.layer.shadowOpacity = 0.28
        climateCard.layer.shadowRadius = 8
        climateCard.layer.shadowOffset = .zero
        let climateGlow = CABasicAnimation(keyPath: "shadowOpacity")
        climateGlow.fromValue = 0.20
        climateGlow.toValue = 0.48
        climateGlow.duration = 2.0
        climateGlow.autoreverses = true
        climateGlow.repeatCount = .infinity
        climateCard.layer.add(climateGlow, forKey: "myhome.climateGlow")
        climateTemperatureLabel.text = "🌡  --°"
        climateHumidityLabel.text = "💧  --%"
        for label in [climateTemperatureLabel, climateHumidityLabel] {
            label.textColor = UIColor(red: 0.30, green: 0.82, blue: 1, alpha: 1)
            label.font = UIFont.systemFont(ofSize: 21, weight: .bold)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.8
            label.translatesAutoresizingMaskIntoConstraints = false
        }
        startupCheckpoint("buildInterface: стиль климата настроен")
        startupCheckpoint("buildInterface: перед созданием climateValues")
        cameraAudioButton.setTitle(cameraAudioEnabled ? "🔊" : "🔇", for: .normal)
        cameraAudioButton.setTitleColor(.white, for: .normal)
        cameraAudioButton.titleLabel?.font = UIFont.systemFont(ofSize: 29, weight: .medium)
        cameraAudioButton.backgroundColor = UIColor(red: 0.025, green: 0.13, blue: 0.25, alpha: 1)
        cameraAudioButton.layer.cornerRadius = 20
        cameraAudioButton.layer.borderWidth = 1.5
        cameraAudioButton.layer.borderColor = UIColor(red: 0.22, green: 0.76, blue: 1, alpha: 0.95).cgColor
        cameraAudioButton.layer.shadowColor = UIColor(red: 0.08, green: 0.55, blue: 1, alpha: 1).cgColor
        cameraAudioButton.layer.shadowOpacity = 0.52
        cameraAudioButton.layer.shadowRadius = 13
        cameraAudioButton.layer.shadowOffset = .zero
        cameraAudioButton.accessibilityLabel = cameraAudioEnabled ? "Выключить звук камеры" : "Включить звук камеры"
        cameraAudioButton.translatesAutoresizingMaskIntoConstraints = false
        cameraAudioButton.addTarget(self, action: #selector(toggleCameraAudio), for: .touchUpInside)
        let climateValues = UIStackView(arrangedSubviews: [climateTemperatureLabel, climateHumidityLabel])
        startupCheckpoint("buildInterface: climateValues создан")
        climateValues.axis = .horizontal
        climateValues.alignment = .center
        climateValues.distribution = .fill
        climateValues.spacing = 8
        climateTemperatureLabel.widthAnchor.constraint(equalTo: climateHumidityLabel.widthAnchor).isActive = true
        climateValues.translatesAutoresizingMaskIntoConstraints = false
        climateCard.addSubview(climateValues)
        startupCheckpoint("buildInterface: climateValues добавлен")
        NSLayoutConstraint.activate([
            climateCard.heightAnchor.constraint(equalToConstant: 66),
            climateValues.leadingAnchor.constraint(equalTo: climateCard.leadingAnchor, constant: 8),
            climateValues.trailingAnchor.constraint(equalTo: climateCard.trailingAnchor, constant: -8),
            climateValues.topAnchor.constraint(equalTo: climateCard.topAnchor, constant: 4),
            climateValues.bottomAnchor.constraint(equalTo: climateCard.bottomAnchor, constant: -4)
        ])
        // Переключатель — самостоятельная карточка с зазором, не часть датчика климата.
        let climateControlRow = UIStackView(arrangedSubviews: [climateCard, cameraAudioButton])
        climateControlRow.axis = .horizontal
        climateControlRow.alignment = .center
        climateControlRow.distribution = .fill
        climateControlRow.spacing = 6
        // Кнопка — отдельный квадрат, точно по высоте климатической карточки.
        cameraAudioButton.widthAnchor.constraint(equalToConstant: 66).isActive = true
        cameraAudioButton.heightAnchor.constraint(equalToConstant: 66).isActive = true
        cameraAudioButton.layer.cornerRadius = 14
        climateControlRow.heightAnchor.constraint(equalToConstant: 66).isActive = true
        startupCheckpoint("buildInterface: карточка климата создана")
        startupCheckpoint("buildInterface: начало карточки погоды")
        let weatherCard = UIView()
        startupCheckpoint("buildInterface: weatherCard создана")
        weatherCard.backgroundColor = UIColor(red: 0.012, green: 0.045, blue: 0.11, alpha: 1)
        weatherCard.tag = 771
        let weatherBackdrop = CAGradientLayer()
        weatherBackdrop.name = "MYHOME.weather.gradient"
        weatherBackdrop.colors = [UIColor(red: 0.035, green: 0.18, blue: 0.34, alpha: 1).cgColor, UIColor(red: 0.018, green: 0.075, blue: 0.18, alpha: 1).cgColor, UIColor(red: 0.008, green: 0.025, blue: 0.085, alpha: 1).cgColor]
        weatherBackdrop.startPoint = CGPoint(x: 0, y: 0)
        weatherBackdrop.endPoint = CGPoint(x: 1, y: 1)
        weatherCard.layer.insertSublayer(weatherBackdrop, at: 0)
        weatherCard.layer.cornerRadius = 16
        weatherCard.layer.borderWidth = 1.2
        weatherCard.layer.borderColor = UIColor(red: 0.12, green: 0.65, blue: 1, alpha: 0.88).cgColor
        weatherCard.layer.shadowColor = UIColor(red: 0.08, green: 0.50, blue: 1, alpha: 1).cgColor
        weatherCard.layer.shadowOpacity = 0.20
        weatherCard.layer.shadowRadius = 10
        let weatherGlow = CABasicAnimation(keyPath: "shadowOpacity")
        weatherGlow.fromValue = 0.16
        weatherGlow.toValue = 0.42
        weatherGlow.duration = 2.8
        weatherGlow.autoreverses = true
        weatherGlow.repeatCount = .infinity
        weatherCard.layer.add(weatherGlow, forKey: "myhome.weatherGlow")
        weatherLabel.text = "ДОНЕЦК · ЗАГРУЗКА ПОГОДЫ…"
        weatherLabel.textColor = UIColor(red: 0.65, green: 0.84, blue: 1, alpha: 1)
        weatherLabel.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        weatherLabel.textAlignment = .left
        weatherLabel.adjustsFontSizeToFitWidth = true
        weatherLabel.minimumScaleFactor = 0.8

        weatherIconLabel.translatesAutoresizingMaskIntoConstraints = false
        weatherIconLabel.widthAnchor.constraint(equalToConstant: 92).isActive = true
        weatherIconLabel.heightAnchor.constraint(equalToConstant: 146).isActive = true

        let temperatureCaption = UILabel()
        temperatureCaption.text = "ТЕМПЕРАТУРА"
        let feelsCaption = UILabel()
        feelsCaption.text = "ОЩУЩАЕТСЯ КАК"
        for label in [temperatureCaption, feelsCaption] {
            label.textColor = UIColor(red: 0.60, green: 0.76, blue: 0.88, alpha: 1)
            label.font = UIFont.systemFont(ofSize: 10, weight: .bold)
            label.textAlignment = .center
        }
        for label in [weatherTemperatureLabel, weatherFeelsLikeLabel] {
            label.text = "—°"
            label.textColor = .white
            label.font = UIFont.systemFont(ofSize: 60, weight: .heavy)
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.75
            label.textAlignment = .center
            label.minimumScaleFactor = 0.7
        }
        weatherHumidityLabel.text = "ВЛАЖНОСТЬ —%"
        weatherHumidityLabel.textColor = UIColor(red: 0.65, green: 0.84, blue: 1, alpha: 1)
        weatherHumidityLabel.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        weatherHumidityLabel.textAlignment = .center
        startupCheckpoint("buildInterface: подписи погоды настроены")

        let temperatureColumn = UIStackView(arrangedSubviews: [temperatureCaption, weatherTemperatureLabel])
        temperatureColumn.axis = .vertical
        temperatureColumn.alignment = .fill
        temperatureColumn.spacing = 0
        let feelsColumn = UIStackView(arrangedSubviews: [feelsCaption, weatherFeelsLikeLabel])
        feelsColumn.axis = .vertical
        feelsColumn.alignment = .fill
        feelsColumn.spacing = 0
        let valuesRow = UIStackView(arrangedSubviews: [temperatureColumn, feelsColumn])
        valuesRow.axis = .horizontal
        valuesRow.alignment = .center
        valuesRow.distribution = .fillEqually
        valuesRow.spacing = 5

        let weatherDetails = UIStackView(arrangedSubviews: [weatherLabel, valuesRow, weatherHumidityLabel])
        weatherDetails.axis = .vertical
        weatherDetails.alignment = .fill
        weatherDetails.distribution = .fill
        weatherDetails.spacing = 4
        let weatherContent = UIStackView(arrangedSubviews: [weatherIconLabel, weatherDetails])
        weatherContent.axis = .horizontal
        weatherContent.alignment = .center
        weatherContent.spacing = 4
        weatherContent.translatesAutoresizingMaskIntoConstraints = false
        weatherCard.addSubview(weatherContent)
        NSLayoutConstraint.activate([
            weatherCard.heightAnchor.constraint(equalToConstant: 270),
            weatherContent.leadingAnchor.constraint(equalTo: weatherCard.leadingAnchor, constant: 7),
            weatherContent.trailingAnchor.constraint(equalTo: weatherCard.trailingAnchor, constant: -7),
            weatherContent.topAnchor.constraint(equalTo: weatherCard.topAnchor, constant: 6),
            weatherContent.bottomAnchor.constraint(equalTo: weatherCard.bottomAnchor, constant: -6)
        ])
        startupCheckpoint("buildInterface: содержимое погоды создано")
        // Почасовой график температуры располагается сразу под карточкой датчика.
        temperatureChartView.translatesAutoresizingMaskIntoConstraints = false
        temperatureChartView.backgroundColor = UIColor(red: 0.008, green: 0.028, blue: 0.085, alpha: 0.94)
        temperatureChartView.layer.cornerRadius = 16
        temperatureChartView.layer.borderWidth = 1.2
        temperatureChartView.layer.borderColor = UIColor(red: 0.26, green: 0.78, blue: 1, alpha: 0.82).cgColor
        temperatureChartView.layer.shadowColor = UIColor(red: 0.04, green: 0.54, blue: 1, alpha: 1).cgColor
        temperatureChartView.layer.shadowOpacity = 0.38
        temperatureChartView.layer.shadowRadius = 13
        temperatureChartView.layer.shadowOffset = .zero
        temperatureChartView.samples = temperatureHistory.map { (Date(timeIntervalSince1970: $0.timestamp), $0.value) }

        let climateWeatherStack = UIStackView(arrangedSubviews: [weatherCard, climateControlRow, temperatureChartView])
        climateWeatherStack.axis = .vertical
        climateWeatherStack.alignment = .fill
        climateWeatherStack.distribution = .fill
        climateWeatherStack.spacing = 5
        NSLayoutConstraint.activate([
            weatherCard.widthAnchor.constraint(equalTo: climateWeatherStack.widthAnchor),
            climateControlRow.widthAnchor.constraint(equalTo: climateWeatherStack.widthAnchor),
            temperatureChartView.widthAnchor.constraint(equalTo: climateWeatherStack.widthAnchor),
            temperatureChartView.heightAnchor.constraint(equalToConstant: 104)
        ])

        // Compact live camera tile, using the tested HLS + AVPlayer pipeline.
        cameraButton = UIButton(type: .custom)
        cameraButton.backgroundColor = UIColor(red: 0.008, green: 0.035, blue: 0.09, alpha: 1)
        cameraButton.layer.cornerRadius = 13
        cameraButton.layer.borderWidth = 1.3
        cameraButton.layer.borderColor = UIColor(red: 0.36, green: 0.86, blue: 1, alpha: 0.95).cgColor
        cameraButton.layer.shadowColor = UIColor(red: 0.08, green: 0.66, blue: 1, alpha: 1).cgColor
        cameraButton.layer.shadowOpacity = 0.56
        cameraButton.layer.shadowRadius = 14
        cameraButton.layer.shadowOffset = .zero
        cameraButton.clipsToBounds = false
        cameraButton.heightAnchor.constraint(equalToConstant: 350).isActive = true
        cameraButton.addTarget(self, action: #selector(openIvideonCamera), for: .touchUpInside)

        let cameraController = IvideonHLSPlayerViewController(compactMode: true, audioEnabled: cameraAudioEnabled)
        embeddedCameraController = cameraController
        addChild(cameraController)
        cameraController.view.translatesAutoresizingMaskIntoConstraints = false
        cameraController.view.layer.cornerRadius = 11
        cameraController.view.clipsToBounds = true
        cameraController.view.isUserInteractionEnabled = false
        cameraButton.addSubview(cameraController.view)
        NSLayoutConstraint.activate([
            cameraController.view.leadingAnchor.constraint(equalTo: cameraButton.leadingAnchor, constant: 2),
            cameraController.view.trailingAnchor.constraint(equalTo: cameraButton.trailingAnchor, constant: -2),
            cameraController.view.topAnchor.constraint(equalTo: cameraButton.topAnchor, constant: 2),
            cameraController.view.bottomAnchor.constraint(equalTo: cameraButton.bottomAnchor, constant: -2)
        ])
        cameraController.didMove(toParent: self)

        let liveLabel = UILabel()
        liveLabel.text = "● LIVE"
        liveLabel.textColor = UIColor(red: 0.55, green: 1, blue: 0.78, alpha: 1)
        liveLabel.font = UIFont.systemFont(ofSize: 10, weight: .bold)
        liveLabel.backgroundColor = UIColor(white: 0.02, alpha: 0.62)
        liveLabel.layer.cornerRadius = 5
        liveLabel.clipsToBounds = true
        liveLabel.translatesAutoresizingMaskIntoConstraints = false
        liveLabel.isUserInteractionEnabled = false
        cameraButton.addSubview(liveLabel)
        NSLayoutConstraint.activate([
            liveLabel.leadingAnchor.constraint(equalTo: cameraButton.leadingAnchor, constant: 9),
            liveLabel.bottomAnchor.constraint(equalTo: cameraButton.bottomAnchor, constant: -9)
        ])


        securityButton = NeonDeviceButton(frame: .zero)
        securityButton.setTitle("◈  ОХРАНА", for: .normal)
        securityButton.setTitleColor(UIColor(red: 0.82, green: 0.95, blue: 1, alpha: 1), for: .normal)
        securityButton.titleLabel?.font = UIFont.systemFont(ofSize: 22, weight: .heavy)
        securityButton.titleLabel?.adjustsFontSizeToFitWidth = true
        securityButton.titleLabel?.minimumScaleFactor = 0.75
        securityButton.backgroundColor = UIColor(red: 0.018, green: 0.11, blue: 0.22, alpha: 1)
        securityButton.layer.cornerRadius = 22
        securityButton.layer.borderWidth = 1.5
        securityButton.layer.borderColor = UIColor(red: 0.28, green: 0.82, blue: 1, alpha: 0.92).cgColor
        securityButton.layer.shadowColor = UIColor(red: 0.08, green: 0.58, blue: 1, alpha: 1).cgColor
        securityButton.layer.shadowOpacity = 0.52
        securityButton.layer.shadowRadius = 15
        securityButton.layer.shadowOffset = .zero
        securityButton.heightAnchor.constraint(equalToConstant: 96).isActive = true
        securityButton.addTarget(self, action: #selector(armSecurityTapped), for: .touchUpInside)
        root.addArrangedSubview(securityButton)

        let bottomDashboardRow = UIStackView(arrangedSubviews: [climateWeatherStack, cameraButton])
        bottomDashboardRow.axis = .horizontal
        bottomDashboardRow.alignment = .center
        bottomDashboardRow.distribution = .fill
        bottomDashboardRow.spacing = 10
        root.addArrangedSubview(bottomDashboardRow)
        NSLayoutConstraint.activate([
            cameraButton.widthAnchor.constraint(equalTo: climateWeatherStack.widthAnchor, multiplier: 56.0 / 44.0)
        ])
        startupCheckpoint("buildInterface: погода и встроенная камера добавлены")

        diagnosticsView.translatesAutoresizingMaskIntoConstraints = false
        diagnosticsView.backgroundColor = UIColor(white: 0.10, alpha: 1)
        diagnosticsView.textColor = UIColor(red: 0.72, green: 0.84, blue: 0.95, alpha: 1)
        diagnosticsView.font = UIFont(name: "Menlo", size: 10) ?? UIFont.systemFont(ofSize: 10)
        diagnosticsView.isEditable = false
        diagnosticsView.isSelectable = true
        diagnosticsView.layer.cornerRadius = 10
        diagnosticsView.text = "ДИАГНОСТИКА: запуск…"
        root.addArrangedSubview(diagnosticsView)
        diagnosticsView.heightAnchor.constraint(equalToConstant: 0).isActive = true
        updateDiagnosticsOnScreen()
        startupCheckpoint("buildInterface: диагностика добавлена")
    }

    private func makeButton(symbol: String, title: String, detail: String, index: Int) -> UIButton {
        let button = NeonDeviceButton(frame: .zero)
        button.backgroundColor = UIColor(red: 0.018, green: 0.075, blue: 0.16, alpha: 1)
        button.layer.cornerRadius = 18
        button.layer.borderWidth = 1.3
        button.layer.borderColor = UIColor(red: 0.28, green: 0.82, blue: 1, alpha: 0.82).cgColor
        button.layer.shadowColor = UIColor(red: 0.04, green: 0.58, blue: 1, alpha: 1).cgColor
        button.layer.shadowOpacity = 0.38
        button.layer.shadowRadius = 12
        button.layer.shadowOffset = CGSize(width: 0, height: 3)
        button.tag = index
        button.addTarget(self, action: #selector(sectionTapped(_:)), for: .touchUpInside)

        let iconSymbol: String
        switch symbol {
        case "☀": iconSymbol = "💡"
        case "▣": iconSymbol = "🔌"
        case "♨": iconSymbol = "❄️"
        case "▤": iconSymbol = "🪟"
        case "⌑": iconSymbol = "◈"
        case "▧": iconSymbol = "📷"
        case "◉": iconSymbol = "💧"
        default: iconSymbol = "✦"
        }
        let icon = NeonDeviceIconView(symbol: iconSymbol)
        icon.tag = 101
        icon.translatesAutoresizingMaskIntoConstraints = false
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
        caption.textColor = UIColor(red: 0.54, green: 0.79, blue: 0.94, alpha: 1)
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
            icon.widthAnchor.constraint(equalToConstant: 42),
            icon.heightAnchor.constraint(equalToConstant: 42)
        ])
        return button
    }

    @objc private func connectQuasar() {
        let controller = QuasarQRViewController()
        controller.modalPresentationStyle = .fullScreen
        controller.onDevicesLoaded = { [weak self] devices in
            self?.applyConnectedDevices(devices)
        }
        present(controller, animated: true)
    }

    private func applyConnectedDevices(_ devices: [YandexDevice]) {
        quasarConnected = true
        QuasarAPI.shared.prepareForActions()
        self.devices = devices
        synchronizeLocalPowerStates(with: devices)
        synchronizeDeviceOrder()
        connectionOK = true
        statusLabel.text = "QUASAR: OK · УСТР. \(devices.count)"
        statusLabel.textColor = UIColor(red: 0.35, green: 0.92, blue: 0.68, alpha: 1)
        qrButton.setTitle("ЯНДЕКС ПОДКЛЮЧЁН", for: .normal)
        qrButton.isHidden = true
        renderDeviceButtons()
        updateTiles()
        updateClimateTemperature()
        updateDiagnosticsOnScreen()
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
            let icon = button.viewWithTag(101) as? NeonDeviceIconView
            if !connectionOK {
                caption?.text = "НЕТ СВЯЗИ"
                caption?.textColor = UIColor(red: 0.62, green: 0.75, blue: 0.88, alpha: 1)
            } else if items.isEmpty {
                caption?.text = "НЕТ УСТРОЙСТВ"
                caption?.textColor = UIColor(red: 0.48, green: 0.65, blue: 0.79, alpha: 1)
            } else {
                caption?.text = "\(items.count) УСТР."
                caption?.textColor = UIColor(red: 0.55, green: 0.82, blue: 1, alpha: 1)
            }
            button.backgroundColor = UIColor(red: 0.018, green: 0.075, blue: 0.16, alpha: 1)
            button.layer.borderColor = UIColor(red: 0.20, green: 0.72, blue: 1, alpha: 0.72).cgColor
            button.layer.shadowColor = UIColor(red: 0.08, green: 0.46, blue: 1, alpha: 1).cgColor
            button.layer.shadowOpacity = 0.24
            button.layer.shadowRadius = 9
            icon?.tintColor = UIColor(red: 0.48, green: 0.88, blue: 1, alpha: 1)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let card = view.viewWithTag(771), let gradient = card.layer.sublayers?.first(where: { $0.name == "MYHOME.weather.gradient" }) {
            gradient.frame = card.bounds
            gradient.cornerRadius = card.layer.cornerRadius
        }
        if let card = view.viewWithTag(772),
           let gradient = card.layer.sublayers?.first(where: { $0.name == "MYHOME.climate.gradient" }) {
            gradient.frame = card.bounds
            gradient.cornerRadius = card.layer.cornerRadius
        }
    }

    private func refreshWeather() {
        YandexWeatherAPI.shared.fetchCurrent { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let weather):
                    self.weatherLabel.text = "ДОНЕЦК · \(weather.condition.uppercased())"
                    UIView.transition(with: self.weatherTemperatureLabel, duration: 0.35, options: .transitionCrossDissolve, animations: {
                        self.weatherTemperatureLabel.text = "\(weather.temperature > 0 ? "+" : "")\(weather.temperature)°"
                    }, completion: nil)
                    UIView.transition(with: self.weatherFeelsLikeLabel, duration: 0.35, options: .transitionCrossDissolve, animations: {
                        self.weatherFeelsLikeLabel.text = "\(weather.feelsLike > 0 ? "+" : "")\(weather.feelsLike)°"
                    }, completion: nil)
                    UIView.transition(with: self.weatherHumidityLabel, duration: 0.35, options: .transitionCrossDissolve, animations: {
                        self.weatherHumidityLabel.text = "ВЛАЖНОСТЬ \(weather.humidity)%"
                    }, completion: nil)
                    self.weatherLabel.textColor = UIColor(red: 0.65, green: 0.84, blue: 1, alpha: 1)
                    self.updateWeatherAnimation(for: weather.condition)
                case .failure(let error):
                    self.weatherLabel.text = "ДОНЕЦК · ПОГОДА НЕДОСТУПНА"
                    self.weatherTemperatureLabel.text = "—°"
                    self.weatherFeelsLikeLabel.text = "—°"
                    self.weatherHumidityLabel.text = "ПРОВЕРЬТЕ ПОДКЛЮЧЕНИЕ"
                    self.weatherLabel.textColor = UIColor(red: 1, green: 0.55, blue: 0.48, alpha: 1)
                    self.updateWeatherAnimation(for: "облачно")
                    DiagnosticsLogger.shared.write("ОШИБКА ПОГОДЫ: \(error.localizedDescription)")
                    self.updateDiagnosticsOnScreen()
                }
            }
        }
    }

    private func updateWeatherAnimation(for condition: String) {
        weatherIconLabel.condition = condition
    }

    private func updateClimateTemperature() {
        // Не скрываем последние показания только потому, что API пометил датчик
        // как временно недоступный: если значения пришли, показываем их.
        func value(in device: YandexDevice, labels: [String], valid: (Double) -> Bool) -> String? {
            for metric in device.metrics {
                let normalized = metric.lowercased()
                guard labels.contains(where: { normalized.contains($0) }) else { continue }
                guard let range = metric.range(of: #"[-+]?[0-9]+(?:[.,][0-9]+)?"#,
                                               options: .regularExpression) else { continue }
                let raw = String(metric[range]).replacingOccurrences(of: ",", with: ".")
                guard let number = Double(raw), number.isFinite, valid(number) else { continue }
                return String(format: "%.1f", number)
            }
            return nil
        }

        let readings = devices.compactMap { device -> (YandexDevice, String?, String?)? in
            let temperature = value(in: device, labels: ["температура", "temperature"],
                                     valid: { $0 > -80 && $0 < 100 })
            let humidity = value(in: device, labels: ["влажность", "humidity"],
                                 valid: { $0 >= 0 && $0 <= 100 })
            guard temperature != nil || humidity != nil else { return nil }
            return (device, temperature, humidity)
        }
        // Предпочитаем один датчик, у которого есть оба значения.
        let selected = readings.first(where: { $0.1 != nil && $0.2 != nil }) ?? readings.first
        if let selected = selected {
            UIView.transition(with: climateTemperatureLabel, duration: 0.30, options: .transitionCrossDissolve, animations: {
                self.climateTemperatureLabel.text = "🌡  " + (selected.1.map { $0 + "°" } ?? "--°")
            }, completion: nil)
            UIView.transition(with: climateHumidityLabel, duration: 0.30, options: .transitionCrossDissolve, animations: {
                self.climateHumidityLabel.text = "💧  " + (selected.2.map { $0 + "%" } ?? "--%")
            }, completion: nil)
            if let rawTemperature = selected.1, let temperature = Double(rawTemperature) {
                recordTemperature(temperature)
            }
            DiagnosticsLogger.shared.write("КЛИМАТ: датчик «\(selected.0.name)», показания=\(selected.0.metrics.joined(separator: " | "))")
        } else {
            climateTemperatureLabel.text = "🌡  --°"
            climateHumidityLabel.text = "💧  --%"
            let sensorNames = devices.filter {
                let name = ($0.name + " " + $0.type).lowercased()
                return name.contains("датчик") || name.contains("sensor") || name.contains("климат") || name.contains("термом")
            }.map { $0.name }
            DiagnosticsLogger.shared.write("КЛИМАТ: показания не найдены; устройств=\(devices.count), кандидаты=\(sensorNames.joined(separator: ", "))")
        }
    }

    private func recordTemperature(_ value: Double) {
        let now = Date().timeIntervalSince1970
        let hourBucket = Int(now / 3600)
        if let last = temperatureHistory.last, Int(last.timestamp / 3600) == hourBucket {
            temperatureHistory[temperatureHistory.count - 1] = TemperatureSample(timestamp: now, value: value)
        } else {
            temperatureHistory.append(TemperatureSample(timestamp: now, value: value))
        }
        temperatureHistory = temperatureHistory.filter { now - $0.timestamp <= 24 * 60 * 60 }
        if let data = try? JSONEncoder().encode(temperatureHistory) {
            UserDefaults.standard.set(data, forKey: temperatureHistoryKey)
        }
        temperatureChartView.samples = temperatureHistory.map { (Date(timeIntervalSince1970: $0.timestamp), $0.value) }
    }

    @objc private func scenariosTapped(_ sender: UIButton) {
        guard connectionOK else {
            showMessage(title: "Нет связи", message: "Подключитесь к Яндексу через QR.")
            return
        }
        showScenarios(from: sender)
    }

    private var orderedDeviceIndices: [Int] {
        // Старые настройки могли содержать повторяющиеся ID. Не строим словарь
        // через Dictionary(uniqueKeysWithValues:), который аварийно завершает приложение при дублях.
        var positions: [String: Int] = [:]
        for (index, id) in deviceOrderIDs.enumerated() where positions[id] == nil {
            positions[id] = index
        }
        return devices.indices.sorted {
            (positions[devices[$0].id] ?? Int.max) < (positions[devices[$1].id] ?? Int.max)
        }
    }

    private func synchronizeDeviceOrder() {
        let current = Set(devices.map { $0.id })
        var seen = Set<String>()
        deviceOrderIDs = deviceOrderIDs.filter { current.contains($0) && seen.insert($0).inserted }
        for device in devices where seen.insert(device.id).inserted {
            deviceOrderIDs.append(device.id)
        }
        UserDefaults.standard.set(deviceOrderIDs, forKey: deviceOrderKey)
    }

    private var availableDeviceIndices: [Int] {
        // В списке редактирования и на главном экране показываем все устройства,
        // включая временно недоступные: их можно скрыть вручную, но не терять из списка.
        return orderedDeviceIndices
    }

    private var visibleDeviceIndices: [Int] {
        return availableDeviceIndices.filter { isEditingDevices || !hiddenDeviceIDs.contains(devices[$0].id) }
    }

    private func renderDeviceButtons() {
        for item in deviceListStack.arrangedSubviews {
            deviceListStack.removeArrangedSubview(item)
            item.removeFromSuperview()
        }
        let visible = visibleDeviceIndices
        guard !visible.isEmpty else {
            let empty = UILabel()
            empty.text = devices.isEmpty
                ? "Устройства не получены от Яндекса. Проверьте QR-подключение."
                : (isEditingDevices
                    ? "Нет доступных устройств для редактирования."
                    : "Нет отображаемых устройств. Нажмите кнопку редактирования.")
            empty.textColor = .lightGray
            empty.textAlignment = .center
            empty.heightAnchor.constraint(equalToConstant: 70).isActive = true
            deviceListStack.addArrangedSubview(empty)
            return
        }

        // Две горизонтальные ленты: прокрутка идёт влево/вправо, плитки квадратные.
        let availableWidth = max(320, view.bounds.width - 56 - 24 - 24)
        let spacing: CGFloat = 8
        let tileSize = floor(min(180, (availableWidth - spacing * 4) / 5))
        let rowCount = Int(ceil(Double(visible.count) / 5.0))
        for rowIndex in 0..<rowCount {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = spacing
            row.alignment = .center
            row.distribution = .equalSpacing
            row.translatesAutoresizingMaskIntoConstraints = false
            for column in 0..<5 {
                let itemPosition = rowIndex * 5 + column
                if itemPosition < visible.count {
                    let deviceIndex = visible[itemPosition]
                    let tile = makeDeviceButton(devices[deviceIndex], index: deviceIndex)
                    tile.widthAnchor.constraint(equalToConstant: tileSize).isActive = true
                    tile.heightAnchor.constraint(equalTo: tile.widthAnchor).isActive = true
                    row.addArrangedSubview(tile)
                } else {
                    let spacer = UIView()
                    spacer.widthAnchor.constraint(equalToConstant: tileSize).isActive = true
                    spacer.heightAnchor.constraint(equalToConstant: tileSize).isActive = true
                    row.addArrangedSubview(spacer)
                }
            }
            row.heightAnchor.constraint(equalToConstant: tileSize).isActive = true
            deviceListStack.addArrangedSubview(row)
        }
    }

    private func deviceIcon(for device: YandexDevice) -> String {
        let value = (device.name + " " + device.type).lowercased()
        if ["light","lamp","свет","ламп","люстр"].contains(where: { value.contains($0) }) { return "💡" }
        if ["socket","розет"].contains(where: { value.contains($0) }) { return "🔌" }
        if ["climate","thermostat","климат","кондиц","температ"].contains(where: { value.contains($0) }) { return "❄️" }
        if ["curtain","blind","штор","жалюзи"].contains(where: { value.contains($0) }) { return "🪟" }
        if ["camera","камера","виде"].contains(where: { value.contains($0) }) { return "📷" }
        if ["water","leak","протеч","вод"].contains(where: { value.contains($0) }) { return "💧" }
        if ["sensor","датчик","охран"].contains(where: { value.contains($0) }) { return "◈" }
        return "⌂"
    }

    private func displayName(for device: YandexDevice) -> String {
        let names = UserDefaults.standard.dictionary(forKey: customDeviceNamesKey) as? [String: String] ?? [:]
        return names[device.id] ?? device.name
    }

    private func renameDevice(_ device: YandexDevice) {
        let alert = UIAlertController(title: "Название устройства",
                                      message: "Новое название будет сохранено на этом iPad.",
                                      preferredStyle: .alert)
        alert.addTextField { field in
            field.text = self.displayName(for: device)
            field.clearButtonMode = .whileEditing
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default) { [weak self, weak alert] _ in
            guard let self = self,
                  let value = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { return }
            var names = UserDefaults.standard.dictionary(forKey: self.customDeviceNamesKey) as? [String: String] ?? [:]
            if value == device.name { names.removeValue(forKey: device.id) }
            else { names[device.id] = value }
            UserDefaults.standard.set(names, forKey: self.customDeviceNamesKey)
            self.renderDeviceButtons()
        })
        present(alert, animated: true)
    }

    @objc private func openIvideonCamera() {
        let controller = IvideonHLSPlayerViewController(compactMode: false, audioEnabled: cameraAudioEnabled)
        controller.modalPresentationStyle = .fullScreen
        present(controller, animated: true)
    }

    @objc private func toggleCameraAudio() {
        cameraAudioEnabled.toggle()
        embeddedCameraController?.audioEnabled = cameraAudioEnabled
        cameraAudioButton.setTitle(cameraAudioEnabled ? "🔊" : "🔇", for: .normal)
        cameraAudioButton.accessibilityLabel = cameraAudioEnabled ? "Выключить звук камеры" : "Включить звук камеры"
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        DiagnosticsLogger.shared.write(cameraAudioEnabled ? "ЗВУК КАМЕРЫ: включён" : "ЗВУК КАМЕРЫ: выключен")
    }

    private func makeDeviceButton(_ device: YandexDevice, index: Int) -> UIButton {
        let button = NeonDeviceButton(frame: .zero)
        button.tag = index
        button.layer.cornerRadius = 22
        button.layer.borderWidth = 1.5
        button.layer.borderColor = UIColor(red: 0.34, green: 0.86, blue: 1, alpha: 0.92).cgColor
        button.layer.shadowColor = UIColor(red: 0.05, green: 0.62, blue: 1, alpha: 1).cgColor
        button.layer.shadowOpacity = 0.56
        button.layer.shadowRadius = 15
        button.layer.shadowOffset = CGSize(width: 0, height: 3)

        let icon = NeonDeviceIconView(symbol: deviceIcon(for: device))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.tag = 201

        let name = UILabel()
        name.text = displayName(for: device)
        name.textColor = UIColor(red: 0.91, green: 0.97, blue: 1, alpha: 1)
        name.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        name.textAlignment = .center
        name.numberOfLines = 1
        name.lineBreakMode = .byTruncatingTail
        name.tag = 203
        name.layer.shadowColor = UIColor(red: 0.30, green: 0.78, blue: 1, alpha: 1).cgColor
        name.layer.shadowOpacity = 0.42
        name.layer.shadowRadius = 4

        let stack = UIStackView(arrangedSubviews: [icon, name])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .fill
        stack.spacing = 7
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 9),
            stack.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -9),
            stack.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 52),
            icon.heightAnchor.constraint(equalToConstant: 52),
            name.heightAnchor.constraint(equalToConstant: 18)
        ])
        button.accessibilityIdentifier = device.id
        button.accessibilityLabel = displayName(for: device)
        button.addTarget(self, action: #selector(deviceButtonTapped(_:)), for: .touchUpInside)
        button.alpha = hiddenDeviceIDs.contains(device.id) ? 0.58 : 1.0

        let badge = UIButton(type: .custom)
        badge.tag = 901
        badge.setTitle(hiddenDeviceIDs.contains(device.id) ? "+" : "−", for: .normal)
        badge.setTitleColor(.white, for: .normal)
        badge.titleLabel?.font = UIFont.systemFont(ofSize: 19, weight: .bold)
        badge.backgroundColor = hiddenDeviceIDs.contains(device.id)
            ? UIColor(red: 0.10, green: 0.72, blue: 0.55, alpha: 1)
            : UIColor(red: 0.88, green: 0.25, blue: 0.30, alpha: 1)
        badge.layer.cornerRadius = 13
        badge.layer.borderWidth = 1
        badge.layer.borderColor = UIColor.white.withAlphaComponent(0.65).cgColor
        badge.layer.shadowColor = UIColor(red: 0.08, green: 0.58, blue: 1, alpha: 1).cgColor
        badge.layer.shadowOpacity = 0.45
        badge.layer.shadowRadius = 7
        badge.isHidden = !isEditingDevices
        badge.accessibilityIdentifier = device.id
        badge.addTarget(self, action: #selector(toggleDeviceVisibility(_:)), for: .touchUpInside)
        badge.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(badge)
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 26),
            badge.heightAnchor.constraint(equalToConstant: 26),
            badge.topAnchor.constraint(equalTo: button.topAnchor, constant: -7),
            badge.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: 7)
        ])

        let holdToDrag = UILongPressGestureRecognizer(target: self, action: #selector(deviceLongPressed(_:)))
        holdToDrag.minimumPressDuration = 2.0
        holdToDrag.allowableMovement = 18
        holdToDrag.cancelsTouchesInView = false
        holdToDrag.delegate = self
        holdToDrag.isEnabled = isEditingDevices
        button.addGestureRecognizer(holdToDrag)
        if isEditingDevices { startJiggle(button) }
        return button
    }

    @objc private func editButtonTapped() {
        guard !devices.isEmpty else {
            showMessage(title: "Редактирование", message: "Сначала дождитесь загрузки устройств через QR-подключение.")
            return
        }
        isEditingDevices.toggle()
        deviceScrollView.isScrollEnabled = true
        editButton.setTitle(isEditingDevices ? "✓" : "✎", for: .normal)
        editButton.layer.borderColor = (isEditingDevices
            ? UIColor(red: 1, green: 0.35, blue: 0.48, alpha: 1)
            : UIColor(red: 0.18, green: 1, blue: 0.82, alpha: 0.9)).cgColor
        renderDeviceButtons()
        deviceScrollView.isScrollEnabled = true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        return isEditingDevices && gestureRecognizer is UILongPressGestureRecognizer
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Кнопки скрытия (+/−) остаются нажимаемыми и не запускают перенос плитки.
        if touch.view?.tag == 901 { return false }
        return isEditingDevices
    }

    @objc private func toggleDeviceVisibility(_ sender: UIButton) {
        guard let id = sender.accessibilityIdentifier else { return }
        if hiddenDeviceIDs.contains(id) { hiddenDeviceIDs.remove(id) }
        else { hiddenDeviceIDs.insert(id) }
        UserDefaults.standard.set(Array(hiddenDeviceIDs), forKey: hiddenDevicesKey)
        renderDeviceButtons()
    }

    private func startJiggle(_ view: UIView) {
        let animation = CAKeyframeAnimation(keyPath: "transform.rotation")
        // Очень мягкое покачивание в стиле iPadOS: меньше одного градуса.
        animation.values = [-0.012, 0.012, -0.012]
        animation.duration = 0.30
        animation.repeatCount = .infinity
        animation.isAdditive = false
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        view.layer.add(animation, forKey: "myhome.jiggle")
    }

    private func stopJiggle(_ view: UIView) {
        view.layer.removeAnimation(forKey: "myhome.jiggle")
    }

    @objc private func deviceLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard isEditingDevices, let tile = gesture.view as? UIButton,
              let id = tile.accessibilityIdentifier else { return }
        switch gesture.state {
        case .began:
            draggingDeviceID = id
            dragStartLocation = gesture.location(in: tile.superview)
            dragStartCenter = tile.center
            tile.layer.zPosition = 30
            tile.transform = CGAffineTransform(scaleX: 1.06, y: 1.06)
            tile.alpha = 0.88
        case .changed:
            let point = gesture.location(in: tile.superview)
            let dx = point.x - dragStartLocation.x
            let dy = point.y - dragStartLocation.y
            tile.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: 1.06, y: 1.06)
        case .ended, .cancelled, .failed:
            tile.transform = .identity
            tile.layer.zPosition = 0
            tile.alpha = 1
            let finalCenter = CGPoint(
                x: dragStartCenter.x + gesture.location(in: tile.superview).x - dragStartLocation.x,
                y: dragStartCenter.y + gesture.location(in: tile.superview).y - dragStartLocation.y
            )
            let point = tile.superview?.convert(finalCenter, to: deviceListStack) ?? .zero
            var nearestID: String?
            var nearestDistance = CGFloat.greatestFiniteMagnitude
            for row in deviceListStack.arrangedSubviews {
                for candidate in row.subviews.compactMap({ $0 as? UIButton }) {
                    guard let candidateID = candidate.accessibilityIdentifier, candidateID != id else { continue }
                    let center = candidate.superview?.convert(candidate.center, to: deviceListStack) ?? .zero
                    let distance = hypot(center.x - point.x, center.y - point.y)
                    if distance < nearestDistance { nearestDistance = distance; nearestID = candidateID }
                }
            }
            if let targetID = nearestID, nearestDistance < 190,
               let from = deviceOrderIDs.firstIndex(of: id),
               let to = deviceOrderIDs.firstIndex(of: targetID) {
                let moved = deviceOrderIDs.remove(at: from)
                deviceOrderIDs.insert(moved, at: to)
                UserDefaults.standard.set(deviceOrderIDs, forKey: deviceOrderKey)
            }
            draggingDeviceID = nil
            renderDeviceButtons()
        default: break
        }
    }

    @objc private func armSecurityTapped() {
        guard !isArmingSecurity else { return }

        // Выключаем только устройства, оставленные на главном экране.
        // Скрытые в редакторе плитки не входят в этот список.
        let targets = orderedDeviceIndices
            .map { devices[$0] }
            .filter {
                !hiddenDeviceIDs.contains($0.id) &&
                $0.supportsOnOff &&
                !pendingDeviceActions.contains($0.id)
            }

        guard !targets.isEmpty else {
            return
        }

        isArmingSecurity = true
        securityButton.isEnabled = false
        securityButton.alpha = 0.72
 
        let group = DispatchGroup()
 
        for device in targets {
            pendingDeviceActions.insert(device.id)
            group.enter()
            self.setDevicePower(device: device, on: false) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else {
                        group.leave()
                        return
                    }
                    self.pendingDeviceActions.remove(device.id)
                     group.leave()
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.isArmingSecurity = false
            self.securityButton.isEnabled = true
            self.securityButton.alpha = 1
        }
    }

    private func synchronizeLocalPowerStates(with incoming: [YandexDevice]) {
        for device in incoming where localDevicePowerStates[device.id] == nil {
            localDevicePowerStates[device.id] = device.isOn ?? false
        }
    }

    private func sendQueuedDeviceCommand(_ device: YandexDevice, target: Bool) {
        guard !deviceCommandInFlight.contains(device.id) else {
            queuedDeviceTargets[device.id] = target
            return
        }
        deviceCommandInFlight.insert(device.id)
        setDevicePower(device: device, on: target) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let nextTarget = self.queuedDeviceTargets.removeValue(forKey: device.id) {
                    self.sendQueuedDeviceCommand(device, target: nextTarget)
                    return
                }
                self.deviceCommandInFlight.remove(device.id)
                if case .failure(let error) = result {
                    DiagnosticsLogger.shared.write("КОМАНДА УСТРОЙСТВУ \(device.name): \(error.localizedDescription)")
                }
            }
        }
    }

    private func setDevicePower(device: YandexDevice, on: Bool,
                                completion: @escaping (Result<Void, Error>) -> Void) {
        // После QR-входа отправляем команду через уже подготовленную Quasar-сессию:
        // не ждём сначала тайм-аут официального API. Если резервный путь не сработал,
        // пробуем официальный Yandex Smart Home API.
        if quasarConnected {
            QuasarAPI.shared.setPower(device: device, on: on) { quasarResult in
                switch quasarResult {
                case .success:
                    completion(.success(()))
                case .failure(let quasarError):
                    DiagnosticsLogger.shared.write("QUASAR: быстрый путь не прошёл, пробую Yandex API: \(quasarError.localizedDescription)")
                    YandexAPI.shared.setPower(device: device, on: on) { yandexResult in
                        switch yandexResult {
                        case .success:
                            completion(.success(()))
                        case .failure(let yandexError):
                            let combined = NSError(domain: "MYHOME.Power", code: 1,
                                userInfo: [NSLocalizedDescriptionKey:
                                    "Quasar: \(quasarError.localizedDescription)\nYandex: \(yandexError.localizedDescription)"])
                            completion(.failure(combined))
                        }
                    }
                }
            }
        } else {
            YandexAPI.shared.setPower(device: device, on: on, completion: completion)
        }
    }

    @objc private func deviceButtonTapped(_ sender: UIButton) {
        guard devices.indices.contains(sender.tag) else { return }
        let device = devices[sender.tag]
        if isEditingDevices {
            renameDevice(device)
            return
        }
        guard device.supportsOnOff else { return }

        // Сразу отправляем противоположную команду; состояние плитки нигде не отображается.
        let target = !(localDevicePowerStates[device.id] ?? device.isOn ?? false)
        localDevicePowerStates[device.id] = target
        sendQueuedDeviceCommand(device, target: target)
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
            let action = UIAlertAction(title: device.name, style: .default) { [weak self] _ in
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
        let target = !(localDevicePowerStates[device.id] ?? device.isOn ?? false)
        let title = target ? "Включить" : "Выключить"
        let alert = UIAlertController(title: device.name, message: "Отправить команду «\(title.lowercased())»?", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
            self?.setDevicePower(device: device, on: target) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success:
                        break
                    case .failure(let error):
                        DiagnosticsLogger.shared.write("КОМАНДА УСТРОЙСТВУ \(device.name): \(error.localizedDescription)")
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


private final class NeonDeviceButton: UIButton {
    private let surface = CAGradientLayer()
    private let reflection = CAGradientLayer()
    private let rim = CAShapeLayer()
    private let innerRim = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        surface.colors = [
            UIColor(red: 0.055, green: 0.31, blue: 0.53, alpha: 1).cgColor,
            UIColor(red: 0.018, green: 0.105, blue: 0.24, alpha: 1).cgColor,
            UIColor(red: 0.004, green: 0.028, blue: 0.095, alpha: 1).cgColor
        ]
        surface.locations = [0, 0.42, 1]
        surface.startPoint = CGPoint(x: 0.12, y: 0)
        surface.endPoint = CGPoint(x: 0.88, y: 1)
        layer.insertSublayer(surface, at: 0)
        reflection.colors = [
            UIColor(white: 1, alpha: 0.32).cgColor,
            UIColor(red: 0.42, green: 0.86, blue: 1, alpha: 0.16).cgColor,
            UIColor(white: 1, alpha: 0).cgColor
        ]
        reflection.locations = [0, 0.34, 1]
        reflection.startPoint = CGPoint(x: 0, y: 0)
        reflection.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(reflection)
        rim.fillColor = UIColor.clear.cgColor
        rim.strokeColor = UIColor(red: 0.40, green: 0.88, blue: 1, alpha: 0.62).cgColor
        rim.lineWidth = 1
        rim.shadowColor = UIColor(red: 0.16, green: 0.72, blue: 1, alpha: 1).cgColor
        rim.shadowOpacity = 0.85
        rim.shadowRadius = 7
        layer.addSublayer(rim)
        innerRim.fillColor = UIColor.clear.cgColor
        innerRim.strokeColor = UIColor(white: 1, alpha: 0.12).cgColor
        innerRim.lineWidth = 1
        layer.addSublayer(innerRim)
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    override var isHighlighted: Bool {
        didSet {
            let duration = isHighlighted ? 0.08 : 0.22
            UIView.animate(withDuration: duration, delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                    self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.965, y: 0.965) : .identity
                    self.layer.shadowOpacity = self.isHighlighted ? 0.95 : 0.56
                    self.layer.shadowRadius = self.isHighlighted ? 20 : 13
                }, completion: nil)
            rim.shadowOpacity = isHighlighted ? 1 : 0.92
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = layer.cornerRadius
        surface.frame = bounds
        surface.cornerRadius = radius
        reflection.frame = CGRect(x: 2, y: 2, width: max(0, bounds.width - 4), height: max(0, bounds.height * 0.48))
        reflection.cornerRadius = max(0, radius - 2)
        rim.frame = bounds
        rim.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 2.5, dy: 2.5), cornerRadius: max(1, radius - 2.5)).cgPath
        innerRim.frame = bounds
        innerRim.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 5), cornerRadius: max(1, radius - 5)).cgPath
    }
}

private final class WeatherSceneView: UIView {
    var condition: String = "облачно" {
        didSet { setNeedsDisplay(); animateScene() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        layer.shadowColor = UIColor(red: 0.20, green: 0.76, blue: 1, alpha: 1).cgColor
        layer.shadowOpacity = 0.58
        layer.shadowRadius = 16
        layer.shadowOffset = .zero
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let text = condition.lowercased()
        let clear = text.contains("ясно")
        let partly = text.contains("малооблач")
        let rain = text.contains("дожд") || text.contains("лив") || text.contains("морос")
        let thunder = text.contains("гроза")
        let snow = text.contains("снег")
        let fog = text.contains("туман")
        let space = CGColorSpaceCreateDeviceRGB()

        func radial(_ center: CGPoint, _ radius: CGFloat, _ inner: UIColor, _ outer: UIColor) {
            let colors = [inner.cgColor, outer.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                    endCenter: center, endRadius: radius, options: [.drawsAfterEndLocation])
            }
        }

        let sun = CGPoint(x: rect.width * 0.68, y: rect.height * 0.33)
        if clear || partly {
            let radius = rect.width * 0.18
            radial(sun, radius * 2.4, UIColor(red: 1, green: 0.78, blue: 0.34, alpha: 0.30),
                   UIColor(red: 1, green: 0.72, blue: 0.25, alpha: 0))
            context.saveGState()
            context.setShadow(offset: .zero, blur: 14, color: UIColor(red: 1, green: 0.67, blue: 0.20, alpha: 0.9).cgColor)
            let circle = UIBezierPath(ovalIn: CGRect(x: sun.x - radius, y: sun.y - radius,
                                                      width: radius * 2, height: radius * 2))
            let colors = [UIColor(red: 1, green: 0.98, blue: 0.74, alpha: 1).cgColor,
                          UIColor(red: 1, green: 0.70, blue: 0.20, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                context.addPath(circle.cgPath)
                context.clip()
                context.drawLinearGradient(gradient, start: CGPoint(x: sun.x, y: sun.y - radius),
                    end: CGPoint(x: sun.x, y: sun.y + radius), options: [])
            }
            context.restoreGState()
            for index in 0..<8 {
                let angle = CGFloat(index) * .pi / 4
                let inner = radius * 1.32
                let outer = radius * 1.68
                let ray = UIBezierPath()
                ray.move(to: CGPoint(x: sun.x + cos(angle) * inner, y: sun.y + sin(angle) * inner))
                ray.addLine(to: CGPoint(x: sun.x + cos(angle) * outer, y: sun.y + sin(angle) * outer))
                UIColor(red: 1, green: 0.84, blue: 0.48, alpha: 0.72).setStroke()
                ray.lineWidth = 2
                ray.lineCapStyle = .round
                ray.stroke()
            }
        }

        if !clear {
            let box = CGRect(x: rect.width * 0.04, y: rect.height * 0.40,
                             width: rect.width * 0.88, height: rect.height * 0.37)
            let cloud = UIBezierPath()
            cloud.move(to: CGPoint(x: box.minX + box.width * 0.12, y: box.minY + box.height * 0.98))
            cloud.addCurve(to: CGPoint(x: box.minX + box.width * 0.20, y: box.minY + box.height * 0.48),
                controlPoint1: CGPoint(x: box.minX - 1, y: box.minY + box.height * 0.80),
                controlPoint2: CGPoint(x: box.minX + box.width * 0.02, y: box.minY + box.height * 0.50))
            cloud.addCurve(to: CGPoint(x: box.minX + box.width * 0.43, y: box.minY + box.height * 0.28),
                controlPoint1: CGPoint(x: box.minX + box.width * 0.20, y: box.minY + box.height * 0.02),
                controlPoint2: CGPoint(x: box.minX + box.width * 0.34, y: box.minY - box.height * 0.05))
            cloud.addCurve(to: CGPoint(x: box.minX + box.width * 0.68, y: box.minY + box.height * 0.39),
                controlPoint1: CGPoint(x: box.minX + box.width * 0.53, y: box.minY + box.height * 0.01),
                controlPoint2: CGPoint(x: box.minX + box.width * 0.66, y: box.minY + box.height * 0.10))
            cloud.addCurve(to: CGPoint(x: box.minX + box.width * 0.91, y: box.minY + box.height * 0.66),
                controlPoint1: CGPoint(x: box.minX + box.width * 0.85, y: box.minY + box.height * 0.39),
                controlPoint2: CGPoint(x: box.maxX + box.width * 0.04, y: box.minY + box.height * 0.47))
            cloud.addCurve(to: CGPoint(x: box.minX + box.width * 0.82, y: box.maxY),
                controlPoint1: CGPoint(x: box.maxX + box.width * 0.02, y: box.maxY - box.height * 0.02),
                controlPoint2: CGPoint(x: box.maxX - box.width * 0.02, y: box.maxY))
            cloud.close()

            context.saveGState()
            context.addPath(cloud.cgPath)
            context.setShadow(offset: CGSize(width: 0, height: 7), blur: 16,
                color: UIColor(red: 0.04, green: 0.46, blue: 0.95, alpha: 0.76).cgColor)
            context.setFillColor(UIColor(red: 0.12, green: 0.28, blue: 0.48, alpha: 1).cgColor)
            context.fillPath()
            context.restoreGState()

            context.saveGState()
            context.addPath(cloud.cgPath)
            context.clip()
            let cloudColors = [
                UIColor(red: 1, green: 1, blue: 1, alpha: 1).cgColor,
                UIColor(red: 0.76, green: 0.90, blue: 0.99, alpha: 1).cgColor,
                UIColor(red: 0.38, green: 0.62, blue: 0.82, alpha: 1).cgColor,
                UIColor(red: 0.10, green: 0.28, blue: 0.50, alpha: 1).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: space, colors: cloudColors, locations: [0, 0.28, 0.72, 1]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: box.midX, y: box.minY),
                    end: CGPoint(x: box.midX, y: box.maxY), options: [])
            }
            radial(CGPoint(x: box.minX + box.width * 0.34, y: box.minY + box.height * 0.30),
                   box.width * 0.32, UIColor(white: 1, alpha: 0.30), UIColor(white: 1, alpha: 0))
            context.restoreGState()

            let highlight = UIBezierPath()
            highlight.move(to: CGPoint(x: box.minX + box.width * 0.18, y: box.minY + box.height * 0.53))
            highlight.addCurve(to: CGPoint(x: box.minX + box.width * 0.70, y: box.minY + box.height * 0.42),
                controlPoint1: CGPoint(x: box.minX + box.width * 0.20, y: box.minY + box.height * 0.14),
                controlPoint2: CGPoint(x: box.minX + box.width * 0.51, y: box.minY + box.height * 0.08))
            UIColor.white.withAlphaComponent(0.58).setStroke()
            highlight.lineWidth = 2
            highlight.lineCapStyle = .round
            highlight.stroke()

            let puff = UIBezierPath(ovalIn: CGRect(x: box.minX + box.width * 0.08,
                y: box.minY + box.height * 0.64, width: box.width * 0.40, height: box.height * 0.22))
            UIColor(red: 0.56, green: 0.77, blue: 0.93, alpha: 0.22).setFill()
            puff.fill()
        }

        if rain || thunder {
            for index in 0..<5 {
                let x = rect.width * (0.20 + CGFloat(index) * 0.14)
                let y = rect.height * (0.80 + CGFloat(index % 2) * 0.035)
                let drop = UIBezierPath()
                drop.move(to: CGPoint(x: x, y: y))
                drop.addCurve(to: CGPoint(x: x - 3.2, y: y + 10),
                    controlPoint1: CGPoint(x: x - 4, y: y + 3), controlPoint2: CGPoint(x: x - 4, y: y + 7))
                drop.addCurve(to: CGPoint(x: x + 3.2, y: y + 10),
                    controlPoint1: CGPoint(x: x + 4, y: y + 7), controlPoint2: CGPoint(x: x + 4, y: y + 3))
                drop.close()
                context.saveGState()
                context.addPath(drop.cgPath)
                context.setShadow(offset: .zero, blur: 5, color: UIColor(red: 0.18, green: 0.72, blue: 1, alpha: 0.85).cgColor)
                context.setFillColor(UIColor(red: 0.42, green: 0.86, blue: 1, alpha: 0.95).cgColor)
                context.fillPath()
                context.restoreGState()
            }
        }
        if thunder {
            let bolt = UIBezierPath()
            bolt.move(to: CGPoint(x: rect.width * 0.63, y: rect.height * 0.73))
            bolt.addLine(to: CGPoint(x: rect.width * 0.52, y: rect.height * 0.88))
            bolt.addLine(to: CGPoint(x: rect.width * 0.61, y: rect.height * 0.87))
            bolt.addLine(to: CGPoint(x: rect.width * 0.55, y: rect.height * 0.99))
            bolt.addLine(to: CGPoint(x: rect.width * 0.76, y: rect.height * 0.82))
            bolt.addLine(to: CGPoint(x: rect.width * 0.66, y: rect.height * 0.83))
            bolt.close()
            UIColor(red: 1, green: 0.88, blue: 0.34, alpha: 1).setFill()
            bolt.fill()
        }
        if snow {
            for index in 0..<5 {
                let center = CGPoint(x: rect.width * (0.18 + CGFloat(index) * 0.15),
                                     y: rect.height * (0.83 + CGFloat(index % 2) * 0.04))
                for arm in 0..<3 {
                    let angle = CGFloat(arm) * .pi / 3
                    let line = UIBezierPath()
                    line.move(to: CGPoint(x: center.x - cos(angle) * 4, y: center.y - sin(angle) * 4))
                    line.addLine(to: CGPoint(x: center.x + cos(angle) * 4, y: center.y + sin(angle) * 4))
                    UIColor.white.withAlphaComponent(0.95).setStroke()
                    line.lineWidth = 1.2
                    line.stroke()
                }
            }
        }
        if fog {
            for index in 0..<3 {
                let y = rect.height * (0.72 + CGFloat(index) * 0.075)
                let line = UIBezierPath()
                line.move(to: CGPoint(x: rect.width * 0.12, y: y))
                line.addCurve(to: CGPoint(x: rect.width * 0.92, y: y - 2),
                    controlPoint1: CGPoint(x: rect.width * 0.40, y: y - 9),
                    controlPoint2: CGPoint(x: rect.width * 0.62, y: y + 8))
                UIColor(red: 0.72, green: 0.91, blue: 1, alpha: 0.58).setStroke()
                line.lineWidth = 2
                line.lineCapStyle = .round
                line.stroke()
            }
        }
    }

    private func animateScene() {
        layer.removeAnimation(forKey: "myhome.weather.float")
        let float = CABasicAnimation(keyPath: "transform.translation.y")
        float.fromValue = -3
        float.toValue = 3
        float.duration = (condition.contains("дожд") || condition.contains("лив")) ? 1.8 : 3.2
        float.autoreverses = true
        float.repeatCount = .infinity
        layer.add(float, forKey: "myhome.weather.float")
        let glow = CABasicAnimation(keyPath: "shadowOpacity")
        glow.fromValue = 0.38
        glow.toValue = 0.78
        glow.duration = 2.6
        glow.autoreverses = true
        glow.repeatCount = .infinity
        layer.add(glow, forKey: "myhome.weather.glow")
    }
}

private final class TemperatureHistoryChart: UIView {
    var samples: [(Date, Double)] = [] {
        didSet { setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let bounds = rect.insetBy(dx: 10, dy: 8)
        let header = "ТЕМПЕРАТУРА · 24 ЧАСА"
        (header as NSString).draw(at: CGPoint(x: bounds.minX, y: bounds.minY),
            withAttributes: [.font: UIFont.systemFont(ofSize: 8, weight: .bold),
                             .foregroundColor: UIColor(red: 0.52, green: 0.76, blue: 1, alpha: 1)])
        let plot = CGRect(x: bounds.minX + 23, y: bounds.minY + 18,
                          width: max(1, bounds.width - 29), height: max(1, bounds.height - 34))
        let values = samples.map { $0.1 }
        let low = min(12, (values.min() ?? 16) - 2)
        let high = max(28, (values.max() ?? 24) + 2)
        func y(_ value: Double) -> CGFloat {
            plot.maxY - CGFloat((value - low) / max(1, high - low)) * plot.height
        }

        context.setStrokeColor(UIColor(red: 0.25, green: 0.48, blue: 0.70, alpha: 0.22).cgColor)
        context.setLineWidth(0.6)
        for fraction in [0.0, 0.5, 1.0] {
            let yy = plot.minY + CGFloat(fraction) * plot.height
            context.move(to: CGPoint(x: plot.minX, y: yy))
            context.addLine(to: CGPoint(x: plot.maxX, y: yy))
        }
        context.strokePath()

        let thresholdY = y(20)
        context.saveGState()
        context.setLineDash(phase: 0, lengths: [3, 3])
        context.setStrokeColor(UIColor(red: 1, green: 0.52, blue: 0.38, alpha: 0.48).cgColor)
        context.move(to: CGPoint(x: plot.minX, y: thresholdY))
        context.addLine(to: CGPoint(x: plot.maxX, y: thresholdY))
        context.strokePath()
        context.restoreGState()
        ("20°" as NSString).draw(at: CGPoint(x: bounds.minX, y: thresholdY - 5),
            withAttributes: [.font: UIFont.systemFont(ofSize: 7, weight: .medium),
                             .foregroundColor: UIColor(red: 1, green: 0.55, blue: 0.42, alpha: 0.9)])

        guard samples.count >= 1 else {
            ("Собираем почасовые показания…" as NSString).draw(at: CGPoint(x: plot.minX + 4, y: plot.midY - 5),
                withAttributes: [.font: UIFont.systemFont(ofSize: 8),
                                 .foregroundColor: UIColor(white: 0.62, alpha: 1)])
            return
        }
        let now = Date().timeIntervalSince1970
        let first = now - 24 * 3600
        func x(_ date: Date) -> CGFloat {
            plot.minX + CGFloat(max(0, min(1, (date.timeIntervalSince1970 - first) / (24 * 3600)))) * plot.width
        }
        if samples.count > 1 {
            let points = samples.map { CGPoint(x: x($0.0), y: y($0.1)) }
            let line = UIBezierPath()
            line.move(to: points[0])
            for index in 1..<points.count {
                let previous = points[index - 1]
                let current = points[index]
                let middle = CGPoint(x: (previous.x + current.x) * 0.5,
                                     y: (previous.y + current.y) * 0.5)
                line.addQuadCurve(to: middle, controlPoint: previous)
                if index == points.count - 1 {
                    line.addQuadCurve(to: current, controlPoint: current)
                }
            }

            let area = UIBezierPath(cgPath: line.cgPath)
            area.addLine(to: CGPoint(x: points.last!.x, y: plot.maxY))
            area.addLine(to: CGPoint(x: points.first!.x, y: plot.maxY))
            area.close()
            context.saveGState()
            context.addPath(area.cgPath)
            context.clip()
            let fillColors = [
                UIColor(red: 0.12, green: 0.76, blue: 1, alpha: 0.34).cgColor,
                UIColor(red: 0.04, green: 0.40, blue: 0.95, alpha: 0.13).cgColor,
                UIColor(red: 0.02, green: 0.18, blue: 0.55, alpha: 0).cgColor
            ] as CFArray
            if let fill = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: fillColors, locations: [0, 0.62, 1]) {
                context.drawLinearGradient(fill, start: CGPoint(x: 0, y: plot.minY),
                    end: CGPoint(x: 0, y: plot.maxY), options: [])
            }
            context.restoreGState()

            context.saveGState()
            context.addPath(line.cgPath)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(6)
            context.setStrokeColor(UIColor(red: 0.06, green: 0.70, blue: 1, alpha: 0.42).cgColor)
            context.setShadow(offset: .zero, blur: 10, color: UIColor(red: 0.04, green: 0.62, blue: 1, alpha: 0.95).cgColor)
            context.strokePath()
            context.restoreGState()

            line.lineCapStyle = .round
            line.lineJoinStyle = .round
            line.lineWidth = 2.4
            UIColor(red: 0.42, green: 0.91, blue: 1, alpha: 1).setStroke()
            line.stroke()
        }
        for sample in samples {
            let point = CGPoint(x: x(sample.0), y: y(sample.1))
            let color = sample.1 < 20
                ? UIColor(red: 0.20, green: 0.70, blue: 1, alpha: 1)
                : UIColor(red: 1, green: 0.34, blue: 0.30, alpha: 1)
            context.saveGState()
            context.setShadow(offset: .zero, blur: 6, color: color.cgColor)
            let halo = UIBezierPath(ovalIn: CGRect(x: point.x - 3.2, y: point.y - 3.2, width: 6.4, height: 6.4))
            color.withAlphaComponent(0.55).setFill()
            halo.fill()
            context.restoreGState()
            let dot = UIBezierPath(ovalIn: CGRect(x: point.x - 1.8, y: point.y - 1.8, width: 3.6, height: 3.6))
            UIColor.white.setFill()
            dot.fill()
        }
        ("24 ч назад" as NSString).draw(at: CGPoint(x: plot.minX, y: plot.maxY + 4),
            withAttributes: [.font: UIFont.systemFont(ofSize: 7),
                             .foregroundColor: UIColor(white: 0.55, alpha: 1)])
        ("Сейчас" as NSString).draw(at: CGPoint(x: plot.maxX - 27, y: plot.maxY + 4),
            withAttributes: [.font: UIFont.systemFont(ofSize: 7),
                             .foregroundColor: UIColor(white: 0.55, alpha: 1)])
    }
}


private final class NeonDeviceIconView: UIView {
    private let symbol: String
    private let rim = CAShapeLayer()

    init(symbol: String) {
        self.symbol = symbol
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        layer.shadowColor = UIColor(red: 0.08, green: 0.70, blue: 1, alpha: 1).cgColor
        layer.shadowOpacity = 0.72
        layer.shadowRadius = 12
        layer.shadowOffset = .zero
        rim.fillColor = UIColor.clear.cgColor
        rim.strokeColor = UIColor(red: 0.44, green: 0.90, blue: 1, alpha: 0.62).cgColor
        rim.lineWidth = 1
        layer.addSublayer(rim)
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        rim.frame = bounds
        rim.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5)).cgPath
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let circle = UIBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2))
        let colors = [
            UIColor(red: 0.08, green: 0.46, blue: 0.76, alpha: 0.72).cgColor,
            UIColor(red: 0.015, green: 0.10, blue: 0.25, alpha: 0.96).cgColor
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.saveGState()
            ctx.addPath(circle.cgPath)
            ctx.clip()
            ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.minX, y: rect.minY),
                                   end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
            ctx.restoreGState()
        }
        let p = UIBezierPath()
        p.lineWidth = 2.5
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        let cx = rect.midX
        let cy = rect.midY
        let blue = tintColor
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 7, color: UIColor(red: 0.08, green: 0.72, blue: 1, alpha: 0.95).cgColor)
        blue.setStroke()
        blue.setFill()

        switch symbol {
        case "💡":
            p.move(to: CGPoint(x: cx - 9, y: cy + 2))
            p.addCurve(to: CGPoint(x: cx - 5, y: cy - 11), controlPoint1: CGPoint(x: cx - 16, y: cy - 9), controlPoint2: CGPoint(x: cx - 13, y: cy - 17))
            p.addCurve(to: CGPoint(x: cx + 5, y: cy - 11), controlPoint1: CGPoint(x: cx - 1, y: cy - 19), controlPoint2: CGPoint(x: cx + 7, y: cy - 19))
            p.addCurve(to: CGPoint(x: cx + 9, y: cy + 2), controlPoint1: CGPoint(x: cx + 13, y: cy - 8), controlPoint2: CGPoint(x: cx + 15, y: cy - 2))
            p.addLine(to: CGPoint(x: cx + 5, y: cy + 8)); p.addLine(to: CGPoint(x: cx - 5, y: cy + 8)); p.close()
            p.move(to: CGPoint(x: cx - 5, y: cy + 12)); p.addLine(to: CGPoint(x: cx + 5, y: cy + 12))
            p.move(to: CGPoint(x: cx - 3, y: cy + 16)); p.addLine(to: CGPoint(x: cx + 3, y: cy + 16))
        case "🔌":
            p.append(UIBezierPath(roundedRect: CGRect(x: cx - 10, y: cy - 5, width: 20, height: 17), cornerRadius: 6))
            p.move(to: CGPoint(x: cx - 5, y: cy - 5)); p.addLine(to: CGPoint(x: cx - 5, y: cy - 13))
            p.move(to: CGPoint(x: cx + 5, y: cy - 5)); p.addLine(to: CGPoint(x: cx + 5, y: cy - 13))
            p.move(to: CGPoint(x: cx, y: cy + 12)); p.addCurve(to: CGPoint(x: cx + 7, y: cy + 18), controlPoint1: CGPoint(x: cx, y: cy + 18), controlPoint2: CGPoint(x: cx + 7, y: cy + 18))
        case "❄️":
            for index in 0..<3 {
                let angle = Double(index) * Double.pi / 3
                let dx = CGFloat(cos(angle)) * 13
                let dy = CGFloat(sin(angle)) * 13
                p.move(to: CGPoint(x: cx - dx, y: cy - dy)); p.addLine(to: CGPoint(x: cx + dx, y: cy + dy))
            }
            p.append(UIBezierPath(ovalIn: CGRect(x: cx - 3, y: cy - 3, width: 6, height: 6)))
        case "🪟":
            p.append(UIBezierPath(roundedRect: CGRect(x: cx - 13, y: cy - 14, width: 26, height: 29), cornerRadius: 3))
            p.move(to: CGPoint(x: cx, y: cy - 13)); p.addLine(to: CGPoint(x: cx, y: cy + 14))
            p.move(to: CGPoint(x: cx - 9, y: cy - 5)); p.addLine(to: CGPoint(x: cx - 3, y: cy + 8))
            p.move(to: CGPoint(x: cx + 9, y: cy - 5)); p.addLine(to: CGPoint(x: cx + 3, y: cy + 8))
        case "📷":
            p.append(UIBezierPath(roundedRect: CGRect(x: cx - 14, y: cy - 9, width: 28, height: 20), cornerRadius: 5))
            p.append(UIBezierPath(ovalIn: CGRect(x: cx - 6, y: cy - 5, width: 12, height: 12)))
            p.move(to: CGPoint(x: cx - 7, y: cy - 9)); p.addLine(to: CGPoint(x: cx - 3, y: cy - 14)); p.addLine(to: CGPoint(x: cx + 5, y: cy - 14)); p.addLine(to: CGPoint(x: cx + 8, y: cy - 9))
        case "✦":
            p.move(to: CGPoint(x: cx, y: cy - 16))
            p.addCurve(to: CGPoint(x: cx + 3, y: cy - 3), controlPoint1: CGPoint(x: cx + 1, y: cy - 7), controlPoint2: CGPoint(x: cx + 1, y: cy - 5))
            p.addLine(to: CGPoint(x: cx + 16, y: cy))
            p.addLine(to: CGPoint(x: cx + 3, y: cy + 3))
            p.addCurve(to: CGPoint(x: cx, y: cy + 16), controlPoint1: CGPoint(x: cx + 1, y: cy + 5), controlPoint2: CGPoint(x: cx + 1, y: cy + 7))
            p.addLine(to: CGPoint(x: cx - 3, y: cy + 3))
            p.addLine(to: CGPoint(x: cx - 16, y: cy))
            p.addLine(to: CGPoint(x: cx - 3, y: cy - 3))
            p.close()
        case "💧":
            p.move(to: CGPoint(x: cx, y: cy - 16))
            p.addCurve(to: CGPoint(x: cx - 11, y: cy + 3), controlPoint1: CGPoint(x: cx - 8, y: cy - 6), controlPoint2: CGPoint(x: cx - 13, y: cy - 1))
            p.addCurve(to: CGPoint(x: cx + 11, y: cy + 3), controlPoint1: CGPoint(x: cx - 11, y: cy + 17), controlPoint2: CGPoint(x: cx + 11, y: cy + 17))
            p.addCurve(to: CGPoint(x: cx, y: cy - 16), controlPoint1: CGPoint(x: cx + 13, y: cy - 1), controlPoint2: CGPoint(x: cx + 8, y: cy - 8))
        case "◈":
            p.move(to: CGPoint(x: cx, y: cy - 16)); p.addLine(to: CGPoint(x: cx + 13, y: cy - 9))
            p.addLine(to: CGPoint(x: cx + 11, y: cy + 6)); p.addLine(to: CGPoint(x: cx, y: cy + 16))
            p.addLine(to: CGPoint(x: cx - 11, y: cy + 6)); p.addLine(to: CGPoint(x: cx - 13, y: cy - 9)); p.close()
            p.move(to: CGPoint(x: cx - 5, y: cy)); p.addLine(to: CGPoint(x: cx - 1, y: cy + 4)); p.addLine(to: CGPoint(x: cx + 6, y: cy - 5))
        default:
            p.move(to: CGPoint(x: cx, y: cy - 15)); p.addLine(to: CGPoint(x: cx + 14, y: cy - 2))
            p.addLine(to: CGPoint(x: cx + 11, y: cy + 14)); p.addLine(to: CGPoint(x: cx - 11, y: cy + 14))
            p.addLine(to: CGPoint(x: cx - 14, y: cy - 2)); p.close()
            p.move(to: CGPoint(x: cx - 5, y: cy + 14)); p.addLine(to: CGPoint(x: cx - 5, y: cy + 2))
            p.addLine(to: CGPoint(x: cx + 5, y: cy + 2)); p.addLine(to: CGPoint(x: cx + 5, y: cy + 14))
        }
        p.stroke()
        ctx.restoreGState()
        let shine = UIBezierPath()
        shine.move(to: CGPoint(x: rect.minX + 12, y: rect.minY + 9))
        shine.addCurve(to: CGPoint(x: rect.maxX - 10, y: rect.minY + 7),
                       controlPoint1: CGPoint(x: rect.midX - 6, y: rect.minY + 2),
                       controlPoint2: CGPoint(x: rect.midX + 8, y: rect.minY + 2))
        UIColor(white: 1, alpha: 0.30).setStroke()
        shine.lineWidth = 1.2
        shine.stroke()
    }
}
