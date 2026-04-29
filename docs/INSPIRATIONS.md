# Inspirations

> Dump zone. Drop links, screenshots, quotes, half-thoughts. Organize later.
> Images live in `docs/inspirations/images/`. Reference them with relative paths.

**How to add stuff (loose template, ignore if it slows you down):**

```markdown
### [Name] — what surface / behavior
- **Source:** link or where you saw it
- **What's good:** one line on the specific thing to steal
- **Where it applies:** capsule / notch / activity pane / completion / voice / safety / metric / other
- **Image:** ![](inspirations/images/filename.png) (optional)
- **Notes:** anything else
```

---

## 🎤 Input Surface (capsule, mic, hotkey)

### Wispr Flow — hold-to-speak floating capsule
- **Source:** wisprflow.ai
- **What's good:** the *ritual* of pressing a global hotkey and a small capsule appearing exactly where your attention goes. Audio waveform during recording. Transcript flashes briefly before commit so you can cancel a misheard input.
- **Where it applies:** capsule, voice
- **Steal:** the capsule shape, the hold-to-speak interaction, the brief transcript-before-dispatch window

### _your next inspo here_
-

---

## 🌗 Ambient Status (notch, menu bar, Live Activity)

### DynamicNotchKit — Mac notch as ambient surface
- **Source:** github.com/MrKai77/DynamicNotchKit
- **What's good:** turns the MacBook notch into a Live-Activity-style surface without window chrome. Expand/collapse animations, content slots.
- **Where it applies:** notch, ambient progress
- **Steal:** library itself for M3 — task running shows thin progress arc around notch, completion expands briefly with truth result

### boring.notch (TheBoredTeam) — open-source notch app, 8.8k ⭐
- **Source:** https://github.com/TheBoredTeam/boring.notch (GPL-3.0, 98% Swift, SwiftUI)
- **What's good:** hover-triggered expansion (compressed by default → reveal details on interaction). Multi-slot content system (music / calendar / file shelf / HUD / charging) — flexible content routing. Vibrant visualizer animation tied to live audio data. Live Activity-style integration planned. XPC helper daemon for privileged ops.
- **What's a watch-out:** monolithic Swift app, *not* a SwiftPM library. We'd need to lift code rather than depend on it. License is GPL-3.0 — copy-as-reference, not direct embed unless we're OK with that.
- **Where it applies:** notch state machine, animation patterns, multi-slot content routing
- **Steal:**
  - **Hover-to-expand interaction** for the notch (compressed running state → expanded truth card on hover)
  - **Multi-slot architecture** — our notch could route between "task running" / "task complete" / "task list" content
  - **Visualizer pattern** — replace audio-data viz with agent-step-stream viz (subtle pulse per tool call)
  - **XPC helper pattern** — if we ever need privileged ops outside the workspace
- **Notes:** primary reference for M3 notch. Alternative to DynamicNotchKit if we want more control. Lean: try DynamicNotchKit first (smaller surface), fall back to lifting boring.notch patterns if we hit walls.

### NotchNook (paid app, inspo only)
- **Source:** lo.cafe/notchnook
- **What's good:** different content modes in the notch (clipboard, music, AirDrop). Shows the notch can be a real surface, not gimmicky.
- **Where it applies:** notch
- **Steal:** the *idea* that notch can hold task list "drawer" if you click it

### iOS Live Activities (Dynamic Island)
- **Source:** developer.apple.com/design/human-interface-guidelines/live-activities
- **What's good:** compact / expanded / minimal states for ongoing tasks. Designed for "in progress, not yet done" — exactly our agent-running state.
- **Where it applies:** notch state machine
- **Steal:** the three-state model (compact / expanded / minimal)

### _your next inspo here_
-

---

## 🤖 Agent Behavior (Cowork, CUA, recipes)

### Claude Cowork — permission-aware desktop agent
- **Source:** anthropic.com (Cowork preview)
- **What's good:** "ask before doing" beat. Shows the user a list of pending tasks it needs to complete. Permission-aware — clear handoff between agent and user.
- **Where it applies:** safety, activity pane, "running tasks" rendering
- **Steal:** visible task list with pending/running/done states, ask-before-doing for risky ops

### HuggingFace smolagents Computer Use Agent
- **Source:** https://huggingface.co/spaces/smolagents/computer-use-agent
- **Direct evidence — running our exact brief task** ("Open Hacker News, grab top 5 headlines, save to Markdown"):
  - **Failed run:** 24/30 steps, **137.5s, 140,816 tokens, 2,378 actions** → "Max Sandbox Time Reached." Got stuck typing into Mousepad. ![](inspirations/images/Screenshot%202026-04-29%20at%2010.13.54%20AM.png)
  - **Successful run:** Same task, **8 steps, 17.8s, 34,515 tokens** → "✓ Task Completed Successfully." ![](inspirations/images/Screenshot%202026-04-29%20at%2010.16.35%20AM.png)
  - **Variance:** ~3× step count, ~4× token burn between success/fail on identical input. **This is the unreliability problem we exist to solve.**
- **What's good (steal):**
  - Right-side step thumbnails — every action has its own screenshot card with action label ("Type text: '...'", "Press key: ['ctrl','s']", "Click at coordinates (...)"). Honest about what the agent did. ![](inspirations/images/Screenshot%202026-04-29%20at%2010.09.28%20AM.png)
  - Clear stat row at top: status / model / steps / time / tokens / actions. **Numbers visible on every run** — anti-demo-illusion built into the UI.
  - Completion screen: green check, plain-English summary of what was done, where the artifact lives. Clean.
- **What's bad (avoid):**
  - GUI control of unfamiliar apps (Mousepad? sometimes Firefox?) is the failure point — same task gets routed through different apps each run, no determinism.
  - No verification — "completed successfully" trusts the agent's claim. The Mousepad-failure run was *also* labeled "Running" until it timed out.
  - Token cost per run is wild — 140k for one failed task is not a sustainable demo.
- **Where it applies:** [[../Knowledge/wiki/topics/recipes-and-verifiers]] (why we need verifier-grounded reliability), [[../Knowledge/wiki/topics/observability-and-truth-card]] (steal the step-card rendering), [[../Knowledge/wiki/topics/metrics-and-success-rate]] (steal the always-visible stat row)
- **The lesson:** GUI computer-use as a brittle boundary is not a hypothesis — it's measured. Our shell-only scope dodges this entire failure mode while still solving the same brief tasks.

### Claude Cowork — running the brief task with subtask + verify pipeline
- **Source:** Claude desktop, observed 2026-04-29
- **Image:** ![](inspirations/images/Screenshot%202026-04-29%20at%203.46.18%20PM.png)
- **What's good (this is huge):**
  - **Right-side Progress panel with 3 explicit subtasks: "1. Fetching top 5 headlines from HN", "2. Save headlines to a Markdown file", "3. Verify the file was created correctly."** This is literally our `Recipe → Verifier` pipeline rendered as UI.
  - **Visible recovery:** "Failed to fetch https://news.ycombinator.com/" twice, then "Try fetching HN top stories from API via curl." User sees the agent self-correcting in real time.
  - **"Working folder"** sidebar panel — workspace-scoped artifacts surfaced as a peer to the conversation, not buried.
  - **"Context"** panel showing tools and referenced files — proves what the agent is and isn't using.
- **Where it applies:**
  - [[../Knowledge/wiki/topics/recipes-and-verifiers]] — Cowork's 3-subtask render IS the recipe contract made visible. Steal the rendering.
  - [[../Knowledge/wiki/topics/observability-and-truth-card]] — Working folder + Context panels = the activity pane done well.
  - [[../Knowledge/wiki/topics/safety-and-permissions]] — see permission UX entry below.
- **Steal:**
  - Render the recipe's contract as a visible 3-step checklist that ticks through during execution
  - Show the workspace folder as a peer panel, not hidden state
  - Surface fallback attempts ("Failed X, trying Y") instead of swallowing them

### Claude permission UX — "Ask before acting" toggle
- **Source:** Claude desktop with computer-use, 2026-04-29
- **Images:**
  - Toggle between modes (hand icon vs warning triangle): ![](inspirations/images/Screenshot%202026-04-29%20at%204.30.45%20PM.png)
  - Per-connection scope dialog ("Act without asking"): ![](inspirations/images/Screenshot%202026-04-29%20at%204.30.38%20PM.png)
- **What's good (gold):**
  - **Two-mode toggle:** "Ask before acting" (hand icon) / "Act without asking" (warning icon). Plain language. Clear semantic split.
  - **Per-connection scoping:** when you switch to "Act without asking," dialog asks *which* connections are auto-allowed (clickup / Control Chrome / granola / playwright-extension / posthog / etc.). Each has its own toggle. **Granular, not all-or-nothing.**
  - Tiny "Ask without asking in Chrome" toggle as default scope.
  - Confirmation footer: "Cancel / Yes, continue."
- **Where it applies:** [[../Knowledge/wiki/topics/safety-and-permissions]] — primary reference for our destructive-action confirm UX
- **Steal:**
  - Two-mode toggle (default: ask) at the global level
  - Per-recipe (or per-tool-category) scoping when user switches to auto mode
  - Hand vs warning iconography — instantly readable
  - Settings persist per scope, not per-task — reduces fatigue without losing safety

### Codex CLI
- **Source:** TBD — investigate
- **What's good:** TBD — event stream format, permission model
- **Where it applies:** M5 alternate executor
- **Steal:** TBD

### open-codex-computer-use (iFurySt) — MCP-based CUA, 602 ⭐
- **Source:** https://github.com/iFurySt/open-codex-computer-use (MIT, Swift)
- **What's good:** wraps macOS Accessibility API + ScreenCaptureKit as an **MCP server** so Codex / Claude Code / Gemini CLI / opencode can all use it. Tools: `list_apps`, `get_app_state`, `press_key`, custom cursor motion. Sequence execution with configurable delays between steps. `doctor` command verifies permissions before use.
- **What's a watch-out:** this is GUI computer-use, which we explicitly scoped *out* of M1. But it's the obvious M6+ extension surface.
- **Where it applies:** future GUI-control milestone, executor architecture (model-agnostic via MCP), permission preflight pattern
- **Steal:**
  - **`doctor` preflight pattern** — explicit permission verification command before any task runs (we have this implicitly in M1's preflight stage; should make it a user-facing command too)
  - **MCP-server-as-executor abstraction** — if we ever want to expose our recipes to *other* agents, package as MCP. Aligns with `CLIExecutor` protocol.
  - **Sequence-with-delay model** — for multi-step recipes that need pacing
- **Notes:** worth depending on this directly if we ever add GUI control — don't reimplement Accessibility-API plumbing.

### Codex vs Claude Code vs Cowork — research brief (2026-04-29)
- **Source:** Compiled by another Claude session, 2026-04-29. Full text: [`docs/research/codex-vs-claude-cowork.md`](research/codex-vs-claude-cowork.md)
- **What's good:** Side-by-side comparison of three production CUA products on Mac. Codex = parallel-session "hand off" model; Claude Code = developer pair-programming with parallel sessions added Apr 2026; Cowork = chat-style for non-developers with the most thoughtful permission model shipping today.
- **Key claims to internalize:**
  - **Cowork preference order: Dedicated MCP > Browser MCP > Computer use (escape hatch).** This is the canonical "tool lane" hierarchy. Our recipes should declare a preferred lane.
  - **Cowork tiered allowlist: read (browsers) / click (terminals/IDEs) / full (everything else).** Frontmost-app check before every action. Most thoughtful permission UX in the category.
  - **Cowork file separation: scratch dir vs explicitly-mounted output folder, `computer://` links.** We already do this with `~/MintAgent/workspace/`.
  - **OSWorld scores:** Opus 4.7 = 78.0%, GPT-5.4 = 75.0%, human = 72.4%. Both agents above human; Anthropic modestly stronger.
  - **Cowork's `schedule` skill:** "Build me a daily HN snapshot at 9am." Pattern to consider for M5+ recurring recipes.
- **Caveats:** Knowledge cutoff May 2025; many claims post-cutoff and from web searches at compile time. Verify benchmark numbers before external citation.
- **Where it applies:** [[../Knowledge/wiki/topics/safety-and-permissions]] (steal Cowork tiered allowlist + frontmost-app check), [[../Knowledge/wiki/topics/recipes-and-verifiers]] (preferred-lane declaration), [[../Knowledge/wiki/topics/executors-claude-code-and-codex]] (architecture comparison)

### HN-via-Chrome-MCP — the actual successful path (2026-04-29)
- **Source:** Direct observation of another Claude session executing the brief task
- **The 4-call best path:**
  1. `tabs_context_mcp` → get a tab
  2. `navigate` → news.ycombinator.com
  3. `javascript_tool` → DOM scrape of `tr.athing.submission` rows (title/url + score/user/age/comments from the next row)
  4. `Write` → save the markdown
- **What didn't work (and why it matters for our prompt template):**
  - WebFetch on news.ycombinator.com → EGRESS_BLOCKED at sandbox proxy
  - WebFetch on Firebase API → same block
  - `curl` in sandbox → 403 from proxy
  - WebSearch fallback → returned thehackernews.com (cybersecurity site), not actual HN. **Could have silently saved the wrong content under the right label.** Verifier catches this.
- **The lesson:** for "open X" web tasks, **prefer browser-MCP-style execution over server-side fetch.** The verb "open" is the hint — server-side fetches hit egress / rate / parsing fragility; in-browser DOM scrape hits a rendered, authenticated page.
- **Where it applies:** [[../Knowledge/wiki/topics/recipes-and-verifiers]] — `HackerNewsToMarkdown` recipe should hint Claude Code toward browser-driven path or Firebase API (which works in user's local environment), not naive HTML scrape. Verifier-on-disk catches the rest.
- **Architectural implication:** recipes can declare `preferred_lane: ["browser-mcp", "api", "shell-curl"]` in priority order. Claude Code routes through them.

### Clicky (Farza) — cursor-anchored AI buddy
- **Source:** https://github.com/farzaa/clicky + local repo at `Coding/clicky/`
- **What it is:** "AI teacher that lives as a buddy next to your cursor — sees screen, talks to you, points at stuff." Open-source. macOS 14.2+ / Xcode 15+ / Cloudflare Worker. Stack: Anthropic + AssemblyAI + ElevenLabs + ScreenCaptureKit.
- **What's good (steal):**
  - **Cursor-anchored UI** instead of fixed-position floating window — feels companion-like rather than tool-like
  - **"Buddy" framing** rather than "agent" — softer mental model, lower expectation of autonomy, easier to use
  - **Voice + screen** combination as the input/output medium — speaks to you about what's on screen, points at it
  - **ScreenCaptureKit** as the perception layer (more efficient than full-screen capture)
  - **Cloudflare Worker as proxy/billing layer** — pattern for productizing an AI app without exposing keys
- **What's a watch-out:** different product category (teaching companion vs. task executor) — don't confuse the metaphor. Clicky points and explains; we execute and verify.
- **Where it applies:** [[../Knowledge/wiki/topics/capsule-and-floating-ui]] (consider cursor-anchored alternative to fixed bottom-center), [[../Knowledge/wiki/topics/voice-and-input]] (voice + visual reference combination)
- **Local resource:** read `Coding/clicky/CLAUDE.md` and `AGENTS.md` for setup patterns + worker architecture before starting M3-M4

### awesome-computer-use (ranpox) — curated CUA resource list, 548 ⭐
- **Source:** https://github.com/ranpox/awesome-computer-use
- **What's good:** index of papers, repos, demos for GUI agents. Categories: VLM agents, browser agents, mobile agents, OS-level frameworks, GUI grounding, eval benchmarks, safety/adversarial robustness, trajectory data synthesis.
- **Where it applies:** research surface — when we hit a wall, look here first
- **Steal:** specific macOS-focused projects to investigate later:
  - **Fazm** — "Open-source voice-controlled AI agent for macOS using accessibility APIs and ScreenCaptureKit" (closest cousin to what we're building, definitely look at this)
  - **Claude Computer Use Demo for MacOS** — Anthropic's reference implementation
  - **OmniParser** — pure vision-based GUI understanding (M6+ if we go GUI)
  - **OS-ATLAS / OS-Copilot** — generalist OS agents (academic)
  - **OSWorld** — benchmark for real computer environments
- **Notes:** treat as the periodic table of CUA. Reference, don't read end-to-end.

### _your next inspo here_
-

---

## ✨ Completion Delight

### Strava — workout summary card
- **Source:** strava.com (any post-activity screen)
- **What's good:** the "you finished" moment is the *peak* of the experience, not a checkpoint to past. Numbers, map, achievements all surface in a celebratory card.
- **Where it applies:** truth card / completion notification
- **Steal:** treat the completion card as the *reward*, not a status update. Lean into "look what you did."

### Apple Fitness — close-the-rings animation
- **Source:** Apple Fitness app
- **What's good:** a small animation + sound = real dopamine
- **Where it applies:** notch completion expand
- **Steal:** subtle particle/glow on completion, small confirmation sound

### Linear — "issue resolved" feel
- **Source:** linear.app
- **What's good:** quiet, satisfying. Strikethrough + green check + the issue moves out of view smoothly.
- **Where it applies:** activity pane task card transitions
- **Steal:** quiet > loud. Polish in the small motion, not big celebration.

### _your next inspo here_
-

---

## 📊 Observability & Truth

### Vercel — deployment log streaming
- **Source:** vercel.com (any deploy page)
- **What's good:** live log stream + final result card. You can watch it happen and trust the outcome. Failures surface with the exact line that broke.
- **Where it applies:** activity pane, truth card
- **Steal:** dual rendering — live stream while running, structured summary after.

### GitHub Actions — workflow run view
- **Source:** github.com (any actions tab)
- **What's good:** explicit stages, each with its own log + status. You can drill into any stage to see what happened.
- **Where it applies:** AgentRunner state machine UI
- **Steal:** named stages with independent logs (preflight / dispatch / execute / verify / complete)

### _your next inspo here_
-

---

## 🛡 Safety / Permission UX

### macOS native permission prompts
- **Source:** built-in
- **What's good:** clear, scoped, system-trusted. "Allow once / always / never" gives real control.
- **Where it applies:** destructive action confirms
- **Steal:** the three-option pattern instead of just allow/deny

### 1Password — confirm-with-context dialog
- **Source:** 1password.com
- **What's good:** explains *why* it's asking, shows exactly what will happen if approved
- **Where it applies:** destructive action confirms
- **Steal:** dialog should show the literal command, the affected paths, and a one-line "what could go wrong"

### _your next inspo here_
-

---

## 🎨 Visual / Aesthetic

### _drop screenshots / palettes / typography refs here_

---

## 📝 Quotes / Principles

> "The act of working is reward in itself" — internal, 2026-04-29
> "The agent says 'done' only when truth on disk says it is" — internal, Pawscript lesson
> "Make magic out of mechanics" — internal

### _your next quote here_

---

## 🗂 Random / Unsorted

> Stuff that doesn't fit yet. Move into a section above when you figure out what it's for.

-
