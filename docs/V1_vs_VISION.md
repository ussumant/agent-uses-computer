# V1 vs Vision — what's shipped vs what's aspirational

> Created 2026-04-30 to ground future sessions. The repo holds **two products** in the same docs:
> 1. **V1** — what's actually built and ships today. Matches the assignment brief.
> 2. **The Mint vision** — what this *could* grow into post-assignment. Captured in THINKING.md §0-11.
>
> **Don't conflate them.** V1 is solid because it's scoped to the brief. The vision is interesting but is *not* what was asked for.

---

## What the brief actually asked for

From the assignment screenshot:

> **Project 1 (Mac Computer Using Agent):** Build a minimal macOS agent that turns natural-language requests into actions.
>
> **Scope (≥2; 3 = bonus):** find 3 largest in folder + zip; convert .docx → .pdf (OK to mock if Word/LibreOffice unavailable); open Hacker News, grab top 5, save as Markdown.
>
> **Requirements:**
> - Input: NL command via **CLI or tiny menu-bar/SwiftUI UI**
> - Actions: **Mac-native means** (Swift/SwiftUI, AppleScript/JXA, PyObjC/osascript)
> - Safety: path whitelist + dry-run + confirm before writes
> - Observability: realtime log + final summary
>
> **Deliverables:** repo + README + Loom video demo.

Two things to underline:
- The brief says **CLI or menu-bar UI**, not "voice-controlled Wispr-style capsule with notch."
- The brief says **Mac-native means**, not "wrap an LLM agent."

I had been pattern-matching to "build a Wispr clone for Mac." That's the Mint vision, not the assignment.

---

## What V1 actually is (shipped 2026-04-30)

**`AgentUsesComputer.app`** — SwiftUI MenuBarExtra. ~1,725 lines of Swift across `cli/Sources/AgentCore/` (the engine) and `app/AgentUsesComputer/` (the UI shell).

### Architecture
- **Deterministic Swift recipes** — no LLM in the loop. Each recipe is hardcoded native code that does the task.
- `Recipe` protocol: `prepare(prompt:context:) → PreparedTask?` and `run(task:context:emit:) → [URL]`
- `AgentRunner` walks recipes in registration order, returns first match
- `PathPolicy` whitelist: expands `~`, rejects system locations, requires readable input folders, restricts writes to managed roots
- `PreparedTask` = the dry-run card (recipe name, prompt, dry-run inputs, output paths, safety warnings, stages, metadata)
- User clicks **Run** to execute, then the recipe runs and emits `TaskEvent` stream (started → stageChanged → log → progress → verificationPassed/Failed → completed)
- Filesystem verifier inspects artifacts on disk before completion
- Truth Strip renders stage labels as a live checklist
- Truth Card records prompt, recipe, inputs, verifier result, elapsed time, and artifacts
- Doctor preflights managed outputs, zip/unzip, network, and DOCX conversion mode
- Demo data helper creates safe sample folders under managed outputs
- Recent Runs persists summaries to `~/AgentUsesComputer/Outputs/run-history.jsonl`
- All output to `~/AgentUsesComputer/Outputs/`; scratch in `~/AgentUsesComputer/workspace/`

### Recipes
- **`LargestFilesZip`** — recursive scan, skip dirs/symlinks/zero-byte, sort by size, write `largest-files-<timestamp>-<id>.zip`. Verify exact archive entry count + names.
- **`DocxToPdf`** — find `.docx` directly inside folder, or accept an exact `.docx` file path. Use LibreOffice `soffice --headless --convert-to pdf --outdir ...` when available; otherwise use the assignment-approved documented mock fallback. Verify each PDF exists, non-empty, starts with `%PDF`.
- **`HackerNewsToMarkdown`** — open `news.ycombinator.com` for visible demo feedback, fetch top stories from Firebase API, write `hacker-news-top-<N>-<timestamp>-<id>.md`. Verify exactly N markdown links + valid HTTP URLs.

### What V1 explicitly does NOT have
- No Claude Code CLI subprocess, no LLM in the execution loop
- No notch UI
- No floating capsule
- No voice / Whisper
- No open-ended task support (refuses unknown prompts)
- No Cowork-style permission tiers
- No marketplace / shareable recipes
- No open-ended L2/L3 agent contracts; V1 recipes are deterministic and parameterized only within their allowlisted task family
- No `preferred_lane` enum
- No retry-on-verifier-failure (each recipe deterministic; either works or doesn't)

These aren't bugs. They're **out of scope for the assignment.** They're Mint vision territory.

### Build / verify
```bash
cd cli && swift test
xcodebuild -project app/AgentUsesComputer.xcodeproj -scheme AgentUsesComputer \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

---

## What the Mint vision is (aspirational, NOT shipped)

Captured in `THINKING.md` §0-11 + `INSPIRATIONS.md` + concept articles in `Knowledge/wiki/concepts/`. The vision is a Wispr-Flow-grade voice agent that wraps Claude Code CLI and adds verifier discipline + Cowork-style permissions + notch ambient + capsule input + marketplace.

### Vision components (all post-assignment)
- **Capsule** (NSPanel bottom-center) for hold-to-speak input
- **Notch** ambient progress + completion delight (when hardware notch is present)
- **Voice** via OpenAI Whisper API → whisper.cpp local
- **Claude Code CLI as executor** — Mint becomes the trust layer around an existing agent
- **L2 parameterized recipes** (Recipe is a contract, not a script)
- **`preferred_lane` enum** (MCP > browser-MCP > computer-use)
- **Cowork two-mode permission toggle** with per-recipe scoping
- **Truth Strip** rendering recipe contract subtasks live
- **Killer demo line:** "smolagents fails our exact brief task ~50% with 4× variance. Mint stays out of the agent business → 96% reliability."
- **Mint marketplace** for shareable recipes (M5+ in old milestone map)

### Why the vision still matters
- It's a real product idea, not just an assignment artifact
- The architectural patterns (verifier, recipe-as-contract, Cowork permission UX, three-layers-of-attention) are good even if not in V1
- Post-assignment, V1 could be the foundation that grows into the vision (V1's `Recipe` protocol can extend to L2, V1's PathPolicy can become Cowork-style tiered allowlist, V1's deterministic recipes can be joined by LLM-routed open-ended tasks)

But: the vision is not what V1 shipped. Don't ask V1 to be it.

---

## How to think about the docs going forward

| Doc | What it describes |
|---|---|
| **`README.md`** | What V1 is, how to build/run. Source of truth for V1. |
| **`docs/M1_ARCHITECTURE.md`** | V1 as-shipped architecture. Source of truth for V1. |
| **`docs/SAFETY.md`** | Pattern-allowlist policy. Mostly applies to V1's PathPolicy already; some text is vision-flavored, harmless. |
| **`docs/THINKING.md` §0-11** | The Mint vision. Aspirational, not V1. |
| **`docs/INSPIRATIONS.md`** | References that shaped both V1 and vision thinking. |
| **`docs/USER_STORY_VISUAL.md`** | Storyboard of the *vision's* M3-M4 happy path (capsule + notch + voice). NOT V1. |
| **`docs/research/codex-vs-claude-cowork.md`** | Research brief informing the *vision*, not V1. |
| **`Knowledge/wiki/`** | Compiled from the above. Articles describe the vision (built before V1 shipped). Will need a `/wiki-compile` to reflect the V1-vs-vision split. |

---

## What's next, honestly

Priority in order:

1. **Ship V1.** Record the Loom video, write the README install steps, submit. The brief is the brief.
2. **Decide if the Mint vision is worth pursuing post-assignment.** If yes, V1 is the foundation. If no, the vision stays in THINKING.md as a capture artifact.
3. **If pursuing the vision:** the natural next step is *replacing* one V1 deterministic recipe with a Claude-Code-wrapped version using the L2 contract pattern, to validate that the trust layer actually adds value over deterministic Swift. (E.g. swap `HackerNewsToMarkdown` deterministic → Claude-Code-routed with same verifier. Compare reliability + token cost + UX.)

---

## TL;DR for any future session

**If you're touching this repo, ask: "is this work for V1 (the assignment) or for the vision (the post-assignment product)?"** They have different scope, different architecture, different recipes. Don't bring vision-only concepts (capsule, notch, voice, Claude Code wrapper, L2 contracts, marketplace) into V1 work, and don't ground V1 work in vision-flavored docs without checking against `M1_ARCHITECTURE.md` and `README.md` first.
