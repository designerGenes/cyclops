# Plan: Improve hub UI (too cluttered)

**Date:** 2026-12-11
**Source:** `FEATURES/dailies/2026_12_11_improvements.md`, item 4
**Priority:** Medium

## Goal

Make the hub ("stream wall") calmer to live with: video-first by default,
controls and statuses tucked behind deliberate interaction, with no loss of
function.

## Current state (grounding facts)

The hub is `deployed/coordinator/opt-cyclops/static/stream.{html,js,css}`
(a vanilla JS wall; the `apps/coordinator-web` React rewrite is a separate
lineage and not what runs daily).

Per tile today:
- **Header:** drag handle, iris icon, camera name, *five* status chips
  (eye, video, frame, thermal), a PERSON badge, and telemetry line.
- **Control strip:** connect, stream, pause, zoom −, zoom value, zoom +,
  fit, rotate, rotation value, timestamp color, OSD size −/+, tier select,
  fps select, alerts toggle — ~15 interactive controls per camera.
- Global bar: iris, grid/list toggle, Reload button, sysline.

With N cameras this is dense even on a desktop; on iPad/phone it's cramped.

## Approach: two layers, progressive disclosure

1. **Watch mode (default):** video + a minimal overlay — camera name,
   status *dot* (color = eye/stream health summary, tap for detail), PERSON
   badge when active, live timestamp. No inline controls.
2. **Control mode (tap/hold or a single entry point per tile):** a
   bottom-sheet / side panel per camera grouping:
   - **Stream:** connect/disconnect, play/pause, reload-stream.
   - **View:** zoom (slider + fit), rotate, OSD timestamp size/color.
   - **Camera:** thermal tier, fps override, alert mute.
   - **Status detail:** the five chips move here as a read-only grid.
3. **Keep global:** grid/list toggle, sysline (collapsed to a dot + dropdown).

### Supporting ground rules
- Touch targets ≥ 44 px; no control visible in watch mode has a single-use
  purpose; mutations that break video (settings apply) confirm first.
- The **hidden tray** behavior stays.
- Person badge must remain visible in watch mode — it's the product's main
  signal, not clutter.

### Which controls actually matter?
Don't guess. Phase 1 adds **local-only click counters** (status line, never
exits the home LAN — privacy-safe) for each control for ~2 weeks, then the
cut list is data-driven: keep top-used controls reachable in one tap, move
the rest into the sheet, delete anything never touched.

## Scope

### In scope
- `static/stream.html/js/css` of the deployed hub.
- A small Playwright/unit smoke test for the hub (none exists today for the
  deployed static app — only the `apps/` React rewrite has tests).

### Out of scope
- Porting the redesign to `apps/coordinator-web` (do it when that lineage
  takes over, carrying over the data-driven findings).
- Rewind playback UI (separate plan; it will *consume* the control-mode
  sheet as its entry point).

## Phases and exit criteria

| Phase | Work | Exit criteria |
| --- | --- | --- |
| 1. Instrument + inventory | Click counters + status-chip visibility audit | 2-week usage table of every control; a concrete "visible in watch mode" list reviewed with the user |
| 2. Layer split | Watch mode default; sheet in control mode; status detail grid | All N cameras: watch mode shows ≤ 5 elements per tile; every existing function reachable in ≤ 2 taps |
| 3. Trim + polish | Apply usage findings; add smoke tests | Playwright smoke passes; user sign-off that the wall reads calm at a glance |

## Risks and open questions

- **Vetoes:** rotating/timestamp controls are rare but config-time-critical;
  keep them discoverable (search or quick-access row in the sheet).
- **The user may actually want *more info* dense, just organized** — the
  watch/control split supports both; the status-detail grid preserves
  information density.
- Sign-off gate is the user's own daily use, not a spec.

## Tie-ins

- Control-mode sheet is the future home for the rewind playback entry
  (see [event rewind](2026-12-11-event-rewind.md)).
- "Brain unseen" status from
  [brain-down behavior](2026-12-11-brain-down-eye-behavior.md) becomes one
  of the status-detail rows.