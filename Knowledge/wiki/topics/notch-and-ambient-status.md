---
topic: Notch & Ambient Status
last_compiled: 2026-04-29 (recompile r2)
sources_count: 3
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Notch & Ambient Status

## Summary [coverage: high — 3 sources]

**The notch IS the capsule.** One surface, four states, modeled on iOS Dynamic Island. Earlier drafts had a separate bottom-center floating capsule + top notch as two surfaces; that's been collapsed (LD-2, 2026-04-29). The notch handles input, ambient progress, and completion delight as one continuous state machine.

This drops the entire `FloatingMicView` / `NSPanel` / position-on-active-screen / draggable-behavior surface. M3's scope collapses from "capsule + hotkey + notch separately" to "one `NotchView` with a state machine + global hotkey." Less code, faster ship, cleaner mental model.

For Macs without a hardware notch (external monitors, pre-2021 MacBooks, Mac Mini, etc.): software-rendered "fake notch" rectangle at top-center — boring.notch already does this; we lift the pattern.

## Current State [coverage: medium — 2 sources]

- LD-2 locked: notch IS the capsule
- Implementation library still TBD (DynamicNotchKit vs. lift-from-boring.notch vs. user's own `Coding/companion notch/`)
- M3 milestone scope updated in [[milestones-and-scope]]
- Architecture survives: same underlying `TaskState` from `AgentRunner` drives the notch's visual state

## Architecture & Code

### Four states of one surface

```
─── notch idle ──────────────────────────────────────
                    ▾ (just the system notch, no Mint visual)

─── notch listening (hotkey held) ────────────────────
              ╭───────────────╮
              │  🎙 ░▁▃▅▇▆▃░  │   ← notch grows downward into a capsule
              ╰───────────────╯       waveform inside, your voice level

─── notch processing (running task) ──────────────────
                    ▾                  ← shrinks back to notch shape
                  (◠‿◠)                  but with progress ring around its
                    ▾                    perimeter (circular/elliptical arc)

─── notch done ──────────────────────────────────────
              ╭───────────────────────╮
              │ ✓ Zipped 3 files       │  ← notch expands again briefly
              │   2.4 MB · Reveal       │     to surface the truth result
              ╰───────────────────────╯     then collapses

─── notch error ─────────────────────────────────────
              ╭───────────────────────╮
              │ ⚠ No recipe for that   │  ← amber expansion, holds longer
              ╰───────────────────────╯
```

### State machine

```
        idle ──────hotkey down──────▶ listening
         ▲                                 │
         │                          hotkey up + transcript
         │                                 ▼
         └◀── done/error ────── processing (progress ring)
                                          │
                                  verifier returns
                                          │
                                       done (or error)
```

All four states bind to the same `TaskState` published from `AgentRunner`. The activity pane and notch are different views of one model — never separate state. See [[../concepts/three-layers-of-attention]].

### Implementation paths (one of three)

1. **DynamicNotchKit** (github.com/MrKai77/DynamicNotchKit) — Swift library, smaller surface, expand/collapse animations, content slots. Lean: try first. Validate "expand-downward into capsule" animation works.
2. **boring.notch lift** — full control, GPL-3.0 (copy-as-reference). Has hover-to-expand, multi-slot routing, viz pattern, XPC helper for privileged ops. Use if DynamicNotchKit hits walls.
3. **`Coding/companion notch/`** — user's own existing Swift Package. Local SwiftPM dep from `app/`. Should be evaluated first as a free dependency.

### Non-notch display fallback

Software-rendered rectangle at top-center mimicking the notch shape. Visually identical to users on non-notch displays. boring.notch already does this — lift the pattern.

Files (planned):
- `app/.../NotchView.swift` (M3) — handles all 4 states
- `app/.../NotchStateMachine.swift` (M3)
- `app/.../FakeNotchOverlay.swift` (M3) — for non-notch displays
- `app/.../HotkeyManager.swift` (M3)

### What's been deleted from the plan

- `FloatingMicView.swift` — gone
- `NSPanel` `nonactivatingPanel` mask — gone
- Position-on-active-screen logic — gone
- Draggable capsule behavior — gone
- Bottom-center positioning — gone
- "Capsule + notch as two surfaces" architecture — gone (see [[capsule-and-floating-ui]] for historical context — that article is now about the deleted-floating-capsule design, kept as inspiration record)

## Inspirations

See [[inspirations-interface-and-notch]] for full prior-art catalog. Highlights for the notch-as-capsule decision:

- **iOS Live Activities / Dynamic Island** — the canonical reference. compact / expanded / minimal three-state model, designed exactly for "in progress, not yet done." Steal: the metaphor wholesale.
- **DynamicNotchKit** — Swift library that turns the notch into a Live-Activity-style surface. Lean: try first.
- **boring.notch** (TheBoredTeam, 8.8k⭐, GPL-3.0) — hover-to-expand pattern, multi-slot architecture, viz tied to live data, fake-notch rendering for non-notch displays.
- **NotchNook** (paid, inspo only) — content modes (clipboard, music, AirDrop). Validates notch as a real surface, not gimmicky.
- **Cowork Progress panel** — bottom inspiration for what the *expanded* state shows during execution: Truth Strip checklist of contract subtasks ticking through.

## Key Decisions

- 2026-04-29 (LD-2): Notch IS the capsule. Drops `FloatingMicView`, `NSPanel`, position logic, draggable behavior. M3 collapses to one NotchView + state machine + hotkey.
- 2026-04-29: Three-state model from iOS Live Activities (compact / expanded / minimal) borrowed wholesale.
- 2026-04-29: Software-rendered fake notch on non-notch displays, lifting boring.notch pattern.
- 2026-04-29: Reuse `Coding/companion notch/` as local SwiftPM dep where applicable.

## Open Questions

- Final library pick (DynamicNotchKit vs boring.notch lift vs companion-notch) — defer to M3 prototyping.
- Replace boring.notch's audio visualizer with an "agent-step-stream viz" (subtle pulse per tool call)?
- Notch-expand-downward animation: does DynamicNotchKit support it natively, or do we need to layer SwiftUI animation on top?
- For non-notch displays: identical visual, or simpler bottom-center fallback as a separate path?

## Gotchas

- boring.notch is GPL-3.0 — copy-as-reference, not direct embed unless we're OK with that license downstream.
- The state machine must live in `cli/` (M1) and only the *view* in `app/` (M3). Otherwise we re-couple state and UI.
- "Notch is always there" is only true for hardware-notch Macs — fake-notch must ship for the feature to work universally.

## Sources

- [[../../docs/THINKING]] §2 (LD-2), §11 (user story walkthrough), §10a
- [[../../docs/INSPIRATIONS]] (Ambient Status section, Input Surface section)
- [[../../docs/research/codex-vs-claude-cowork]] (background on Cowork-style live rendering)
