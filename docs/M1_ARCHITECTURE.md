# M1 Architecture

Status: implemented V1.

M1 is a tiny SwiftUI menu-bar app backed by a deterministic Swift package named `AgentCore`. It proves the assignment with native macOS actions, not a wrapped LLM agent.

## Decision

The repo previously had competing plans: a CLI-first Claude Code wrapper and a native Mac app. V1 chooses:

- SwiftUI `MenuBarExtra` as the primary surface
- native deterministic recipes for the three assignment tasks
- dry-run before execution
- explicit Run confirmation before writes
- filesystem verification before completion
- no Claude Code, Codex, voice, notch, or open-ended task execution

## Runtime flow

```text
Prompt
  -> AgentRunner.prepare(prompt:)
  -> first matching Recipe.prepare(...)
  -> PreparedTask dry-run card
  -> user clicks Run
  -> AgentRunner.run(task:)
  -> Recipe executes native action
  -> verifier inspects artifacts on disk
  -> TaskEvent.completed
```

The app is intentionally thin. `AgentPanelModel` owns UI state, but `AgentCore` owns parsing, path safety, execution, and verification.

## Core interfaces

- `AgentRunner`
  - `prepare(prompt:) async throws -> PreparedTask`
  - `run(task:) -> AsyncStream<TaskEvent>`
- `Recipe`
  - `prepare(prompt:context:) throws -> PreparedTask?`
  - `run(task:context:emit:) async throws -> [URL]`
- `PreparedTask`
  - recipe name, prompt, dry-run inputs, output paths, safety warnings, stages, and metadata
- `TaskEvent`
  - `started`, `stageChanged`, `log`, `progress`, `verificationPassed`, `verificationFailed`, `completed`
- `PathPolicy`
  - expands `~`, rejects system locations, requires readable input folders, and restricts writes to managed roots

## Recipes

`LargestFilesZip`

- Recursively scans regular files in the requested folder.
- Skips directories, symlinks, package descendants, and zero-byte files.
- Sorts by byte size, writes `largest-files-<timestamp>-<id>.zip`.
- Verifies exact archive entry count and entry names.

`DocxToPdf`

- Finds `.docx` files directly inside the requested folder.
- Uses LibreOffice `soffice --headless --convert-to pdf --outdir ...`.
- Supports `AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1` for demo/test mode.
- Verifies each PDF exists, is non-empty, and starts with `%PDF`.

`HackerNewsToMarkdown`

- Opens `https://news.ycombinator.com` for visible demo feedback.
- Fetches top stories from the Hacker News Firebase API.
- Writes `hacker-news-top-<N>-<timestamp>-<id>.md`.
- Verifies exactly N Markdown links and valid HTTP URLs.

## App surface

The menu-bar panel shows:

- prompt input
- dry-run card
- Doctor preflight checks
- demo-data prompt loader
- Truth Strip checklist
- safety note
- Run button
- progress timeline
- Truth Card final proof
- artifact reveal buttons
- recent verified runs

All outputs land in:

```text
~/AgentUsesComputer/Outputs/
```

Scratch workspaces are reserved under:

```text
~/AgentUsesComputer/workspace/
```

## Build and verification

Core tests:

```bash
cd cli && swift test
```

App build:

```bash
xcodebuild -project app/AgentUsesComputer.xcodeproj -scheme AgentUsesComputer -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```
