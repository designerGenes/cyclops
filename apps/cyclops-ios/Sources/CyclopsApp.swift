import SwiftUI
import WebRTC

@main
struct CyclopsApp: App {
    init() {
        RTCInitializeSSL()
        RTCSetMinDebugLogLevel(.verbose)
    }

    var body: some Scene {
        WindowGroup {
            WallView()
        }
    }
}