import UIKit
import AVFoundation

final class IvideonHLSPlayerViewController: UIViewController {
    private let compactMode: Bool
    private let statusLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var statusObserver: NSKeyValueObservation?
    var audioEnabled: Bool {
        didSet { player?.isMuted = !audioEnabled }
    }

    init(compactMode: Bool = false, audioEnabled: Bool = true) {
        self.compactMode = compactMode
        self.audioEnabled = audioEnabled
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        compactMode = false
        audioEnabled = true
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let audioSession = AVAudioSession.sharedInstance()
        try? audioSession.setCategory(.playback, mode: .moviePlayback)
        try? audioSession.setActive(true)

        if !compactMode {
            closeButton.setTitle("ЗАКРЫТЬ", for: .normal)
            closeButton.setTitleColor(.white, for: .normal)
            closeButton.titleLabel?.font = .boldSystemFont(ofSize: 16)
            closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
            closeButton.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(closeButton)
            NSLayoutConstraint.activate([
                closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
                closeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16)
            ])
        }

        statusLabel.text = "Подключаем камеру Ivideon…"
        statusLabel.textColor = .white
        statusLabel.font = .systemFont(ofSize: compactMode ? 10 : 14, weight: .medium)
        statusLabel.textAlignment = compactMode ? .left : .center
        statusLabel.numberOfLines = 0
        statusLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        statusLabel.layer.cornerRadius = 5
        statusLabel.clipsToBounds = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: compactMode ? 7 : 20),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),
            statusLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
        if compactMode { statusLabel.isHidden = true }

        IvideonAPI.shared.hlsStreamURL { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let url):
                    self.startPlayback(url: url)
                case .failure(let error):
                    self.statusLabel.isHidden = false
                    self.statusLabel.text = "Ошибка Ivideon: \(error.localizedDescription)"
                }
            }
        }
    }

    private func startPlayback(url: URL) {
        // Check the returned address before handing it to AVPlayer. Ivideon may
        // return an API/error document instead of an HLS playlist.
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.apple.mpegurl, application/x-mpegURL, */*", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, networkError in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let networkError = networkError {
                    self.showPlaybackError("HLS: ошибка загрузки плейлиста · \(networkError.localizedDescription)")
                    return
                }
                guard let data = data, let http = response as? HTTPURLResponse else {
                    self.showPlaybackError("HLS: Ivideon вернул пустой ответ")
                    return
                }
                let prefix = String(data: data.prefix(512), encoding: .utf8) ?? ""
                guard (200..<300).contains(http.statusCode),
                      prefix.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U") else {
                    let mime = (http.allHeaderFields["Content-Type"] as? String) ?? "не указан"
                    let sample = prefix.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\r", with: " ")
                    self.showPlaybackError("HLS: плейлист не распознан · HTTP \(http.statusCode) · \(mime) · \(String(sample.prefix(140)))")
                    return
                }
                self.createPlayer(url: url)
            }
        }.resume()
    }

    private func createPlayer(url: URL) {
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = !audioEnabled
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        layer.frame = view.bounds
        view.layer.insertSublayer(layer, at: 0)
        playerLayer = layer
        self.player = player

        statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch item.status {
                case .readyToPlay:
                    if !self.compactMode {
                        self.statusLabel.isHidden = false
                        self.statusLabel.text = "Ivideon · HLS + AVPlayer"
                    }
                    player.play()
                case .failed:
                    let failure = item.error as NSError?
                    let logEvent = item.errorLog()?.events.last
                    var detail = "Ошибка AVPlayer: \(failure?.localizedDescription ?? "неизвестно")"
                    if let failure = failure { detail += " [\(failure.domain):\(failure.code)]" }
                    if let event = logEvent, event.errorStatusCode > 0 {
                        detail += " · HTTP \(event.errorStatusCode)"
                    }
                    self.showPlaybackError(detail)
                default:
                    break
                }
            }
        }
        player.play()
    }

    private func showPlaybackError(_ message: String) {
        statusLabel.isHidden = false
        statusLabel.text = message
        statusLabel.numberOfLines = 0
        statusLabel.sizeToFit()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer?.frame = view.bounds
    }

    private func stopPlayback() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        statusObserver = nil
    }

    @objc private func close() {
        stopPlayback()
        dismiss(animated: true)
    }

    deinit { stopPlayback() }
}
