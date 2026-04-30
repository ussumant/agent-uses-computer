# agent-uses-computer

Minimal macOS menu-bar agent for Project 1: it turns natural-language requests into verified native actions.

V1 is deliberately deterministic. It does not wrap Claude Code, Codex, voice, or open-ended GUI computer use. The app routes prompts to three verifier-backed assignment recipes plus one constrained generic Mac-action lane, shows a dry run, waits for the user to click **Run**, writes only to a managed output folder, and verifies artifacts on disk before calling artifact-producing tasks complete.

![Agent Uses Computer V1 architecture](docs/images/agent-uses-computer-v1-excalidraw.png)

## What V1 does

Supported prompt shapes:

```text
find the 3 largest files in ~/Downloads and zip them
zip the biggest files from downloads
compress the huge files in ~/Desktop
convert all .docx to .pdf in ~/Desktop/docs
turn the docs on Desktop into PDFs
pdf the Word files in ~/Documents
open Hacker News, grab the top 5 headlines, save to a Markdown file
make a markdown digest of HN
save the HN front page to markdown
```

Recipes:

- `LargestFilesZip` recursively scans a folder, picks the N largest regular files, writes a zip archive, and verifies the archive entries.
- `DocxToPdf` converts `.docx` files directly inside a folder to PDFs with LibreOffice, then verifies each PDF exists, is non-empty, and starts with `%PDF`.
- `HackerNewsToMarkdown` opens Hacker News for demo visibility, fetches reliable story metadata from the Hacker News Firebase API, writes Markdown links, and verifies the Markdown.
- `GenericMacAction` handles safe non-recipe requests like opening a folder, URL, web search, or known app. It never writes files and is labeled separately from verifier-backed artifact recipes.

Generic examples:

```text
open my Downloads folder
open https://example.com
search the web for Swift menu bar app
open Notes
```

Submission polish:

- **Truth Strip** shows recipe stages as a live checklist.
- **Truth Card** summarizes prompt, recipe, inputs, verifier result, elapsed time, and artifacts.
- **Doctor** checks managed output writes, zip/unzip, network, and DOCX conversion readiness.
- **Demo** creates sample input folders under the managed output area and offers one-click prompt loading.
- **Recent Runs** persists verifier-backed summaries to `~/AgentUsesComputer/Outputs/run-history.jsonl`.

All final artifacts are written to:

```text
~/AgentUsesComputer/Outputs/
```

## Requirements

- macOS 14+
- Xcode command line tools
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) if regenerating the project from `app/project.yml`
- LibreOffice for real `.docx` to `.pdf` conversion:

```bash
brew install --cask libreoffice
```

For a demo-only document-conversion mock, launch the app with:

```bash
./script/build_and_run.sh --demo
```

## Build and test

Run the core test suite:

```bash
cd cli
swift test
```

Regenerate the Xcode project after changing `app/project.yml`:

```bash
cd app
./generate_project.sh
```

Build the app:

```bash
xcodebuild -project app/AgentUsesComputer.xcodeproj -scheme AgentUsesComputer -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

Build and launch the current app in one step:

```bash
./script/build_and_run.sh --verify
```

Build and launch in demo mode with mock DOCX conversion:

```bash
./script/build_and_run.sh --demo-verify
```

## App flow

1. Click the menu-bar sparkle icon.
2. Click **Doctor** to preflight the machine.
3. Optional: click **Demo** to create safe sample input folders.
4. Enter a supported natural-language task.
5. Press Return or click the checklist button to prepare a dry run.
6. Review the detected recipe, inputs, outputs, and safety note.
7. Click **Run**.
8. Watch the Truth Strip and event log stream.
9. Use the Truth Card reveal button after verification passes.

Unsupported prompts fail before execution with:

```text
No verified recipe for that task yet.
```

Near-miss prompts show a recipe-specific hint, for example:

```text
No verified recipe matched that exact prompt. I can convert .docx files in a folder to .pdf...
```

## Demo prompts

After clicking **Demo**, use the prompt buttons in the app or copy the generated folder paths into these shapes:

```text
find the 3 largest files in "<demo-largest-files-folder>" and zip them
convert all .docx to .pdf in "<demo-docx-folder>"
open Hacker News, grab the top 5 headlines, save to a Markdown file
```

For the DOCX demo with placeholder files, launch the app in mock mode:

```bash
./script/build_and_run.sh --demo
```

## Project layout

```text
cli/
  Package.swift
  Sources/AgentCore/          deterministic recipe engine
  Tests/AgentCoreTests/       temp-dir tests and fake services

app/
  project.yml                 XcodeGen source of truth
  AgentUsesComputer.xcodeproj generated app project
  AgentUsesComputer/          SwiftUI MenuBarExtra app

docs/
  M1_ARCHITECTURE.md
  SAFETY.md
  ARCHITECTURE.md
  V1_vs_VISION.md
```
