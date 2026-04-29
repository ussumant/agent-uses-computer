---
source: Compiled by another Claude session, 2026-04-29
imported_to: agent-uses-computer repo on 2026-04-29
caveats:
  - Knowledge cutoff May 2025; key claims (Codex Apr 16, 2026 update; Claude Code Apr 14, 2026 redesign; Opus 4.7 OSWorld scores; GPT-5.4/5.5 model names) are post-cutoff and sourced from web searches at compile time.
  - Web-search summaries can hallucinate. Specific benchmark numbers should be verified before being cited externally.
  - Pricing/availability changes constantly; confirm with vendors directly.
status: reference document — do not edit, treat as an immutable snapshot of one Claude's research at a point in time
---

# Codex vs Claude Code vs Cowork — Computer Use on Mac

*A research brief comparing three desktop agents that can drive macOS apps: OpenAI Codex's Background Computer Use, Anthropic's Claude Code computer use, and Anthropic's Cowork computer use.*

*Compiled April 29, 2026.*

---

## TL;DR

All three let an AI agent see the screen, move a cursor, and operate Mac apps autonomously. The same underlying capability shows up in three different product wrappers, each making different bets about who the user is and how the agent should fit into their workflow:

- **Codex's computer use** — extension of a *coding agent*. Runs in **its own parallel session** alongside your normal work; multiple Codex agents can drive the Mac simultaneously without touching what you're doing. Optimized for "hand off and review."
- **Claude Code's computer use** — Anthropic's developer surface. Runs **in the session you're in** but the April 14, 2026 redesign added parallel sessions, integrated terminal/diff/preview, and Routines (scheduled or triggered runs). Closing the gap on Codex's "hand off" model while keeping Anthropic's "work with me" feel.
- **Cowork's computer use** — Anthropic's *non-developer* surface. Same model, same `computer-use` MCP, same tiered permission system, but the wrapper is a chat-style desktop app oriented around skills, plugins, and connectors (Notion, Granola, ClickUp, Calendar, Gmail, Spotify, etc.). Optimized for "general-purpose digital coworker."

Where each genuinely shines:

| You want… | Best fit |
|---|---|
| Drive QA / repro bugs / iterate on a frontend while you keep working | **Codex** (parallel sessions are the right primitive) |
| Pair with an agent through a long, multi-step coding task in your repo | **Claude Code** |
| Have an AI assistant that touches native apps + Slack + Notion + Calendar in one conversation | **Cowork** |
| Long autonomous coding loops in a sandboxed VM | **Codex Cloud** (separate surface from desktop computer use) |
| Cheapest per task, freemium entry point | **Codex** |
| Highest-precision model output during the task | **Claude Code or Cowork** (Opus leads OSWorld + SWE-bench by small but consistent margins) |
| Agent that can also save outputs to your selected folder, run skills, schedule jobs | **Cowork** |

All three still fail in similar places: drag-and-drop, very small UI targets, and tasks that exceed the context window.

---

## What each product actually is

### OpenAI Codex (with Background Computer Use)

Codex started as a coding agent — terminal CLI, cloud sandbox, IDE extensions. On **April 16, 2026**, OpenAI shipped "Codex for (almost) everything," which added a desktop app feature called **Background Computer Use**: the agent can now "see, click, and type with its own cursor" across any Mac app, with multiple agents working in parallel without interfering with the user's foreground work. The same release added an in-app browser, image generation, persistent memory, and 90+ plugin integrations (Atlassian Rovo, CircleCI, CodeRabbit, etc.). The desktop app itself is Apple-Silicon-only on Mac and is also available on Windows since March 4, 2026, though the computer-use feature is macOS-only at launch.

The architecture is two-layer:

1. **Codex Cloud** — isolated containers, two-phase runtime (setup phase with full internet to install deps; agent phase offline by default unless an explicit allowlist is configured). This is where long-running coding tasks happen.
2. **Codex App + Computer Use plugin** — an MCP-based plugin that drives macOS apps via accessibility + screen recording, running each agent in its own session.

### Anthropic Computer Use on Mac

Anthropic introduced computer use in **October 2024** with Claude 3.5 Sonnet (new) as a public-beta API capability — the first frontier model to ship the capability. It's exposed three different ways today:

1. **The `computer use` API tool** — generic primitive: model receives screenshots, returns mouse/keyboard actions. The runtime environment (a VM, a Mac, a Docker container) is the developer's responsibility.
2. **Claude Code desktop app** — Anthropic's own client. The app was rebuilt around **parallel sessions** on April 14, 2026, with an integrated terminal, file editor, diff viewer, in-app preview, and **Routines** (scheduled or trigger-based agent runs).
3. **The `computer-use` MCP** (what's running for you in Cowork mode) — a permission-gated MCP server that exposes screenshots + click/type/scroll, with a tiered allowlist. Browsers are read-only, terminals are click-only, everything else is full access.

Native-app control increasingly relies on the macOS **accessibility tree** — community MCPs like `macos-use` walk the a11y tree and return structured diffs, which is far more reliable than pure screenshot+pixel-coords. Pure vision is still the fallback when an app's accessibility surface is missing or wrong.

---

## Zooming in: Cowork specifically

Cowork is the most useful comparison subject for non-developers, and it's where most of the day-to-day "agent on my Mac" experience lives for knowledge workers. A few things that distinguish it from both Codex and Claude Code:

**Audience and framing.** Cowork was launched in **January 2026** as a research preview and promoted to GA in **April 2026**. Anthropic's pitch is explicitly "Claude Code power for knowledge work" — the same agent loop that ships in their developer tools, repackaged for PMs, marketers, designers, finance, ops, and so on. Codex (even with computer use) and Claude Code both target developers; Cowork is the one product that treats native-app control as a tool for non-coders.

**Computer use is one tier in a stack of capabilities, not the headline.** In Cowork, the agent has a clear preference order:

1. **Dedicated MCP** (Notion, Granola, ClickUp, Gmail, Calendar, etc.) — fastest, structured, no UI.
2. **Browser MCP** (Claude in Chrome / playwright) for web work — DOM-aware, no pixel clicks.
3. **Computer use** (the `computer-use` MCP) — fallback for native apps and cross-app workflows.

This tiering matters. The same task ("get top 5 HN headlines") routes through API/browser-MCP first; computer use is the *escape hatch* for native-app work, not the default surface. Codex's Background Computer Use feels more like a default surface — the agent will drive Mac apps even when an API would do.

**Plugins, Skills, and the customization stack.** Cowork's distinct value is the ecosystem layered on top:

- **Plugins** bundle skills + MCPs + sub-agents. You can install a "finance" plugin and instantly get journal entries, SOX testing, reconciliation, variance analysis as named workflows.
- **Skills** are contextual capability packages (e.g., `pptx`, `xlsx`, `pdf`, `docx`, `canvas-design`, `authentic-writing`, `branding-from-first-principles`). They activate when the task matches their description — the agent self-selects, the user doesn't have to think about which one to use.
- **MCPs** are the connector layer (Notion, Granola, ClickUp, Strava, Spotify, Calendar, Gmail, etc.). Cowork ships with a much broader connector inventory out of the box than either Codex or Claude Code.

**Permission UX is the tier system.** Computer use in Cowork is gated by:

- A `request_access` flow at session start, listing each app the agent will touch.
- A **tiered allowlist** enforced by a frontmost-app check before every action: browsers run at tier "read" (visible but click/type blocked at OS level — that's why I had to use the Chrome MCP for the HN task earlier), terminals/IDEs at "click" (clickable but not typeable), everything else at "full." If a tier-mismatch happens, the OS-level check fails the action with a clear error.
- Per-action confirmation for high-risk operations (downloads, financial actions, content publishing, agreement acceptance). Some actions (banking data, account creation, modifying file permissions) are flat-out prohibited regardless of user permission.

This is the most thoughtful permission model shipping in any computer-use product today, and it's why Cowork can be handed to non-technical users without immediate disaster.

**File handling.** Cowork has a clean separation between scratch work (the session's working directory) and outputs (a workspace folder the user explicitly mounts). The user gets `computer://` links to deliverables; the agent can't write outside the mounted folder unless explicitly granted. Codex doesn't have an equivalent abstraction — it operates in the user's filesystem with the macOS sandbox as the only boundary. Claude Code is between the two: it has working directory awareness but assumes the user is a developer who knows what they're doing.

**Schedule / scheduled tasks.** Cowork has a `schedule` skill that lets the agent set up tasks to run on demand or on an interval. This is the closest analog to Codex's "hand off and review" model in the Anthropic stack — but framed as "build me a daily HN snapshot at 9am" rather than "spin up a parallel agent session right now."

**The architectural tradeoff vs Codex.** Cowork's "shared session" design means it can't run a long autonomous task in the background while you keep using your Mac the way Codex can — if Cowork's agent is driving Notes, you're watching it drive Notes. The mitigation is: most knowledge-work tasks aren't long enough for that to matter, and the in-conversation "I'll take a screenshot, you tell me what you see" loop is more useful than parallelism for a non-developer.

---

## Architecture: how each agent "sees" and "acts"

The key engineering question: *what does the agent perceive, and where does it act?*

| Dimension | Codex (Background Computer Use) | Claude Code | Cowork |
|---|---|---|---|
| **Primary user** | Developers | Developers | Knowledge workers (PMs, ops, marketing, finance, design, etc.) |
| **Where the agent runs** | Its own parallel macOS session — separate cursor, separate "lane" | Shared session, but April 2026 redesign added parallel sessions sidebar + side-chat (Cmd+;) | Shared session — agent and user see the same screen |
| **Default surface** | Computer use is a first-class capability of the agent | Terminal + repo first; computer use is escalated when needed | Connectors/MCPs first → browser MCP second → computer use third (escape hatch) |
| **Perception** | Screen pixels + a11y tree + app context, scoped to the agent's session | Screenshots + a11y tree where MCPs expose it | Screenshots + a11y tree; MCPs return structured data wherever possible |
| **Action gating** | Per-app approvals + Screen Recording / Accessibility grants | Per-app approvals; permission model inherited from the OS APIs | Tiered allowlist: read (browsers) / click (terminals, IDEs) / full (everything else), enforced by frontmost-app check before every action |
| **Customization stack** | Plugins (90+ at launch — Atlassian, CircleCI, CodeRabbit, etc.) | MCPs + skills via Claude Code plugin marketplace | Plugins (bundles of skills + MCPs + sub-agents), skills (contextual capabilities like pptx/xlsx/pdf), MCPs (Notion, Granola, ClickUp, Calendar, etc.) |
| **Concurrency with user** | Built for parallel work | Parallel sessions for tasks; foreground display can share | Shared session; scheduled jobs via `schedule` skill |
| **File handling** | Operates in user's filesystem | Working directory awareness; assumes developer hygiene | Strict separation — session scratch dir vs explicitly-mounted output folder; `computer://` links |
| **Hardware floor** | Apple Silicon only (M1+) | Apple Silicon recommended, broader compatibility | Apple Silicon recommended; runs as a Claude Desktop tab |
| **Platform** | macOS (Computer Use); Windows app exists but Computer Use is Mac-only at launch; Windows expansion announced | macOS + Windows desktop control rolled out April 3, 2026 | macOS + Windows desktop control rolled out April 3, 2026 |
| **Pricing posture** | Free tier exists; $20 plan typically lasts a month under heavy use | Pro plan can run out in days under heavy use; more expensive per task | Available on all paid Claude plans |
| **Geographic availability** | Computer Use unavailable in EEA/UK/Switzerland at launch | Where Claude is available | Where Claude is available |

The "parallel session vs shared session" design is the most consequential difference between Codex and the two Anthropic surfaces. Codex assumes you'll **hand off** a task and keep working. Claude Code and Cowork both assume **you and the agent are in the same session**, with parallel-session UI bolted on top in Claude Code's April 2026 redesign. The Cowork → Claude Code → Codex axis can be read as increasing autonomy and decreasing observability.

---

## What each genuinely shines at

### Where Codex pulls ahead

1. **Long autonomous tasks where you don't want to be interrupted.** The parallel-session design is genuinely the right primitive for "I'm shipping a release, run my regression suite on the desktop app while I keep coding." Anthropic doesn't have an equivalent OS-level multi-session story today — closest is Routines (scheduled background runs), which is more limited.
2. **Cloud-native + cost-sensitive workflows.** Codex Cloud (separate from computer use) runs in OpenAI-managed sandboxes and is meaningfully cheaper per task. Several developer comparisons report Codex's $20/mo tier lasting roughly a month vs Claude Code's Pro plan running out in days under heavy use.
3. **Zero-setup onboarding.** Free tier exists. Sign in, start using. Anthropic Claude Code requires a paid plan to test seriously.
4. **Tight integration with the OpenAI agentic stack.** ChatGPT, Operator, Atlas browser agent, Codex — they share auth, memory, and connectors. If your team is already in OpenAI's ecosystem, friction is low.
5. **Plugin breadth at GA.** 90+ plugins announced at the April 2026 update. Atlassian, CircleCI, CodeRabbit, etc. are first-party integrations rather than community MCPs.

### Where Anthropic computer use pulls ahead

1. **General-purpose surface, not just coding.** Anthropic's computer-use MCP is exposed everywhere Claude is — Cowork mode, Claude Code, the API. Same primitive works for a designer, a PM, a finance analyst. Codex's computer use lives inside a coding-agent app.
2. **Better on actual work during the task.** Claude Opus 4.7 scores **78.0%** on OSWorld-Verified vs GPT-5.4 at 75.0% (human baseline 72.4%). On coding benchmarks specifically, Opus 4.6 hit 80.9% on SWE-bench Verified, narrowly ahead of GPT-5.4's ~80%. The deltas are small but consistent — Anthropic is the modestly stronger model on the work itself.
3. **Tighter permission/safety model.** The tiered system (read / click / full) plus per-app allowlists is the most thoughtful permission UX shipping today. The "frontmost-app check before every action" is a real safety primitive that prevents an agent from clicking through a system prompt that wasn't approved.
4. **Cross-app workflows in a single conversation.** Because the agent shares your session, asking it to "read this email, summarize it in Notes, and add a Reminder" is one continuous task with shared context. Codex's parallel design is awkward for this — you'd be asking a separate session to look at things you're already looking at.
5. **Routines + parallel session Claude Code.** The April 14, 2026 redesign added scheduled runs, side-chat shortcuts (Cmd+;), and an integrated terminal/diff viewer/preview pane that closes the gap on long-running task management.

---

## Reliability and failure modes

Both agents fail in roughly the same places:

- **Drag-and-drop, scrub bars, very small UI targets.** Pixel-precise interactions are the long tail of failures. Both systems benefit when the underlying app exposes a good accessibility tree.
- **Context overflow on long tasks.** Real incidents include a Claude Code sub-agent that ran `npm install` 300+ times over 4.6 hours, consuming 27M tokens. OpenAI documented a known GPT-5.4 failure mode where explicit constraints would get ignored by step 8–9 of a multi-step task; GPT-5.5 reportedly addresses this.
- **Reasoning loops and stuck states.** Same tool call repeated without progress. Both platforms recommend hard timeouts and retry budgets.
- **Approval-flow bugs.** Codex has multiple open GitHub issues where the ComputeUse plugin shows "unavailable" despite being installed correctly, and where MCP elicitation denies approval for every app even after granting Screen Recording + Accessibility. Anthropic's permission flow is better-tested but still occasionally hangs on the approval dialog (we hit this earlier today — `request_access` timed out at 180s).
- **Long-task crashes.** Codex specifically has multiple open issues about crashes during long-context tasks on macOS 26.4.1.

The honest takeaway: **neither agent is reliable enough to leave fully unattended on critical workflows.** Both shine when there's a human reviewing checkpoints.

---

## Where the comparison is unfair

A few caveats worth flagging:

1. **Different categories.** Codex is fundamentally a coding-agent product that has *added* computer use. Anthropic's computer use is a model capability that ships in many surfaces. Comparing them head-to-head as "computer use products" understates Codex's coding focus and Anthropic's surface-area advantage.
2. **Codex Cloud ≠ Codex Computer Use.** Codex's most-praised feature in 2025–26 is Codex Cloud — long-running sandboxed coding agents. Computer Use is the newer surface and is less mature. If you only used Codex Cloud, you might overestimate how good the desktop computer use is.
3. **Geographic gating.** Codex Computer Use is unavailable in EEA/UK/Switzerland at launch. If you're in those regions, the comparison is moot.
4. **Hardware gating.** Codex desktop is Apple-Silicon-only. Anthropic's computer-use MCP is more permissive on hardware.
5. **Fast-moving target.** Both products shipped major updates in April 2026. Anything written here will be partially outdated within the quarter.

---

## When to pick which

A practical decision tree:

- **You're a developer who wants an agent to run QA / repro bugs / iterate on a frontend while you keep working** → **Codex**. Background computer use is the right primitive.
- **You're a developer who wants to pair with the agent on a long, multi-file change in a repo** → **Claude Code**. Stronger model on coding work, better long-context, parallel sessions for "branch off" tasks.
- **You're a non-developer (PM, marketer, designer, finance, ops) wanting an AI assistant that touches Slack + Notion + Calendar + native apps in one conversation** → **Cowork**. The connector inventory, the skills system, and the strict tiered permission model are designed for exactly this.
- **You're a team already paying for ChatGPT Enterprise / Plus** → **Codex** is the lowest-friction add. Try it first, then evaluate.
- **You're a team already paying for Claude** → **Cowork** is included on paid plans and is sitting in the Claude desktop app as a tab. Use it before adding another vendor.
- **You need both autonomous coding (long horizon) AND a knowledge-work assistant** → Use **both**. Codex Cloud for the long autonomous loops, Cowork for the "drive my Mac through a multi-app workflow with my data." They don't conflict — different jobs.
- **You want a recurring scheduled agent task** → **Cowork's `schedule` skill** for knowledge-work tasks; **Claude Code's Routines** for code/repo tasks; **Codex** for long autonomous coding runs.
- **You're shipping production agentic workflows you can't supervise** → None of them yet. Pick the one with better reliability metrics for *your* specific task and design heavy guardrails (timeouts, retry budgets, checkpoint review).

---

## Caveats on this research

- Knowledge cutoff is May 2025; the most consequential events here (Codex's April 16, 2026 update; Anthropic's April 14, 2026 redesign; Claude Opus 4.7 OSWorld scores; GPT-5.4/5.5 model names) are post-cutoff and were sourced from web searches today.
- Web-search summaries can contain LLM-generated hallucinations. Authoritative sources (OpenAI developer docs, Anthropic, MacRumors, VentureBeat, OpenAI's GitHub issues, NeurIPS papers) were weighted higher than SEO blog content, but some figures (especially specific benchmark scores) should be verified before being cited externally.
- Pricing/availability changes constantly; confirm current numbers directly with the vendor.

---

## Sources

**OpenAI Codex (primary)**
- [Codex for (almost) everything — OpenAI](https://openai.com/index/codex-for-almost-everything/)
- [Computer Use — Codex app — OpenAI Developers](https://developers.openai.com/codex/app/computer-use)
- [Use your computer with Codex — OpenAI Developers](https://developers.openai.com/codex/use-cases/use-your-computer-with-codex)
- [Sandbox — Codex — OpenAI Developers](https://developers.openai.com/codex/concepts/sandboxing)
- [Agent internet access — Codex — OpenAI Developers](https://developers.openai.com/codex/cloud/internet-access)
- [Agent approvals & security — Codex — OpenAI Developers](https://developers.openai.com/codex/agent-approvals-security)
- [Troubleshooting — Codex app — OpenAI Developers](https://developers.openai.com/codex/app/troubleshooting)
- [OpenAI Codex (AI agent) — Wikipedia](https://en.wikipedia.org/wiki/OpenAI_Codex_(AI_agent))
- [VentureBeat: OpenAI drastically updates Codex desktop app](https://venturebeat.com/technology/openai-drastically-updates-codex-desktop-app-to-use-all-other-apps-on-your-computer-generate-images-preview-webpages)

**Anthropic Computer Use (primary)**
- [Computer use tool — Claude API Docs](https://platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool)
- [Let Claude use your computer from the CLI — Claude Code Docs](https://code.claude.com/docs/en/computer-use)
- [Introducing computer use, a new Claude 3.5 Sonnet — Anthropic](https://www.anthropic.com/news/3-5-models-and-computer-use)
- [MacRumors: Anthropic Rebuilds Claude Code Desktop App Around Parallel Sessions](https://www.macrumors.com/2026/04/15/anthropic-rebuilds-claude-code-desktop-app/)
- [VentureBeat: We tested Anthropic's redesigned Claude Code desktop app and 'Routines'](https://venturebeat.com/orchestration/we-tested-anthropics-redesigned-claude-code-desktop-app-and-routines-heres-what-enterprises-should-know)
- [Thurrott: Anthropic Redesigns Claude App on Desktop for Parallel Agents](https://www.thurrott.com/a-i/anthropic/334911/anthropic-redesigns-claude-app-on-desktop-for-parallel-agents)

**Cowork (primary)**
- [Cowork: Claude Code power for knowledge work — Anthropic](https://claude.com/blog/cowork-research-preview)
- [Claude Cowork product page — Anthropic](https://www.anthropic.com/product/claude-cowork)
- [Get started with Claude Cowork — Claude Help Center](https://support.claude.com/en/articles/13345190-get-started-with-claude-cowork)
- [Use Claude Cowork safely — Claude Help Center](https://support.claude.com/en/articles/13364135-use-claude-cowork-safely)
- [Use plugins in Claude Cowork — Claude Help Center](https://support.claude.com/en/articles/13837440-use-plugins-in-claude-cowork)
- [Anthropic Expands Claude's "Computer Agent" Tools Beyond Developers with Cowork — ADTmag](https://adtmag.com/articles/2026/01/20/anthropic-expands-claude-computer-agent-with-cowork.aspx)
- [WinBuzzer: Claude Cowork and Claude Code Can Now Control Your Windows Desktop](https://winbuzzer.com/2026/04/04/anthropic-claude-desktop-control-windows-cowork-dispatch-xcxwbn/)
- [Simon Willison: First impressions of Claude Cowork](https://simonwillison.net/2026/Jan/12/claude-cowork/)
- [Aaron Ott: The Claude Customization Stack — MCP vs Skills vs Plugins](https://www.ado.im/posts/claude-customization-stack-mcp-skills-plugins/)

**Comparisons and benchmarks**
- [WorkOS: Anthropic's Computer Use vs OpenAI's Computer Using Agent](https://workos.com/blog/anthropics-computer-use-versus-openais-computer-using-agent)
- [Computer Use Agents 2026: Claude vs OpenAI vs Gemini — Digital Applied](https://www.digitalapplied.com/blog/computer-use-agents-2026-claude-openai-gemini-matrix)
- [DataCamp: Codex vs Claude Code](https://www.datacamp.com/blog/codex-vs-claude-code)
- [Northflank: Claude Code vs OpenAI Codex which is better in 2026](https://northflank.com/blog/claude-code-vs-openai-codex)
- [OSWorld benchmark paper (NeurIPS)](https://papers.nips.cc/paper_files/paper/2024/file/5d413e48f84dc61244b6be550ff5-Paper-Datasets_and_Benchmarks_Track.pdf)
- [OSWorld project page](https://os-world.github.io/)

**Reliability / failure modes**
- [GitHub: Codex Computer Use plugin "unavailable" — Issue 18258](https://github.com/openai/codex/issues/18258)
- [GitHub: Codex macOS app crashing on long tasks — Issue 19081](https://github.com/openai/codex/issues/19081)
- [GitHub: Codex Computer Use approval denied via MCP — Issue 18896](https://github.com/openai/codex/issues/18896)
- [Common Agent Failure Modes — Agent Wiki](https://agentwiki.org/common_agent_failure_modes)
