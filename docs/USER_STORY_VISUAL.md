# User Story — Visual Storyboard

> Storyboard for the M4 happy-path user story. Companion to [`THINKING.md`](THINKING.md) §11.
> Updated 2026-04-29 (m) for **LD-2-revised**: capsule for input (bottom-center), notch for ambient status (top, hardware-notch Macs only).

---

## Frame 1 — Idle

Sumant working in Cursor. Mint is invisible.

```
─────────────────╮      ╭──────────────── ← top of screen (system notch)
                 │      │
                 ╰──────╯

┌────────────────────────────────────────────────────────┐
│ Cursor — main.swift                                    │
│                                                        │
│  func computeBalance() {                               │
│     let total = items.reduce(0, +) ▌ ← cursor here     │
│  }                                                     │
└────────────────────────────────────────────────────────┘

                                                          ← no Mint UI
```

---

## Frame 2 — Holds ⌥Space → capsule fades in at bottom

Cursor keeps focus. Capsule appears bottom-center of active screen. Waveform animates with voice.

```
─────────────────╮      ╭────────────────
                 │      │
                 ╰──────╯

┌────────────────────────────────────────────────────────┐
│ Cursor — main.swift                  (still focused)   │
│     let total = items.reduce(0, +) ▌                   │
└────────────────────────────────────────────────────────┘



              ╭──────────────────────╮
              │ 🎙  ░▁▃▅▇▆▃░         │   ← capsule, bottom-center
              ╰──────────────────────╯       NSPanel non-activating

💬 "Find the three largest files in my Downloads folder
    and zip them."
```

---

## Frame 3 — Releases ⌥Space → transcript flashes 500ms

Esc cancels. He doesn't press it.

```
─────────────────╮      ╭────────────────
                 │      │
                 ╰──────╯



              ╭──────────────────────────────────────╮
              │ "Find the three largest files in my   │ ●
              │  Downloads folder and zip them."      │  pulse
              │                          Esc to cancel│
              ╰──────────────────────────────────────╯
```

---

## Frame 4 — Capsule fades. Notch shows progress arc.

Sumant goes back to typing. Two surfaces, two roles.

```
                  ╭⌒⌒⌒⌒⌒⌒╮
─────────────────╮        ╭────────────────  ← thin progress arc
                ╱│        │╲                   curving around notch
               ╱ ╰────────╯ ╲                  (Apple Watch ring style)
                ╲──────────╱

┌────────────────────────────────────────────────────────┐
│ Cursor — main.swift                                    │
│     let total = items.reduce(0, +)                     │
│     return total - discount ▌ ← typing again           │
└────────────────────────────────────────────────────────┘

              (capsule has faded — its job is done)
```

**On non-notch displays** (external monitor, Mac mini, older MacBook):

```
                                                  ╭──────╮
                                                  │ ◐ ◑  │ ← menu-bar icon
                                                  ╰──────╯   spinning glyph

┌────────────────────────────────────────────────────────┐
│ Cursor — same task running, surfaced via menu bar      │
└────────────────────────────────────────────────────────┘
```

---

## Frame 5 — Arc fills as task progresses (peripheral glance)

```
                  ╭━━━━━━━━━━╮
─────────────────╮            ╭────────────────
                ┃│            │┃   ← arc thickening
                ┃╰────────────╯┃     filling clockwise
                 ╲            ╱
                  ━━━━━━━━━━

                ~4 seconds elapsed
```

---

## Frame 6 — Notch expands briefly. Truth + sound. Holds 2s.

```
─────────────────╮      ╭────────────────
                 │      │
                 ╰──────╯
   ┌──────────────────────────────────────────────────┐
   │  ✓  Zipped 3 files (2.4 MB)                      │
   │     largest.zip                          [Reveal]│
   └──────────────────────────────────────────────────┘

   🔔 *chime* (subtle)

   Sumant didn't have to look. He keeps typing.
```

**Non-notch fallback** = native macOS notification:

```
   ┌─────────────────────────────────────────┐
   │ 🟢 Mint                          now    │
   │ ✓ Zipped 3 files (2.4 MB)               │
   │ largest.zip          [Reveal]  [Dismiss]│
   └─────────────────────────────────────────┘
```

---

## Frame 7 — Idle again

```
─────────────────╮      ╭────────────────
                 │      │
                 ╰──────╯  ← invisible Mint, just the system notch
```

---

## Curious? — Click menu bar Mint icon → activity pane drops down

```
   ⌘ Mint  ◐ Now  ⚙
   ┌──────────────────────────────────────────────────────────┐
   │ ▾ Just now                                              │
   │ ┌──────────────────────────────────────────────────────┐│
   │ │ ✓ Find largest files          0.4s                  ││
   │ │ ✓ Build zip archive           3.7s                  ││  ← Truth Strip
   │ │ ✓ Verify archive              0.1s                  ││
   │ ├──────────────────────────────────────────────────────┤│
   │ │ "Find the three largest files in my Downloads        ││
   │ │  folder and zip them."                               ││
   │ │                                                      ││
   │ │ Prompt sent → Claude Code  (expand ▸)                ││
   │ │ Tool calls (8)             (expand ▸)                ││
   │ │                                                      ││
   │ │ Output: ~/Downloads/largest.zip      [Reveal]        ││
   │ │                                                      ││
   │ │              8 steps · 4.2s · 96% reliability        ││
   │ └──────────────────────────────────────────────────────┘│
   │                                                          │
   │ ▸ Earlier today                                          │
   │   ✓ Convert report.pdf → report.docx       2 hr ago     │
   │   ⚠ "Open email and reply..." (refused)    3 hr ago     │
   │                                                          │
   │                              Refused tasks · Settings    │
   └──────────────────────────────────────────────────────────┘
```

---

## Honest failure — "Open email and reply..." → no recipe matches

**On notch Mac:**

```
─────────────────╮      ╭────────────────
                 │      │
                 ╰──────╯
   ┌──────────────────────────────────────────────────┐
   │  ⚠  I don't run that kind of task yet —          │
   │     would need to control Mail.app, not safe yet.│
   │     Saved your idea.                             │
   └──────────────────────────────────────────────────┘

   (amber, holds longer than success — ~4s)
```

**Non-notch Mac:** native amber notification with the same content.

---

## The whole flow — sequence diagram

```
Sumant       Capsule      Notch/MenuBar    AgentRunner    Claude Code
  │            │              │                 │               │
  │ hold ⌥Space│              │                 │               │
  ├───────────▶│              │                 │               │
  │            │ fade in      │                 │               │
  │            │ start audio  │                 │               │
  │            │              │                 │               │
  │ "find 3..."│              │                 │               │
  ├ ─ ─ ─ ─ ─ ▶│              │                 │               │
  │            │              │                 │               │
  │ release    │              │                 │               │
  ├───────────▶│              │                 │               │
  │            │ transcribe   │                 │               │
  │            │ flash 500ms  │                 │               │
  │            │ (Esc window) │                 │               │
  │            │              │                 │               │
  │            │ fade out ────┼────dispatch────▶│               │
  │            │              │                 ├──────────────▶│
  │            │              │                 │               │
  │ ⌨ Cursor   │              │ arc starts      │               │
  │            │              │                 │ ◀ tool call ──┤
  │            │              │ arc fills       │ ◀ tool call ──┤
  │            │              │                 │ ◀ file write ─┤
  │            │              │                 │ ◀ completion ─┤
  │            │              │                 │               │
  │            │              │                 ├ verify on disk│
  │            │              │                 │  (3 files? ✓) │
  │            │              │                 │               │
  │            │              │ ◀ ─verified ─ ─ ┤               │
  │            │              │ expand "✓ done" │               │
  │            │              │ 🔔 chime        │               │
  │ glances    │              │                 │               │
  │            │              │ collapse 2s     │               │
  │            │              │                 │               │
  │ keeps      │              │ idle            │               │
  │ typing     │              │                 │               │
  ▼            ▼              ▼                 ▼               ▼
```

---

## Surface roles (LD-2-revised)

| Surface | Role | Lifetime in a task |
|---|---|---|
| **Capsule** (NSPanel, bottom-center) | Input ritual | hotkey-down → release+dispatch → fade out |
| **Notch arc** (or menu-bar glyph on non-notch) | Ambient progress | dispatch → completion |
| **Notch expand** (or native notification on non-notch) | Truth result + delight | completion (~2s) |
| **Activity pane** (menu-bar dropdown) | Forensic depth | always available, always optional |

Two surfaces serving three attentional functions: foreground intent (capsule), peripheral truth (notch), on-demand depth (pane).
