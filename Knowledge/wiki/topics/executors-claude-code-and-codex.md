---
topic: Executors — Claude Code & Codex
last_compiled: 2026-04-29 (recompile r2)
sources_count: 3
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Executors — Claude Code & Codex

## Summary [coverage: high — 3 sources]

The agent brain is *not* a from-scratch loop. Mint shells out to the user's existing **Claude Code** or **Codex** CLI subscription as the executor. This sidesteps token costs (subscription-funded), inherits a battle-tested tool-use loop, and reduces Mint's surface to "beautiful Mac shell + verifier" around an already-trusted CLI.

Claude Code wins for M1-M4 (cleanest JSON event stream, easiest to render as truth, modestly stronger on the work — Opus 4.7 78% OSWorld vs GPT-5.4 75%). Codex slots in at M5 behind the same `CLIExecutor` protocol — zero rewrite (see [[../concepts/protocols-as-time-travel]]).

**New this round (LD-4): tool preference order.** Recipes declare a `preferred_lane` like `[.api, .browserMCP, .shellCurl]` so the agent routes through the most reliable tool first. Stolen from Cowork's preference order: dedicated MCP > browser MCP > computer use (escape hatch).

## Current State [coverage: medium — 3 sources]

- `CLIExecutor` protocol designed, not yet implemented in Swift
- M1-M4 lock on `ClaudeCodeExecutor`
- M5 adds `CodexExecutor` + user-switchable settings UI (Cowork two-mode + executor switch)
- Codex CLI event stream + permission model now characterized via the research brief — investigation mostly done
- `preferred_lane` declared per recipe (LD-4) — implementation is hint-in-prompt for M1, could enforce in M5+

## Architecture & Code

**`CLIExecutor` protocol shape (planned):**
```swift
protocol CLIExecutor {
    func run(prompt: String, workspace: URL) -> AsyncStream<TaskEvent>
}
```

Both implementations normalize to a unified `TaskEvent` enum (`tool_use`, `tool_result`, `assistant_text`, `completion`, …) so the UI stays executor-agnostic.

**ClaudeCodeExecutor:**
- Spawns `claude -p "<prompt>" --output-format stream-json --permission-mode acceptEdits --cwd <workspace>`
- Parses each JSONL line into a `TaskEvent`
- Auto-approve permissions; safety enforced at Mint layer (see [[safety-and-permissions]])

**CodexExecutor (M5):**
- Spawns `codex exec "<prompt>" --json --cd <workspace>` (TBD — needs final command verification)
- Parses Codex's event stream
- Same `TaskEvent` output normalization
- **Trade-off awareness:** Codex parallel-session "hand off" model is wasted on Mint's shared-session product — we lose Codex's strongest differentiator. Use Codex when user prefers free tier or already pays for ChatGPT.

**`EventStreamParser`** isolates the JSONL parsing per executor — pin Claude Code CLI version in README to mitigate format drift.

### Recipe-declared `preferred_lane` (LD-4)

Each recipe has:
```swift
var preferredLane: [ExecutionLane] { get }
```

Lanes (in Cowork's preference order):
1. `.api` — direct HTTP calls to a known-good API (e.g. HN Firebase)
2. `.dedicatedMCP` — MCP server for a specific app/service (e.g. notion-mcp)
3. `.browserMCP` — DOM-aware browser automation
4. `.shellCurl` — generic shell + curl (last resort for web)
5. `.shell` — local shell commands (file ops, archives, conversions)
6. `.computerUse` — GUI control (out of scope until M6)

In M1, `preferred_lane` is a *hint* embedded in the recipe's prompt template — Claude Code is told "prefer X, fall back to Y." In M5+, we may enforce by exposing only the allowed lane's tools to the executor.

### Codex/Cowork research brief — what we learned

From [[../../docs/research/codex-vs-claude-cowork]]:
- **Anthropic models modestly stronger on the work.** Opus 4.7 OSWorld 78.0%, SWE-bench 80.9%. GPT-5.4 OSWorld 75.0%. Both above human baseline (72.4%). Why we prefer Claude Code default.
- **Codex parallel-session model is irrelevant for Mint's shared-session product.** Codex's strongest differentiator (multiple agents in their own lane) doesn't apply here.
- **Codex pricing edge.** $20/mo lasts ~month for Codex vs Claude Pro running out in days under heavy use. Reason to support Codex in M5.
- **Both fail in similar places** — drag-and-drop, very small UI targets, context overflow. Doesn't matter much for Mint's shell-only scope.
- **GPT-5.4 known issue:** drops constraints by step 8-9 in multi-step tasks. GPT-5.5 reportedly fixes. Pin model versions in M5.

Files (planned):
- `cli/Sources/AgentCore/CLIExecutor.swift` (protocol)
- `cli/Sources/AgentCore/ClaudeCodeExecutor.swift` (M1)
- `cli/Sources/AgentCore/EventStreamParser.swift`
- `cli/Sources/AgentCore/ExecutionLane.swift` (enum, M1)
- `cli/Sources/AgentCore/CodexExecutor.swift` (M5)

## Inspirations

- **Codex/Cowork research brief** — characterizes Codex event stream, parallel-session vs shared-session split, OSWorld scores, known failure modes. See [[inspirations-cua-prior-art]] and [[../../docs/research/codex-vs-claude-cowork]].
- **Cowork preference order** (MCP > browser MCP > computer use) — drives `preferred_lane`. LD-4.
- **HN-via-Chrome-MCP narrative** — proves browser-MCP path beats server-side for "open X" tasks. Drives why `HackerNewsToMarkdown` recipe declares `preferred_lane: [.api, .browserMCP, .shellCurl]`.
- **open-codex-computer-use** — MCP-server-as-executor abstraction, relevant for M6 marketplace direction.

## Key Decisions

- 2026-04-29: Claude Code CLI for M1-M4. Cleanest JSON event stream. User already trusts it. Modestly stronger on the work (Opus 78% OSWorld).
- 2026-04-29: Codex CLI slots in at M5 behind same `CLIExecutor` protocol. Zero rewrite from M1.
- 2026-04-29: Both executors run with auto-approve permissions. Safety enforced at Mint layer, not delegated to CLI.
- 2026-04-29 (LD-4): Recipes declare `preferred_lane`. M1 implements as prompt hint; M5+ may enforce.

## Open Questions

- Codex CLI exact command + flags — `codex exec "<prompt>" --json --cd <workspace>` or different? Investigate before M5.
- Should `preferred_lane` enforce vs hint in M1? Lean: hint (smaller surface).
- M5 Codex executor — pin to specific GPT-5.5+ model version to avoid GPT-5.4 step-9 constraint drop?
- Expose Mint recipes as MCP server in M5+? Could let Codex/Gemini/opencode trigger our verified recipes.

## Gotchas

- Claude Code CLI's JSON event format may change between versions — pin version in README, abstract behind `EventStreamParser`.
- Don't trust the CLI's "completed" claim — that's why the `Verifier` exists (see [[recipes-and-verifiers]]).
- Codex parallel-session model is a non-feature for us. Don't let users assume it works that way in Mint.
- GPT-5.4's step-9 constraint drop is documented — if M5 ships before GPT-5.5 is stable, design for shorter recipes or pin to 5.5+.

## Sources

- [[../../docs/THINKING]] §2 (LD-4), §5
- [[../../docs/INSPIRATIONS]] (Agent Behavior section, Cowork preference order)
- [[../../docs/research/codex-vs-claude-cowork]]
