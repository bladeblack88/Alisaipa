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
    var onVideoSize: ((CGSize) -> Void)?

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
        // Pass the HLS URL directly to AVPlayer. The previous manual preflight
        // GET could consume a one-time/short-lived live playlist URL.
        createPlayer(url: url)
    }

    private func createPlayer(url: URL) {
        let item = AVPlayerItem(url: url)
        // Низкий профиль HLS уменьшает нагрузку на сеть и декодер старого iPad.
        item.preferredPeakBitRate = 40_000
        item.preferredMaximumResolution = CGSize(width: 80, height: 60)
        item.preferredForwardBufferDuration = 0.25
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = false
        player.isMuted = !audioEnabled
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        layer.masksToBounds = true
        layer.frame = view.bounds
        view.layer.insertSublayer(layer, at: 0)
        playerLayer = layer
        self.player = player

        statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch item.status {
                case .readyToPlay:
                    // Подгоняем размер самого окна под реальные пропорции кадра.
                    // Так весь кадр помещается без чёрных полос и без обрезки.
                    if let track = item.asset.tracks(withMediaType: .video).first {
                        let transformed = track.naturalSize.applying(track.preferredTransform)
                        let size = CGSize(width: abs(transformed.width), height: abs(transformed.height))
                        if size.width > 0, size.height > 0 {
                            self.onVideoSize?(size)
                        }
                    }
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
