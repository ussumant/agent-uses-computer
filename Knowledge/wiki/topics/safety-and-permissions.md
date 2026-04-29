---
topic: Safety & Permissions
last_compiled: 2026-04-29 (recompile r2)
sources_count: 4
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Safety & Permissions

## Summary [coverage: high — 4 sources]

**Permission UX is locked: adopt the Cowork two-mode model wholesale (LD-3, 2026-04-29).** Global toggle: "Ask before acting" (hand icon) / "Act without asking" (warning icon). Per-recipe and per-tool-category scoping when in auto mode. Per-app frontmost-check before each action. Settings persist per scope, not per-task.

Underneath the UX, the engine remains: pattern allowlist over LLM classifier (predictable, fast, no latency tax), with `SafetyClassifier` running regex over the user prompt and every tool-call event from the CLI stream. Destructive matches → confirm dialog (M2+) or refuse with stderr (M1). The CLI itself runs with auto-approve permissions; Mint intercepts at its own layer.

Cowork also gives us the **tiered allowlist** model (read for browsers, click for terminals/IDEs, full for everything else), which we should adopt for the M5+ "expand to GUI" surface. For M1's shell-only scope, the destructive-pattern list is enough.

## Current State [coverage: medium — 2 sources]

- LD-3 locked: Cowork two-mode permission UX
- Pattern allowlist documented in `docs/SAFETY.md` (stub)
- `SafetyClassifier` not yet implemented in Swift
- M1 enforcement: refuse with stderr (no UI). M2+ adds confirm dialog with the two-mode toggle
- Tiered allowlist model captured for M5+ GUI expansion

## Architecture & Code

### Cowork two-mode toggle (LD-3)

**Global setting** (Settings UI in M5, hardcoded "Ask before acting" in M2-M4):
```
○ Ask before acting   🤚    Mint pauses so you can approve each action
● Act without asking  ⚠     Mint works without pausing for approval
```

When the user switches to "Act without asking," a follow-up dialog asks **which scopes** are auto-allowed:
```
☑ LargestFilesZip       — file ops in workspace, archive creation
☑ HackerNewsToMarkdown  — HTTP GET to news.ycombinator.com + Firebase API
☐ PdfToDocx             — runs soffice/pandoc subprocess
```

Settings persist per scope, not per-task.

### Destructive patterns (always confirm, even in "Act without asking")

These bypass the auto-mode toggle — *always* pause for confirmation:
- `rm`, `rmdir`, `trash` targeting paths outside `~/MintAgent/workspace/`
- `mv` / `cp` writing outside workspace
- `git push`, `git reset --hard`, `git clean -fd`
- `sudo`, `chmod 777`, `chown`
- `curl ... | sh`, `wget ... | bash`
- HTTP `POST` / `PUT` / `DELETE` to non-allowlisted hosts
- Any write to `/Library`, `/System`, `/Applications`, `~/Library/Keychains`

### Tiered allowlist (M5+ GUI scope, captured for future)

Stolen from Cowork:
- **read** — browsers (visible but click/type blocked at OS level)
- **click** — terminals/IDEs (clickable but not typeable)
- **full** — everything else

Enforced by **frontmost-app check before every action**. If a tier-mismatch happens, the OS-level check fails with a clear error.

### Non-destructive (auto-execute when in auto mode)

Reads, queries, computation, writes within `~/MintAgent/workspace/<task-id>/`, GET requests to allowlisted hosts.

### Enforcement points

- Pre-scan user prompt before dispatch
- Post-scan each `tool_use` event from CLI stream
- Frontmost-app check before each tool call (M5+ when GUI is in scope)
- Kill subprocess if a destructive pattern slips through unconfirmed

### Confirm dialog content (steal from 1Password)

Show:
- The literal command / tool call about to run
- Affected paths
- One-line "what could go wrong"
- [Cancel] [Allow once] [Always allow for this scope]

### Workspace scoping

All agent file ops default to `~/MintAgent/workspace/<task-id>/`. User overrides ("save to my Desktop") trigger destructive-pattern confirm. Mirrors Cowork's `computer://` link model — strict separation between scratch dir and explicitly-mounted output folder.

Files (planned):
- `cli/Sources/AgentCore/SafetyClassifier.swift`
- `cli/Sources/AgentCore/WorkspaceManager.swift`
- `app/.../ConfirmDialogView.swift` (M2)
- `app/.../PermissionSettingsView.swift` (M5)

## Inspirations

- **Claude Cowork permission UX (primary, LD-3 wholesale steal):**
  - Two-mode toggle ("Ask before acting" / "Act without asking") with hand vs warning icons
  - Per-connection scoping list when switching to auto mode
  - **Tiered allowlist (read/click/full)** with frontmost-app check before every action — most thoughtful permission UX shipping today
  - Settings persist per scope, not per-task
- **macOS native permission prompts** — three-option pattern (allow once / always / never). Steal: three options at the per-action confirm dialog.
- **1Password confirm-with-context** — show *why* it's asking, the literal command, affected paths, "what could go wrong." Steal: dialog content shape.
- **open-codex-computer-use `doctor` command** — explicit permission verification before any task. We surface this as `mint doctor` (open question — likely yes for M1).
- See [[inspirations-cua-prior-art]] for full catalog and [[../../docs/research/codex-vs-claude-cowork]] for the Cowork tiered model deep dive.

## Key Decisions

- 2026-04-29 (LD-3): Cowork two-mode toggle adopted wholesale. Closes the open question about permission UX.
- 2026-04-29: Pattern allowlist over LLM classifier. Predictability + speed beat flexibility for M1.
- 2026-04-29: Auto-execute non-destructive by default (when in auto mode). Confirms only for destructive patterns. Latency = product feel.
- 2026-04-29: CLI runs with auto-approve; Mint intercepts at its own layer. Gives Mint final control over the process.
- 2026-04-29: Tiered allowlist (read/click/full) captured for M5+ GUI scope. Not enforced in M1's shell-only scope.

## Open Questions

- **`doctor` preflight as user-facing command?** Lean: yes, ship in M1 — solves "judge runs it on a fresh machine" problem (and steals from open-codex).
- Do we want a "panic" hotkey that kills the running task instantly? (Different from cancel — kill mid-tool-call.)
- For network destructive patterns: how do we define the allowlist — explicit hosts only, or wildcard for `localhost`?
- See [[open-questions-and-decisions]] for full list.

## Gotchas

- Network firewall enforcement is out of scope — only inspect declared HTTP calls in tool events.
- Sandboxing the Claude Code subprocess itself is out of scope — rely on macOS user permissions.
- "Act without asking" should NEVER suppress destructive-pattern confirms. Even with auto mode on, `rm -rf ~` should always pause. Make this clear in the toggle's helper text.
- Tiered allowlist is a M5+ feature — don't conflate with M1's destructive-pattern allowlist (different abstraction layers).

## Sources

- [[../../docs/SAFETY]]
- [[../../docs/THINKING]] §2 (LD-3), §5
- [[../../docs/INSPIRATIONS]] (Safety / Permission UX section, Agent Behavior section)
- [[../../docs/research/codex-vs-claude-cowork]] (Cowork tiered allowlist deep dive)
