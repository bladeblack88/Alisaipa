import UIKit
import AVFoundation

final class IvideonHLSViewController: UIViewController {
    private let statusLabel = UILabel()
    private let diagnosticsLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var statusObserver: NSKeyValueObservation?
    private var timeObserver: Any?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let audioSession = AVAudioSession.sharedInstance()
        try? audioSession.setCategory(.playback, mode: .moviePlayback)
        try? audioSession.setActive(true)

        closeButton.setTitle("ЗАКРЫТЬ", for: .normal)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.titleLabel?.font = .boldSystemFont(ofSize: 16)
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeButton)

        statusLabel.text = "Запрашиваем HLS-поток Ivideon…"
        statusLabel.textColor = .white
        statusLabel.font = .systemFont(ofSize: 14, weight: .medium)
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        diagnosticsLabel.text = "HLS · AVPlayer\nОжидание статистики…"
        diagnosticsLabel.textColor = .white
        diagnosticsLabel.font = UIFont(name: "Menlo", size: 11) ?? UIFont.systemFont(ofSize: 11)
        diagnosticsLabel.numberOfLines = 0
        diagnosticsLabel.backgroundColor = UIColor.black.withAlphaComponent(0.68)
        diagnosticsLabel.layer.cornerRadius = 6
        diagnosticsLabel.clipsToBounds = true
        diagnosticsLabel.isHidden = true
        diagnosticsLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(diagnosticsLabel)

        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            closeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            statusLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            diagnosticsLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            diagnosticsLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10)
        ])

        IvideonAPI.shared.liveStreamURL(videoCodec: "h264", audioEnabled: true, format: "hls") { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let url):
                    self.startPlayback(url: url)
                case .failure(let error):
                    self.statusLabel.text = "Ошибка получения HLS: \(error.localizedDescription)"
                }
            }
        }
    }

    private func startPlayback(url: URL) {
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        layer.frame = view.bounds
        view.layer.insertSublayer(layer, at: 0)
        playerLayer = layer
        self.player = player
        diagnosticsLabel.isHidden = false
        statusLabel.text = "HLS · AVPlayer · запуск потока…"

        statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                switch item.status {
                case .readyToPlay:
                    self?.statusLabel.text = "HLS + AVPlayer · видео и звук · наблюдай 1–2 минуты"
                    player.play()
                case .failed:
                    self?.statusLabel.text = "Ошибка AVPlayer: \(item.error?.localizedDescription ?? "неизвестно")"
                default:
                    break
                }
            }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 1),
            queue: DispatchQueue.main
        ) { [weak self, weak item] time in
            guard let self = self, let item = item else { return }
            self.updateDiagnostics(item: item, time: time)
        }
        player.play()
    }

    private func updateDiagnostics(item: AVPlayerItem, time: CMTime) {
        let seconds = time.seconds.isFinite ? time.seconds : 0
        let bufferedUntil = item.loadedTimeRanges
            .compactMap { $0.timeRangeValue as CMTimeRange? }
            .map { CMTimeGetSeconds(CMTimeRangeGetEnd($0)) }
            .filter { $0.isFinite }
            .max() ?? seconds
        let bufferAhead = max(0, bufferedUntil - seconds)

        let events = item.accessLog()?.events ?? []
        let dropped = events.reduce(0) { $0 + max(0, $1.numberOfDroppedVideoFrames) }
        let stalls = events.reduce(0) { $0 + max(0, $1.numberOfStalls) }
        let bitrate = events.last?.observedBitrate ?? 0

        diagnosticsLabel.text = String(
            format: "HLS · AVPlayer\nВремя: %.0f сек\nБуфер: %.1f сек\nПропущено кадров: %ld\nОстановки: %ld\nБитрейт: %.0f кбит/с",
            seconds,
            bufferAhead,
            dropped,
            stalls,
            bitrate / 1000
        )
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer?.frame = view.bounds
    }

    private func stopPlayback() {
        if let observer = timeObserver, let player = player {
            player.removeTimeObserver(observer)
        }
        timeObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        statusObserver = nil
    }

    @objc private func close() {
        stopPlayback()
        dismiss(animated: true)
    }

    deinit {
        stopPlayback()
    }
}
