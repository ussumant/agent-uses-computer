# agent-uses-computer

Resolver-first macOS launcher for local files, PDFs, browser discovery, artifacts, and sharing. auc turns messy natural-language requests into bounded tool plans, verifies each step, remembers recent context, and lets follow-up prompts like "this file", "those transactions", and "send it" continue the same chain.

Current v0.3 direction: **AUC lives in your notch.** The default launcher surface is a top-center notch agent inspired by Boring Notch, while the existing task runtime, OpenAI tool loop, permission gates, and full details window remain the same.

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for Boring Notch attribution and GPL-3.0 release obligations for the notch host files.

Current milestone framing: **Spotlight learned how to finish work.** The Swift app remains the product shell, while the Go planner/runtime is invoked through `go run` for this branch and composes registered tools instead of routing through hardcoded recipes.

## Current milestone flows

Local PDF recent-context flow:

```text
open the latest file in Downloads
what is this file?
get the highest vendor
save those transactions as CSV
send it to Kinjal
```

Browser PDF flow:

```text
search "Attention is all you need" paper
choose or resolve a public PDF candidate
download and verify the PDF
convert it to DOCX
draft an email or iMessage share
```

Sharing tools are draft/confirmation-first. Email and iMessage sends never run silently.

## Demo video

[![Watch the Agent Uses Computer demo](https://img.youtube.com/vi/RFBqdZLmyZw/maxresdefault.jpg)](https://www.youtube.com/watch?v=RFBqdZLmyZw)

[Watch on YouTube](https://www.youtube.com/watch?v=RFBqdZLmyZw)

## Download the app

**[Download AgentUsesComputer.dmg](https://github.com/ussumant/agent-uses-computer/releases/download/v0.1-demo/AgentUsesComputer.dmg)**

Open the DMG, drag `auc.app` to Applications, then launch it from Applications.

If macOS says Apple cannot check the app for malicious software, use the one-time Gatekeeper override:

1. Click **Show in Finder**.
2. Right-click `auc.app`.
3. Click **Open**.
4. If it is still blocked, open **System Settings -> Privacy & Security**.
5. Scroll to the security message for `auc` and click **Open Anyway**.

![macOS Privacy & Security Open Anyway button for auc](docs/images/gatekeeper-open-anyway.png)

This appears because the demo app is signed to run locally, not Apple-notarized.

The older assignment recipes remain historical context and regression coverage, but the active branch is planner-first. The app prepares a resolver/tool plan in the background, auto-runs high-confidence safe plans, writes only to managed output folders, emits typed recent-context events, and verifies artifacts before calling tasks complete.

![Agent Uses Computer current architecture and capability future](docs/images/current-to-capability-future-architecture.png)

## Task flow example

This is the shared architecture for the three assignment recipes:

```text
find the 3 largest files in <folder> and zip them
convert all .docx to .pdf in <folder>
open Hacker News, grab the top 5 headlines, save to a Markdown file
```

![Three assignment recipe task flows](docs/images/v1-three-recipes-task-flow.svg)

The three flows share the same spine: the full panel or floating bar captures the prompt, `AgentPanelModel.submitPrompt()` sends it into `AgentRunner.prepare`, `PathPolicy` and deterministic prompt understanding resolve safe inputs, and the recipe registry creates a `PreparedTask` with stage labels, expected outputs, safety notes, and verifier expectations. Run execution then streams `TaskEvent` updates into the Truth Strip, and `TaskRunSummary` records the final verifier proof for the Truth Card and run history.

Confirmed current behavior:

- `LargestFilesZip` recursively scans regular files, selects the N largest files, writes a zip archive under managed outputs, and verifies exact archive entries with `unzip -Z1`.
- `DocxToPdf` finds `.docx` files directly inside the folder, converts through LibreOffice `soffice` or documented mock mode, and verifies each output PDF is non-empty with a `%PDF` header.
- `HackerNewsToMarkdown` opens Hacker News for visible demo feedback, fetches top stories through the Hacker News Firebase API, writes Markdown links, and verifies the expected link count and URLs.

Optimization points:

- Pass resolved slots from deterministic prompt understanding into recipes so folder/count parsing happens once.
- Use a bounded top-N heap during large folder scans instead of sorting every file.
- Add cancellation checks and finer progress events inside long scans, zip creation, and conversion loops.
- Surface LibreOffice versus mock conversion diagnostics directly in the Intent + Plan card.
- Keep Hacker News network timing isolated in tests and demos with fixtures or cached smoke data.

This is the current happy path for:

```text
can you zip the largest 2 files in cua-test folder in desktop?
```

![Task flow for zipping the largest files](docs/images/task-flow-largest-files-zip.png)

In this flow, the floating bar or full panel captures the prompt, `AgentPanelModel.submitPrompt` sends it through `AgentRunner.prepare`, and the deterministic safety/understanding layer resolves `~/Desktop/cua-test`. If the folder is ambiguous, the app asks for one inline clarification instead of guessing. If it is clear, `LargestFilesZipRecipe.prepare` creates a `PreparedTask` with `count=2`, output path, selected files, and stage labels. Execution then streams `Scan files -> Create zip -> Verify archive`; the verifier inspects the zip with `unzip -Z1` before the Truth Card and run history mark the task complete.

Optimization points from this flow:

- Pass resolved slots into recipes so folder/count parsing happens once.
- Use a bounded top-N heap during file scans instead of sorting every file.
- Add cancellation checks inside long scans and zip creation.
- Emit live scanned-file progress so large folders do not feel stuck.
- Cache recent folder candidates for retries and clarification choices.
- Split understanding confidence from execution confidence in the UI.

## What The Current Runtime Does

Supported prompt shapes now include generic compositions:

```text
open the latest file in Downloads
what is this file?
get the highest vendor by transaction count
save those transactions as CSV
send it to Kinjal
search for Attention Is All You Need and download the PDF
convert the downloaded PDF to DOCX
show me the top 3 largest files in Desktop
```

Registered tool families:

- `context.*` resolves and remembers active files, artifacts, query results, records, recipients, and browser observations.
- `file.*` finds latest files, opens files, lists/sorts/selects files, verifies paths, and reads safe local inputs.
- `document.*` verifies PDFs, extracts text, summarizes, queries text, extracts records, and converts PDF/DOCX/image formats.
- `browser.*` uses the Playwright sidecar for rendered navigation, observation, link extraction, downloads, and screenshots.
- `artifact.*` writes CSV, Markdown, PDF, JSON, and zip outputs under managed Outputs.
- `contact.*`, `mail.*`, and `message.*` resolve recipients and compose shares; sends are confirmation-gated.

Generic examples:

```text
open my Downloads folder
open https://example.com
search the web for Swift menu bar app
open Notes
```

Launcher polish:

- **Two surfaces** keep the app fast and safe: the full panel owns setup, permissions, logs, previews, history, and proof; the floating bar is a quick command surface for high-confidence tasks.
- **Resolver choices** show 2-4 concrete options when a file, source, contact, or consequence is ambiguous.
- **Recent context strip** keeps active files/results/artifacts visible for follow-ups.
- **Truth Strip** shows progress as human labels rather than raw tool IDs.
- **Truth Card** summarizes prompt, inputs, verifier result, elapsed time, and artifacts.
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
- Optional: `OPENAI_API_KEY` for structured OpenAI planning. The Swift fallback planner and the Go tool planner default to `gpt-5.5`; override with `OPENAI_MODEL`.
- Optional: Go toolchain for the planner-backed browser/download/document/email workflow under `go-planner/`.
- Optional: Node.js plus the Playwright sidecar for rendered browser navigation and recovery:

```bash
cd browser-sidecar
npm install
npm run install-browsers
```

- Optional: LibreOffice for real `.docx` to `.pdf` conversion:

```bash
brew install --cask libreoffice
```

If LibreOffice is not installed, the app automatically uses the documented mock converter allowed by the assignment. The Intent + Plan card and header label it as `DOCX Mock`, and the generated PDFs are demo placeholders that pass the verifier but are not true rendered documents. To force mock mode even when LibreOffice is installed, launch with:

```bash
./script/build_and_run.sh --demo
```

## Permissions

| Capability | Permission or setup | Required for assignment demo? |
| --- | --- | --- |
| Largest files / DOCX folders | Read access to the folder named in the prompt. The folder must be in Settings > Safety Whitelist. Defaults include Desktop, Documents, Downloads, and managed demo outputs. | Yes, if using those folders |
| Managed outputs | Write access to `~/AgentUsesComputer/Outputs/`. | Yes |
| Hacker News | Network access. | Yes |
| DOCX to PDF | LibreOffice for real conversion, or the documented mock fallback when LibreOffice is unavailable. | Yes |
| Optional app control / OCR | Accessibility, Automation, Screen Recording, Spotify, or local CLI understanding connectors only when you explicitly demo advanced capability packs. | No |

macOS grants protected folder permissions at first use. The core setup keeps this minimal: file recipes read only the folder in the prompt, and all writes stay under managed outputs/workspaces. Advanced permissions are not part of the assignment happy path.

The safety whitelist controls readable input folders for file workflows. It does not expand write permissions: writes remain limited to `~/AgentUsesComputer/Outputs/` and task workspaces.

## Build and test

Run the core test suite:

```bash
cd cli
swift test
```

Run deterministic agent-loop evals:

```bash
./script/run_agent_evals.sh
```

The eval runner loads `cli/Evals/agent-loop-evals.json`, mocks the OpenAI Responses API, records the AUC tools the loop chooses, and checks expected tool order, final answer text, confirmation state, artifacts, context, and event stages. Add new cases there when a run fails in-product and we want a permanent regression check.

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

Package a local DMG:

```bash
./script/package_dmg.sh
```

This creates `dist/AgentUsesComputer.dmg`, containing `auc.app` and an Applications shortcut. The DMG is a generated release artifact, so it is ignored by Git and should be shared through a GitHub Release rather than committed to the repository. The app is signed to run locally, not Apple-notarized; on another Mac, use right-click **Open** if Gatekeeper blocks the first launch.

## App flow

1. Click the menu-bar sparkle icon for the full panel, or press **Control+Space** for the floating bar.
2. Review **Core Setup**. It runs Doctor automatically on first launch.
3. Click **Demo Data** or **Demo** to create safe sample input folders.
4. Enter a supported natural-language task.
5. Press Return or click **Run**.
6. The app prepares the resolver/tool plan in the background, auto-runs high-confidence safe tasks, and shows proof details when needed.
7. If the task is missing a target, permission, recipient, or confidence, execution stops and the panel asks with concrete options.
8. Watch the Truth Strip and event log stream.
9. Use the Truth Card reveal button after verification passes.

The floating bar intentionally stays compact. It can submit commands, show understanding/running/done/refused states, and reveal verified artifacts. Setup, permission repair, raw logs, and full run history stay in the full panel.

Low-confidence or unsupported prompts stop before execution with a clarification or blocked message, for example:

```text
Which file should I use?
```

Ambiguous prompts show 2-4 executable options when possible:

```text
Open newest file
Open newest PDF instead
Show Downloads folder
```

## Demo prompts

After clicking **Demo** or **Demo Data**, use the prompt buttons in the app or copy the generated folder paths into these shapes:

```text
find the 3 largest files in "<demo-largest-files-folder>" and zip them
convert all .docx to .pdf in "<demo-docx-folder>"
open Hacker News, grab the top 5 headlines, save to a Markdown file
```

For the DOCX demo with placeholder files, normal launch is enough when LibreOffice is missing. To force mock mode explicitly:

```bash
./script/build_and_run.sh --demo
```

## Troubleshooting

- **DOCX conversion is mocked:** install LibreOffice for real rendering. Without LibreOffice, the app intentionally uses the assignment-approved mock fallback and labels it as `DOCX Mock`.
- **Need to share diagnostics:** open **Settings** and click **Copy Diagnostics**. It copies permission-flow states and Doctor checks to the clipboard.
- **Typed folder fails:** use a real readable folder path or grant Files and Folders access in System Settings.
- **Folder not in whitelist:** open **Settings** > **Safety Whitelist**, click **Add Folder**, and run the prompt again.
- **Floating bar hotkey does not appear:** Control+Space may already be registered by another app. Use the menu-bar sparkle icon for the full panel.
- **Menu-bar popover disappears during a run:** click the persistent window button in the header before running long tasks.

## Project layout

```text
cli/
  Package.swift
  Sources/AgentCore/          planner workflow, recent context, action models, verifiers
  Sources/AUCEvals/           deterministic agent-loop eval runner
  Evals/                      JSON eval fixtures for tool-loop regressions
  Tests/AgentCoreTests/       temp-dir tests and fake services

app/
  project.yml                 XcodeGen source of truth
  AgentUsesComputer.xcodeproj generated app project
  AgentUsesComputer/          SwiftUI MenuBarExtra app plus floating command bar

go-planner/
  main.go                     registered tool runtime and bounded executor
  main_test.go                planner/runtime tests

browser-sidecar/
  browser-agent.mjs           Playwright browser navigation/download sidecar
  test/                       sidecar observation and download tests

docs/
  M1_ARCHITECTURE.md
  SAFETY.md
  ARCHITECTURE.md
  V1_vs_VISION.md
```
