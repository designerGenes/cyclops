# Plan: Possible upgrade to Jev — decision-model spike

**Date:** 2026-12-11
**Source:** `FEATURES/dailies/2026_12_11_improvements.md`, item 8
**Priority:** Low (explicitly a decision spike — no adoption without approval)

## Goal

Decide whether a "System One"/decision model (Jev or an open equivalent)
should replace or augment Cyclops's rule-based alert logic — without breaking
the project's core privacy intent ("footage never leaves the home").

## Background: what "Jev" is

Researched 2026-12-11 (see observation
`2026-12-11--system-one-decision-models-for-alert-triage.md`):

- **Jev** is TypeSafe AI's hosted *decision model* (jev-1.13.0-class),
  released Sep 2026 — the first of a class called "System One models":
  instead of generating text, they return typed judgments (yes/no,
  classification, scores, probabilities) about an input, in a fraction of
  the time/cost of a full LLM. Wire format `/v1/systemone`.
- Ecosystem since: open-weights clones (pplx-decider, mammoth-1/Baseten,
  Cloudflare **Clef** via Workers AI, `decider` Qwen3.5 fine-tunes
  0.8B–35B, Sarvam Prism, …) and local serving that is Jev-compatible
  (**ollaya**, vLLM) so the hosted SDK can point at a self-hosted model.

## Current state (grounding facts)

- Detection: Hailo-8 on the Pi 5 runs local person detection on the
  640×360 `/detect` stream; `deployed/coordinator/opt-cyclops/cyclops/detector.py`
  raises presence events; `alerts.py` sends ntfy (+ optional Twilio)
  messages. The *decision layer* — "is this worth an alert?" — is threshold
  and dedup rules.
- Known pain that motivates this item: alert noise (the 2026-10-17 dailies
  noted ~6 alerts in 3 weeks — sensitivity tuning), reping, "person vs
  shadow/floodlight/squirrel".
- Privacy posture (README): no camera footage to any cloud service; trusted
  LAN/Tailscale only.

## What a decision model would (and wouldn't) do here

| Layer | Today | With a decision model |
| --- | --- | --- |
| Person detection | Hailo (local, fast, no change) | unchanged |
| Verify "is this really a person?" | thresholds | decider over the crop + temporal metadata |
| "Worth an alert?" (triage) | rules/dedup | decider: alert / quiet / digest |
| Severity ("lingering vs passing") | none | decider score + reason tags |

So Jev is *not* a detection upgrade — it's a **triage-layer upgrade**, and
only a small amount of data flows there. That's exactly why it MUST be
analyzed for privacy first.

## Privacy analysis (the gate)

- Hosted Jev/Workers AI Clef: any payload (crop image, even text metadata)
  leaves the home → **violates the project's privacy intent as written.**
  Payload minimization (e.g. sending only confidence numbers) shrinks but
  doesn't eliminate disclosure of activity patterns. Default: reject.
- Self-hosted open decider (ollaya-decider on the home Mac / a small home
  box): payload never leaves the LAN → privacy intent preserved. Pi 5 CPU
  is underpowered for even a 0.8B model at useful latency; decisions are
  infrequent so 1–5 s latency may be acceptable — measure.
- Hybrid: local detection (Hailo) always; local decider optionally; never
  cloud. This is the only path this plan takes past the gate.

## Plan: evaluation spike (no adoption)

1. **Measure the baseline.** Instrument `detector.py`/`alerts.py` (local
   logging only) for 2–4 weeks: FP count, duplicate pings, missed-real
   events (hand-labeled), per event the exact rule that fired.
2. **Build the eval set.** Crop person/not-person images + metadata (time,
   duration, motion, confidence) from the event index
   ([event rewind](2026-12-11-event-rewind.md) — reuse its SQLite source;
   keep on-disk, at home).
3. **Run the comparison matrix offline:**
   - baseline rules (today),
   - hosted Jev (for numbers only; privacy-rejected for production),
   - local open decider via ollaya on the home Mac.
   Metric: alert precision/recall on the labeled set, latency, RAM/CPU cost,
   dollars per 1,000 detections.
4. **Write the decision record** (`docs/adr/`): outcome is one of (a) rules
   stay — a decider adds no measurable value; (b) local decider adopted for
   triage only, with a privacy-safe payload contract; (c) revisit if a
   future open model fits the Pi 5 itself.

## Scope

### In scope
- The instrumentation, eval set, comparison run, and ADR.

### Out of scope until the ADR approves
- Any production integration, any cloud-hosted decision service, any change
  to Hailo detection itself.

## Phases and exit criteria

| Phase | Work | Exit criteria |
| --- | --- | --- |
| 1. Baseline + eval set | Instrument alert rules; assemble labeled crops/metadata | 2–4 weeks of labeled ground truth exist for ≥ 30 detection events |
| 2. Comparison run | Baseline vs hosted vs local-decider scoring | Precision/recall, latency, and cost table for all three |
| 3. Decision record | ADR + recommendation | Explicit go/no-go with privacy gate verdict — user approves |

## Risks and open questions

- **Scope creep:** "upgrade to Jev" sounds bigger than it is; this plan
  keeps it a bounded spike with an explicit user gate.
- **Labeling effort:** person-triage labels are quick but need the
  household's help ("was this alert useful?") — build a tiny thumbs
  up/down on ntfy/local hub to collect them.
- **License/serving:** confirm a chosen open decider's license allows
  personal self-hosting and that ollaya runs well on Apple Silicon.
- **The honest likely outcome:** with a Hailo already doing the local
  detection, a decider adds marginal alert-precision value. The spike buys
  the evidence instead of the assumption.

## Tie-ins

- Depends on the event index from
  [event rewind](2026-12-11-event-rewind.md) for evaluation data.
- If approved later, integrates with `alerts.py` only — never `detector.py`
  — and keeps the LAN-only constraint alongside the
  [VPN migration](2026-12-11-private-vpn.md).