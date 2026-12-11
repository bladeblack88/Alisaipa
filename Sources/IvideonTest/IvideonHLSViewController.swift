import UIKit
import AVFoundation

final class IvideonHLSViewController: UIViewController {
    private let statusLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var statusObserver: NSKeyValueObservation?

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

        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            closeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            statusLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24)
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
        player.play()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer?.frame = view.bounds
    }

    @objc private func close() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        statusObserver = nil
        dismiss(animated: true)
    }

    deinit {
        player?.pause()
    }
}
