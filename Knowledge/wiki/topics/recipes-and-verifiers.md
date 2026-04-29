---
topic: Recipes & Verifiers
last_compiled: 2026-04-29 (recompile r2)
sources_count: 3
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Recipes & Verifiers

> V1 note: this article captures the broader recipe-contract vision. The submitted V1 keeps execution deterministic: allowlisted Swift recipes parse prompts, execute native actions, and verify artifacts on disk. See `README.md`, `docs/M1_ARCHITECTURE.md`, and `docs/V1_vs_VISION.md`.

## Summary [coverage: high — 3 sources]

**A recipe is a contract, not a script.** It declares what kind of artifact must exist on disk for a class of tasks + how to verify it. The prompt template is a *hint* to Claude Code, not a command. The verifier on the filesystem is the truth.

M1 ships **L2 recipes** — parameterized templates (one `LargestFiles` recipe handles "3 vs 5 files", "Downloads vs Desktop", "zip vs tar" without new files). Three M1 recipes: `LargestFilesZip`, `PdfToDocx`, `HackerNewsToMarkdown`. Each has a corresponding `Verifier` that inspects the filesystem after the CLI finishes — no "done" notification fires until verifier passes. The HN recipe goes further: re-fetches headlines and asserts ≥80% overlap with extracted ones, catching hallucination directly.

Recipes also declare a **`preferred_lane`** — for "open X" web tasks, the prompt template hints Claude Code toward browser-MCP path (or a known-working API like HN's Firebase endpoint), not a naive HTML scrape. This came directly from the HN-via-Chrome-MCP narrative in INSPIRATIONS.

## Current State [coverage: medium — 2 sources]

- L2 recipe shape locked (LD-1, 2026-04-29)
- All three M1 recipes designed, none implemented in Swift
- `Recipe` protocol shape outlined; exact Swift signatures still to define (next jam item)
- Verifiers planned per-recipe; generic `Verifier` runs `ArtifactContract` against filesystem

## Architecture & Code

### The L1 → L4 spectrum

| Level | What a "recipe" is | Example | Where |
|---|---|---|---|
| L1 — Hardcoded script | Exact prompt + exact verifier | "Zip exactly 3 files from ~/Downloads" | Rejected (brittle) |
| **L2 — Templated task** | Parameterized prompt + parameterized verifier | `LargestFiles(N, folder, archive_format)` | **M1 target** |
| L3 — Composable tools | Matcher + tool whitelist + contract; agent picks order | "Match this intent, use these tools, verify against this contract" | M5 |
| L4 — Open-ended w/ contract | Just give Claude Code everything + a contract | "Make this artifact exist with these properties" | M6 |

### `Recipe` protocol shape (M1, L2)

```swift
protocol Recipe {
    func matches(_ transcript: String) -> Bool
    func prompt(from transcript: String, workspace: URL) -> String
    func contract(from transcript: String) -> ArtifactContract
    func verify(workspace: URL, contract: ArtifactContract) -> VerificationResult
    var preferredLane: [ExecutionLane] { get }  // e.g. [.browserMCP, .api, .shellCurl]
}
```

The two `from transcript` arguments make this L2 (parameterized) instead of L1 (hardcoded). Adding "5 files instead of 3" or "tar instead of zip" requires zero new files — just better parameter parsing in the same recipe.

### `ArtifactContract` (declarative)

Example for zip task: `{ path: "<workspace>/largest.<ext>", mustExist: true, mustContain: <N> entries, totalSize: > 0 }`. Both `<ext>` and `<N>` come from the parsed transcript.

### Three M1 recipes

**Recipe A — `LargestFilesZip`** (handles `LargestFiles*` family)
- Matches: "largest files" + folder path + archive format ("zip" / "tar" / "archive")
- Prompt: structured instruction telling Claude Code to scan `<folder>`, rank by size, write `<workspace>/largest.<ext>` with top N
- Contract: archive exists, contains exactly N entries, each is a real file from `<folder>`
- Verifier: extract in temp, count entries, confirm size ranking via `stat`
- Preferred lane: `[.shell]`

**Recipe B — `PdfToDocx`**
- Matches: ".pdf" + "convert" + (".docx" or "Word")
- Prompt: instruct CLI to use `soffice --headless --convert-to docx`; fallback `pandoc` if available
- Contract: output `.docx` exists, > 0 bytes, valid zip header (docx is a zip)
- Verifier: file exists + magic bytes check
- Preferred lane: `[.shell]`

**Recipe C — `HackerNewsToMarkdown`**
- Matches: "Hacker News" + "headlines" + "markdown"
- Prompt: **prefer Firebase API** (`https://hacker-news.firebaseio.com/v0/topstories.json` + per-item lookup) over HTML scrape; fall back to browser-MCP DOM scrape if API blocked
- Contract: output `.md` exists, contains exactly N markdown links, each URL parses
- Verifier: parse markdown, count links, validate URL shape, **re-fetch HN and assert ≥80% headline overlap** — anti-hallucination guard
- Preferred lane: `[.api, .browserMCP, .shellCurl]` — explicitly de-prioritize naive HTML scrape (the HN-via-Chrome-MCP narrative showed this matters)

### Cowork-style live rendering of the contract

The contract's named subtasks render in the activity pane as a **Truth Strip** ticking through during execution: "1. Find largest → 2. Zip → 3. Verify." Steal directly from Cowork's right-side Progress panel. See [[observability-and-truth-card]].

Files (planned):
- `cli/Sources/AgentCore/Recipes/Recipe.swift` (protocol)
- `cli/Sources/AgentCore/Recipes/ArtifactContract.swift`
- `cli/Sources/AgentCore/Recipes/Verifier.swift`
- `cli/Sources/AgentCore/Recipes/LargestFilesZip.swift`
- `cli/Sources/AgentCore/Recipes/PdfToDocx.swift`
- `cli/Sources/AgentCore/Recipes/HackerNewsToMarkdown.swift`

## Inspirations

- **Pawscript lesson — end-to-end testing = look at the artifact.** Drives the `Verifier` requirement. See [[pawscript-lessons-applied]].
- **HuggingFace smolagents** — measured failure data for our exact brief task: 24 steps / 137s / 140k tokens to fail vs 8 steps / 17.8s to succeed. Drives the auto-retry-on-verifier-failure proposal. See [[inspirations-cua-prior-art]].
- **Cowork Progress panel** — renders 3-subtask checklist live (Fetch → Save → Verify) — literally `Recipe.contract()` made visible. We steal this rendering for the Truth Strip.
- **HN-via-Chrome-MCP narrative** — the 4-call best path proves browser-MCP / Firebase API beats naive HTML scrape. Drives the `preferred_lane` declaration.

## Key Decisions

- 2026-04-29: **A recipe is a contract, not a script.** Single most important framing in this article.
- 2026-04-29 (LD-1): Recipes are L2 — parameterized templates, not L1 hardcoded scripts. Spectrum named for future reference: L1 → L2 (M1) → L3 (M5) → L4 (M6).
- 2026-04-29 (LD-4): Recipes declare a `preferred_lane` (e.g. `[.api, .browserMCP, .shellCurl]`). Matches Cowork's tool preference order.
- 2026-04-29 (LD-5): Recipe contract subtasks render live in the activity pane as a Truth Strip (Cowork pattern).
- 2026-04-29: HN verifier re-fetches and cross-checks ≥80% overlap. Anti-hallucination, not just structural validation.
- 2026-04-29: M1 refuses prompts that don't match a known recipe. Honesty over flexibility.

## Open Questions

- Recipe matching: hardcoded keyword regex (predictable, brittle to phrasing) vs. small Haiku call to classify intent (flexible, latency, cost). Lean: regex for M1, swap to LLM router in M5 behind same `IntentMatcher` protocol.
- Auto-retry on verifier failure with structured "here's what went wrong, fix it" prompt? Lean: yes, one retry. See [[open-questions-and-decisions]].
- Workspace policy for tasks targeting user paths ("zip files in my Downloads") — run in place vs copy-to-workspace?
- Should `preferred_lane` actually constrain Claude Code, or just hint? In M1 it's a hint embedded in the prompt template; M5 might enforce.

## Gotchas

- Don't add LLM calls for routing/classification in M1 — `RegexMatcher` only (CLAUDE.md rule).
- The CLI's "completed" claim doesn't count. Only the verifier counts.
- For HN: don't trust naive HTML scrape — page changes break it, and WebSearch fallback can return *thehackernews.com* (cybersecurity site, wrong content) under the right label. Verifier-on-disk catches this only if the verifier is strict about URL shape and headline cross-check.

## Sources

- [[../../docs/THINKING]] §2 (LD-1, LD-4, LD-5), §5, §7
- [[../../docs/INSPIRATIONS]] (HN-via-Chrome narrative, Cowork Progress panel, smolagents data)
- [[../../CLAUDE]]
