---
topic: Milestones & Scope
last_compiled: 2026-04-29 (recompile r2)
sources_count: 3
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Milestones & Scope

> V1 note: this article captures the pre-implementation Mint vision and milestone map. For the submitted assignment app, use `README.md`, `docs/M1_ARCHITECTURE.md`, and `docs/V1_vs_VISION.md` as source of truth.

## Summary [coverage: high — 3 sources]

Six compounding milestones. Each is a real shippable product. The next *wraps* the previous — no throwaway code (see [[../concepts/protocols-as-time-travel]]). M1 is "prove the assignment is achievable" (CLI binary with 3 verified L2 recipes). M4 is the hackathon submission target (voice). M5+ is post-hackathon hardening and Mint marketplace tie-in.

**M3 scope shrunk this round (LD-2):** notch IS the capsule. M3 collapses from "capsule + hotkey + notch separately" to "one `NotchView` with a state machine + global hotkey." `FloatingMicView`, `NSPanel`, position-on-screen logic, and draggable behavior are all out of scope.

The brief (Project 1): build a minimal macOS agent for natural-language → action. Three reference tasks (≥2 required, 3 = bonus): find largest files + zip; PDF→DOCX; HN top headlines → markdown. Deliverables: runnable repo, README, demo video.

## Current State [coverage: high — 2 sources]

- **M1 active.** All design locked, no Swift code yet.
- M2-M6 sequenced and scoped. None started.
- Compounding architecture means M2 imports M1 as SwiftPM module, M3-M4 layer on top.
- M3 simplified by LD-2 (single-surface notch).
- M4 is hackathon submission target — timebox still TBD (open question, blocks rehearsal planning).

## Architecture & Code

| Milestone | Ships | New code | Reuses |
|---|---|---|---|
| **M1** | `mint` CLI binary, 3 verified L2 recipes, `mint doctor` | `AgentRunner`, `CLIExecutor` protocol + `ClaudeCodeExecutor`, `EventStreamParser`, `SafetyClassifier` (pattern allowlist), `WorkspaceManager`, `TaskStore`, `Recipe` (L2) + 3 recipes, `ArtifactContract`, `Verifier`, `IntentMatcher` + `RegexMatcher`, `Doctor` | — |
| **M2** | SwiftUI menu-bar app, activity pane with **Truth Strip** rendering live contract subtasks (LD-5) | `MenuBarExtra` app, `ActivityPaneView`, `TaskCard`, `TruthStripView`, `ConfirmDialogView` (with Cowork two-mode toggle from LD-3) | All of M1, unchanged |
| **M3** | **Single notch surface** with 4 states (idle/listening/processing/done/error), global hotkey, fake-notch fallback for non-notch displays | `NotchView` (handles all states), `NotchStateMachine`, `FakeNotchOverlay`, `HotkeyManager` | M1+M2, unchanged |
| **M4** ⬅ hackathon | Hold-to-speak via OpenAI Whisper API. Live audio waveform inside notch-expanded-as-capsule. Transcript-confirm window (~500ms). | `AudioCapture`, `Transcriber` protocol + `OpenAIWhisperTranscriber` | M1+M2+M3, unchanged |
| **M5** | Hardening, alternate executors/transcribers, Cowork-style settings UI with two-mode permission toggle | `LocalWhisperTranscriber`, `CodexExecutor`, `PermissionSettingsView`, SQLite persistence | All previous |
| **M6** | Shareable recipes (Mint marketplace), MCP-server-as-executor surface | User-defined recipes + verifiers, MCP server export | All previous |

**M1 done = this passes:**
```bash
for i in {1..50}; do mint run "find 3 largest files in ~/Downloads and zip them"; done
# All 50 produce truth cards. Failures are typed. No zombie state.
```
Same loop for the other two recipes. The 96% target in the killer demo line (LD-6) is keyed off this. See [[recipes-and-verifiers]] and [[user-story-and-flow]].

**Explicitly NOT in M1:** UI, menu bar, capsule, notch, voice, persistence beyond JSON, multi-task concurrency, open-ended task support, Codex executor.

**M3 scope clarification (LD-2 update):**
- ✅ One `NotchView` with 4-state machine
- ✅ Global hotkey
- ✅ Fake-notch overlay for non-notch displays
- ❌ NOT: bottom-center floating capsule (deleted from plan)
- ❌ NOT: NSPanel `nonactivatingPanel` mask (deleted)
- ❌ NOT: position-on-active-screen logic (deleted)
- ❌ NOT: draggable behavior (deleted)

## Inspirations

- **Pawscript lesson — narrow the demo path:** M1 promises three reliable task families, not "any task." See [[pawscript-lessons-applied]].
- **iOS Dynamic Island / Live Activities** — single-surface notch model that makes M3 simpler. See [[notch-and-ambient-status]].
- **Cowork two-mode permission toggle** — locks M2's `ConfirmDialogView` design. See [[safety-and-permissions]].
- **Cowork Progress panel** — locks M2's `TruthStripView` rendering pattern.
- **smolagents failure data** — the variance between 8 vs 24 steps on identical input is what M1's 50-run definition-of-done is calibrated against. See [[inspirations-cua-prior-art]].

## Key Decisions

- 2026-04-29: No throwaway code — each milestone wraps the previous. Protocols introduced early get new implementations later, not rewrites.
- 2026-04-29: M1 refuses tasks that don't match a known recipe. Open-ended support deferred to M2+ with explicit "unverified" labeling.
- 2026-04-29: Voice deferred to M4 — highest risk, most replaceable. Building it last means demo never depends on STT working.
- 2026-04-29: Voice (hackathon) = OpenAI Whisper API; voice (post-hack) = whisper.cpp local. Same `Transcriber` protocol.
- 2026-04-29 (LD-2): M3 = single notch surface, not capsule + notch as two surfaces. Significant scope reduction.
- 2026-04-29 (LD-3): M2 ships Cowork two-mode permission toggle and per-recipe scope picker — locks the dialog design.
- 2026-04-29 (LD-5): M2 ships Truth Strip live rendering of recipe contract subtasks.

## Open Questions

- **Hackathon timebox?** 24h, 48h, weekend? Determines how aggressively we cut M4 features. **Still unanswered — blocks M4 rehearsal planning.**
- Live demo or video submission? Changes how much we lean on rehearsed happy path.
- Multi-task concurrency in M2+? Lean: single-task queue M1-M4, parallelism M5.
- See [[open-questions-and-decisions]] for full list.

## Gotchas

- Don't add features from a future milestone — that's the throwaway-code trap.
- Check `docs/THINKING.md` §6 + LD-2 (in §2) before adding anything to know what milestone you're in.
- The single-`TaskState` model from M1 must NOT be re-implemented in M2/M3 — that's the one-source-of-truth rule.

## Sources

- [[../../docs/THINKING]] §1, §2 (LD-2, LD-3, LD-5), §6, §11
- [[../../README]]
- [[../../CLAUDE]]
