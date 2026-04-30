# agent-uses-computer

Minimal macOS agent for Project 1: it turns natural-language requests into confidence-gated, verified native actions from either the full menu-bar panel or a lightweight floating command bar.

The assignment recipes remain deterministic and verifier-backed. M3 adds a hybrid planner for dynamic file workflows: existing recipes become high-confidence canned plans, vague file prompts become clarification plans with **Run** disabled, and safe multi-step file plans can be composed from an allowlisted action registry. M4 adds a scalable capability runtime with Spotify as the first media capability. M5 adds visual extraction for Spotify Liked Songs CSV. M7 adds a local CLI understanding connector: Apple Vision reads screenshots, Codex or Claude can classify the screen/rows, and deterministic app code still owns every action and file write. If `OPENAI_API_KEY` is present, the app can ask OpenAI for a structured file plan; otherwise it falls back to deterministic recognizers and local tests.

It does not allow Claude Code, Codex, arbitrary shell commands, or open-ended GUI computer use to execute Mac actions. Local CLI connectors are understanding-only: they may classify screenshot evidence and recommend retry/save states, but registered native actions still do the work. The app prepares and validates an Intent + Plan in the background, auto-runs high-confidence safe plans, writes only to a managed output folder, and verifies artifacts or app state before calling tasks complete.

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
play Shoot to Thrill on Spotify
play spotify:track:<track-id> on Spotify
go to my liked songs and create a csv of my first 10 liked songs on Spotify
export first 10 Spotify liked songs to csv
```

Recipes:

- `LargestFilesZip` recursively scans a folder, picks the N largest regular files, writes a zip archive, and verifies the archive entries.
- `DocxToPdf` converts `.docx` files directly inside a folder to PDFs with LibreOffice, then verifies each PDF exists, is non-empty, and starts with `%PDF`.
- `HackerNewsToMarkdown` opens Hacker News for demo visibility, fetches reliable story metadata from the Hacker News Firebase API, writes Markdown links, and verifies the Markdown.
- `GenericMacAction` handles safe non-recipe requests like opening a folder, URL, web search, or known app. It never writes files and is labeled separately from verifier-backed artifact recipes.
- `DynamicFileWorkflow` handles safe composed file workflows such as list/filter/sort/select/zip and file-extension summaries.
- `MediaPlayback` handles Spotify playback by opening Spotify, either playing an exact track URI or using a fixed local search flow, and verifying Spotify reports the expected current track.
- `VisualExtraction` handles Spotify Liked Songs CSV export by opening the desktop app, capturing only the Spotify window, OCRing visible rows with Apple Vision, running a local understanding pass through Codex/Claude when available, showing semantic confidence/retry guidance, and writing a verified CSV only after explicit save.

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
- **Doctor** checks managed output writes, zip/unzip, network, DOCX conversion readiness, Spotify readiness, permissions, Vision OCR, and local understanding connector readiness.
- **Settings** centralizes permission repair, managed storage, local connector status, and the safety whitelist for readable input folders.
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

The first launch shows **Setup + Permissions**. It runs Doctor automatically, explains which checks are required versus optional, offers shortcuts to macOS Privacy settings, and re-checks after you grant permissions. The gear button opens **Settings**, where you can manage permissions, outputs, connector readiness, and the readable-folder whitelist. This follows the same shape as Familiar's onboarding: silent check, explicit request CTA, open the exact Privacy pane, poll/recheck when you return, then nudge after macOS has not granted access.

After launch, click the menu-bar sparkle icon for the full panel, or press **Control+Space** for the floating bar. If that global hotkey is already taken by another app, Agent Uses Computer logs the registration failure and the full panel still works normally.

## Requirements

- macOS 14+
- Xcode command line tools
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) if regenerating the project from `app/project.yml`
- Optional: `OPENAI_API_KEY` for structured OpenAI fallback planning.
- Optional: Codex CLI or Claude Code CLI for local screenshot understanding. Codex is preferred because `codex exec` supports image attachments.
- Optional for exact Spotify catalog resolution: `SPOTIFY_CLIENT_ID` and `SPOTIFY_CLIENT_SECRET`.
- Spotify desktop app for media playback and Liked Songs CSV extraction.
- Screen Recording permission may be requested for Spotify window capture.
- Accessibility or Automation permission may be requested for Spotify local search/playback.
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
| Spotify playback | Spotify app plus Apple Events/Automation; local search needs Accessibility before Run is enabled. | No, bonus |
| Spotify Liked Songs CSV | Spotify app plus Screen Recording for the Spotify-window screenshot. Optional Codex/Claude CLI improves screenshot understanding. | No, bonus |

macOS grants protected permissions at first use. The setup card links to Files, Automation, Accessibility, and Screen Recording settings so a new user can recover quickly if a prompt is missed. **Enable Computer Use** calls the macOS Accessibility prompt. **Enable Screen Recording** calls the macOS Screen Capture permission API first, then opens the Screen Recording pane so the app can be added to the list. Doctor does not mark Screen Recording ready from OS status alone: it must write a real probe screenshot under the managed workspace. If Spotify local search hits the macOS keystroke block, the app shows a repair card with **Enable Computer Use**, **Accessibility**, **Automation**, and **Recheck** actions.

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
2. Review **Setup + Permissions**. It runs Doctor automatically on first launch.
3. Click **Demo Data** or **Demo** to create safe sample input folders.
4. Enter a supported natural-language task.
5. Press Return or click **Run**.
6. The app prepares the plan in the background, auto-runs high-confidence safe tasks, and shows the Intent + Plan as expandable proof.
7. If the task is missing a folder, permission, or confidence, execution stops and the panel asks only for the missing piece.
8. Watch the Truth Strip and event log stream.
9. Use the Truth Card reveal button after verification passes.

The floating bar intentionally stays compact. It can submit commands, show understanding/running/done/refused states, and reveal verified artifacts. Setup, permission repair, visual extraction preview, CSV save, raw logs, and full run history stay in the full panel.

For Spotify Liked Songs CSV extraction, **Run** stops at a preview card. Review the OCR rows and warnings, then click **Save CSV** to write and verify the CSV under `~/AgentUsesComputer/Outputs/`.

Low-confidence or unsupported prompts fail before execution with:

```text
No verified recipe for that task yet.
```

Medium-confidence file prompts stay in the panel with **Run** disabled until the missing slot is clarified. Near-miss prompts can include a recipe-specific hint, for example:

```text
No verified recipe matched that exact prompt. I can convert .docx files in a folder to .pdf...
```

Spotify playback prompts require Spotify to be installed. Track-name prompts do **not** require Spotify developer credentials: without credentials, the app opens Spotify, searches locally, plays the top result, and verifies the current track. Because local search sends fixed keystrokes to Spotify, **Run** stays disabled until Accessibility permission is granted. Direct Spotify track URI prompts still use exact URI playback.

Spotify Liked Songs CSV prompts do not use Spotify OAuth, client secrets, or web fallback. They use the desktop app plus a Spotify-window-only screenshot. If fewer than the requested rows are visible, the preview warns and lets you save the visible subset.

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
- **Spotify local search warning:** click **Enable Computer Use** or open **Accessibility**, enable Agent Uses Computer or Xcode depending on how you launched the app, then relaunch and rerun Doctor.
- **Spotify Automation warning:** open Setup, click **Automation**, and allow Agent Uses Computer or Xcode when macOS asks.
- **Screen Recording warning:** open Setup, click **Enable Screen Recording**, enable Agent Uses Computer or Xcode in System Settings, then restart the app. Doctor only passes after a real probe screenshot succeeds; if it keeps nudging, toggle the app off/on in Screen Recording and relaunch. Use `./script/build_and_run.sh` for local demos because it signs the app with "Sign to Run Locally"; unsigned builds are less reliable for macOS privacy prompts.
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
