import SwiftUI

/// Mobile-first stream wall: one vertically stacked tile per camera, parity
/// with the web layout. Each tile plays via WHEP (sub-second); HLS is a later
/// fallback.
struct WallView: View {
    @State private var cameras: [CameraNode] = []
    @State private var serverURL = "http://192.168.1.18:8080"
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote).foregroundStyle(.red)
                    .padding(.horizontal)
            }
            List(cameras) { camera in
                TileView(camera: camera, serverBase: serverURL)
                    .listRowInsets(EdgeInsets())
            }
            .listStyle(.plain)
            .refreshable { await load() }
        }
        .navigationTitle("Cyclops")
        .task { await load() }
    }

    private func load() async {
        do {
            let client = APIClient(baseURL: URL(string: serverURL)!)
            cameras = try await client.cameras()
            errorMessage = nil
        } catch {
            errorMessage = "brain unreachable: \(error.localizedDescription)"
        }
    }
}

private struct TileView: View {
    let camera: CameraNode
    let serverBase: String

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(camera.name).font(.headline)
                Spacer()
                Text(camera.online ? "live" : "offline")
                    .font(.caption).foregroundStyle(camera.online ? .green : .red)
            }
            .padding(8)
            HlsPlayer(url: hlsURL())
                .frame(height: 200)
                .background(.black)
        }
    }

    /// MediaMTX HLS lives on :8888 (the coordinator's API is :8080).
    private func hlsURL() -> URL {
        let mediaBase = serverBase.replacingOccurrences(of: ":8080", with: ":8888")
        return URL(string: "\(mediaBase)/\(camera.whepPath)/index.m3u8")!
    }
}