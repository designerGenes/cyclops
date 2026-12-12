# Cyclops iOS

Native SwiftUI viewer for the Cyclops stream wall. Plays cameras over
**WebRTC/WHEP** (MediaMTX `:8889`) so the iPhone gets sub-second latency
instead of Safari's 4–7 s HLS buffering.

See the plan: [`docs/plans/2026-12-11-ios-app.md`](../../docs/plans/2026-12-11-ios-app.md).

## Build

```sh
brew install xcodegen        # once
xcodegen generate            # writes Cyclops.xcodeproj
open Cyclops.xcodeproj       # set a signing team (personal/TestFlight), run
```

## Layout

| Path | Purpose |
| --- | --- |
| `project.yml` | XcodeGen spec (bundle id, deployment target, WebRTC package) |
| `Sources/CyclopsApp.swift` | App entry point |
| `Sources/WallView.swift` | Camera wall (fetches `/api/nodes`, one tile per eye) |
| `Sources/APIClient.swift` | Coordinator API client (server URL is a local setting) |
| `Sources/WhepPlayer.swift` | WHEP playback (`webrtc-ios`); connect logic is the phase-2 fill-in |

## Status

- Scaffold compiles against the pinned `WebRTC` Swift package (stasel/WebRTC
  mirror of Google's prebuilt XCFramework; pin a milestone once validated).
- `WhepPlayer` renders a placeholder until the WHEP offer/answer handshake is
  completed and verified against the live coordinator.
- Server base defaults to `http://192.168.1.18:8080` (the brain's LAN); will
  become a configurable setting + WireGuard peer name after the VPN migration.