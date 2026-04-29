---
topic: Observability & Truth Card
last_compiled: 2026-04-29 (recompile r2)
sources_count: 4
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Observability & Truth Card

## Summary [coverage: high — 4 sources]

Observability is the brief's graded "observability" deliverable and Mint's primary differentiator vs other CUA tools. The pattern: **named state-machine stages**, each emitting events; **dual rendering** (live stream while running, structured truth card after); **filesystem-grounded truth** (the `Verifier` decides "done", not the CLI's stdout).

The truth card surfaces the *chain of truth*, not a green checkmark: transcript → prompt sent → tool calls streamed → files written → exit code → verifier result → artifact path. This is what separates "demo illusion" from a product you can trust.

**New this round (LD-5): Truth Strip** — the recipe's `contract()` subtasks render as a live checklist at the top of each task card, ticking through as the task runs. Stolen wholesale from Cowork's right-side Progress panel ("1. Fetch → 2. Save → 3. Verify"). The notch shows the progress arc; the activity pane shows this checklist. Two views of the same `TaskState`.

## Current State [coverage: medium — 3 sources]

- Architecture stages defined: `preflight → capture → intent → dispatch → execute → verify → complete`
- Truth Strip pattern locked (LD-5)
- M1 ships truth card as terminal output; M2 brings it into the UI as `TruthStripView` + `TaskCard`
- Single `TaskState` published by `AgentRunner` drives notch + pane (see [[architecture-truth-loop]])

## Architecture & Code

**Named state-machine stages (each observable, each can fail with typed reason):**
- `preflight` — CLI present, workspace writable, mic permission, network if needed (`mint doctor` covers this user-facing)
- `capture` — audio → transcript with confidence score (M4) / text input (M3 stub)
- `intent` — transcript classified to recipe vs. open-ended
- `dispatch` — CLI invoked, PID known
- `execute` — live tool-call stream
- `verify` — task-specific contract check against filesystem
- `complete` — notification fires only after verify passes

Any failure → `failed(stage, reason, recoverable)` with clear next action.

### Truth Strip (LD-5, M2)

Top of every task card. Renders the `Recipe.contract()` subtasks as a live checklist ticking through during execution.

Example for `LargestFilesZip`:
```
✓ Find largest files     0.4s
✓ Build zip archive      3.7s
◐ Verify archive         (running)
```

Example for `HackerNewsToMarkdown`:
```
✓ Fetch headlines        0.6s
✓ Save to markdown       0.1s
◐ Verify ≥80% overlap    (running)
```

Stolen directly from Cowork's Progress panel rendering of subtasks.

### Truth card contents (M2 — full task card)

Below the Truth Strip:
- Original transcript
- Prompt actually sent to Claude Code (so user sees how their words were translated)
- Every tool call streamed (collapsed by default — Vercel-style log expand)
- Every file written (with path)
- Exit code
- Verifier result (passed / failed with reason)
- Final artifact path with "Reveal in Finder"
- **Metric strip** at bottom-right: `8 steps · 4.2s · 96% success rate (24/25 runs)` — see [[metrics-and-success-rate]]

### Dual rendering

- **Live stream** — Vercel-deploy-style log scrolling while the task runs
- **Structured summary** — once verifier returns, render the truth card as the final state

### Notch ↔ pane sync (one TaskState, two views)

The notch (see [[notch-and-ambient-status]]) and the pane render *the same* `TaskState`. Notch shows compressed live state (progress ring, brief expansions). Pane shows full forensic depth on demand. They are projections of one model — never independent state.

Files (planned):
- `cli/Sources/AgentCore/AgentRunner.swift` — emits stage events, publishes `TaskState`
- `cli/Sources/AgentCore/TaskStore.swift` — per-run JSON dump
- `app/.../TruthStripView.swift` (M2)
- `app/.../TaskCardView.swift` (M2)
- `app/.../ActivityPaneView.swift` (M2) — list of past + running cards

## Inspirations

- **Cowork Progress panel (LD-5 source)** — explicit "Fetch → Save → Verify" subtask checklist with visible recovery ("Failed X, trying Y"). Steal: Truth Strip rendering. See [[inspirations-cua-prior-art]].
- **Vercel deployment log streaming** — live log + final result card. Failures surface with the exact line that broke. Steal: dual rendering pattern.
- **GitHub Actions workflow run view** — explicit stages, each with own log + status, drill-in possible. Steal: named-stages-with-independent-logs pattern.
- **Pawscript lesson — debug at right abstraction.** Not "why did the click fail?" but "what state, which tab, which event, what the user sees." Drives the chain-of-truth surfacing. See [[pawscript-lessons-applied]].
- **smolagents step-card rendering** — every action with screenshot + label, status row at top with steps/time/tokens/actions always visible. Numbers visible on every run = anti-demo-illusion built into the UI. See [[inspirations-cua-prior-art]].

## Key Decisions

- 2026-04-29: Truth card surfaces the chain, not a green checkmark. "Done" is a state of the system, not a claim by the CLI.
- 2026-04-29: Named stages with typed failures. Vague "failed" messages forbidden.
- 2026-04-29: Dual rendering (live + structured). Both required for the experience.
- 2026-04-29 (LD-5): Truth Strip — recipe contract subtasks render live, Cowork-style.
- 2026-04-29 (LD-2): Notch + pane are projections of one `TaskState` — never separate state.

## Open Questions

- Sketch the truth card visual for terminal (M1) and UI (M2+) — open §12 jam item.
- Render granularity: collapse all tool calls by default, or show a few? UX research needed.
- Activity pane sort/filter: by recipe? Status? Time?
- Should the metric strip update live during execution, or only post-verify?

## Gotchas

- "Looks like it worked once" demos kill trust. Always show the chain, never just the result.
- Don't render the truth card until the verifier has actually returned — premature renders create false confidence.
- Truth Strip subtasks come from `Recipe.contract()` — if the recipe author writes vague subtask names, the user sees vague rendering. Subtask naming is part of recipe quality.

## Sources

- [[../../docs/THINKING]] §0b, §2 (LD-5), §4, §5, §11
- [[../../docs/INSPIRATIONS]] (Observability section, Cowork Progress panel, smolagents step-cards)
- [[../../CLAUDE]]
- [[../../docs/research/codex-vs-claude-cowork]] (Cowork rendering details)
