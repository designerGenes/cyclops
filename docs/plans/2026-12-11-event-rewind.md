# Plan: Rewind ability after person detected

**Date:** 2026-12-11 (requirements clarified 2026-12-12)
**Source:** `FEATURES/dailies/2026_12_11_improvements.md`, item 7
**Priority:** Medium-High

## Clarified requirements (2026-12-12)

Owner's next feature after iOS timestamp-parity: **scrub back 5–10 s on a live
stream, and jump back to real-time from a rewound position.** Broader than the
original event-triggered rewind: a rolling short buffer available on demand,
with a "LIVE" jump affordance, in the iOS app (and the hub).

Simplification vs. the event-sealed design: a 5–10 s window is small enough to
hold entirely in memory server-side (no disk ring needed for the scrub itself;
event sealing can reuse the same buffer).

## Goal

When a person is detected, the user can open the event and watch the minutes
around it — pre-roll included — in the hub. "What just happened at the gate"
without continuous NVR.

## Current state (grounding facts)

- **No recording today.** Coordinator MediaMTX (`mediamtx.server.yml`) has
  `playback: no`; detection (deployed `cyclops/detector.py`) samples the
  640×360 `/detect` RTSP stream (~8 fps) on the Hailo and raises presence
  events → `alerts.py` → ntfy notification + snapshot. Nothing durable
  except the snapshot.
- **A partial precedent exists in the other lineage:** the `apps/` edge
  rewrite keeps a JPEG ring buffer (`/api/v1/frame?seconds_ago=`) — a
  useful design reference, but not present in the deployed LuckFox eyes.
- Eyes stream H.264 via hardware encode; both `/cam` (1080p) and `/detect`
  (640×360) are on every eye. The eye has ~180 MB RAM total — buffering
  must live on the coordinator, not the eye.
- Coordinator storage: Pi 5; exact free space/disk type must be measured in
  phase 1 (SSD vs SD card determines retention and wear policy).

## Approach: coordinator-side rolling ring + event sealing

1. **Rolling ring (continuously running):** record the `/detect` stream (and
   later `/cam`) per eye in short MediaMTX MPEG-TS/FMP4 segments, e.g.
   5–10 s, into a per-eye directory. Keep only the last ~3–5 min (a simple
   segment pruner, not a ring-buffer format — deletion at segment granularity
   is robust and crash-safe).
   - Size sanity: 640×360 H.264 @ 8 fps ≈ 0.1–0.3 MB/s → ~30–90 MB/eye for
     5 min. Negligible vs. even a small SSD; unacceptable on flash wear if
     the Pi boots from SD — hence the phase-1 measurement gate.
2. **Event sealing:** on a presence event from the detector, copy/concatenate
   segments [event − pre-roll … event + post-roll] into a clip (e.g. 60 s
   before, 30 s after), write an index row (SQLite, coordinator):
   `event_id, camera_id, started_at, ended_at, clip_path, snapshot_path,
   retention`. A single 1080p clip per event is optional (start a temporary
   `/cam` record on trigger — MediaMTX supports on-demand record per path).
3. **API + UI:** coordinator endpoints `/api/events` (latest N per camera)
   and clip playback (HLS from the recorded file or an on-the-fly HLS
   segmenter; reuse the existing `:8888` HLS port if MediaMTX `playback: yes`
   is acceptable — measure first because enabling playback changes path
   config and the `mediamtx.py` hot-patch logic).
   - Hub UI: an events strip/sheet per camera (fits the hub declutter's
     control-mode sheet), scrubber player, jump-to-live.
4. **Retention:** keep clips for X days or Y GB per camera (configurable),
   with a daily prune; snapshots stay disposable.

## Scope

### In scope
- Ring recording + pruning, event sealing + index, playback in the hub.
- Coordinator-side changes only (eye firmware untouched).

### Out of scope
- Continuous NVR, motion-only recording policies, export/share, face ID.
- Eye-side buffering (RAM-constrained); rely on coordinator-side capture.

## Phases and exit criteria

| Phase | Work | Exit criteria |
| --- | --- | --- |
| 1. Storage + MTX experiment | Measure Pi storage; test ring recording + segment prune on /detect | 5-min ring per eye runs for 48 h; disk wear numbers documented |
| 2. Event sealing + index | Hook detector event → clip seal → SQLite row | Triggering a real detection produces a playable clip with correct pre-roll |
| 3. API + hub playback | Events endpoint, clip HLS, hub scrubber UI | From the hub, view event list → open clip → scrub to pre-roll |
| 4. Retention + hardening | Pruners, disk-full failsafe (stop ring, never fill boot disk), alert-backpressure test | Simulated disk pressure degrades gracefully; clips survive coordinator restarts |

## Risks and open questions

- **MediaMTX config changes are hot-patched by `cyclops/mediamtx.py` at
  runtime** — adding record/playback config must go through that path to
  avoid eyes-reloading streams unexpectedly.
- **Storage medium:** if the Pi 5 boots from SD, ring recording accelerates
  wear — recommend an external SSD for ring dirs before enabling.
- **Detection stream quality is enough for "what happened", not id quality** —
  acceptable for v1; the optional per-event 1080p capture is the upgrade
  path.
- **Privacy:** recording (even 5-min window) changes the "no stored footage"
  posture — retention policy must be explicit and short; check in with the
  household.

## Tie-ins

- Feeds the [iOS app](2026-12-11-ios-app.md) event list and the
  [Jev triage spike](2026-12-11-jev-decision-model.md) (event index is its
  evaluation data).
- Playback UI entry point rides the [hub declutter](2026-12-11-hub-ui-declutter.md)
  control sheet.

## Implementation status (2026-12-12 — v1 shipped)

The clarified scrub-back requirement is implemented coordinator-side and live:

- **Ring:** MediaMTX `hlsAlwaysRemux: yes`, 1.5 s mpegts segments,
  `hlsSegmentCount: 20`, `hlsDirectory: /dev/shm/mediamtx-hls` (tmpfs — the
  Pi boots from SD, so the ring writes zero bytes to flash). Ring verified
  rolling: MEDIA-SEQUENCE advances 0.67 seg/s per camera. ~30 MB RAM per eye.
- **API** (`cyclops/rewind.py`):
  - `GET /api/rewind/{name}/window?offset=N&duration=M` → VOD playlist over
    the ring's own segments covering `[offset+duration, offset]` seconds
    back, vendor/master-playlist aware, ENDLIST-terminated. 503 while cold.
  - `GET /api/rewind/{name}/seg/{f}` → serves the tmpfs segment (200/404 as
    it rotates out).
- **Hub wall:** per-tile `⏪ 12s` button → replays the last 12 s through the
  same decode path (zoom/rotation intact), auto-jumps to live at clip end;
  button becomes `LIVE` during replay for immediate return. `hls.min.js`
  vendored (mock-dep-free Chrome/Firefox support; Safari/iOS native).
- **Verified:** ffprobe over the API — h264 1280×720@30, ~13.4 s clips;
  scrub variant `offset=8&duration=10` works; both eyes serve windows.
- **Not yet done (later phases):** iOS app playback integration, event
  sealing + index, retention/pruning of sealed clips, longer-ring tuning.