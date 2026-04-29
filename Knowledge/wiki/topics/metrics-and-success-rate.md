---
topic: Metrics & Success Rate
last_compiled: 2026-04-29 (recompile r2)
sources_count: 2
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Metrics & Success Rate

## Summary [coverage: medium — 1 source]

Per-task metrics: **task success rate** (verifier passed / total runs, per recipe), **number of steps** (tool calls in the agent loop), **time taken** (preflight to verify-passed). Logged per run by `TaskStore` and surfaced in the truth card. Cross-run aggregation is M5+ "Stats" pane.

**Why this matters now:** these metrics define what "improving the agent" means. If success rate is 60%, we know what to fix. If steps is 12 for a 1-step task, the recipe prompt is bad. **Metrics are the architecture of getting better, not just bragging rights.**

**Killer demo line (LD-6):** "smolagents fails our exact brief task ~50% with 4× token variance. Here's how we get to 96% reliability with 100× less compute." The 96% number is keyed off the M1 50-run definition-of-done; the smolagents comparison numbers are sourced from screenshots in `docs/inspirations/images/` (24 steps / 137s / 140k tokens to fail vs 8 steps / 17.8s / 34k tokens to succeed on identical input).

## Current State [coverage: low — 1 source]

- Metrics list locked (success rate, steps, time)
- `TaskStore` JSON dump in M1 captures them per-run
- Cross-run "Stats" pane scoped to M5+
- Possible M2 add: tiny stats table (recipe / runs / success% / median steps / median time) — costs ~1 hour, makes the project look 10x more rigorous

## Architecture & Code

**Per-run JSON dump (M1):**
```json
{
  "task_id": "uuid",
  "recipe": "LargestFilesZip",
  "transcript": "find 3 largest files in ~/Downloads and zip them",
  "started_at": "2026-04-29T12:00:00Z",
  "stages": [
    { "name": "preflight", "passed": true, "ms": 12 },
    { "name": "dispatch", "passed": true, "ms": 45 },
    { "name": "execute", "passed": true, "ms": 4200, "tool_calls": 4 },
    { "name": "verify", "passed": true, "ms": 80 }
  ],
  "total_ms": 4337,
  "verifier_result": "passed",
  "artifact_path": "..."
}
```

Files (planned):
- `cli/Sources/AgentCore/TaskStore.swift` — JSON dump per run (M1) → SQLite (M5)
- `app/.../StatsView.swift` (M2 stretch / M5)

## Inspirations

- The 50-run success rate test is the M1 definition of done — see [[milestones-and-scope]] and [[recipes-and-verifiers]].
- Numbers that auditable beat any visual flourish in a demo.

## Key Decisions

- 2026-04-29: Three metrics — success rate, steps, time. Per-recipe granularity.
- 2026-04-29: Logged per run from M1 (JSON dump). Cross-run aggregation deferred.
- 2026-04-29: Metrics define what "improving" means. Not vanity numbers.

## Open Questions

- Should success rate / steps / time appear *on* the truth card, or only in a separate stats view?
- Stats pane in M2 (1 hour, makes project look 10x more rigorous) vs M5 (clean separation)?
- Track "auto-retry on verifier failure" outcomes separately when that lands?

## Gotchas

- "Steps" must be defined precisely — does it mean tool calls, or LLM round-trips, or both? Decide before logging.
- Don't conflate "verifier passed" with "user happy" — verifier is a structural check, not a quality judgment.

## Sources

- [[../../docs/THINKING]] §0c
