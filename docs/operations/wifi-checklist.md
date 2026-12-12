# Wi-Fi stability checklist

**Date:** 2026-12-12
**Context:** The wired backbone (cameras → coordinator → MediaMTX) is verified
healthy, but Wi-Fi clients (iPhone, Mac) freeze intermittently even while the
wired stream is clean. Symptom signature: stream plays then freezes for
extended periods, and the Mac intermittently reports `No route to host` to LAN
devices while SSH/curl to the same hosts work minutes apart.

## First-line checks

1. **Reboot the router** — clears stale Wi-Fi/NAT/DHCP state (done once already
   and it helped).
2. **Toggle Wi-Fi off/on on the affected device** — forces a fresh association.

## Band / channel

3. **2.4 vs 5 GHz.** The eyes and coordinator are on the *wired* LAN, so the
   Wi-Fi band only affects the viewer link. Prefer 5 GHz for the iPhone/Mac if
   signal allows (less congestion); avoid the crowded 2.4 GHz band if neighbors
   are dense.
4. **Channel width & congestion.** On 5 GHz, 80 MHz vs 40/20 MHz trades speed
   for stability; prefer a less-congested, fixed channel over "auto" if the AP
   keeps hopping.
5. Check "AP isolation / client isolation" is **off** (it would let clients
   reach the internet but not LAN devices like `192.168.1.18` — a perfect mimic
   of the "frozen stream while wired is fine" symptom).

## Signal / placement

6. Confirm the phone/Mac actually have solid RSSI where they're used (bars are
   not enough; walls/air ducts between AP and the viewing spot are the usual
   culprit).
7. If one camera's mount location is also where the phone is held, remember the
   camera stream is wired — Wi-Fi congestion at that AP doesn't imply a camera
   problem.

## How to know it's Wi-Fi and not Cyclops

- Pull a feed over the **wired** path and it's clean (`camera_ready:true`,
  MediaMTX bytes climbing, no RTP-loss/timeout) while the Wi-Fi client freezes
  → it's wireless.
- The Mac showing `No route to host` to `192.168.1.x` intermittently is the
  signature of a flaky wireless association, not a server issue.

## HLS-specific note

The native app's HLS player re-buffers on any Wi-Fi dip (extended freezes). The
WebRTC/WHEP path (in progress) is both lower-latency and more tolerant of
transient dips, so it will mask residual Wi-Fi jitter once it lands.