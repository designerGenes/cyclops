# Plan: Improve "shut down, automatic reload" behavior

**Date:** 2026-12-11
**Source:** `FEATURES/dailies/2026_12_11_improvements.md`, item 3
**Priority:** Medium-High (operational annoyance)

## Goal

When the coordinator (brain) is intentionally shut down, eyes should stop
their useless reboot loop — holding steady, keeping local video serving — and
recover cleanly when the brain returns.

## Current state (grounding facts)

- LuckFox firmware `src/main.c` reboots the eye when the brain is
  unreachable for `reboot_after_unreachable_seconds` (default **600 s** in
  `src/config.c`; configurable in `cyclops-eye.conf`).
- `provision-eye.sh` already works around the annoyance by writing
  `reboot_after_unreachable_seconds=65535` during provisioning so the eye
  doesn't "reboot-loop while the brain is down" — i.e., the failure mode is
  real and known enough to have a scripted workaround.
- The dead-man reboot exists to recover from a genuinely wedged eye; the eye
  also has separate protections that reboot for the *right* reasons: the
  RV1106 hardware watchdog (`make-image.sh`, `CONFIG_WATCHDOG_NOWAYOUT=y`) and
  the `RkLunch.sh` supervisor, which explicitly "never reboot-loops" for a
  missing CSI ribbon.

So the dead-man reboot is now the *least* surgical of three reboot triggers,
and it fires in a case (brain down) where rebooting changes nothing.

## Approach

Move the dead-man check from "brain unreachable → reboot" to
"eye unhealthy AND brain gone → consider reboot", with backoff:

1. **Classify the failure, don't reboot blindly**
   - Brain host reachable but Cyclops service refused/down (TCP RST/refused
     on `:8080`) → brain is up, we'll retry; **never reboot**.
   - Network down / no carrier → retry + wait; rebooting may legitimately
     help; use bounded tries, not a fixed 10-min loop.
   - Brain registered earlier and heartbeats time out (the true "gone"
     case) → what we have today, but with backoff.
2. **Exponential backoff:** first reboot after 10 min (current), then 1 h,
   6 h, capped at 24 h — reset on any successful heartbeat.
3. **Keep serving while the brain is away.** The eye's RTSP streams run
   independently of registration; verify nothing tears them down when the
   brain vanishes, and add a "brain unseen (streaming normally)" field to the
   status/telemetry so the hub can show it honestly.
4. **Re-sync on return.** On first successful heartbeat after an absence,
   reset backoff and re-register if the brain forgot the node (today's
   `_NodeUnknown` / 404 path stays the only re-register trigger).
5. **Config surface:** replace the boolean-ish `reboot_after_unreachable_seconds`
   with `reboot_unreachable` policy (off | backoff | fixed) to keep the
   provisioning-time `65535` hack expressible deliberately.

## Scope

### In scope
- `firmware/luckfox-pico-pro/src/main.c` (+ `config.c`, `eye.h`, conf example,
  tests in `tests/test_core.c` style).
- Status reporting of "brain unseen" through the existing heartbeat/telemetry
  contract.

### Out of scope
- Coordinator-side changes; hub UI changes beyond rendering the new status
  (the [hub declutter plan](2026-12-11-hub-ui-declutter.md) covers surfaces).
- Changing hardware-watchdog or media-supervisor behavior.

## Phases and exit criteria

| Phase | Work | Exit criteria |
| --- | --- | --- |
| 1. Behavior spec + tests | Unit tests for each failure class (refused / unreachable / network down) against the state machine | Tests encode the do/don't-reboot table; ctest passes |
| 2. Firmware change | Implement classification + backoff + brain-unseen status | Bench test: kill brain → eye logs "brain unseen" and does NOT reboot for 24 h; restore brain → clean re-register |
| 3. Field validation | One eye on the new firmware, remember set `reboot_after_unreachable_seconds` default | 2 weeks with no spurious reboots; genuine network-loss case still self-recovers |

## Risks

- **Softening the dead-man too much** could leave a genuinely wedged eye
  running blind video forever. Mitigation is deliberate: the hardware
  watchdog and media supervisor still own real wedge recovery; the dead-man
  only handles "eye confused about the network".
- **Backoff state across reboots:** persist last-reboot timestamps
  (`/oem`) so a crash loop during an outage can't reset the clock.

## Tie-ins

- Independent of the VPN migration, but both touch `cyclops-eye.conf`
  provisioning; batch the two firmware changes onto the same SDK build.