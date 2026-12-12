# Plan: Move from Tailscale to a private VPN

**Date:** 2026-12-11
**Source:** `FEATURES/dailies/2026_12_11_improvements.md`, item 2
**Priority:** Medium

## Goal

Replace Tailscale with a self-run overlay (WireGuard), preserving the current
reachability model: eyes ↔ coordinator ↔ viewers, with no footage or traffic
through any third party.

## Current state (grounding facts)

- **Topology is a star around the coordinator (Pi 5).** Eyes push RTSP
  (TCP-only — `rtspTransports: [tcp]` in every `mediamtx*.yml` and the
  Python pull) and heartbeats; viewers hit the coordinator dashboard.
- **Eyes are RV1106 with no TUN.** `S98tailscale` documents that the LuckFox
  kernel has `# CONFIG_TUN is not set`, so tailscaled runs in
  userspace-networking mode (inbound TCP proxy only), costing ~30–60 MB RAM
  of the board's 180 MB. This constraint disappears with our own kernel.
- **Enrollment today:** `mint_tailscale_key.sh` (Tailscale OAuth API) →
  `provision-tailscale.sh <node>` or `firstboot.sh` `tailscale up
  --authkey=...`.
- **`tailscale_ip`** is a plain nullable string field threaded through the
  contracts, schema, coordinator API models, registry, UI, and tests — a
  mechanical rename or keep-as-is.
- **LAN-first design already exists:** eyes advertise `lan_host` so the
  coordinator pulls RTSP over the LAN and avoids encrypting video frames
  (heat/CPU saving, `agent.py` / firmware heartbeat).

## Chosen approach: WireGuard, hub-and-spoke, coordinator as hub

1. **LuckFox kernel:** enable `CONFIG_TUN` (+ in-tree `CONFIG_WIREGUARD` if
   the 5.10 tree offers it cleanly, else wireguard-go) via the SDK's
   existing `./build.sh kernel` loop used in the firmware RUNBOOK. One
   defconfig change, validated on a bench eye.
2. **Coordinator:** kernel WireGuard server (one interface per role),
   systemd-managed, restart-safe. Each eye gets a peer keypair + a fixed
   CGNAT-range address (100.64.0.x, matching today's tailnet addresses so
   nothing downstream notices).
3. **Enrollment:** replace the authkey flow with
   `provision-wireguard.sh <node>`: generates keypair, submits the public key
   to the coordinator, writes the peer config. Keys persist in `/oem` like
   today's `cyclops-eye.conf`. No OAuth, no admin console — a pubkey
   allowlist is the control plane.
4. **Viewers (Mac/iOS/Android):** official WireGuard apps with per-device
   client configs.
5. **Remote viewing:** the coordinator needs one inbound path — a router
   port forward (UDP) or a small VPS bounce. This is the replacement for
   Tailscale's DERP/NAT traversal; no hole-punching code of our own is
   needed because the topology is a star and eyes connect outbound.

### Considered and rejected

- **Eye-initiated reverse TCP tunnels (no kernel change):** could carry
  RTSP+HTTP (all TCP already), but isn't a VPN — no phone access, no IP
  layer, ad hoc. Keep as an emergency fallback idea, not the plan.
- **Fully bespoke tunnel protocol:** months of work plus crypto risk. Never.
- **WireGuard without kernel changes (userspace netstack):** possible but
  heavier than the kernel module and we already own the kernel build.

## Phases and exit criteria

| Phase | Work | Exit criteria |
| --- | --- | --- |
| 1. Kernel + bench | Enable TUN in defconfig, boot one eye with kernel WireGuard | WG handshake works; `ping` and RTSP pull over WG from the coordinator succeed |
| 2. Coordinator hub | WG server, peers, port forward for remote viewers | Mac and iPhone reach coordinator over WG from LAN and remote |
| 3. Eye enrollment | `provision-wireguard.sh` replaces tailscale scripts; remove `S98tailscale` | Fresh-flash → provision → running eye, no manual key steps |
| 4. Field rename | `tailscale_ip` → `vpn_ip` (or keep field name) across contracts/API/UI/tests | Full test suites pass; zero Tailscale references in repo except historical docs |
| 5. Cutover + decommission | Move eyes one by one, watch burn-in, delete tailnet | All eyes + viewers on WG for 2 weeks; Tailscale fully removed |

**Effort estimate:** ~4–5 focused days to a parallel running network, plus a
week of burn-in/cleanup. Largest single chunk is enrollment/tooling; the code
change is mostly the `tailscale_ip` rename.

## Risks and mitigations

- **RV1106 crypto/heat budget:** WG adds ChaCha20-Poly1305 per frame on the
  VPN path only (LAN path unchanged). Validate sustained throughput on one
  eye and watch its thermal tier before fleet rollout.
- **NAT for phones on cellular:** requires the coordinator port forward;
  document that remote viewing dies if the home router can't forward.
- **Key lifecycle across reflash:** bake keys into `/oem` (persists); add
  "re-provision" idempotency like today's scripts.
- **IPv6 / multicast:** none used today; don't introduce.
- **Continuity:** keep Tailscale running in parallel during the migration so
  rollback is `tailscale up` on any one device.

## Tie-ins

- Coordinate with [eye renaming](2026-12-11-functional-eye-names.md) — set
  final hostnames/peer names once.
- `webrtcAdditionalHosts` in `mediamtx.server.yml` hardcodes the Pi's
  Tailscale IP; becomes the WG IP or a hostname.