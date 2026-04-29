---
topic: Architecture — The Truth Loop
last_compiled: 2026-04-29 (recompile r2)
sources_count: 4
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Architecture — The Truth Loop

> V1 note: this article captures the pre-implementation Mint/Claude-Code vision. The submitted V1 is a deterministic Swift menu-bar app with native recipes, Doctor preflight, Truth Strip, Truth Card, demo data, and run history. See `README.md`, `docs/ARCHITECTURE.md`, and `docs/V1_vs_VISION.md`.

## Summary [coverage: high — 4 sources]

**The architectural bet:** the CLI can lie. The filesystem can't. Every "did this work?" answer comes from inspecting actual artifacts on disk, not parsing the agent's stdout.

The runtime is a state machine: `preflight → dispatch → stream → verify → emit truth`. A typed transcript routes through `IntentMatcher` to a `Recipe` (now an L2 contract — see [[recipes-and-verifiers]]), which encapsulates everything task-specific (parameterized prompt template, parameterized artifact contract, verifier, `preferred_lane`). The `AgentRunner` is task-agnostic. The `ClaudeCodeExecutor` is recipe-agnostic. Adding a new task = adding one new file in `Recipes/`, nothing else changes.

**One surface, three views.** The same `TaskState` published by `AgentRunner` drives the notch (M3 — see [[notch-and-ambient-status]]) and the activity pane (M2 — see [[observability-and-truth-card]]). They are different projections of one model, never independent UIs. See [[../concepts/three-layers-of-attention]].

## Current State [coverage: medium — 3 sources]

- Five primitives designed, not yet implemented in Swift
- Layout decided: `cli/Sources/AgentCore/` SwiftPM module (M1)
- Imported by `app/` (M2+) without modification — the compounding-milestones property
- M1 deliberately CLI-only, no UI/voice — see [[milestones-and-scope]]
- Recipes lock to L2 (parameterized templates) per LD-1
- `mint doctor` preflight as user-facing CLI command — open question (lean: yes, M1)

## Architecture & Code

```
mint run "find 3 largest in ~/Downloads, zip"
        ▼
   IntentMatcher  ← which recipe is this? (RegexMatcher in M1)
        ▼
      Recipe     ← L2 contract: matches? prompt(t)? contract(t)? verify? preferred_lane
        ▼
   AgentRunner   ← preflight → dispatch → stream → verify → emit
        ▼            (publishes TaskState observed by notch + pane)
   CLIExecutor   ← protocol; ClaudeCodeExecutor in M1, CodexExecutor in M5
        ▼
ClaudeCodeExecutor  ← subprocess + JSONL parser
```

**Five primitives, each with one job:**

1. `Recipe` — L2 contract. Task knowledge lives here only. See [[recipes-and-verifiers]].
2. `ArtifactContract` — declarative description of what must exist on disk for "done."
3. `Verifier` — runs contract against filesystem, returns `passed | failed(reason)`.
4. `AgentRunner` — task-agnostic state machine, publishes `TaskState`.
5. `ClaudeCodeExecutor` — thin subprocess wrapper, doesn't know what task is running.

**Protocols introduced early that pay off later (see [[../concepts/protocols-as-time-travel]]):**
- `CLIExecutor` → `CodexExecutor` slots in M5 with zero rewrite
- `Transcriber` → `OpenAIWhisperTranscriber` (M4) → `LocalWhisperTranscriber` (M5)
- `IntentMatcher` → `RegexMatcher` (M1) → `LLMRouter` (M5+)
- `Recipe` → user-defined recipes in M6

**Named state-machine stages (from §11 user story):**
```
preflight → capture → intent → dispatch → execute → verify → complete
```
Any failure → `failed(stage, reason, recoverable)`. Each stage emits an event consumable by the notch + activity pane.

**`mint doctor` — user-facing preflight (LD candidate, lean: ship in M1):**
```
$ mint doctor
✓ Claude Code CLI installed (v0.42.1)
✓ ~/MintAgent/workspace writable
✓ soffice (LibreOffice) found at /Applications/LibreOffice.app
✗ Microphone permission denied → grant in System Settings
✓ Network reachable
```

Files (planned):
- `cli/Sources/AgentCore/AgentRunner.swift` — state machine + TaskState publisher
- `cli/Sources/AgentCore/CLIExecutor.swift` (protocol) + `ClaudeCodeExecutor.swift` (M1)
- `cli/Sources/AgentCore/EventStreamParser.swift`
- `cli/Sources/AgentCore/SafetyClassifier.swift`
- `cli/Sources/AgentCore/WorkspaceManager.swift`
- `cli/Sources/AgentCore/TaskStore.swift`
- `cli/Sources/AgentCore/IntentMatcher.swift` (protocol) + `RegexMatcher.swift` (M1)
- `cli/Sources/AgentCore/Doctor.swift` — `mint doctor` preflight
- `cli/Sources/AgentCore/Recipes/Recipe.swift`, `ArtifactContract.swift`, `Verifier.swift`

## Inspirations

- **Pawscript lesson:** "completed" can lie. Filesystem can't. See [[pawscript-lessons-applied]].
- **Vercel deploys / GitHub Actions** — named stages with independent observable logs. See [[observability-and-truth-card]].
- **open-codex `doctor` command** — explicit user-facing preflight. See [[inspirations-cua-prior-art]].
- **Cowork file separation** — scratch dir vs mounted output folder. We mirror with `~/MintAgent/workspace/<task-id>/`.

## Key Decisions

- 2026-04-29: Filesystem is the source of truth, not the CLI's stdout. Drives the `Verifier` requirement.
- 2026-04-29: Five primitives, one job each. Adding tasks = one file. Constraint that prevents abstraction creep.
- 2026-04-29: Protocols introduced in M1 enable M5 swaps without rewrites. No throwaway code.
- 2026-04-29 (LD-1): Recipes are L2 contracts (parameterized), not L1 scripts. See [[recipes-and-verifiers]].
- 2026-04-29: `AgentRunner` publishes single `TaskState`; notch + pane are different views. Never independent state.

## Open Questions

- Pressure-test the M1 architecture by walking one task end-to-end through the 5 primitives — find gaps before writing Swift. (§11 user story does some of this.)
- Define the `Recipe` interface in actual Swift signatures (next §12 jam item).
- Should `mint doctor` exist as a user-facing preflight command? Lean: yes, ship in M1.
- Single `TaskState` published — Combine, AsyncStream, or NotificationCenter? Defer to M2 prototyping.

## Gotchas

- Don't put task-specific logic outside a `Recipe`. If a change touches multiple files, the abstraction is wrong.
- Don't add UI to `cli/` — that's `app/`'s job (CLAUDE.md rule).
- Don't claim a task is "done" without a passing verifier (CLAUDE.md rule).
- The state machine MUST live in `cli/` (M1), not `app/` — otherwise we re-couple state and UI when M3 arrives.

## Sources

- [[../../docs/THINKING]] §2 (LD-1), §5, §10a, §11 (user story walkthrough)
- [[../../CLAUDE]]
- [[../../README]]
- [[../../docs/INSPIRATIONS]] (Cowork preference order, open-codex `doctor`)
