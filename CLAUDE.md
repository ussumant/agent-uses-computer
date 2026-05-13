# CLAUDE.md - agent-uses-computer

Project-specific guidance for future coding sessions in this repo.

## Current Milestone

auc is now being built as a resolver-first Mac launcher, not a recipe-first demo app.

- `app/` is the SwiftUI macOS product shell: launcher, panel, settings, recent context, proof surfaces.
- `cli/` is the SwiftPM `AgentCore` package used by the app.
- `go-planner/` is the milestone planner/executor runtime, invoked with `go run` by the Swift app.
- `browser-sidecar/` is the Node Playwright sidecar for rendered browser navigation, observation, download, and screenshot tools.

The runtime goal is:

```text
messy prompt -> resolver/context -> bounded tool plan -> validated execution -> typed context events -> natural follow-up
```

## Read First

1. `README.md` - current setup, launcher framing, and milestone flows.
2. `docs/M1_ARCHITECTURE.md` - original architecture notes; may lag the planner-first branch.
3. `docs/SAFETY.md` - safety model and path policy.
4. `go-planner/main.go` - registered tool runtime, canonicalizers, and bounded executor.
5. `browser-sidecar/browser-agent.mjs` - rendered browser sidecar.

## Core Principles

- auc should feel like Spotlight learned how to finish work.
- Natural language is primary, but concrete candidates/options are shown when target or intent is ambiguous.
- Recent context matters: "this file", "it", "those transactions", and "the result" should resolve from typed context before asking for paths.
- Tools stay generic. Prefer `document.extractText`, `document.queryPdfText`, `document.extractRecords`, and `artifact.writeCsv` over domain-specific bank/finance tools.
- Browser tools are for discovery/navigation. Once a concrete URL or file path exists, deterministic file/document tools take over.
- Writes stay under managed outputs/workspaces unless the safety model explicitly allows more.
- Email and iMessage sends are always confirmation-gated. Draft/ready-to-send is okay; silent send is not.
- Unknown tools, unsafe paths, risky browser actions, bad downloads, unreadable PDFs, and failed conversions must stop with a clear error or clarification options.

## Milestone Flows

Local PDF recent context:

```text
open the latest file in Downloads
what is this file?
get the highest vendor
save those transactions as CSV
send it to Kinjal
```

Browser PDF path:

```text
search for a paper
choose/resolve a public PDF candidate
download and verify the PDF
convert it to DOCX
draft a share
```

## Build And Test

```bash
cd cli && swift test
```

```bash
cd go-planner && go test ./...
```

```bash
cd browser-sidecar && npm test
```

```bash
xcodebuild -project app/AgentUsesComputer.xcodeproj -scheme AgentUsesComputer -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

Regenerate the Xcode project after editing `app/project.yml`:

```bash
cd app && ./generate_project.sh
```

## Do Not

- Do not reintroduce recipe matching as the user-facing router.
- Do not hardcode the Northstar bank statement or Attention paper as special workflows.
- Do not put UI logic into `AgentCore`.
- Do not write outputs into user source folders.
- Do not claim success without verifier/proof events.
- Do not add open-ended shell, login, posting, purchases, account settings, or messaging without explicit safety design and confirmation gates.
