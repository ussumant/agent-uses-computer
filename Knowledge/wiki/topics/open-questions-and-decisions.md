---
topic: Open Questions & Decisions
last_compiled: 2026-04-29 (recompile r2)
sources_count: 1
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Open Questions & Decisions

## Summary [coverage: high — 1 source]

Living index of locked decisions (with rationale) and unresolved open questions. Pulled from THINKING.md §2 (locked) and §3 (open). Newer decisions land here first, then propagate to topic articles on next compile.

**Recent batch (2026-04-29 evening): 5 LD-1 through LD-5 decisions locked in one session.** Several open questions closed; new questions surfaced from the Codex/Cowork research brief and Clicky reference.

## Current State [coverage: high — 1 source]

15 decisions locked (10 from earlier + 5 new in LD-1..LD-5). 8 open questions actively being jammed on (down from 13 — five closed this session).

## Architecture & Code

### Locked Decisions

Original decisions:

| Decision | Choice | Why |
|---|---|---|
| Action surface | Shell + filesystem + web | Brief examples are shell-ish. GUI computer-use too fragile for "flawlessly." |
| Executor | Claude Code CLI (M1-M4), Codex slot in M5 | Cleanest JSON event stream → renderable as truth. |
| Safety engine | Pattern allowlist (regex) | Predictable, fast, no LLM-classifier latency. |
| Voice (hackathon) | OpenAI Whisper API | Half-day saved vs local. |
| Voice (post-hack) | whisper.cpp local | Real Wispr-Flow polish, offline. Same `Transcriber` protocol. |
| Build philosophy | No throwaway code | Each milestone wraps the previous. |
| Verification model | Filesystem is source of truth | Pawscript lesson — "completed" can lie. See [[pawscript-lessons-applied]]. |
| M1 scope | Refuses non-recipe tasks | Verifiable only in M1. Open-ended in M2+ with "unverified" labeling. |
| Repo location | `Coding/agent-uses-computer/` | Already created. Avoids "Mint" naming collision. |
| Notch code reuse | Local SwiftPM dep on `Coding/companion notch/` | No duplication. Improvements propagate. |

**New (2026-04-29 evening):**

| Decision | Choice | Why |
|---|---|---|
| **LD-1: Recipe genericness** | L2 — parameterized templates | One `LargestFiles` recipe handles "3 vs 5", "Downloads vs Desktop", "zip vs tar." Reframe: a recipe is a contract, not a script. See [[recipes-and-verifiers]]. |
| **LD-2: One surface, not two** | Notch IS the capsule (Dynamic Island) | Drops `FloatingMicView`, `NSPanel`, position-on-screen logic. M3 collapses to one `NotchView`. See [[notch-and-ambient-status]]. |
| **LD-3: Permission UX** | Cowork two-mode toggle wholesale | "Ask before acting" / "Act without asking" + per-recipe scoping + frontmost-app check. See [[safety-and-permissions]]. |
| **LD-4: Tool preference order** | MCP > browser-MCP > computer-use | Recipes declare a `preferred_lane`. HN-via-Chrome narrative confirmed: browser-MCP path beats server-side fetch for "open X" tasks. |
| **LD-5: Live contract render** | Truth Strip checklist (Cowork pattern) | Activity pane renders contract subtasks ticking through during execution. Notch shows progress ring; pane shows checklist. |

### Open Questions

**Hackathon framing:**
- [ ] Hackathon timebox? 24h, 48h, weekend? Determines M4 cuts and rehearsal count. **Still unanswered — blocks M4 planning.**
- [ ] Live demo or video submission?
- [ ] What's *the* clip in the demo video? Lean: notch-progress-arc → completion-expand sequence (the 8-second moment from the user story).

**Architecture:**
- [ ] Recipe matching strategy — hardcoded regex (predictable, brittle) vs Haiku call (flexible, latency, cost). Lean: regex for M1, swap to LLM router in M5.
- [ ] Multi-task concurrency in M2+? Lean: single-task queue M1-M4, parallelism M5.
- [ ] Workspace policy for tasks targeting user paths ("zip files in my Downloads") — run in place vs copy-to-workspace?

**Voice:**
- [ ] Transcript confirm window? ~500ms before commit. Lean: yes (in user story §11). **Effectively closed by the user story walkthrough — verify before locking.**
- [ ] Investigate Fazm before locking voice architecture. (todo)
- [ ] Investigate Clicky's worker architecture (`Coding/clicky/`) before locking M3-M4. (todo)

**Safety:**
- [ ] `doctor` preflight as user-facing command? Lean: yes, ship in M1.
- [ ] Retry / feedback loop as first-class? Lean: one auto-retry on verifier failure with structured "here's what went wrong, fix it" prompt.
- [ ] "Panic" hotkey to kill mid-tool-call?

**Future:**
- [ ] Expose recipes as MCP server in M5+? Mint marketplace lever.
- [ ] Cowork's `schedule` skill pattern for recurring recipes (M5+)?

### Recently Closed Questions (this session)

- ✅ ~~Permission UX — "ask before doing" beat?~~ → **LD-3: Cowork two-mode toggle wholesale**
- ✅ ~~Notch vs. capsule vs. both?~~ → **LD-2: notch IS the capsule (Dynamic Island)**
- ✅ ~~Recipe genericness — task scripts or generic tools?~~ → **LD-1: L2 parameterized templates**
- ✅ ~~Should the truth-card render the contract?~~ → **LD-5: yes, Truth Strip live**
- ✅ ~~Tool routing for "open X" web tasks — server fetch or browser-MCP?~~ → **LD-4: MCP > browser-MCP > computer-use, declared per recipe**

## Inspirations

The decisions and questions are informed by:
- [[pawscript-lessons-applied]] — drives verification + scope decisions
- [[inspirations-cua-prior-art]] — drives Cowork / open-codex / Fazm / Clicky questions, plus the Codex/Cowork research brief
- [[inspirations-interface-and-notch]] — drives notch / capsule UX questions
- [[../../docs/research/codex-vs-claude-cowork]] — primary source for LD-3, LD-4 Cowork patterns

## Key Decisions

(See full table above. Each links to the topic article that owns the decision.)

## Open Questions

(See full list above.)

## Gotchas

- Open questions get answered in jam sessions, then move into the locked-decisions table.
- Update THINKING.md §10 changelog when locking a decision. Recompile wiki to propagate.
- Don't let "lean: X" answers become defaults silently — surface them when they actually block work.
- LD-X decisions supersede earlier sections of THINKING.md where they conflict — the LD prefix flags them as the authoritative current view.

## Sources

- [[../../docs/THINKING]] §2, §3, §10, §11
- [[../../docs/research/codex-vs-claude-cowork]]
