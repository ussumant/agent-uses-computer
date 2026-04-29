# agent-uses-computer — Thinking Doc

> Living planning doc. Not a final spec. Edit freely.
> Started: 2026-04-28. Last touched: 2026-04-30.
>
> **⚠️ Grounding note (2026-04-30):** V1 of the assignment shipped as a **deterministic native Swift app** — no Claude Code wrapper, no notch, no voice, no capsule. See [`V1_vs_VISION.md`](V1_vs_VISION.md) for the boundary. **Sections 0-11 below describe the aspirational "Mint vision"** — kept as the post-assignment direction. **`M1_ARCHITECTURE.md` and `README.md` describe what V1 actually is.** Don't conflate.
>
> **Naming note:** earlier drafts called this "Mint Agent" — wrong, "Mint" = Workflow Recorder. This is the Project 1 / school assignment. Repo: `Coding/agent-uses-computer/`.

---

## 0. North Star

A Mac-native voice agent that makes work *feel* like it's getting done in the background — but with the truth visible so you can trust it. Hold a hotkey, speak a task, the agent runs it, an ambient notification fires when done. A status pane lets you peek at running and past tasks. Polish should *wow*.

**One-liner:** Wispr Flow's mic, but for executing tasks instead of dictating text.

**The taste line (from Pawscript):** push past the demo illusion. The agent says "done" only when truth on disk says it is.

---

## 0a. Exploration — what's out there (user notes 2026-04-29)

> 📂 **Inspirations live in [`INSPIRATIONS.md`](INSPIRATIONS.md)** — categorized dump zone for links, screenshots, quotes, half-thoughts. Drop stuff in freely; the table below summarizes the load-bearing ones.
>
> 📚 **Knowledge wiki** at `Knowledge/wiki/` (compiled from this repo via `/wiki-compile`). Config in `.wiki-compiler.json`. First run: `/wiki-init` to propose topics, then `/wiki-compile` to build. Searchable, cross-linked synthesis of all docs + code.

**Existing tools / inspo:**

| Tool | What's good | What to steal |
|---|---|---|
| **Claude Cowork** | With right setup, smooth. Permission-aware. | "Ask before doing" beat. Live "tasks I need to do" list visible to user. |
| **HuggingFace small CUA agents** | Demo wow factor | Unpredictable — took 3 tries for a simple task. **Lesson: make feedback / re-try the first-class loop**, not the exception. |
| **Codex CLI** | TBD — investigate event stream + permission model | — |

**Interface inspo:**
- **Mac notch** (DynamicNotch / NotchNook style) — ambient progress without a window
- **Live Activity** — iOS-style live updates pinned to a surface; on Mac this maps to notch or menu bar
- Wispr Flow (already locked as the mic interaction model)

**Implication for Mint:** the capsule isn't the only surface. The notch could *be* the always-on "task in progress" indicator. Capsule = input. Notch = ambient status. Activity pane = deep dive. Three layers of observability matched to three layers of attention.

---

## 0b. UX Philosophy (user notes 2026-04-29)

The product should make users feel:

1. **Super delighted when a task completes.** Completion is the moment we earn — not the moment we move past. Sound, animation, the artifact appearing.
2. **The act of working is reward in itself.** Watching the agent do its thing is satisfying. Slows down the perception of time. Anti-anxiety, not just productivity.
3. **In control, even when delegating.** The CUA pattern fails when users feel they've handed over a black box. Visible mechanics → trust.

**Design heuristic from this:** every screen should answer "what is the agent doing right now, and what proof will I have when it's done?" If a screen doesn't, it's noise.

---

## 0c. Metrics we'll track (user notes 2026-04-29)

Per task:
- **Task success rate** — verifier passed / total runs (per recipe)
- **Number of steps** — tool calls in the agent loop
- **Time taken** — preflight to verify-passed

These get logged per run by `TaskStore` and surfaced in the truth card. Cross-run aggregation is a M5+ "Stats" pane.

**Why this matters now:** these metrics define what "improving the agent" means. If success rate is 60%, we know what to fix. If steps is 12 for a 1-step task, the recipe prompt is bad. **Metrics are the architecture of getting better, not just bragging rights.**

---

## 1. The Brief (Project 1)

> Build a minimal macOS agent that turns natural-language requests into actions.
>
> **Scope (≥2; 3 = bonus):**
> - Find 3 largest files in `<folder>` and zip them
> - Convert `<file>.pdf` to `.docx` using LibreOffice (or pandoc / Word)
> - Open Hacker News, scrape top 5 headlines, save as Markdown
>
> **Requirements:** Native CLI/macOS (Swift/SwiftUI/UIKit, AppleScript/JXA, PyObjC). Safety: dry-run + allowlist + clear errors. Observability: live progress + final summary.
>
> **Deliverables:** Repo with runnable app/script + README + a video demo explaining design + safety + architecture.

---

## 2. Decisions Locked (with why)

| Decision | Choice | Why |
|---|---|---|
| Action surface | Shell + filesystem + web | Brief examples are all shell-ish. GUI computer-use is too fragile to ship "flawlessly." |
| Executor | Claude Code CLI (M1-M4), Codex slot in M5 | Cleanest JSON event stream → renderable as truth. We already trust it. |
| Safety model | Pattern allowlist (regex) | Predictable, fast, no LLM-classifier latency. Documented in `docs/SAFETY.md`. |
| Voice (hackathon) | OpenAI Whisper API | Half-day saved vs. local. Fall back to typing if it flakes. |
| Voice (post-hack) | whisper.cpp local | Real Wispr-Flow polish, offline. Behind same `Transcriber` protocol so it slots in. |
| Build philosophy | No throwaway code | Each milestone wraps the previous. Protocols introduced early get new implementations later, not rewrites. |
| M1 verification model | **Filesystem is the source of truth, not the CLI's stdout** | Pawscript lesson: "completed" can lie. Artifacts on disk can't. |
| M1 scope | Refuses tasks that don't match a known recipe | We commit to verifiable tasks only in M1. Open-ended comes in M2+ with honest "unverified" labeling. |
| Repo location | `Coding/agent-uses-computer/` | Already created. Matches brief's language. Avoids "Mint" naming collision with Workflow Recorder. |
| Notch code reuse | Local SwiftPM dep on `Coding/companion notch/` | Cleanest. Improvements in companion-notch propagate. No duplication. |
| **Mint is the trust layer, not the agent (LD-11)** | **We don't build a CUA. We wrap Claude Code CLI.** | Surfaced by the question "don't we need a computer use agent to execute the tasks?" Anthropic already ships the agent (Claude Code). Mint adds: native Mac UI (capsule + notch + pane), filesystem-grounded verifier, recipe contracts, pattern allowlist safety, observable mechanics. M1's three brief tasks are all shell — Claude Code CLI's native bash + curl + write are sufficient. NO GUI computer-use needed for M1. GUI control (Mail.app reply etc.) is M5+ via wired computer-use MCP or Anthropic Computer Use API. Reframe: smolagents fails because it tries to BE the agent and GUI is fragile; Mint stays out of the agent business and adds verifier discipline → 96% reliability. |
| **Recipe genericness (LD-1)** | **L2 — parameterized templates**, not L1 scripts | Single `LargestFiles` recipe handles "3 vs 5", "Downloads vs Desktop", "zip vs tar" via `Recipe.prompt(transcript, workspace) → String` and `Recipe.contract(transcript) → ArtifactContract`. Spectrum: L1 hardcoded → L2 templated (M1) → L3 composable tools (M5) → L4 open-ended (M6). **Reframe: a recipe is a contract, not a script.** |
| **Two surfaces, role-separated (LD-2-revised, supersedes LD-2)** | **Capsule for input, notch for ambient status** | LD-2's "notch IS the capsule" was reversed 2026-04-29 after honest pressure-test. Capsule (bottom-center NSPanel non-activating, Wispr-style) handles input ritual: hold-to-speak → waveform → transcript flash → dispatch → invisible. Notch (when present) handles ambient status: progress arc around perimeter while task runs, brief expand-down on completion. **No fake notch.** On non-notch displays, the notch role degrades to a menu-bar icon with progress glyph + native completion notification. Reasoning: Wispr-style capsule wins on familiarity, eye travel, real estate, and works on every display. Notch wins on ambient progress for hardware that has it. Forcing one surface to do both jobs degraded the experience on non-notch displays (the dominant productivity setup). |
| **Permission UX (LD-3)** | **Cowork two-mode toggle wholesale** | Global toggle: "Ask before acting" (hand) / "Act without asking" (warning). Per-recipe + per-tool-category scoping in auto mode. Per-app frontmost-check before each action. Settings persist per scope. Closes the open question on permission UX. |
| **Tool preference order (LD-4)** | **Cowork tier order**: dedicated MCP > browser MCP > computer use | For "open X" web tasks: browser-MCP path beats server-side fetch (HN-via-Chrome narrative confirmed this). Recipes declare a `preferred_lane`. Verifier catches the rest. Computer use (GUI control) stays out of scope until M6. |
| **Render contract live (LD-5)** | **Truth Strip checklist** in activity pane | Cowork shows "1. Fetch → 2. Save → 3. Verify" as task runs. We render `Recipe.contract()` subtasks the same way. Notch shows progress ring; activity pane shows the named-stage checklist. |
| **Output location (LD-8)** | `~/MintAgent/Outputs/` always | All artifacts land in one mint-managed folder regardless of input source. Predictable, easy to find, simpler workspace lifecycle. Workspace (`~/MintAgent/workspace/<task-id>/`) is internal scratch; on verifier-pass, artifact moves to `~/MintAgent/Outputs/`. Trades "in-place" mental model for predictability — user always knows where to look. |
| **Recipe registration (LD-9)** | Hardcoded array in `main.swift` for M1 | `let recipes: [any Recipe] = [LargestFilesZip(), PdfToDocx(), HackerNewsToMarkdown()]`. Adding a 4th recipe = edit one array + write one file. Switch to a registry pattern in M5+ when user-defined recipes arrive (M6 marketplace). No yak-shaving in M1. |
| **Auto-retry on verifier fail (LD-10)** | Configurable per-recipe (default = 1 retry) | `Recipe` exposes `maxRetries: Int { get }` (default 1). On verifier-fail, re-prompt Claude Code with structured failure context: "Last attempt produced X but contract requires Y. Try again." Improves reliability numbers (matches HuggingFace lesson). Per-recipe override means HN scrape can retry once, PDF conversion can be `maxRetries: 0` if soffice failure is unrecoverable. |

---

## 3. Open Questions (active jam)

These are unresolved and need conversation before we lock them.

- [ ] **Hackathon timebox?** 24h, 48h, weekend? Determines how aggressively we cut M4 features and how many demo rehearsals we get.
- [ ] **Live demo or video submission?** Live = rehearsed happy-path matters more. Video = we can re-shoot.
- [ ] **Recipe matching strategy?** Hardcoded keyword regex (predictable, brittle to phrasing) vs. small Haiku call to classify intent (flexible, adds latency, costs $). Lean: hardcoded for M1, swap to LLM router in M5 behind same `IntentMatcher` protocol.
- [ ] **What's *the* clip in the demo video?** The single 8-second moment that sells it. Once we name it, M3-M4 work serves that clip.
- [ ] **Multi-task concurrency in M2+?** Can two tasks run in parallel? If yes, how do we render? Lean: single-task queue in M1-M4, parallelism in M5.
- [ ] **Transcript confirm window?** Wispr shows transcript briefly before committing. Do we? Adds 500ms but catches misheard tasks.
- [ ] **Workspace policy for tasks that explicitly target user paths?** "Zip files in my Downloads" — do we run in `~/Downloads` directly, or copy to workspace, run, copy back? Latter is safer but adds latency and breaks "in place" mental model.
- [ ] **Notch vs. capsule vs. both?** New from §0a. Capsule for *input* feels right (you focus on it to speak). Notch for *ambient status* (peripheral awareness while you work). Are these complementary or do we pick one? Lean: capsule for input, notch for ambient progress. Both ship in M3+. Investigate DynamicNotchKit / NotchNook libraries for prior art.
- [ ] **Retry / feedback loop as first-class?** From HuggingFace lesson: small CUA failed 2/3 attempts. If our verifier fails, do we auto-retry once with the failure context fed back to the CLI? Or just surface failure and let user re-issue? Lean: one auto-retry on verifier failure with structured "here's what went wrong, fix it" prompt.
- [ ] **Permission UX — "ask before doing" beat from Cowork.** Even for non-destructive tool calls, do we show a 1-second "about to run X" preview that user can cancel? Or only for destructive? Lean: only destructive (latency tax otherwise).
- [ ] **`doctor` preflight as user-facing command?** From open-codex-computer-use. We have preflight implicitly in `AgentRunner` — should `mint doctor` be a separate CLI command that checks Claude Code installed, soffice installed, mic permission, workspace writable, network, and prints a green/red checklist? Lean: yes, ship in M1 — solves "judge runs it on a fresh machine" problem.
- [ ] **Investigate Fazm before locking voice architecture.** awesome-computer-use lists Fazm as "voice-controlled AI agent for macOS using accessibility APIs and ScreenCaptureKit" — closest cousin to what we're building. Worth 30 min of code-reading before M4 to either steal patterns or confirm our path is different.
- [ ] **Expose recipes as MCP server in M5+?** From open-codex-computer-use's MCP-as-executor pattern. If our `Recipe` protocol is clean, we could publish it as MCP and let *other* agents (Codex / Gemini / opencode) trigger our verified recipes. Could be a real Mint marketplace lever.

---

## 4. Pawscript Lessons → Mint Application

The hackathon learnings from last time, mapped directly to design choices here.

| Lesson | Mint application |
|---|---|
| Magic → mechanics | Name every checkpoint: preflight → capture → intent → dispatch → execute → verify → complete. Each emits an event. Each can fail with a typed reason. |
| Product promise vs. implementation reality | M1 promises **three reliable task families**, not "any task." Open-ended tasks are explicitly tagged "unverified." |
| End-to-end testing = look at the artifact | Every recipe has a `Verifier` that inspects the filesystem after the CLI finishes. No "done" notification until verifier passes. |
| Narrow the demo path | Demo leads with the three deterministic recipes. One ad-hoc task at the end, framed honestly as "best-effort, unverified." |
| Debug at right abstraction | Truth card surfaces: transcript → prompt sent → tool calls streamed → files written → exit code → verifier result → artifact path. Not "✅ done" — the chain. |
| Ambition needs checkpoints | State machine in `AgentRunner` with explicit named stages, all observable. |
| Push past demo illusion | HN recipe verifier re-fetches headlines and asserts ≥80% overlap with what the agent extracted. Catches hallucination directly. |

**The pattern we're following:** dream big → map the flow → identify the brittle boundary (CLI subprocess) → make truth observable (filesystem verification) → build the narrow reliable loop (M1 with 3 recipes) → expand autonomy only after the loop is trustworthy (M2+).

---

## 5. Architecture (current thinking)

**The architectural bet:** the CLI can lie. The filesystem can't. Every "did this work?" answer comes from inspecting actual artifacts on disk.

```
┌───────────────────────────────────────────────────┐
│  mint run "find 3 largest in ~/Downloads, zip"    │  ← CLI entrypoint (M1)
└───────────────────────┬───────────────────────────┘
                        ▼
              ┌──────────────────┐
              │  IntentMatcher   │  ← which recipe is this?
              └────────┬─────────┘
                       ▼
              ┌──────────────────┐
              │     Recipe       │  ← only thing that knows the task
              │  ─ matches?      │
              │  ─ prompt        │
              │  ─ contract      │
              │  ─ verifier      │
              └────────┬─────────┘
                       ▼
              ┌──────────────────┐
              │  AgentRunner     │  ← dumb orchestrator
              │  preflight       │
              │  → dispatch      │
              │  → stream        │
              │  → verify        │
              │  → emit truth    │
              └────────┬─────────┘
                       ▼
              ┌──────────────────┐
              │ ClaudeCodeExec   │  ← thin subprocess wrapper
              └──────────────────┘
```

**Five primitives, each with one job:**

1. `Recipe` — task knowledge lives here. Adding a new task = writing a new file. Nothing else changes.
2. `ArtifactContract` — declarative description of what must exist on disk for "done."
3. `Verifier` — runs contract against filesystem. Returns `passed | failed(reason)`.
4. `AgentRunner` — task-agnostic state machine. `preflight → dispatch → stream → verify → emit`.
5. `ClaudeCodeExecutor` — subprocess + JSONL parser. Doesn't know what task is running.

**Protocols introduced early that pay off later:**
- `CLIExecutor` → enables `CodexExecutor` in M5 with zero rewrite
- `Transcriber` → enables swap from `OpenAIWhisperTranscriber` (M4) to `LocalWhisperTranscriber` (M5)
- `IntentMatcher` → enables swap from `RegexMatcher` (M1) to `LLMRouter` (M5+)
- `Recipe` → enables user-defined recipes in M6 (Mint marketplace tie-in)

---

## 6. Milestones

Each milestone is a real shippable product. The next *wraps* the previous, never replaces.

### M1 — The Truth Loop ⬅ start here

**Definition of done:**
```bash
for i in {1..50}; do mint run "find 3 largest files in ~/Downloads and zip them"; done
# All 50 produce truth cards. Failures are typed. No zombie state.
```
Same loop for the other two brief recipes.

**Ships:** `mint` CLI binary, callable from terminal, end-to-end with verification.

**Permanent code (built once, used forever):**
- `AgentRunner` (state machine)
- `CLIExecutor` protocol + `ClaudeCodeExecutor`
- `EventStreamParser`
- `SafetyClassifier` (pattern allowlist)
- `WorkspaceManager` (`~/MintAgent/workspace/<task-id>/`)
- `TaskStore` (per-run JSON dump for now)
- `Recipe` protocol + 3 recipes
- `ArtifactContract` + `Verifier`
- `IntentMatcher` protocol + `RegexMatcher`

**Explicitly NOT in M1:** UI, menu bar, capsule, voice, persistence beyond JSON, multi-task concurrency, open-ended task support, Codex executor.

**The HN verifier deserves a callout:** re-fetches headlines after agent runs and asserts ≥80% overlap with extracted ones. This is the anti-hallucination guard.

### M2 — The Mac App Shell

SwiftUI menu-bar app that imports M1 as a Swift module. Activity pane renders live event stream + truth card. Type prompt into a text field.

**New code:** `MenuBarExtra` app, `ActivityPaneView`, `TaskCard`, `TruthCardView`, `ConfirmDialogView`.

**Reuses M1 unchanged.** Validates the visual language for everything above.

### M3 — Capsule + Hotkey (text input)

Floating `NSPanel` capsule with global hotkey. Press → capsule appears → type → enter → dispatches into M1 runner → result in M2 pane. Voice stub: capsule has the visual but is keyboard-driven.

**New code:** `FloatingMicView`, `HotkeyManager`, `CapsuleStateMachine`.

**Why text first:** locks the capsule UX before voice complicates it. Demo-day fallback: type if Whisper flakes.

### M4 — Voice Layer ⬅ hackathon submission target

Hold-to-speak via OpenAI Whisper API. Live audio waveform. Transcript flashes for 500ms before dispatch (Wispr cancel window).

**New code:** `AudioCapture`, `Transcriber` protocol + `OpenAIWhisperTranscriber`.

**Reuses M1+M2+M3 unchanged.** Voice is highest-risk and most-replaceable; building it last means demo never depends on STT.

### M5 — Hardening (post-hackathon)

- `LocalWhisperTranscriber` (whisper.cpp) behind same `Transcriber` protocol
- `CodexExecutor` behind same `CLIExecutor` protocol
- Settings UI (executor switch, hotkey customization)
- SQLite persistence (replaces JSON via same `TaskStore` interface)
- Failure recovery polish, notification deep links
- Recipe library expands

### M6 — Shareable Recipes (future, ties to Mint marketplace)

Recipes become user-definable, exportable, shareable. On-ramp into the broader Mint direction.

---

## 7. M1 Recipes (the entire deliverable for milestone 1)

### Recipe A — `LargestFilesZip`
- **Matches:** "largest files" + a folder path + "zip" / "archive"
- **Prompt template:** structured instruction telling Claude Code to scan `<folder>`, rank by size, write `<workspace>/largest.zip` with top N
- **Contract:** `largest.zip` exists, contains exactly N entries, each is a real file from `<folder>`
- **Verifier:** unzip in temp, count entries, confirm size ranking via `stat`

### Recipe B — `PdfToDocx`
- **Matches:** ".pdf" + "convert" + (".docx" or "Word")
- **Prompt template:** instruct CLI to use `soffice --headless --convert-to docx`
- **Contract:** output `.docx` exists at expected path, > 0 bytes, valid zip header (docx is a zip)
- **Verifier:** file exists + magic bytes check

### Recipe C — `HackerNewsToMarkdown`
- **Matches:** "Hacker News" + "headlines" + "markdown"
- **Prompt template:** fetch news.ycombinator.com, extract top N from `.titleline > a`, write structured markdown
- **Contract:** output `.md` exists, contains exactly N markdown links, each URL parses
- **Verifier:** parse markdown, count links, validate URL shape, **re-fetch HN and assert ≥80% headline overlap**

---

## 8. Risks & Unknowns

| Risk | Likelihood | Mitigation |
|---|---|---|
| Claude Code CLI's JSON event format changes between versions | Medium | Pin version in README; abstract behind `EventStreamParser`. |
| HN scraping breaks because page changes | Medium | Verifier catches it (overlap drops). Recipe prompt can be updated independently. |
| `soffice` not installed on judge's machine | High | README install step + preflight check. Fallback to `pandoc` if available. |
| Mic permission UX is jarring on first launch | Medium | Onboarding screen in M3 explains why. |
| Whisper API key required for M4 | High (for demo) | Ship with `.env.example`, fall back to text input gracefully. |
| Demo machine is a different Mac than build machine | Medium | M5 ships proper bundle. For hackathon, rehearse on demo machine. |

---

## 9. Parking Lot (out of scope, capture only)

Things we've explicitly decided NOT to build, but worth remembering:

- GUI computer-use (clicking through Mail.app etc.)
- AppleScript / JXA app control
- Multi-step task chaining ("then do X")
- Cloud sync of task history
- Multi-task parallelism (M5+)
- Recipe sharing / marketplace (M6, ties to Mint)
- Voice-driven recipe authoring
- Mobile companion
- Anything Hoomanely / Lingotune / Job hunt related (out of scope per Canopy sprint)

---

## 10. Changelog

- **2026-04-28** — Initial brainstorm. Locked: shell scope, dual executor, pattern allowlist, local Whisper.
- **2026-04-29 (a)** — Pawscript lessons applied. Added Verifier concept, truth card, anti-hallucination check on HN recipe.
- **2026-04-29 (b)** — Reframed milestones to compounding (no throwaway). M1 = CLI-only truth loop. Voice deferred to M4.
- **2026-04-29 (c)** — M1 narrowed to "prove the assignment is achievable, refuse anything else." Open-ended tasks deferred to M2+.
- **2026-04-29 (d)** — Restructured as living thinking doc with open questions + parking lot.
- **2026-04-29 (e)** — User folded in CUA exploration notes: Cowork / HuggingFace / Codex inspo, notch + Live Activity interface ideas, UX philosophy ("act of working is reward"), metrics (success rate / steps / time). New open questions: notch vs. capsule, retry-as-first-class, "ask before doing" beat.
- **2026-04-29 (f)** — Located repo: `Coding/agent-uses-computer/` (already exists). Renamed away from "Mint" to avoid confusion with Workflow Recorder. Locked SwiftPM `cli/` + Xcode `app/` layout so milestones compound. Identified `Coding/companion notch/` as reusable prior art for M3.
- **2026-04-29 (g)** — Bootstrapped repo (README, CLAUDE.md, .gitignore, docs/ scaffolding, INSPIRATIONS.md with 7 categories). Set up wiki compiler config at `.wiki-compiler.json` for searchable cross-linked knowledge.
- **2026-04-29 (h)** — Filed three repos into INSPIRATIONS.md: **boring.notch** (8.8k⭐ notch UI patterns — hover-to-expand, multi-slot routing, viz pattern), **open-codex-computer-use** (602⭐ MCP-based CUA — `doctor` preflight, MCP-as-executor abstraction), **awesome-computer-use** (548⭐ research index — Fazm is closest cousin, Claude Computer Use Mac Demo, OmniParser).
- **2026-04-29 (i)** — Compiled initial wiki: 16 topic articles, 3 concept articles ([[truth-over-claims]], [[protocols-as-time-travel]], [[three-layers-of-attention]]), schema, INDEX. All sources current (2026-04-29).
- **2026-04-29 (j)** — User dropped 7 screenshots + smolagents Computer Use Agent (HF) link. **Key finding: smolagents running our exact brief task fails ~50% (24/30 steps, 137s, 140k tokens to fail) and succeeds 8 steps/17s when it works — ~3-4× variance on identical input. Direct measured evidence that GUI computer-use is the wrong scope.** Filed: smolagents (with both runs), Cowork progress-panel rendering of subtasks (Fetch → Save → Verify — literally our recipe pipeline as UI), Cowork permission UX (two-mode toggle + per-connection scoping — gold standard for [[safety-and-permissions]]).
- **2026-04-29 (k)** — **Major decisions locked**: LD-1 recipes are L2 contracts (parameterized templates), LD-2 notch IS the capsule (Dynamic Island metaphor — drops `FloatingMicView` + `NSPanel` entirely), LD-3 Cowork two-mode permission toggle adopted wholesale, LD-4 tool preference order = MCP > browser-MCP > computer-use (recipes declare `preferred_lane`), LD-5 Truth Strip renders contract live, LD-6 killer demo line locked, LD-7 user story walkthrough captured as §11. New §12 next-jam list.
- **2026-04-29 (l)** — Folded in research brief (`docs/research/codex-vs-claude-cowork.md`) compiled by another Claude session — Codex / Claude Code / Cowork comparison with OSWorld scores, tiered permission model details, and HN-via-Chrome-MCP narrative. Filed Clicky (github.com/farzaa/clicky + local `Coding/clicky/`) as cursor-anchored AI buddy reference. Three new INSPIRATIONS entries.
- **2026-04-29 (m)** — **LD-2 reversed.** Honest pressure-test surfaced that "notch IS the capsule" traded function fit for elegance: input on the notch is worse-ergonomics than a bottom-center capsule, and external displays / non-notch Macs (the dominant productivity setup) get a degraded fake-notch experience. **New LD-2-revised: capsule for input (bottom-center, Wispr-style, NSPanel non-activating), notch for ambient status (progress arc + brief completion expand on hardware-notch Macs only). No fake notch — non-notch displays get menu-bar icon + native notification.** Restores `FloatingMicView` to M3 scope (input-only role); narrows notch role (ambient + completion only).
- **2026-04-29 (n)** — **M1 architecture aligned.** Three new locked decisions: LD-8 output location = `~/MintAgent/Outputs/` always (predictable), LD-9 recipe registration = hardcoded array in `main.swift` (M1 simplest), LD-10 auto-retry = configurable per-recipe (default 1, matches HuggingFace failure lesson). Concrete file structure, L2 Recipe Swift signatures, and 4-day vertical-slice build order written into `docs/M1_ARCHITECTURE.md`. The killer demo line lives in M1's `mint reliability` command.
- **2026-04-29 (o)** — **LD-11 locked: Mint is the trust layer, not the agent.** Surfaced by the question "don't we need a computer use agent to execute the tasks?" Reframed: Anthropic already ships the agent (Claude Code CLI). Mint wraps it with verifier + UI + safety + recipes. **Milestone collapse: M1 = SwiftUI menu bar app + truth loop** (not a CLI binary as separate deliverable). Old M1+M2 merge. New milestone map: M1 (Mac app + truth loop, was M1+M2) → M2 (capsule + notch, was M3) → M3 (voice, was M4) → M4 (hardening, was M5) → M5 (marketplace + GUI recipes, was M6). M1_ARCHITECTURE.md reframed accordingly.
- **2026-04-30 (p)** — **GROUNDING: V1 shipped as a different product than the Mint vision in §0-11.** Re-read of the brief surfaced that the assignment asks for "Mac-native means (Swift/SwiftUI, AppleScript/JXA, PyObjC/osascript)" — *not* "wrap an LLM agent." V1 was implemented overnight as **deterministic native Swift recipes** with no Claude Code wrapper, no notch, no voice, no capsule. ~1,725 lines: PathPolicy whitelist, prepared-task dry-run, explicit Run button, filesystem verifier, realtime event stream, mock-mode env var for doc conversion. Three recipes: `LargestFilesZip`, `DocxToPdf` (note: brief is .docx → .pdf, not .pdf → .docx as I'd been planning), `HackerNewsToMarkdown`. Output dir `~/AgentUsesComputer/Outputs/`. **The Mint vision (capsule + notch + voice + Claude Code wrapper + L2 contracts + marketplace) is now classified as the post-assignment direction, not the V1 spec.** New `docs/V1_vs_VISION.md` makes the boundary explicit. `M1_ARCHITECTURE.md` is now the V1-as-shipped truth; `README.md` matches.

---

## 10a. Repo layout (locked)

```
Coding/agent-uses-computer/
├── .git/
├── README.md
├── docs/
│   ├── THINKING.md          # this doc moves here
│   ├── ARCHITECTURE.md
│   ├── SAFETY.md
│   └── DEMO_SCRIPT.md
├── prototypes/              # quick validation runs (per personal-os convention)
│   ├── notch-progress.swift
│   └── claude-cli-stream.swift
├── cli/                     # M1 — SwiftPM module
│   ├── Package.swift
│   └── Sources/AgentCore/
│       ├── AgentRunner.swift
│       ├── CLIExecutor.swift / ClaudeCodeExecutor.swift
│       ├── EventStreamParser.swift
│       ├── SafetyClassifier.swift
│       ├── WorkspaceManager.swift
│       ├── TaskStore.swift
│       ├── IntentMatcher.swift
│       └── Recipes/
│           ├── Recipe.swift
│           ├── ArtifactContract.swift
│           ├── Verifier.swift
│           ├── LargestFilesZip.swift
│           ├── PdfToDocx.swift
│           └── HackerNewsToMarkdown.swift
├── app/                     # M2+ — Xcode project, imports `cli` as SwiftPM dep
└── CLAUDE.md
```

**Why this shape:** `cli/` is a SwiftPM module. `app/` (M2) imports it — that's how each milestone wraps the previous instead of replacing it.

**Reusable prior art:** `Coding/companion notch/` is an existing Swift Package that already does notch UI. Either local SwiftPM dep from `app/` in M3, or lift the relevant NSPanel/notch code directly.

---

## 11. User Story (M4 happy path) — locked 2026-04-29

**The spec we design against.** All milestones serve this single 30-second loop.

### Setup (one-time, day of install)

Sumant downloads the Mint app from a DMG. First launch: small onboarding panel — "Mint needs your microphone, Claude Code installed, and one shortcut. Want me to check?" → runs `mint doctor` style preflight inline, shows ✓/✗ per dependency. All green → "Hold ⌥Space anywhere to give Mint a task." Notch capsule appears briefly at top-center as a teach moment, then settles back to invisible.

### The moment (the 30-second loop the demo lives or dies on)

> **Note:** Updated 2026-04-29 (m) to reflect LD-2-revised — capsule for input (bottom-center, Wispr-style), notch for ambient status (top, hardware-notch Macs only).

1. *Sumant is in Cursor, mid-flow on something else.*
2. **Holds ⌥Space.** A small capsule fades in at the bottom-center of his active screen. Mic icon pulses. A waveform animates with his voice level. Cursor keeps focus.
3. **Speaks:** "Find the three largest files in my Downloads folder and zip them."
4. **Releases ⌥Space.** The capsule shrinks slightly. The transcript appears in it for ~500ms — *"Find the three largest files in my Downloads folder and zip them"* — with a pulsing dot. He doesn't Esc. The capsule fades to invisible.
5. *His attention is back in Cursor.* Up at the system notch (he's on a MacBook Pro), a thin progress arc starts curving around the notch's perimeter. Subtle. Not distracting. (On non-notch displays: a small spinning glyph appears next to the Mint menu-bar icon — same information, different surface.)
6. *~4 seconds pass.* The progress arc completes. The notch briefly expands downward — *"✓ Zipped 3 files (2.4 MB) — `largest.zip`"* — with a "Reveal" affordance. Subtle confirmation sound. The expansion holds for 2s, then collapses back to system notch. (Non-notch displays: native macOS notification with the same content + Reveal action.)
7. *He didn't have to look. He knows it worked.*

### The "is it really working?" check (when he *does* look)

- Clicks the Mint menu-bar icon → activity pane drops down. Top of the pane: the just-completed task as a card.
- Card has a **Truth Strip** at top: 3 ticks for the recipe's contract subtasks (Find largest → Zip → Verify), each with elapsed time.
- Below: full transcript, the prompt actually sent to Claude Code, every tool call streamed (collapsed by default), the artifact path with "Reveal in Finder" button.
- Bottom-right: "8 steps · 4.2s · 96% success rate (24/25 runs)" — the metric strip.

### The honest failure (the thing that makes this not vapor)

He tries: "Open my email and reply to the latest one with 'Got it, will do.'" → no recipe matches. The notch shows ⚠️ "No recipe for that task — see app for details." Activity pane card explains: "I only run verified tasks. This one would need GUI control of Mail.app, which I don't do yet. Saved to ideas/." Honest. Specific. Not a black box.

### What this story forces (architectural pressure points)

| # | Moment | What it forces |
|---|---|---|
| 1 | Onboarding doctor check | `mint doctor` as a real, testable CLI command (not just runtime). Steal pattern from open-codex. |
| 2 | Hotkey + non-stealing capsule appears | Global hotkey infra + `NSPanel` `nonactivatingPanel` mask + capsule state machine + position-on-active-screen logic |
| 3 | Live waveform in capsule | Audio capture pipeline running while hotkey held, not after release |
| 4 | Transcript-confirm window | 500ms delay between transcript and dispatch — explicit cancel path (Esc) |
| 5 | Notch progress arc (or menu-bar glyph on non-notch) while pane closed | Both surfaces bound to same `TaskState` as activity pane — *not three independent UIs*. Display-detection picks notch vs menu-bar fallback. |
| 6 | Notch completion expand (or native notification on non-notch) | Verifier result drives notch state, sound is bound to it. **Notification only fires after verifier passes.** |
| 7 | Activity pane Truth Strip | Recipe contract subtasks rendered live as the task runs (Cowork-style) |
| 8 | "No recipe" honest refusal | `IntentMatcher` returns "unknown" cleanly + UI knows how to render it |

### The killer demo line (LD-6)

"smolagents fails our exact brief task ~50% with 4× token variance. Here's how we get to 96% reliability with 100× less compute." (Numbers: smolagents data from screenshots in `docs/inspirations/images/`. Our 96% is the M1 definition-of-done target.)

---

## 12. Next jam

Pick what to push on next:
- Sketch the Recipe interface in actual Swift signatures (L2-shape protocols)
- Pressure-test the user story walkthrough — find the gap that kills the demo
- Define the truth card visual (terminal output for M1, then UI card for M2+)
- Investigate Clicky's worker architecture (`Coding/clicky/`) before locking M3-M4 voice + screen pipeline
- Investigate Fazm before locking M4 voice architecture
- Lock the hackathon timebox so M4 cuts can be planned
