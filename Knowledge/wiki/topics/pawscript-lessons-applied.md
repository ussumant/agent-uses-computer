---
topic: Pawscript Lessons Applied
last_compiled: 2026-04-29 (recompile r2 — no content change since r1)
sources_count: 1
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Pawscript Lessons Applied

## Summary [coverage: high — 1 source]

The user's previous hackathon (Pawscript / Spanks) produced a set of senior-engineer lessons about turning agent-shaped fantasies into product-shaped systems. These lessons are load-bearing in this project — they directly drove decisions about the verification model, milestone scoping, and what to expose vs. hide.

**The pattern:** dream big → map the flow → identify the brittle boundary → make truth observable → build the narrow reliable loop → expand autonomy only after the loop is trustworthy.

## Current State [coverage: medium — 1 source]

Lessons applied directly to architecture and scope:
- The `Verifier` exists because of "end-to-end testing = look at the artifact"
- M1 refuses non-recipe tasks because of "separate product promise from implementation reality"
- The truth card surfaces the chain because of "debug at right abstraction"
- HN recipe re-fetches and cross-checks because of "push past the demo illusion"

## Architecture & Code

**Lesson → application mapping:**

| Lesson | Application here |
|---|---|
| Magic → mechanics | Named checkpoints in `AgentRunner`: `preflight → capture → intent → dispatch → execute → verify → complete`. Each emits an event. Each can fail with a typed reason. See [[architecture-truth-loop]]. |
| Product promise vs. implementation reality | M1 promises three reliable task families, not "any task." Open-ended tasks tagged "unverified" in M2+. See [[milestones-and-scope]]. |
| End-to-end testing = look at the artifact | Every recipe has a `Verifier` that inspects the filesystem. No "done" notification until verifier passes. See [[recipes-and-verifiers]]. |
| Narrow the demo path | Demo leads with three deterministic recipes. One ad-hoc task at the end, framed honestly as "best-effort, unverified." |
| Debug at right abstraction | Truth card surfaces transcript → prompt sent → tool calls streamed → files written → exit code → verifier result → artifact path. Not "✅ done" — the chain. See [[observability-and-truth-card]]. |
| Ambition needs checkpoints | State machine in `AgentRunner` with explicit named stages, all observable. |
| Push past the demo illusion | HN recipe verifier re-fetches headlines and asserts ≥80% overlap with extracted ones. Catches hallucination directly. See [[recipes-and-verifiers]]. |

## Inspirations

The full Pawscript retrospective lives in the user's previous hackathon notes. Key quotes:

> "You started with magic, then moved toward mechanics. The breakthrough was asking: where exactly is the gap in the flow?"

> "You learned to separate product promise from implementation reality. 'Watch Spanks do it' sounded like full autonomy, but the implementation could only reliably support setup plus limited browser actions."

> "You were right to demand end-to-end testing. The bug only became obvious when looking at actual run logs: success=false hidden inside a 'completed' run. Unit reasoning would not have caught the product lie."

> "You found the value of narrowing the demo path. The Paper workflow was too big for first-pass autonomy. The stronger move was making Guide mode deterministic and using Browser Use only where it had a chance."

## Key Decisions

- 2026-04-29: Filesystem is the source of truth, not the CLI's stdout. Direct application of the "look at the artifact" lesson.
- 2026-04-29: M1 refuses non-recipe tasks. Direct application of the "narrow the demo path" lesson.
- 2026-04-29: HN recipe gets the anti-hallucination cross-check verifier. Direct application of "push past the demo illusion."
- 2026-04-29: Named state-machine stages, typed failures. Direct application of "ambition needs checkpoints."

## Open Questions

- Are there Pawscript lessons we *haven't* applied yet that we should?
- How do we keep these principles alive as the codebase grows? (CLAUDE.md captures some — is that enough?)

## Gotchas

- "Looks like it worked once" is the failure mode these lessons exist to prevent. Resist demos that don't show the chain.
- The brittle boundary in this project is the CLI subprocess (Claude Code executing arbitrary shell tasks). Treat it like Pawscript treated Browser Use — verify everything it claims.

## Sources

- [[../../docs/THINKING]] §4
- User's Pawscript retrospective (referenced in jam conversations 2026-04-29)
