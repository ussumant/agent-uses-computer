# agent-uses-computer

Minimal macOS agent for Project 1: it turns natural-language requests into verified native actions from either the full menu-bar panel or a lightweight floating command bar.

The submission path focuses on the three assignment tasks: zip the largest files in a folder, convert `.docx` files to `.pdf`, and save the top Hacker News headlines to Markdown. Advanced experiments such as Spotify playback and screenshot/OCR extraction are optional capability packs and are not required for the core demo.

It does not allow Claude Code, Codex, arbitrary shell commands, or open-ended GUI computer use to execute Mac actions. The app prepares and validates an Intent + Plan in the background, auto-runs high-confidence safe plans, writes only to a managed output folder, and verifies artifacts before calling tasks complete.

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
find PDFs over 10MB in ~/Downloads and zip them
summarize files in ~/Desktop by extension
```

Recipes:

- `LargestFilesZip` recursively scans a folder, picks the N largest regular files, writes a zip archive, and verifies the archive entries.
- `DocxToPdf` converts `.docx` files directly inside a folder to PDFs with LibreOffice, then verifies each PDF exists, is non-empty, and starts with `%PDF`.
- `HackerNewsToMarkdown` opens Hacker News for demo visibility, fetches reliable story metadata from the Hacker News Firebase API, writes Markdown links, and verifies the Markdown.
- `GenericMacAction` handles safe non-recipe requests like opening a folder, URL, web search, or known app. It never writes files and is labeled separately from verifier-backed artifact recipes.
- `DynamicFileWorkflow` handles safe composed file workflows such as list/filter/sort/select/zip and file-extension summaries.

Generic examples:

```text
open my Downloads folder
open https://example.com
search the web for Swift menu bar app
open Notes
```

Submission polish:

- **Two surfaces** keep the app fast and safe: the full panel owns setup, permissions, logs, previews, history, and proof; the floating bar is a quick command surface for high-confidence tasks.
- **Intent + Plan Card** shows confidence, understood intent, missing slots, reasons, and the proposed steps.
- **Truth Strip** shows recipe stages as a live checklist.
- **Truth Card** summarizes prompt, recipe, inputs, verifier result, elapsed time, and artifacts.
- **Doctor** checks core assignment readiness: managed outputs, readable folder whitelist, zip/unzip, Hacker News network, and DOCX conversion mode.
- **Settings** centralizes managed storage and the safety whitelist for readable input folders. Optional app-control/OCR permissions live under Advanced Capabilities.
- **Demo** creates sample input folders under the managed output area and offers one-click prompt loading.
- **Recent Runs** persists verifier-backed summaries to `~/AgentUsesComputer/Outputs/run-history.jsonl`.

All final artifacts are written to:

```text
~/AgentUsesComputer/Outputs/
```

## Quick setup

```bash
git clone https://github.com/ussumant/agent-uses-computer.git
cd agent-uses-computer
./script/verify_submission.sh
```

For the smoothest assignment demo when LibreOffice is not installed, use demo mode:

```bash
./script/build_and_run.sh --demo-verify
```

The first launch shows **Core Setup**. It runs Doctor automatically and checks only what the assignment demo needs: managed outputs, readable input folders, zip/unzip, Hacker News network, and DOCX conversion mode. The gear button opens **Settings**, where you can manage outputs and the readable-folder whitelist. Optional Spotify/OCR permissions are tucked under **Advanced Capabilities**.

After launch, click the menu-bar sparkle icon for the full panel, or press **Control+Space** for the floating bar. If that global hotkey is already taken by another app, Agent Uses Computer logs the registration failure and the full panel still works normally.

## Requirements

- macOS 14+
- Xcode command line tools
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) if regenerating the project from `app/project.yml`
- Optional: `OPENAI_API_KEY` for structured OpenAI fallback planning.
- LibreOffice for real `.docx` to `.pdf` conversion:

```bash
brew install --cask libreoffice
```

For a demo-only document-conversion mock, launch the app with:

```bash
./script/build_and_run.sh --demo
```

## Permissions

| Capability | Permission or setup | Required for assignment demo? |
| --- | --- | --- |
| Largest files / DOCX folders | Read access to the folder named in the prompt. The folder must be in Settings > Safety Whitelist. Defaults include Desktop, Documents, Downloads, and managed demo outputs. | Yes, if using those folders |
| Managed outputs | Write access to `~/AgentUsesComputer/Outputs/`. | Yes |
| Hacker News | Network access. | Yes |
| DOCX to PDF | LibreOffice, or demo mode mock converter. | Yes |
| Optional app control / OCR | Accessibility, Automation, Screen Recording, Spotify, or local CLI understanding connectors only when you explicitly demo advanced capability packs. | No |

macOS grants protected folder permissions at first use. The core setup keeps this minimal: file recipes read only the folder in the prompt, and all writes stay under managed outputs/workspaces. Advanced permissions are not part of the assignment happy path.

The safety whitelist controls readable input folders for file workflows. It does not expand write permissions: writes remain limited to `~/AgentUsesComputer/Outputs/` and task workspaces.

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

Run the full submission check:

```bash
./script/verify_submission.sh
```

## App flow

1. Click the menu-bar sparkle icon for the full panel, or press **Control+Space** for the floating bar.
2. Review **Core Setup**. It runs Doctor automatically on first launch.
3. Click **Demo Data** or **Demo** to create safe sample input folders.
4. Enter a supported natural-language task.
5. Press Return or click **Run**.
6. The app prepares the plan in the background, auto-runs high-confidence safe tasks, and shows the Intent + Plan as expandable proof.
7. If the task is missing a folder, permission, or confidence, execution stops and the panel asks only for the missing piece.
8. Watch the Truth Strip and event log stream.
9. Use the Truth Card reveal button after verification passes.

The floating bar intentionally stays compact. It can submit commands, show understanding/running/done/refused states, and reveal verified artifacts. Setup, permission repair, raw logs, and full run history stay in the full panel.

Low-confidence or unsupported prompts fail before execution with:

```text
No verified recipe for that task yet.
```

Medium-confidence file prompts stay in the panel with **Run** disabled until the missing slot is clarified. Near-miss prompts can include a recipe-specific hint, for example:

```text
No verified recipe matched that exact prompt. I can convert .docx files in a folder to .pdf...
```

## Demo prompts

After clicking **Demo** or **Demo Data**, use the prompt buttons in the app or copy the generated folder paths into these shapes:

```text
find the 3 largest files in "<demo-largest-files-folder>" and zip them
convert all .docx to .pdf in "<demo-docx-folder>"
open Hacker News, grab the top 5 headlines, save to a Markdown file
```

For the DOCX demo with placeholder files, launch the app in mock mode:

```bash
./script/build_and_run.sh --demo
```

## Troubleshooting

- **DOCX conversion warning:** install LibreOffice or launch with `./script/build_and_run.sh --demo-verify`.
- **Need to share diagnostics:** open **Settings** and click **Copy Diagnostics**. It copies permission-flow states and Doctor checks to the clipboard.
- **Typed folder fails:** use a real readable folder path or grant Files and Folders access in System Settings.
- **Folder not in whitelist:** open **Settings** > **Safety Whitelist**, click **Add Folder**, and run the prompt again.
- **Floating bar hotkey does not appear:** Control+Space may already be registered by another app. Use the menu-bar sparkle icon for the full panel.
- **Menu-bar popover disappears during a run:** click the persistent window button in the header before running long tasks.

## Project layout

```text
cli/
  Package.swift
  Sources/AgentCore/          recipes, planner, action registry, verifiers
  Tests/AgentCoreTests/       temp-dir tests and fake services

app/
  project.yml                 XcodeGen source of truth
  AgentUsesComputer.xcodeproj generated app project
  AgentUsesComputer/          SwiftUI MenuBarExtra app plus floating command bar

docs/
  M1_ARCHITECTURE.md
  SAFETY.md
  ARCHITECTURE.md
  V1_vs_VISION.md
```
