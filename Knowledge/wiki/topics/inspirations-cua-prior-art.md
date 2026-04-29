---
topic: Inspirations — CUA Prior Art
last_compiled: 2026-04-29 (recompile r2)
sources_count: 3
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Inspirations — CUA Prior Art

## Summary [coverage: high — 3 sources]

Catalog of computer-use agent (CUA) tools, repos, and patterns shaping how this project thinks about agent behavior, safety, and architecture. **Three load-bearing references:** the Codex/Cowork research brief (canonical comparison of three production CUAs and their permission/architecture differences); the HN-via-Chrome-MCP narrative (proof that browser-MCP path beats server-side fetch for "open X" tasks); and Clicky (cursor-anchored AI buddy with voice + screen + ScreenCaptureKit pattern).

Plus: Cowork (permission UX template), HuggingFace smolagents (measured failure data on our exact brief task), open-codex (MCP-as-executor + `doctor` preflight), awesome-computer-use (research index).

## Current State [coverage: medium — 3 sources]

- 8 CUA references catalogued (5 from initial compile + 3 new this session)
- Codex CLI investigation now mostly satisfied by the research brief
- Fazm marked as "investigate before M4" (closest cousin to what we're building)
- Clicky marked as "investigate worker architecture before M3-M4"

## Architecture & Code

Patterns directly informing the build:

| Pattern | Source | Where it applies |
|---|---|---|
| Two-mode permission toggle ("Ask before acting" / "Act without asking") | Claude Cowork | LD-3 — [[safety-and-permissions]] |
| Tiered allowlist (read/click/full) + frontmost-app check | Claude Cowork | M5+ GUI scope |
| Tool preference order (MCP > browser-MCP > computer-use) | Claude Cowork | LD-4 — recipe `preferred_lane` |
| Live Progress panel with subtask checklist | Claude Cowork | LD-5 — Truth Strip rendering |
| File separation: scratch dir vs mounted output folder, `computer://` links | Claude Cowork | Workspace scoping in [[architecture-truth-loop]] |
| `schedule` skill for recurring tasks | Claude Cowork | M5+ — open question |
| Retry as first-class loop | HuggingFace smolagents (failed 2/3 of our brief task) | Verifier-failure auto-retry |
| 4-call best path (browser-MCP for "open X") | HN-via-Chrome narrative | LD-4 — `HackerNewsToMarkdown` recipe template |
| MCP-server-as-executor | open-codex-computer-use | M6 — expose recipes as MCP for Codex/Gemini/opencode |
| `doctor` preflight command | open-codex-computer-use | `mint doctor` — open question (lean: yes M1) |
| Sequence-with-delay execution | open-codex-computer-use | Multi-step recipe pacing |
| Parallel-session vs shared-session split | Codex/Cowork research brief | Architectural awareness — we choose shared-session like Cowork |
| Cursor-anchored "buddy" UI | Clicky | Alternative to fixed-position; consider for M3 |
| ScreenCaptureKit perception layer | Clicky | M5+ if we add screen-aware features |
| Cloudflare Worker as proxy/billing layer | Clicky | M6+ marketplace pattern |

## Inspirations

### ★ Codex vs Claude Code vs Cowork — research brief (2026-04-29)
- **Source:** Compiled by another Claude session, 2026-04-29. Full text: [[../../docs/research/codex-vs-claude-cowork]]
- **What's good:** Side-by-side comparison of three production CUAs on Mac. Codex = parallel-session "hand off"; Claude Code = developer pair-programming with parallel sessions added Apr 2026; Cowork = chat-style for non-developers with the most thoughtful permission model shipping today.
- **Key claims internalized:**
  - **Cowork preference order: Dedicated MCP > Browser MCP > Computer use (escape hatch).** → LD-4
  - **Cowork tiered allowlist: read / click / full**, frontmost-app check before every action. → LD-3 (UX) + M5+ (full enforcement)
  - **Cowork file separation:** scratch dir vs mounted output folder, `computer://` links. → matches our `~/MintAgent/workspace/` pattern
  - **OSWorld scores:** Opus 4.7 = 78.0%, GPT-5.4 = 75.0%, human = 72.4%. Both agents above human; Anthropic modestly stronger.
  - **Cowork's `schedule` skill** for recurring tasks. → captured for M5+
- **Caveats:** Knowledge cutoff May 2025; many claims post-cutoff and from web searches at compile time. Verify benchmark numbers before external citation.

### ★ HN-via-Chrome-MCP — the actual successful path (2026-04-29)
- **The 4-call best path:**
  1. `tabs_context_mcp` → get a tab
  2. `navigate` → news.ycombinator.com
  3. `javascript_tool` → DOM scrape of `tr.athing.submission` rows
  4. `Write` → save the markdown
- **What didn't work (and why):** WebFetch on news.ycombinator.com → EGRESS_BLOCKED; Firebase API → same block; `curl` in sandbox → 403; WebSearch fallback returned thehackernews.com (cybersecurity site) under the right label — could have silently saved wrong content.
- **The lesson:** for "open X" web tasks, prefer browser-MCP-style execution over server-side fetch. The verb "open" is the hint. → LD-4
- **Implication:** `HackerNewsToMarkdown` recipe declares `preferred_lane: [.api, .browserMCP, .shellCurl]` and explicitly de-prioritizes naive HTML scrape.

### ★ Clicky (Farza) — cursor-anchored AI buddy
- **Source:** github.com/farzaa/clicky + local `Coding/clicky/`
- **What it is:** "AI teacher that lives as a buddy next to your cursor — sees screen, talks, points at stuff." Open-source. macOS 14.2+ / Xcode 15+ / Cloudflare Worker. Stack: Anthropic + AssemblyAI + ElevenLabs + ScreenCaptureKit.
- **What's good (steal):**
  - Cursor-anchored UI (companion-like vs tool-like)
  - "Buddy" framing rather than "agent" — softer mental model
  - Voice + screen combination as input/output medium
  - ScreenCaptureKit as perception layer (more efficient than full-screen capture)
  - Cloudflare Worker as proxy/billing layer — pattern for productizing without exposing keys
- **Watch-out:** different category (teaching companion vs task executor) — don't confuse the metaphor. Clicky points and explains; we execute and verify.
- **Local resource:** read `Coding/clicky/CLAUDE.md` and `AGENTS.md` for setup patterns + worker architecture before starting M3-M4.

### Claude Cowork — permission-aware desktop agent
- **Source:** anthropic.com (Cowork preview), observed 2026-04-29 + research brief
- Right-side **Progress panel with explicit subtasks** ("1. Fetch → 2. Save → 3. Verify"). → LD-5 Truth Strip
- **Visible recovery** ("Failed to fetch X → trying Y"). Self-correcting in real time, not hidden.
- **Working folder** sidebar — workspace artifacts as a peer panel.
- **Permission UX**: two-mode toggle, per-connection scoping, hand vs warning iconography. → LD-3 wholesale
- **Where it applies:** [[recipes-and-verifiers]], [[observability-and-truth-card]], [[safety-and-permissions]]

### HuggingFace smolagents Computer Use Agent
- **Source:** https://huggingface.co/spaces/smolagents/computer-use-agent
- **Direct evidence — running our exact brief task:**
  - Failed run: 24/30 steps, 137.5s, 140,816 tokens, 2,378 actions → "Max Sandbox Time Reached"
  - Successful run: 8 steps, 17.8s, 34,515 tokens → completed
  - ~3× step count, ~4× token burn variance on identical input
- **The lesson:** GUI computer-use as a brittle boundary is not a hypothesis — it's measured. Our shell-only scope dodges this entire failure mode.
- **Killer demo line:** "smolagents fails our exact brief task ~50% with 4× token variance. Here's how we get to 96% reliability with 100× less compute." (LD-6)

### open-codex-computer-use (iFurySt) — MCP-based CUA, 602⭐
- **Source:** https://github.com/iFurySt/open-codex-computer-use (MIT, Swift)
- **What's good:** wraps macOS Accessibility API + ScreenCaptureKit as **MCP server** so Codex / Claude Code / Gemini CLI / opencode can all use it. `doctor` command verifies permissions before use.
- **Watch-out:** GUI computer-use, scoped *out* of M1. Obvious M6+ extension surface.
- **Steal:** `doctor` preflight pattern (`mint doctor` — open question), MCP-server-as-executor abstraction, sequence-with-delay model.

### Codex CLI
- **Source:** Now characterized in the research brief above
- **Key findings:** parallel-session "hand off" model, free tier exists, 90+ plugins at GA, weaker on actual work (OSWorld 75% vs Opus 78%), GPT-5.4 known to drop constraints by step 8-9 (GPT-5.5 fixes)
- **Where it applies:** [[executors-claude-code-and-codex]] (M5)

### awesome-computer-use (ranpox) — curated CUA resource list, 548⭐
- **Source:** https://github.com/ranpox/awesome-computer-use
- **macOS-relevant repos surfaced:**
  - **Fazm** — voice-controlled AI agent for macOS using Accessibility APIs + ScreenCaptureKit. *Closest cousin. Worth 30 min before M4.*
  - **Claude Computer Use Demo for MacOS** — Anthropic's reference implementation
  - **OmniParser** — pure vision-based GUI understanding (M6+ if we go GUI)
  - **OS-ATLAS / OS-Copilot** — generalist OS agents (academic)
  - **OSWorld** — benchmark for real computer environments
- **Notes:** treat as periodic table of CUA. Reference, don't read end-to-end.

## Key Decisions

- 2026-04-29 (LD-3): Cowork permission UX adopted wholesale. Closes the open question.
- 2026-04-29 (LD-4): Tool preference order = MCP > browser-MCP > computer-use. Recipes declare `preferred_lane`.
- 2026-04-29 (LD-5): Live Progress panel pattern stolen from Cowork. Truth Strip in activity pane.
- 2026-04-29: Codex CLI investigation deferred to M5 prep — research brief covers it adequately.
- 2026-04-29: Clicky and Fazm flagged as todos before M4 voice locking.

## Open Questions

- Investigate Fazm code patterns before locking M4 voice architecture.
- Investigate Clicky's worker architecture before M3-M4.
- Should `mint doctor` ship in M1? Lean: yes.
- Expose Mint recipes as MCP server in M5+?
- Use Cowork's `schedule` skill pattern for recurring recipes (M5+)?

## Gotchas

- HuggingFace agent failures (2/3) are public knowledge — judges have probably seen unreliable CUA demos. Our verifier-grounded reliability is a differentiator we should *show*, not just claim.
- The Codex/Cowork research brief was compiled by another Claude with knowledge cutoff May 2025 — many claims are post-cutoff and from web searches. Treat benchmark numbers as approximate.
- Cowork's "shared session" design is what we're copying — we're not building Codex's parallel-session model. Different category.

## Sources

- [[../../docs/INSPIRATIONS]] (Agent Behavior section)
- [[../../docs/THINKING]] §0a, §2 (LD-3, LD-4, LD-5), §3
- [[../../docs/research/codex-vs-claude-cowork]] (primary reference for Cowork architecture)
