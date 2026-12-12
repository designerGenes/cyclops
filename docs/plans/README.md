# Cyclops plans (2026-12-11)

Plans for the items in `FEATURES/dailies/2026_12_11_improvements.md`
(left_pocket `78ec7d1c84b9`). One document per checklist item.

| # | Checklist item | Plan |
| --- | --- | --- |
| 1 | iOS app for Cyclops (fix stream delay) | [2026-12-11-ios-app.md](2026-12-11-ios-app.md) |
| 2 | Move from Tailscale to private VPN | [2026-12-11-private-vpn.md](2026-12-11-private-vpn.md) |
| 3 | Improve "shut down, automatic reload" behavior | [2026-12-11-brain-down-eye-behavior.md](2026-12-11-brain-down-eye-behavior.md) |
| 4 | Improve hub UI (too cluttered) | [2026-12-11-hub-ui-declutter.md](2026-12-11-hub-ui-declutter.md) |
| 5 | Look into printing our own boards | [2026-12-11-own-boards-feasibility.md](2026-12-11-own-boards-feasibility.md) |
| 6 | Rename eyes to functional names | [2026-12-11-functional-eye-names.md](2026-12-11-functional-eye-names.md) |
| 7 | Rewind ability after person detected | [2026-12-11-event-rewind.md](2026-12-11-event-rewind.md) |
| 8 | Possible upgrade to Jev? (privacy risk) | [2026-12-11-jev-decision-model.md](2026-12-11-jev-decision-model.md) |

## Reading order / dependencies

- **VPN migration (2)** and **eye renaming (6)** both touch per-eye hostnames and
  provisioning at the same time — rename after (or together with) the VPN work so
  each eye only gets re-provisioned once.
- **Event rewind (7)**, the **iOS app (1)**, and **Jev (8)** share plumbing: an
  event index and an events API. Rewind should land first so the other two can
  consume it.
- **Hub UI declutter (4)** changes the surface that rewind playback (7) will plug
  into — settle the two-tier UI model before building the playback modal.
- **Jev (8)** is intentionally a decision spike, not an adoption plan. Its "go"
  gate depends on the event index from (7) for evaluation data.

## Lineage note

These plans target the **deployed lineage**
(`deployed/coordinator/opt-cyclops/`, `deployed/eyes/`, `firmware/luckfox-pico-pro/`)
because it is the running system. The `apps/` rewrite is deliberately out of
scope unless a plan says otherwise.