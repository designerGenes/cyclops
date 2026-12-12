import SwiftUI
import AVFoundation

/// AVPlayer-based low-latency HLS playback (MediaMTX `:8888`).
/// Reliable today; WHEP/WebRTC (sub-second) remains the follow-up path.
final class PlayerContainerView: UIView {
    var playerLayer: AVPlayerLayer?

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer?.frame = bounds
    }
}

struct HlsPlayer: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .black
        let item = AVPlayerItem(url: url)
        // Low-latency live HLS: only allow ~1s of client buffering (the host
        // already serves 1s segments) and preserve live-position semantics.
        item.preferredForwardBufferDuration = 1.0
        item.automaticallyPreservesTimeOffsetFromLive = true
        let player = AVPlayer(playerItem: item)
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        view.layer.addSublayer(layer)
        view.playerLayer = layer
        context.coordinator.player = player
        player.play()
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {}

    final class Coordinator {
        var player: AVPlayer?
    }
}