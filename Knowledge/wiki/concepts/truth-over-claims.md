---
concept: Truth over claims
last_compiled: 2026-04-29
topics_connected: [architecture-truth-loop, recipes-and-verifiers, observability-and-truth-card, pawscript-lessons-applied, completion-delight]
status: active
---

# Truth over claims

## Pattern

Across this project, the same architectural commitment recurs: **never trust a claim — always verify the underlying truth.** The CLI claims "completed" → the verifier checks the artifact. The agent claims "I extracted the headlines" → the verifier re-fetches and cross-checks. The notification fires only after verifier pass, not after the CLI exits.

This is the same lesson the user learned in Pawscript ("success=false hidden inside a 'completed' run"), promoted from a one-off bug-find into the project's load-bearing architectural principle.

## Instances

- **2026-04-29** in [[../topics/architecture-truth-loop]]: "The CLI can lie. The filesystem can't." Five primitives organized around the verifier as the final arbiter.
- **2026-04-29** in [[../topics/recipes-and-verifiers]]: HN recipe re-fetches headlines and asserts ≥80% overlap with extracted ones — direct anti-hallucination guard.
- **2026-04-29** in [[../topics/observability-and-truth-card]]: Truth card surfaces the chain (transcript → prompt → tool calls → files written → exit code → verifier result), not a green checkmark.
- **2026-04-29** in [[../topics/pawscript-lessons-applied]]: "End-to-end testing = look at the artifact" lesson promoted to architectural principle.
- **2026-04-29** in [[../topics/completion-delight]]: "Don't fire the completion delight before the verifier passes. False-positive completions destroy trust forever."

## What This Means

The user's design instinct is to make the system *honest about what it knows*, not to optimize for the appearance of working. This is unusual — most CUA demos optimize for the wow shot and let the verification story slide. By making truth-over-claims the architectural commitment, this project trades some velocity for trust the user can actually feel.

Practical implication: never add a feature that makes the system *seem* more capable without also adding the verification path that proves it. If a feature can't be verified, label it "unverified" and let the user judge.

The risk: this discipline can slow shipping if taken to extremes. The countervailing principle is that M1's three recipes have been deliberately scoped small enough that the verifiers are tractable. Verification is not in tension with shipping when scope is honest.

## Sources

- [[../topics/architecture-truth-loop]]
- [[../topics/recipes-and-verifiers]]
- [[../topics/observability-and-truth-card]]
- [[../topics/pawscript-lessons-applied]]
- [[../topics/completion-delight]]
