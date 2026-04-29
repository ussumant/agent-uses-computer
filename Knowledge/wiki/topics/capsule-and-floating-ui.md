---
topic: Capsule & Floating UI (superseded — kept as historical record)
last_compiled: 2026-04-29 (recompile r2)
sources_count: 2
status: superseded
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
superseded_by: notch-and-ambient-status
superseded_on: 2026-04-29 (LD-2)
---

> **⚠️ This article is superseded by [[notch-and-ambient-status]] as of 2026-04-29 (LD-2).**
> The bottom-center floating capsule design described below was replaced by the **notch-as-capsule (Dynamic Island)** model — one surface, four states. `FloatingMicView`, `NSPanel`, position-on-screen logic, and draggable behavior are all out of scope.
>
> Body kept as historical record / inspiration snapshot of the original UI plan. Do not implement what's described here. Read [[notch-and-ambient-status]] for the current design.

# Capsule & Floating UI

## Summary [coverage: medium — 2 sources]

The capsule is the *foreground intent* surface — a small floating pill (~120×40) that appears via global hotkey, accepts input (text M3, voice M4), and dispatches the task. Wispr Flow is the explicit interaction model: hold-to-speak, audio waveform, transcript-before-commit window.

Built on `NSPanel` with `.floating` level + `nonactivatingPanel` style mask so it never steals focus from the active app. Three visual states: idle (dim mic icon), listening (animated waveform), thinking (subtle pulse). Lives bottom-center of active screen by default, draggable.

## Current State [coverage: medium — 2 sources]

- M3 milestone target. Built on M2's app shell.
- Text-input first (M3), voice added in M4 — the capsule UX is locked before voice complicates it
- Global hotkey via `Carbon` `RegisterEventHotKey` (default proposal: `⌥Space` hold)

## Architecture & Code

**Capsule states (CapsuleStateMachine):**
- `idle` — dim mic icon, capsule hidden or minimal
- `input` — text field shown, waiting for input (M3)
- `listening` — recording audio, waveform animating (M4)
- `processing` — transcript visible briefly, then dispatch
- `done` — collapse back to idle (truth surfaces in notch + activity pane)
- `error` — clear remediation message, back to idle on dismiss

**Window properties:**
- `NSPanel` with `.floating` level + `nonactivatingPanel` style mask — doesn't steal focus
- Default position: bottom-center of active screen
- Draggable by user
- Disappears on Esc or task dispatch

Files (planned):
- `app/.../FloatingMicView.swift` (M3)
- `app/.../HotkeyManager.swift` (M3)
- `app/.../CapsuleStateMachine.swift` (M3)

## Inspirations

- **Wispr Flow** — the entire interaction template. The *ritual* of pressing a global hotkey and a small capsule appearing exactly where your attention goes. Audio waveform during recording. Transcript flashes briefly before commit so you can cancel a misheard input. See [[inspirations-interface-and-notch]].

## Key Decisions

- 2026-04-29: Text-input first (M3), voice second (M4). Locks the capsule UX before voice complicates it. Demo-day fallback: type if Whisper flakes.
- 2026-04-29: `NSPanel` `nonactivatingPanel` mask — capsule never steals focus from the active app.

## Open Questions

- **Transcript confirm window?** ~500ms before auto-dispatch so user can Esc a misheard task. Lean: yes, ship it.
- Default hotkey: `⌥Space` hold? Conflicts with Spotlight if tapped vs held. Settings to customize in M5.
- Draggable position remembered across sessions?

## Gotchas

- `nonactivatingPanel` mask is non-obvious — without it the capsule steals focus and breaks the "doesn't interrupt my work" feel.
- Global hotkey APIs on macOS have changed across versions — `Carbon`'s `RegisterEventHotKey` is the durable choice.

## Sources

- [[../../docs/THINKING]] §0a, §6 (M3 section)
- [[../../docs/INSPIRATIONS]] (Input Surface section)
