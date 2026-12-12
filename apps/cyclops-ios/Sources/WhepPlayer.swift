import SwiftUI
import WebRTC

/// Counts every frame WebRTC delivers, then forwards them to the Metal view.
final class CountingRenderer: NSObject, RTCVideoRenderer {
    private var lock = NSLock()
    private var privateCount = 0
    var frameCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return privateCount
    }
    let metalView = RTCMTLVideoView(frame: CGRect(x: 0, y: 0, width: 640, height: 360))

    override init() {
        super.init()
        metalView.backgroundColor = .black
    }

    func renderFrame(_ frame: RTCVideoFrame?) {
        lock.lock()
        privateCount += 1
        lock.unlock()
        metalView.renderFrame(frame)
    }

    func setSize(_ size: CGSize) {
        metalView.setSize(size)
    }
}

/// Hosts the Metal view and keeps it exactly the size of its own bounds.
final class RendererContainerView: UIView {
    let metalView: RTCMTLVideoView

    init(metalView: RTCMTLVideoView) {
        self.metalView = metalView
        super.init(frame: .zero)
        backgroundColor = .black
        addSubview(metalView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        metalView.frame = bounds
    }
}

/// A WHEP playback surface. POSTs a WebRTC offer to MediaMTX's `/…/whep` and
/// renders the returned H.264 via WebRTC.
final class WhepController: NSObject, ObservableObject, RTCPeerConnectionDelegate {
    @Published var status: String = "connecting"
    @Published var diag: String = ""
    let whepURL: URL
    let renderer = CountingRenderer()
    private var pc: RTCPeerConnection?
    private var attachedTrackIds = Set<String>()   // main-thread only
    private var started = false
    private var delegateReceiverEvents = 0
    private var delegateStreamTracks: [RTCVideoTrack] = []   // main-thread only

    init(whepURL: URL) {
        self.whepURL = whepURL
        super.init()
    }

    private func setStatus(_ s: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if s == "playing" || !self.attachedTrackIds.isEmpty && s != "playing" {
                // keep ICE labels from stomping "playing"
                if !self.attachedTrackIds.isEmpty, s != "playing" { return }
            }
            self.status = s
        }
    }

    func start() {
        guard !started else { return }
        started = true
        setStatus("connecting")
        let config = RTCConfiguration()
        config.iceServers = []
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
        startDiagnostics()

        let transceiverInit = RTCRtpTransceiverInit()
        // sendrecv (not recvonly) — MediaMTX's documented H264-compat direction;
        // it always answers sendonly for WHEP playback anyway.
        transceiverInit.direction = .sendRecv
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
            self.pc?.setLocalDescription(sdp) { _ in }
        }
    }

    private func sendOffer() {
        guard let pc, let offer = pc.localDescription else {
            setStatus("failed: no local offer")
            return
        }
        postOffer(offer.sdp, attempt: 1)
    }

    private func postOffer(_ sdp: String, attempt: Int) {
        var request = URLRequest(url: whepURL)
        request.httpMethod = "POST"
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.httpBody = sdp.data(using: .utf8)
        URLSession.shared.dataTask(with: request) { [weak self] data, resp, error in
            guard let self else { return }
            if let error {
                self.setStatus("failed: \(error.localizedDescription)")
                return
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 400 && attempt < 3 {
                self.setStatus("WHEP 400, retrying (\(attempt))")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    self?.postOffer(sdp, attempt: attempt + 1)
                }
                return
            }
            guard (code == 200 || code == 201), let data,
                  let answer = String(data: data, encoding: .utf8),
                  !answer.isEmpty else {
                self.setStatus("failed: WHEP http \(code)")
                return
            }
            let desc = RTCSessionDescription(type: .answer, sdp: answer)
            self.pc?.setRemoteDescription(desc) { [weak self] _ in
                self?.attachTracks()
            }
        }.resume()
    }

    /// Register this exact track instance with the renderer (idempotent).
    private func registerTrack(_ track: RTCVideoTrack) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.registerTrack(track) }
            return
        }
        guard !attachedTrackIds.contains(track.trackId) else { return }
        // Official pattern (AppRTC): register the MTK view itself, not a wrapper.
        track.add(renderer.metalView)
        track.add(renderer)   // counting listener
        attachedTrackIds.insert(track.trackId)
        setStatus("playing")    }

    /// Attach every video track currently visible on the peer connection,
    /// deduped by trackId. Runs on the main thread; called from multiple paths
    /// (setRemote, delegate events, periodic diagnostics) so a late-appearing
    /// track is always caught.
    private func attachTracks() {
        guard let pc else { return }
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.attachTracks() }
            return
        }
        for receiver in pc.receivers {
            guard let track = receiver.track as? RTCVideoTrack else { continue }
            guard !attachedTrackIds.contains(track.trackId) else { continue }
            track.add(renderer)
            attachedTrackIds.insert(track.trackId)
            setStatus("playing")
        }
        for transceiver in pc.transceivers {
            guard let track = transceiver.receiver.track as? RTCVideoTrack else { continue }
            guard !attachedTrackIds.contains(track.trackId) else { continue }
            track.add(renderer.metalView)
            track.add(renderer)
            attachedTrackIds.insert(track.trackId)
            setStatus("playing")
        }
        for track in delegateStreamTracks {
            guard !attachedTrackIds.contains(track.trackId) else { continue }
            track.add(renderer.metalView)
            track.add(renderer)
            attachedTrackIds.insert(track.trackId)
            setStatus("playing")
        }
    }

    // MARK: - diagnostics

    func startDiagnostics() {
        scheduleDiag()
    }

    private func scheduleDiag() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self, let pc = self.pc else { return }
            pc.statistics { [weak self] report in
                var packets = 0
                var decoded = -1
                var rtpTrackId = "?"
                for (_, stat) in report.statistics {
                    if stat.type.contains("inbound-rtp") {
                        if let p = stat.values["packetsReceived"] as? NSNumber {
                            packets = p.intValue
                        }
                        if let d = stat.values["framesDecoded"] as? NSNumber {
                            decoded = d.intValue
                        }
                        if let t = stat.values["trackIdentifier"] as? String,
                           !t.isEmpty {
                            rtpTrackId = t
                        }
                    }
                }
                let receivers = self?.pc?.receivers.count ?? 0
                let kinds = self?.pc?.receivers
                    .compactMap { $0.track?.kind }.joined(separator: ",") ?? ""
                let frames = self?.renderer.frameCount ?? 0
                DispatchQueue.main.async {
                    guard let self else { return }
                    let ourIds = self.attachedTrackIds.joined(separator: ",")
                    self.diag = "pkts=\(packets) dec=\(decoded) frames=\(frames) attached=[\(ourIds)] rtpTrack=\(rtpTrackId) deleg=\(self.delegateReceiverEvents)"
                    self.attachTracks()
                    self.scheduleDiag()
                }
            }
        }
    }

    // MARK: - RTCPeerConnectionDelegate

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didChange stateChanged: RTCSignalingState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didAdd stream: RTCMediaStream) {
        // Cache delegate-provided stream tracks (plan-B path) — attach all of
        // them; one of these may be the live track the receivers don't expose.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegateStreamTracks.append(contentsOf: stream.videoTracks)
            for track in stream.videoTracks { self.registerTrack(track) }
        }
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
        if !attachedTrackIds.isEmpty, label != "playing" { return }   // don't stomp playing
        if newState != .checking { setStatus(label) }
        if newState == .connected || newState == .completed {
            attachTracks()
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
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegateReceiverEvents += 1
        }
        // Use the delegate-provided receiver instance (NOT a re-polled wrapper,
        // which the SDK documents as returning fresh instances per access).
        if let track = rtpReceiver.track as? RTCVideoTrack {
            DispatchQueue.main.async { [weak self] in self?.registerTrack(track) }
        }
        for stream in mediaStreams {
            for track in stream.videoTracks {
                let t = track
                DispatchQueue.main.async { [weak self] in self?.registerTrack(t) }
            }
        }
    }

    static let sharedFactory: RTCPeerConnectionFactory = {
        RTCPeerConnectionFactory()
    }()
}

private struct RendererView: UIViewRepresentable {
    let controller: WhepController

    func makeUIView(context: Context) -> RendererContainerView {
        RendererContainerView(metalView: controller.renderer.metalView)
    }

    func updateUIView(_ uiView: RendererContainerView, context: Context) {}
}

struct WhepPlayer: View {
    @StateObject private var controller: WhepController

    init(whepURL: URL) {
        _controller = StateObject(wrappedValue: WhepController(whepURL: whepURL))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RendererView(controller: controller)
                .background(.black)
            VStack(alignment: .leading, spacing: 2) {
                Text(controller.status)
                if !controller.diag.isEmpty {
                    Text(controller.diag)
                }
            }
            .font(.caption2).monospaced()
            .foregroundStyle(.white)
            .padding(4)
            .background(.black.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .onAppear { controller.start() }
    }
}