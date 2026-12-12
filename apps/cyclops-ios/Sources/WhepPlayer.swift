import SwiftUI
import WebRTC

/// A WHEP playback surface. POSTs a (complete) WebRTC offer to MediaMTX's
/// `/…/whep` endpoint and renders the returned video with `RTCMTLVideoView`.
final class WhepController: NSObject, ObservableObject, RTCPeerConnectionDelegate {
    @Published var status: String = "connecting"
    let renderer: RTCMTLVideoView
    private var pc: RTCPeerConnection?
    private var didAttach = false

    init(whepURL: URL) {
        self.whepURL = whepURL
        self.renderer = RTCMTLVideoView(frame: .zero)
        self.renderer.videoContentMode = .scaleAspectFit
        super.init()
    }

    let whepURL: URL

    private func setStatus(_ s: String) {
        DispatchQueue.main.async { [weak self] in self?.status = s }
    }

    func start() {
        setStatus("connecting")
        let config = RTCConfiguration()
        config.iceServers = []      // LAN/tailnet host candidates; no TURN
        let factory = WhepController.sharedFactory
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil,
                                              optionalConstraints: nil)
        guard let pc = factory.peerConnection(with: config,
                                              constraints: constraints,
                                              delegate: self) else {
            setStatus("failed: no peer connection")
            return
        }
        self.pc = pc

        let transceiverInit = RTCRtpTransceiverInit()
        transceiverInit.direction = .recvOnly
        pc.addTransceiver(of: .video, init: transceiverInit)

        let offerConstraints = RTCMediaConstraints(mandatoryConstraints: nil,
                                                   optionalConstraints: nil)
        pc.offer(for: offerConstraints) { [weak self] sdp, error in
            guard let self else { return }
            if let error {
                self.setStatus("failed: offer \(error.localizedDescription)")
                return
            }
            guard let sdp else { self.setStatus("failed: empty offer"); return }
            self.pc?.setLocalDescription(sdp) { _ in
                self.setStatus("negotiating (ICE)")
                // sendOffer() fires when ICE gathering completes
            }
        }
    }

    private func sendOffer() {
        guard let pc, let offer = pc.localDescription else {
            setStatus("failed: no local offer")
            return
        }
        var request = URLRequest(url: whepURL)
        request.httpMethod = "POST"
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.httpBody = offer.sdp.data(using: .utf8)
        URLSession.shared.dataTask(with: request) { [weak self] data, resp, error in
            guard let self else { return }
            if let error {
                self.setStatus("failed: \(error.localizedDescription)")
                return
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 || code == 201, let data,
                  let answer = String(data: data, encoding: .utf8),
                  !answer.isEmpty else {
                self.setStatus("failed: WHEP http \(code)")
                return
            }
            let desc = RTCSessionDescription(type: .answer, sdp: answer)
            self.pc?.setRemoteDescription(desc) { [weak self] _ in
                guard let self else { return }
                self.setStatus("negotiating (ICE)")
                self.attachRemoteTracks()
            }
        }.resume()
    }

    private func attach(_ track: RTCVideoTrack) {
        track.add(renderer)
        didAttach = true
        setStatus("playing")
    }

    /// Robust attach: pull the video track straight off the peer connection's
    /// receivers/transceivers once ICE+DTLS are up. Polls briefly because the
    /// receiver's track SSRC isn't known at the exact instant ICE connects.
    private func attachRemoteTracks(tries: Int = 0) {
        guard let pc, !didAttach else { return }
        for receiver in pc.receivers {
            if let track = receiver.track as? RTCVideoTrack { attach(track); return }
        }
        for transceiver in pc.transceivers {
            if let track = transceiver.receiver.track as? RTCVideoTrack { attach(track); return }
        }
        if tries < 8 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.attachRemoteTracks(tries: tries + 1)
            }
        } else {
            setStatus("no-track (receivers=\(pc.receivers.count))")
        }
    }

    // MARK: - RTCPeerConnectionDelegate

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didChange stateChanged: RTCSignalingState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didAdd stream: RTCMediaStream) {
        if let track = stream.videoTracks.first { attach(track) }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didRemove stream: RTCMediaStream) {}

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didChange newState: RTCIceConnectionState) {
        let label: String
        switch newState {
        case .new: label = "new"
        case .checking: label = "checking"
        case .connected: label = "connected"
        case .completed: label = "completed"
        case .failed: label = "ice-failed"
        case .disconnected: label = "disconnected"
        case .closed: label = "closed"
        @unknown default: label = "ice-\(newState.rawValue)"
        }
        if newState != .checking { setStatus(label) }
        if newState == .connected || newState == .completed {
            attachRemoteTracks()
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didChange newState: RTCIceGatheringState) {
        if newState == .complete { sendOffer() }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didGenerate candidate: RTCIceCandidate) {}

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didRemove candidates: [RTCIceCandidate]) {}

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didOpen dataChannel: RTCDataChannel) {}

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didAdd rtpReceiver: RTCRtpReceiver,
                        streams mediaStreams: [RTCMediaStream]) {
        if let track = rtpReceiver.track as? RTCVideoTrack { attach(track) }
    }

    static let sharedFactory: RTCPeerConnectionFactory = {
        RTCPeerConnectionFactory()
    }()
}

private struct RendererView: UIViewRepresentable {
    let renderer: RTCMTLVideoView

    func makeUIView(context: Context) -> RTCMTLVideoView {
        renderer.backgroundColor = .black
        renderer.translatesAutoresizingMaskIntoConstraints = false
        return renderer
    }

    func updateUIView(_ uiView: RTCMTLVideoView, context: Context) {}
}

struct WhepPlayer: View {
    @StateObject private var controller: WhepController

    init(whepURL: URL) {
        _controller = StateObject(wrappedValue: WhepController(whepURL: whepURL))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RendererView(renderer: controller.renderer)
                .background(.black)
            Text(controller.status)
                .font(.caption2).monospaced()
                .foregroundStyle(.white)
                .padding(4)
                .background(.black.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .onAppear { controller.start() }
    }
}