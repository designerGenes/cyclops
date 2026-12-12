# Plan: Rename eyes to functional names

**Date:** 2026-12-11
**Source:** `FEATURES/dailies/2026_12_11_improvements.md`, item 6
**Priority:** Medium

## Goal

Eyes are named for where they watch, not what they are — "front-gate",
"drive-way", "back-patio" instead of camera-01/camera-02 — in every surface a
human sees, while machine identifiers stay stable.

## Current state (grounding facts)

Names live in several places today:

- **Registry/config:** `config/examples/cameras.example.yaml` (`id:
  camera-01`, display `name: Niles Crane`, hostname `camera-01.local`).
- **Firmware:** eye node name in `/oem/etc/cyclops-eye.conf` (written by
  `provision-eye.sh <node_name>`), Tailscale hostname via
  `provision-tailscale.sh <node_name>`.
- **Brain:** coordinator node registry keyed by name, `mint_tailscale_key.sh
  --desc "cyclops eye $NAME"`, RUNBOOK references to node names such as
  `frasiercrane`, `martincrane`.
- **UI/alerts:** hub tile title, PiP window title, ntfy notification text,
  detector watchdog logs.

Key insight: the `id` (camera-01 …) is the *stable* internal key — layout
persistence, history, and contracts key off it. A functional rename should
change display surfaces only, keeping `id` immutable.

## Naming convention

- Slug: `<location>-<side/role>` kebab-case, lowercase — e.g. `front-drive`,
  `side-gate`, `back-patio`, `garage-int`.
- Surfaces:
  - `name` (display, used in hub + alerts): human form "Front drive".
  - `hostname` + VPN/Tailscale name: the slug.
  - `id`: unchanged (`camera-01`), never renamed.

## Migration plan

1. **Choose names** and document them in the cameras config and a
   `docs/operations/` table mapping old → new.
2. **Flip display name** in the registry/config only; confirm the hub,
   PiP, and ntfy messages show the new names (fast, low risk, do first).
3. **Rename the network/device layer** — eye `/oem` conf, hostname,
   Tailscale peer or WireGuard peer name. Batch with the
   [VPN migration](2026-12-11-private-vpn.md) so each eye is provisioned
   once: `provision-*.sh` takes the slug and sets conf + network name in a
   single pass.
4. **Sweep hardcoded names:** scripts, RUNBOOK examples, cameras
   example config, and any docs (`NilesCrane`/`DaphneMoon`/Frasier-era
   names) — like the VPN rename sweep, done with `rg` and a checklist.
5. **Verify identity-stability:** layout persistence, event history, and
   registry continuity are keyed on `id`, so confirm with a rename in a
   test environment that layouts/history survive (add a regression test for
   it in the coordinator API tests).

### Rollback
- Display name: one config revert.
- Network layer: re-run provisioning with the old name.

## Phases and exit criteria

| Phase | Work | Exit criteria |
| --- | --- | --- |
| 1. Display names | Registry/config display-name flip | Hub + alerts show functional names; `id`s untouched |
| 2. Network/devices | Hostname + peer name rename, batched with VPN work | `ssh camera-slug` / WG peer names resolve; no stale `camera-0x` remains |
| 3. Cleanup + tests | Repo sweep, regression test for id-stability | `rg -i "nilescrane|daphnemoon|frasier"` clean (except change-log docs); tests pass |

## Risks and open questions

- State migration: none expected for `id`-keyed data; verify detector
  watchdog / websocket clients reference ids not names.
- Are there household names the user prefers (personal vs. positional)?
- Sequencing constraint: do not start phase 2 before the VPN cutover,
  otherwise eyes get named twice.

## Tie-ins

- Names appear in the new [hub UI](2026-12-11-hub-ui-declutter.md) sport
  positions and in [event rewind](2026-12-11-event-rewind.md) clip titles.

## Execution log (2026-12-11)

- **frontdoor-outside**: renamed wirelessly (conf `node_name` + tailscale
  hostname + reboot). Brain registry/layout cleaned; `cam_frontdoor-outside`
  serving. Prefs (osd_scale 10, notify) carried from martincrane.
- **livingroom-inside**: same. Prefs (osd_scale 12) carried from daphnemoon.
  Preserved the old hidden-on-wall state.
- **hallway-inside**: board was dead; reflashed `cyclops-update.img` via
  MaskROM (`upgrade_tool v2.25`, run `adb kill-server` first!). Provisioned
  over USB: conf, SSH key, tailscale 1.104.1 binaries, self-login `S99tsup`
  (fires when ethernet provides a route; retires to `.done` on success).
  Pending: user connects ethernet+power; board self-joins as `hallway-inside`
  and registers with the brain. Binary is the Oct 9 baseline image build —
  fleet-wide firmware unification tracked separately
  (task `78ec7d1c84b9-7UDFS1`).
- Mac `~/.ssh/config` and `~/.config/cyclops/config.toml` updated to the new
  names; `hallway-inside` tailnet IP is a placeholder until first login.