---
topic: Inspirations — Interface & Notch
last_compiled: 2026-04-29 (recompile r2)
sources_count: 2
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Inspirations — Interface & Notch

## Summary [coverage: high — 2 sources]

Catalog of interface patterns shaping the notch (the single surface — see [[notch-and-ambient-status]]), the activity pane, the completion-delight beat, the observability rendering, and the safety dialog. **Four load-bearing references for the post-LD-2 single-surface design:** **iOS Dynamic Island** (the canonical three-state metaphor we adopted wholesale), **DynamicNotchKit / boring.notch** (Mac implementations of the notch surface), **Wispr Flow** (the hold-to-speak ritual that maps onto the notch's listening state), and **Clicky** (cursor-anchored AI buddy — alternative anchoring pattern + voice + ScreenCaptureKit).

Plus: Strava / Apple Fitness / Linear (completion delight), Vercel / GitHub Actions (observability rendering), Cowork / 1Password / macOS native (permission UX).

## Current State [coverage: medium — 2 sources]

- 12+ interface references catalogued in INSPIRATIONS.md across input / ambient / completion / observability / safety / aesthetic
- Visual / aesthetic section still empty — drop screenshots there
- Notch implementation library still TBD (DynamicNotchKit vs lift-from-boring.notch vs companion-notch)
- Clicky added this round as cursor-anchored alternative pattern + worker architecture reference

## Architecture & Code

Pattern → application mapping (post-LD-2 reorganization):

| Pattern | Source | Where it applies |
|---|---|---|
| Notch as Live-Activity surface | DynamicNotchKit | [[notch-and-ambient-status]] (M3) |
| Hover-to-expand / multi-slot routing | boring.notch | M3 notch interactions |
| Three-state model (compact/expanded/minimal) | iOS Live Activities | M3 notch state machine |
| Notch grows downward into capsule shape | iOS Dynamic Island | M3 listening state |
| Hold-to-speak ritual | Wispr Flow | M4 listening state |
| Audio waveform during recording | Wispr Flow | M4 capsule listening state |
| Transcript-before-commit window (~500ms) | Wispr Flow | M4 capsule processing state |
| Cursor-anchored "buddy" UI (alternative) | Clicky | Considered alternative; not chosen — notch is the primary surface |
| ScreenCaptureKit perception | Clicky | M5+ if we add screen-aware features |
| Cloudflare Worker as proxy/billing | Clicky | M6+ marketplace pattern |
| Completion as peak experience | Strava | [[completion-delight]] |
| Subtle particle + sound | Apple Fitness close-rings | M3 notch completion expand |
| Quiet > loud transitions | Linear | M2 activity pane card transitions |
| Live log + final result card | Vercel | [[observability-and-truth-card]] dual rendering |
| Named stages, independent logs | GitHub Actions | M2 truth card stage rendering |
| Two-mode permission toggle | Claude Cowork | LD-3 — [[safety-and-permissions]] |
| Three-option permissions | macOS native | Confirm dialog UX |
| Confirm-with-context dialog | 1Password | Destructive-action confirm |

## Inspirations

### Input Surface (now mostly the notch's listening state)

**Wispr Flow** (wisprflow.ai) — the *ritual* of pressing a global hotkey and a small capsule appearing where your attention goes. Audio waveform during recording. Transcript flashes briefly before commit so you can cancel a misheard input. Steal: hold-to-speak interaction, transcript-before-dispatch window. **Note:** post-LD-2, the "capsule" is the notch's expanded-downward listening state — same interaction, different surface.

**Clicky** (Farza, github.com/farzaa/clicky + local `Coding/clicky/`) — "AI teacher that lives as a buddy next to your cursor — sees screen, talks, points at stuff." Open-source. macOS 14.2+ / Xcode 15+ / Cloudflare Worker. Stack: Anthropic + AssemblyAI + ElevenLabs + ScreenCaptureKit. Steal: voice + screen combination, ScreenCaptureKit perception layer, Worker-as-proxy pattern (productize without exposing keys), "buddy" framing rather than "agent" (softer mental model). Watch-out: different category — Clicky points and explains; we execute and verify.

### Ambient Status (the notch surface — primary M3 inspiration cluster)

**iOS Live Activities / Dynamic Island** (developer.apple.com/design/HIG/live-activities) — compact / expanded / minimal states for ongoing tasks. Designed exactly for "in progress, not yet done." **Adopted wholesale for the notch state machine (LD-2).**

**DynamicNotchKit** (github.com/MrKai77/DynamicNotchKit) — turns the MacBook notch into a Live-Activity-style surface without window chrome. Expand/collapse animations, content slots. Lean: try first for M3 implementation.

**boring.notch** (TheBoredTeam, 8.8k⭐, GPL-3.0, SwiftUI monolith) — hover-triggered expansion, multi-slot content system, vibrant visualizer tied to live audio data, fake-notch rendering for non-notch displays, XPC helper daemon for privileged ops. Watch-out: monolith not library, GPL-3.0 (copy-as-reference). Steal: hover-to-expand, multi-slot architecture, visualizer pattern (replace audio data with agent-step-stream), fake-notch fallback pattern.

**NotchNook** (paid app, lo.cafe/notchnook) — content modes (clipboard, music, AirDrop). Validates notch as real surface. Steal: notch-as-drawer idea.

### Completion Delight

**Strava workout summary card** — completion is the peak, not a checkpoint. Steal: treat completion card as the reward, not a status update.

**Apple Fitness close-the-rings** — small animation + sound = real dopamine. Steal: subtle particle/glow on completion, small confirmation sound.

**Linear "issue resolved"** — quiet, satisfying. Strikethrough + green check + smooth move out of view. Steal: quiet > loud. Polish in small motion, not big celebration.

### Observability

**Vercel deployment logs** — live log stream + final result card. Failures surface with the exact line that broke. Steal: dual rendering pattern.

**GitHub Actions workflow runs** — explicit stages, each with own log + status, drill-in possible. Steal: named stages with independent logs.

**Cowork Progress panel** — subtask checklist rendered live ("1. Fetch → 2. Save → 3. Verify"). Steal: Truth Strip rendering (LD-5).

### Safety / Permission UX

**Claude Cowork two-mode toggle (LD-3 wholesale)** — "Ask before acting" / "Act without asking" with hand vs warning icons, per-connection scoping. See [[safety-and-permissions]].

**macOS native permission prompts** — three-option pattern (allow once / always / never). Steal: three options.

**1Password confirm-with-context** — explains *why* it's asking, shows literal command + affected paths + "what could go wrong." Steal: dialog content shape.

## Key Decisions

- 2026-04-29 (LD-2): Notch is the canonical capsule surface. iOS Dynamic Island metaphor wholesale. Drops separate floating-capsule design (see [[capsule-and-floating-ui]] historical record).
- 2026-04-29: Wispr Flow remains the canonical interaction model — hold-to-speak ritual, waveform, transcript-cancel window — but now plays out on the notch surface, not a bottom-center capsule.
- 2026-04-29: Completion delight follows Linear's "quiet > loud" — not Strava's "celebration." Strava's the reward framing, Linear's the motion.
- 2026-04-29: Clicky added as cursor-anchored alternative + worker-as-proxy + ScreenCaptureKit reference. Worth investigating before M3-M4.

## Open Questions

- Custom completion sound or system default?
- Does the notch hover-to-expand on M3, or only on completion fire? (boring.notch does both.)
- Visual / aesthetic direction — no references dropped yet.
- Cursor-anchored "buddy" pattern (Clicky) vs notch — is there a place for both? (E.g. notch for ambient, cursor-tooltip for in-task hints.) Defer to M5+.

## Gotchas

- boring.notch is GPL-3.0. Copy-as-reference, not direct embed.
- Wispr Flow is closed-source — interaction inspo only, no code.
- Clicky's worker setup uses three vendor APIs (Anthropic / AssemblyAI / ElevenLabs) — borrow the proxy pattern, but don't assume the same vendor mix maps onto Mint's needs.
- Post-LD-2, the term "capsule" in this article means the *notch's expanded-downward listening state*, not a separate floating window. Don't conflate.

## Sources

- [[../../docs/INSPIRATIONS]] (all interface sections, including Clicky entry)
- [[../../docs/THINKING]] §2 (LD-2, LD-3), §11
