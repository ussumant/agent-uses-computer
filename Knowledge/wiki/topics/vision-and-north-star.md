---
topic: Vision & North Star
last_compiled: 2026-04-29 (recompile r2)
sources_count: 3
status: active
time_sensitive: true
source_date_range: 2026-04-28 to 2026-04-29
---

# Vision & North Star

## Summary [coverage: high — 3 sources]

A Mac-native voice agent that makes work *feel* like it's getting done in the background — but with the truth visible so you can trust it. Hold a hotkey, speak a task, the agent runs it, an ambient notification fires when done. A status pane lets you peek at running and past tasks. Polish should *wow*.

**One-liner:** Wispr Flow's mic, but for executing tasks instead of dictating text.

**Taste line (from Pawscript):** push past the demo illusion — the agent says "done" only when truth on disk says it is.

The product targets three felt experiences: super delight on completion, the act of working as reward in itself (slowing perception of time), and visible mechanics so users feel in control even when delegating.

Sources span 2026-04-28 to 2026-04-29 (initial brainstorm to current jam). All claims current.

## Current State [coverage: medium — 2 sources]

- Project 1 / school assignment, also being scoped as a hackathon submission target (M4)
- Repo bootstrapped at `Coding/agent-uses-computer/` with docs scaffold and wiki compiler config
- Naming locked: this is *not* "Mint" (that's Workflow Recorder)
- M1 in active design — see [[milestones-and-scope]]

## Architecture & Code

Vision implemented across **two surfaces serving three attentional functions** (post-LD-2 — see [[notch-and-ambient-status]], [[observability-and-truth-card]], [[../concepts/three-layers-of-attention]]):
- **Notch in listening state** = foreground intent (you're looking at it briefly to issue a task)
- **Notch in processing state** = peripheral truth (progress arc around perimeter, you're working in another app)
- **Activity pane** = on-demand depth (forensic detail when you click in)

The capsule and notch are *one surface in different states*, not two separate UIs. See [[user-story-and-flow]] for the full M4 happy-path walkthrough.

## Inspirations

- **Wispr Flow** — the interaction model template (hold-to-speak, floating capsule, brief transcript-before-commit window). See [[inspirations-interface-and-notch]].
- **Pawscript hackathon** — taste line and verification ethos. See [[pawscript-lessons-applied]].
- **Strava / Apple Fitness / Linear** — completion delight references. See [[completion-delight]].

## Key Decisions

- 2026-04-29: One-liner locked as "Wispr Flow's mic, but for executing tasks." Frames the product to anyone in 5 seconds.
- 2026-04-29: Taste line locked as "agent says 'done' only when truth on disk says it is" — drives the verification architecture.

## Open Questions

- What's *the* clip in the demo video? The single 8-second moment that sells the vision. Until named, M3-M4 work doesn't have a target. See [[open-questions-and-decisions]].

## Gotchas

- Earlier drafts called this "Mint Agent" — that name belongs to Workflow Recorder. Use `agent-uses-computer` to avoid brand collision.

## Sources

- [[../../README]]
- [[../../docs/THINKING]] §0, §0b
- [[../../docs/INSPIRATIONS]] (quotes/principles)
