import Foundation

/// A camera node as served by the coordinator's `/api/nodes`.
/// Field names match the deployed coordinator API.
struct CameraNode: Decodable, Identifiable {
    let name: String
    let whepPath: String
    let online: Bool
    let streamReady: Bool

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name
        case whepPath = "whep_path"
        case online
        case streamReady = "stream_ready"
    }
}

/// Minimal client for the Cyclops coordinator. The server base URL is a local
/// setting (LAN IP or Tailscale/WireGuard peer), never a baked-in host.
struct APIClient {
    var baseURL: URL

    init(baseURL: URL = URL(string: "http://192.168.1.18:8080")!) {
        self.baseURL = baseURL
    }

    func cameras() async throws -> [CameraNode] {
        let url = baseURL.appendingPathComponent("api/nodes")
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode([CameraNode].self, from: data)
    }
}