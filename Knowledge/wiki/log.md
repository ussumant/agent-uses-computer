# Wiki Compile Log

## 2026-05-06 (manual - AUC task/update log)

**Method:** lightweight manual topic creation.
**New topics:** tasks-and-updates
**Status changes:** none.

**Summary:**
- Created a running task/update intake log for Agent Uses Computer / AUC.
- Added the first raw intake item from Sumant.
- Linked the topic from the wiki index.

## 2026-05-05 (r3 - Distill company thesis import)

**Method:** manual topic import from YC/application conversations and design-partner calls.
**Sources scanned:** May 3 Sumant <> Harshit discussion, May 4 Sumant <> Nish call, YC application draft edits, Distill naming/one-liner discussion, Standard Intelligence FDM-1 discussion, existing agent-uses-computer principles.
**New topics:** distill-company-thesis
**Status changes:** none.

**Summary:**
- Captured the company evolution from Workflow Recorder to Distill.
- Locked current one-liner: "Distill turns repetitive work into reliable AI agents."
- Preserved the current product loop: record workflow -> extract skill/eval -> run agent -> review output -> improve next run.
- Added Nish design-partner learnings: known-vs-unknown work, expert-vs-clone spectrum, trust by task stakes, concrete workflows to automate.
- Added YC-safe language, business model framing, competitor map, progress proof points, and terminology guardrails.

## 2026-04-29 (r1 — initial)

**Topics updated:** all (initial compile)
**New topics:** vision-and-north-star, architecture-truth-loop, milestones-and-scope, recipes-and-verifiers, safety-and-permissions, voice-and-input, notch-and-ambient-status, capsule-and-floating-ui, executors-claude-code-and-codex, completion-delight, observability-and-truth-card, metrics-and-success-rate, pawscript-lessons-applied, inspirations-cua-prior-art, inspirations-interface-and-notch, open-questions-and-decisions
**New concepts:** truth-over-claims, protocols-as-time-travel, three-layers-of-attention
**Sources scanned:** 7 (5 substantive, 2 stubs)
**Sources changed:** 7 (first run)
**Skipped topics from hints:** demo-script-and-clip (source DEMO_SCRIPT.md is empty)

## 2026-04-29 (r2 — iterative recompile after LD-1..LD-7 + research brief import)

**Method:** iterative — 3 batches with checkpoints (BIG → MEDIUM → MINOR + housekeeping)
**Sources scanned:** 8 (5 substantive + 1 new substantive `docs/research/codex-vs-claude-cowork.md` + 2 stubs)
**Sources changed:** 3 (THINKING.md, INSPIRATIONS.md, new research file)
**New topics:** user-story-and-flow
**Status changes:** capsule-and-floating-ui → superseded (deprecation note added at top, body intact per user instruction)

**Batch 1 (BIG impact):**
- recipes-and-verifiers — L1-L4 spectrum, L2 lock, `preferred_lane`, contract-not-script reframe
- notch-and-ambient-status — notch IS the capsule, four states, drops `FloatingMicView`
- safety-and-permissions — Cowork two-mode toggle wholesale, tiered allowlist for M5+
- open-questions-and-decisions — 5 closed (LD-1..LD-5), 3 new
- inspirations-cua-prior-art — research brief + HN-via-Chrome + Clicky entries
- capsule-and-floating-ui — superseded note (body kept as historical record)
- user-story-and-flow — NEW topic for M4 happy-path spec

**Batch 2 (MEDIUM impact):**
- architecture-truth-loop — `mint doctor`, single TaskState, recipe-as-L2-contract integration
- milestones-and-scope — M3 collapsed scope, M2 ships Truth Strip + Cowork dialog
- observability-and-truth-card — Truth Strip pattern fully described
- executors-claude-code-and-codex — `preferred_lane` enum, OSWorld scores, GPT-5.4 step-9 issue
- inspirations-interface-and-notch — reorganized post-LD-2, Clicky added
- three-layers-of-attention (concept) — updated for 2-surfaces-3-functions reality

**Batch 3 (MINOR + housekeeping):**
- vision-and-north-star — updated three-layers framing
- voice-and-input — Clicky reference added
- completion-delight — verifier-gating + post-LD-2 notch surface
- metrics-and-success-rate — killer demo line refined
- pawscript-lessons-applied — frontmatter only (no content change)
- schema.md — full regen with all r2 changes
- INDEX.md — full regen
- log.md — this entry
- .compile-state.json — updated
