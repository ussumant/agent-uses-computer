# CLAUDE.md - agent-uses-computer

Project-specific guidance for future coding sessions in this repo.

## Current V1

This repo now implements a native deterministic macOS menu-bar app:

- `cli/` is a SwiftPM package exposing the `AgentCore` library.
- `app/` is a SwiftUI `MenuBarExtra` app generated from `app/project.yml`.
- V1 does not depend on Claude Code, Codex, voice, notch UI, or open-ended GUI computer use.

## Read first

1. `README.md` - runnable setup and demo flow.
2. `docs/M1_ARCHITECTURE.md` - implemented V1 architecture.
3. `docs/SAFETY.md` - safety model and path policy.

## Core principles

- The filesystem is the source of truth. A task is not complete until its verifier passes.
- Recipes encapsulate task knowledge. Task-specific parsing, execution, and verification live in a recipe.
- Unsupported prompts are refused before execution.
- Writes stay under `~/AgentUsesComputer/Outputs/` or `~/AgentUsesComputer/workspace/`.
- Pressing Return prepares a dry run; the user must click Run to write.

## Build and test

```bash
cd cli && swift test
```

```bash
xcodebuild -project app/AgentUsesComputer.xcodeproj -scheme AgentUsesComputer -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

Regenerate the Xcode project after editing `app/project.yml`:

```bash
cd app && ./generate_project.sh
```

## Do not

- Do not reintroduce Claude Code or Codex as the V1 executor.
- Do not put UI logic into `AgentCore`.
- Do not write outputs into user source folders.
- Do not claim success without a passing verifier event.
- Do not add open-ended command execution without a new safety design.
