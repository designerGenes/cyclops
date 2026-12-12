# Plan: Look into printing/fabbing our own boards

**Date:** 2026-12-11
**Source:** `FEATURES/dailies/2026_12_11_improvements.md`, item 5
**Priority:** Low (feasibility spike)

## Goal

Decide whether designing and fabricating our own camera board (instead of
buying LuckFox Pico modules) is worth it, and if so, what a first revision
would look like. This is a **decision spike**, not a commitment to fab.

## Current state (grounding facts)

- Eyes today are off-the-shelf **LuckFox Pico Pro/Max** boards (RV1106,
  SC3336 sensor), in a custom parametric enclosure designed *around* the
  stock board (`hardware/luckfox-pico-pro/v1_1/`).
- Firmware/BSP come from the LuckFox SDK (`firmware/luckfox-pico-pro/sdk-integration/`,
  custom kernel build loop exists).
- Known frictions with the stock board that a custom board could address:
  enclosure fit compromises, USB-C tether orientation, no PoE (WiFi/DC only),
  flash size, the CSI ribbon fragility noted in the RUNBOOK, and the
  heat/enclosure thermal coupling.

## Decision tree (options)

1. **Custom carrier board for the LuckFox Core SoM** — keeps the stock
   SoM/BSP/firmware; we only design power, PoE, connectors (CSI, USB, LED,
   sensors), watchdog, and mounting. No DDR routing. This is the realistic
   home-project option.
2. **Full bare-RV1106 board** — DDR3 layout, impedance control, BGA, EMI,
   certification. Months of expert-level work; only reaches economics at
   dozens of units. Likely rejected.
3. **Keep buying stock boards** — current state; always the fallback.

## Deliverables of the spike

1. **Requirements list:** what the stock board does *not* do that we want —
   e.g. PoE (802.3af), native M12/Ethernet drop, onboard temp/light sensor,
   USB-C placement for the enclosure, eMMC ≥ 8 GB, IR-cut driver, second CSI.
   Each requirement gets a note: blocker vs nice-to-have.
2. **BOM/COGS vs buy:** load an interactive BOM in KiCad, price the carrier
   at JLCPCB (PCB + SMT assembly, 5–10 units) against LuckFox module cost.
3. **Toolchain check:** KiCad schematic/layout for a carrier (no RF, no DDR)
   is well-trodden; confirm SoM edge-connector footprint availability.
4. **Risk list:** supply of SoMs (LuckFox Core availability), flash/eMMC
   provisioning path (maskROM via USB), thermal coupling to the enclosure
   (moves from "accidental" to "designed" — reuse `enclosure_geometry.py`
   tests if the board outline changes).
5. **Gate recommendation:** proceed to a rev-0 carrier only if (a) we need
   ≥ N boards (N ≈ 6+) *or* (b) a stock-board limitation actively blocks a
   wanted feature (e.g., PoE). Otherwise: keep buying.

## Phases and exit criteria

| Phase | Work | Exit criteria |
| --- | --- | --- |
| 1. Requirements + survey | Enumerate wants; check LuckFox Core SoM availability/pinout | Written requirements list, each tagged blocker vs nice-to-have |
| 2. COGS estimate | KiCad BOM + JLCPCB quotes for carrier | Cost per board vs. buying stock modules, at 5/10/25 units |
| 3. Decision | Write decision record (append to `docs/adr/`) | Go/no-go on rev-0 with a budget and timeline |

## Risks and open questions

- **Economics:** home volumes rarely justify fabbing; the honest likely
  answer is "no — keep buying, redesign the enclosure instead."
- **SoM vs SoC:** if LuckFox Core is discontinued, the carrier strategy
  dies; bare-metal RV1106 is not viable as a hobby project — state this in
  the decision record.
- **Time sink:** layout, DFM, bring-up, and firmware adaptation routinely
  take months; the spike must close with a hard gate.

## Tie-ins

- PoE on the eye would make placement independent of power outlets — feeds
  [functional naming](2026-12-11-functional-eye-names.md) (location-first
  thinking) and enclosure revisions.
- Unrelated to the VPN/network plans.