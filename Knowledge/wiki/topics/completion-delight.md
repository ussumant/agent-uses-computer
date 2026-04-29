---
topic: Completion Delight
last_compiled: 2026-04-29 (recompile r2)
sources_count: 2
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Completion Delight

## Summary [coverage: medium — 2 sources]

Completion is the *peak* of the experience, not a checkpoint to past. The product targets three felt experiences: super delight on completion, the act of working as reward in itself (slowing perception of time), and visible mechanics so users feel in control even when delegating.

The completion moment must earn its weight: notch expansion with truth result + brief animation + subtle sound + artifact accessible via "Reveal in Finder." Quiet over loud (Linear-style), polish in small motion not big celebration.

## Current State [coverage: low — 1 source]

- UX philosophy locked, exact completion-moment design not yet sketched
- Notification + truth-card surface defined at architecture level (M2-M3); the *delight* layer is open
- One of §11's "next jam" items: sketch the truth card visual

## Architecture & Code

**Completion moment surfaces (planned):**
- **Notch expand-downward** (M3, post-LD-2) — same surface as listening capsule, briefly expands with truth result e.g. "✓ Zipped 3 files (2.4 MB) — `largest.zip`" + Reveal affordance, holds 2s, collapses
- **Native macOS notification** with "View" / "Reveal in Finder" action
- **Activity pane card** transitions: strikethrough + green check + smooth move out of view (Linear pattern)
- **Audio** — subtle confirmation sound (Apple Fitness close-rings style)
- **Verifier-gated:** none of these fire until `Verifier` returns passed. The notification is bound to the verifier result, not the CLI's "completed" claim. See [[../concepts/truth-over-claims]].

**Truth card** (the structured summary that fires on verification pass — see [[observability-and-truth-card]]):
- Original transcript
- Final artifact path with reveal action
- Stats (steps, time, success — see [[metrics-and-success-rate]])
- "Done" only displayed after verifier passes

## Inspirations

- **Strava workout summary card** — the "you finished" moment is the peak. Numbers, map, achievements all surface in a celebratory card. Steal: treat completion card as the *reward*, not a status update. Lean into "look what you did."
- **Apple Fitness close-the-rings animation** — small animation + sound = real dopamine. Steal: subtle particle/glow on completion, small confirmation sound.
- **Linear "issue resolved"** — quiet, satisfying. Strikethrough + green check + smooth move out of view. Steal: quiet > loud. Polish in small motion, not big celebration.

See [[inspirations-interface-and-notch]] for the full ambient/completion catalog.

## Key Decisions

- 2026-04-29: Completion is the peak, not a checkpoint to past. Drives the "delight" budget.
- 2026-04-29: Quiet > loud. Linear-style. Small polished motion beats fireworks.
- 2026-04-29: Audio + visual + artifact-access combine. No single channel does it alone.

## Open Questions

- What's *the* clip in the demo video? The 8-second moment that sells it. Likely the completion moment.
- Sketch the truth card visual (terminal output for M1, then UI card for M2+) — open §11 jam item.
- Confirmation sound: custom or system? Loud enough to feel, quiet enough to not annoy.

## Gotchas

- Don't fire the completion delight before the verifier passes. False-positive completions destroy trust forever.
- "Quiet > loud" is the rule — fireworks animations on every task quickly become annoying.

## Sources

- [[../../docs/THINKING]] §0b
- [[../../docs/INSPIRATIONS]] (Completion Delight section)
