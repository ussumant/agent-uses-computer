---
topic: User Story & Flow
last_compiled: 2026-04-29 (new, recompile r2)
sources_count: 1
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# User Story & Flow

## Summary [coverage: high — 1 source]

The locked M4 happy-path walkthrough — the spec all milestones serve. Hold ⌥Space → speak task → release → notch shows progress arc → notch expands briefly with truth result + sound → collapse. If user looks: activity pane shows Truth Strip (3 ticks for the recipe contract subtasks) + transcript + prompt sent + tool calls + artifact path + metrics. Honest refusal for unsupported tasks: "No recipe for that task — see app for details."

This 30-second loop is the demo that lives or dies the project. Every architectural decision (notch-as-capsule, recipe-as-contract, Cowork permission UX, Truth Strip rendering) ladders up to making this loop reliable, polished, and observable.

## Current State [coverage: medium — 1 source]

- Story locked 2026-04-29 (LD-7). All milestones now scoped against this.
- 8 architectural pressure points identified (see table below) — each forces a specific implementation choice.
- M1 = the truth loop CLI version of this flow (no UI). M2 = pane. M3 = notch. M4 = voice.

## Architecture & Code

### The 30-second loop (M4 happy path)

**Setup (one-time, day of install):**
1. Download Mint from a DMG, first launch
2. Onboarding panel runs `mint doctor` preflight — ✓/✗ for mic, Claude Code installed, soffice, network
3. All green → "Hold ⌥Space anywhere to give Mint a task" — notch capsule does a brief teach-moment expand at top-center

**The moment:**
1. User in Cursor, mid-flow on something else
2. Holds ⌥Space → notch grows downward into capsule shape, mic icon pulses, waveform animates with voice level
3. Speaks: "Find the three largest files in my Downloads folder and zip them"
4. Releases ⌥Space → capsule shrinks to notch shape, transcript flashes briefly at bottom edge for ~500ms (Wispr cancel window), then notch shows progress arc around perimeter
5. User's attention back in Cursor, sees progress arc peripherally
6. ~4 seconds pass, progress arc completes, notch briefly expands downward — *"✓ Zipped 3 files (2.4 MB) — `largest.zip`"* — Reveal affordance, subtle confirmation sound, hold 2s, collapse
7. User didn't have to look. Knows it worked.

**The "is it really working?" check:**
- Click Mint menu-bar icon → activity pane drops down
- Top of pane: just-completed task as a card
- **Truth Strip** at top: 3 ticks for recipe's contract subtasks (Find largest → Zip → Verify), each with elapsed time
- Below: full transcript, prompt actually sent to Claude Code, every tool call streamed (collapsed by default), artifact path with "Reveal in Finder"
- Bottom-right: "8 steps · 4.2s · 96% success rate (24/25 runs)" metric strip

**The honest failure:**
- User tries: "Open my email and reply to the latest one with 'Got it, will do.'" → no recipe matches
- Notch shows ⚠️ "No recipe for that task — see app for details"
- Activity pane card explains: "I only run verified tasks. This one would need GUI control of Mail.app, which I don't do yet. Saved to ideas/"
- Honest. Specific. Not a black box.

### 8 architectural pressure points the story forces

| # | Moment | What it forces | Owned by |
|---|---|---|---|
| 1 | Onboarding doctor check | `mint doctor` as testable CLI command (steal from open-codex) | M1 [[architecture-truth-loop]] |
| 2 | Hotkey + non-stealing notch expand | Global hotkey infra + notch state machine. **No `NSPanel` needed.** | M3 [[notch-and-ambient-status]] |
| 3 | Live waveform in notch | Audio capture pipeline running while hotkey held, not after release | M4 [[voice-and-input]] |
| 4 | Transcript-confirm window | 500ms delay between transcript and dispatch — explicit cancel (Esc) | M4 [[voice-and-input]] |
| 5 | Notch progress arc while pane closed | Notch surface bound to same `TaskState` as activity pane — *not three independent UIs* | M2/M3 [[notch-and-ambient-status]] [[../concepts/three-layers-of-attention]] |
| 6 | Notch completion expand | Verifier result drives notch state, sound bound to it. **Notification only fires after verifier passes.** | M3 [[completion-delight]] |
| 7 | Activity pane Truth Strip | Recipe contract subtasks rendered live as task runs (Cowork-style) | M2 [[observability-and-truth-card]] [[recipes-and-verifiers]] |
| 8 | "No recipe" honest refusal | `IntentMatcher` returns `unknown` cleanly + UI knows how to render | M1 + M2 [[architecture-truth-loop]] |

### The killer demo line (LD-6)

"smolagents fails our exact brief task ~50% with 4× token variance. Here's how we get to 96% reliability with 100× less compute."

Numbers: smolagents data from screenshots in `docs/inspirations/images/`. Our 96% is the M1 definition-of-done target.

### How M1 maps onto this story

M1 has *no UI* — but the story's underlying state and verification are all M1's job. M1 produces the TaskEvents, recipe matches, contract verification, truth card data. M2 wraps it in a pane. M3 wraps it in a notch. M4 wraps it in voice. **The loop that lives or dies on demo day is built bottom-up — M1 is where reliability is forged.**

## Inspirations

- **Wispr Flow** — the hotkey + transcript-confirm-window template (moments 2, 3, 4)
- **iOS Dynamic Island / Live Activities** — the notch state model (moments 2, 5, 6)
- **Cowork Progress panel** — the Truth Strip rendering (moment 7)
- **Strava completion summary / Linear "issue resolved" / Apple Fitness rings** — the completion expand + sound (moment 6) — see [[completion-delight]]
- See [[inspirations-interface-and-notch]] and [[inspirations-cua-prior-art]] for full catalogs.

## Key Decisions

- 2026-04-29 (LD-7): User story locked as the M4 happy path. All milestones scoped against this single 30-second loop.
- 2026-04-29: 8 architectural pressure points identified; each maps to a topic article that owns its implementation.
- 2026-04-29 (LD-6): Killer demo line locked.

## Open Questions

- Hackathon timebox? **Still unanswered — the user story implies M4 by demo day; we need this answered to plan rehearsals.**
- Live demo or video submission? Story's "user in Cursor mid-flow" framing reads better in a video.
- The "single 8-second clip" within the 30-second loop — likely the notch progress-arc → expand-with-truth sequence (moments 5-6).

## Gotchas

- Don't claim the story is "done" until all 8 pressure points have working implementations. Each is a checkpoint.
- The story's failure path (the email/Mail.app refusal) is *load-bearing for trust* — without it, the product looks like vapor when judges poke.
- The 96% number is a target, not a guarantee. M1 must actually pass the 50-run test for the demo line to be honest.

## Sources

- [[../../docs/THINKING]] §11 (full walkthrough), §2 (LD-6, LD-7)
