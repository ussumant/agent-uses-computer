# Wiki Schema — agent-uses-computer

Source of truth for wiki structure. Edit between compiles to rename, merge, or change conventions; the compiler respects your changes.

## Topics

| Slug | Description | Status |
|---|---|---|
| `vision-and-north-star` | Product vision, one-liner, taste line, three felt experiences | active |
| `architecture-truth-loop` | Five primitives (Recipe, Contract, Verifier, Runner, Executor), filesystem-as-truth, single TaskState, `mint doctor` | active |
| `milestones-and-scope` | M1-M6 plan, scope per milestone, brief mapping, the 50-run definition of done; M3 collapsed to single notch surface | active |
| `recipes-and-verifiers` | L1-L4 spectrum, L2 lock for M1, three M1 recipes, `preferred_lane`, anti-hallucination cross-check | active |
| `safety-and-permissions` | Cowork two-mode toggle, pattern allowlist engine, tiered allowlist captured for M5+ | active |
| `voice-and-input` | M4 voice layer, hold-to-speak, Whisper API → whisper.cpp swap, Fazm + Clicky investigation | active |
| `notch-and-ambient-status` | Notch IS the capsule (Dynamic Island), four states, fake-notch fallback | active |
| `capsule-and-floating-ui` | Historical record of the superseded floating-capsule design | **superseded** by `notch-and-ambient-status` |
| `executors-claude-code-and-codex` | CLIExecutor protocol, Claude Code (M1-M4) vs Codex (M5), `preferred_lane` enum | active |
| `completion-delight` | The peak experience, quiet > loud, verifier-gated, sound + animation + artifact-access | active |
| `observability-and-truth-card` | Named stages, dual rendering, Truth Strip live contract render | active |
| `metrics-and-success-rate` | Per-task success rate / steps / time, killer-demo line | active |
| `pawscript-lessons-applied` | Previous hackathon lessons → architectural decisions in this project | active |
| `inspirations-cua-prior-art` | Cowork brief, smolagents, Codex, open-codex, awesome-CU, Fazm, Clicky, HN-via-Chrome | active |
| `inspirations-interface-and-notch` | Wispr, DynamicNotchKit, boring.notch, Dynamic Island, Strava, Linear, Vercel, Cowork | active |
| `open-questions-and-decisions` | Locked decisions table (LD-1 through LD-7) + active open questions index | active |
| `user-story-and-flow` | M4 happy-path walkthrough + 8 architectural pressure points | active (new in r2) |
| `distill-company-thesis` | Company-level evolution from Workflow Recorder to Distill: repetitive work into reliable AI agents, operator workflows, skills/evals, YC framing, design-partner learnings | active (new in r3) |

## Concepts

| Slug | Connects | Description |
|---|---|---|
| `truth-over-claims` | architecture-truth-loop, recipes-and-verifiers, observability-and-truth-card, pawscript-lessons-applied, completion-delight | Never trust a claim — always verify the underlying truth on disk |
| `protocols-as-time-travel` | architecture-truth-loop, milestones-and-scope, executors-claude-code-and-codex, voice-and-input, recipes-and-verifiers | Protocols introduced in M1 with named second implementations enable no-rewrite future milestones |
| `three-layers-of-attention` | vision-and-north-star, notch-and-ambient-status, observability-and-truth-card, user-story-and-flow | Two surfaces (notch, pane) serving three attentional functions (foreground intent, peripheral truth, on-demand depth) — post-LD-2 update |

## Naming Conventions

- Slugs: lowercase-kebab-case
- Topic articles: `topics/{slug}.md`
- Concept articles: `concepts/{slug}.md`
- Source backlinks: Obsidian-style `[[../../docs/THINKING]]` from topics, `[[../topics/{slug}]]` from concepts
- Coverage tags: `[coverage: high|medium|low — N sources]`
- Time-decay: all topics treated as time-sensitive
- Decision tags: `LD-N` prefix for "locked decision" entries in §2 of THINKING.md

## Topic Hints (for next compile)

- `demo-script-and-clip` — pending until DEMO_SCRIPT.md has content
- `prototypes-and-validation` — pending until prototypes/ has content
- `cli-source-code` — pending until cli/ has Swift code (will switch to codebase mode)

## Evolution Log

- **2026-04-29 (r1)**: Initial schema generated from 16 topics, 3 concepts. Sources: docs/THINKING.md, docs/INSPIRATIONS.md, docs/SAFETY.md, README.md, CLAUDE.md.
- **2026-04-29 (r2)**: Added topic `user-story-and-flow` (new). Marked `capsule-and-floating-ui` as **superseded** by LD-2 (notch IS the capsule). Updated all topics affected by LD-1 through LD-7. Added `docs/research/codex-vs-claude-cowork.md` as new source. Three new INSPIRATIONS entries (research brief link, HN-via-Chrome narrative, Clicky). 7 BIG / 6 MEDIUM / 5 MINOR articles updated; concepts updated.
- **2026-05-05 (r3)**: Added topic `distill-company-thesis` to preserve the renamed company thesis, YC pitch language, user/wedge decisions, Nish design-partner insights, progress proof points, business model, and product architecture implications.
