# Agent Uses Computer V1 Submission

## One-Line Story

Agent Uses Computer is a tiny macOS menu-bar app that turns natural-language requests into deterministic native actions: prepare a dry run, ask for confirmation, execute, verify, and summarize the proof.

## Recommended Demo Path

Start the app in demo mode so DOCX conversion uses the documented mock converter:

```bash
./script/build_and_run.sh --demo-verify
```

Then click the menu-bar sparkle icon.

Run this sequence:

1. Click **Doctor**.
2. Click **Demo**.
3. Run the generated **Largest files** prompt.
4. Run the generated **DOCX mock** prompt.
5. Run the generated **Hacker News** prompt.
6. Run one generic no-write prompt, such as `open outputs folder`.

Each artifact-producing run should show:

- dry-run plan before execution
- explicit **Run** confirmation
- Truth Strip stage checklist
- Event Log
- final Truth Card with verifier result and files

## Assignment Coverage

V1 implements all three assignment tasks:

- `LargestFilesZip`: find the largest files in a folder, zip them, and verify archive entries.
- `DocxToPdf`: convert `.docx` files in a folder to `.pdf`; real mode uses LibreOffice, demo/test mode uses an explicit mock converter.
- `HackerNewsToMarkdown`: open Hacker News, fetch top headlines through the Firebase API, write Markdown, and verify Markdown links.

V1 also includes one constrained no-write lane:

- `GenericMacAction`: open folders, paths, URLs, web searches, or known apps. It does not write files.

## Good Prompts

Largest files:

```text
find the 3 largest files in ~/Downloads and zip them
zip the biggest files from downloads
compress huge stuff in ~/Desktop
archive the top three space hogs from documents
show me the fattest files in ~/Downloads
```

DOCX to PDF:

```text
convert all .docx to .pdf in ~/Desktop/docs
turn the docs on Desktop into PDFs
pdf the Word files in ~/Documents
export the docs in ~/Desktop as PDFs
make pdfs from docx files in ~/Documents
```

Hacker News:

```text
open Hacker News, grab the top 5 headlines, save to a Markdown file
make a markdown digest of HN
save the HN front page to markdown
get five hackernews links
hn top stories
```

Generic no-write actions:

```text
open outputs folder
open https://example.com
search the web for Swift menu bar app
open Notes
```

## Safety Model

V1 is deterministic and allowlisted.

- Pressing Return only prepares a dry run.
- The user must click **Run** before execution.
- Artifact recipes write only under `~/AgentUsesComputer/Outputs/`.
- Input folders must exist and be readable.
- System roots are rejected.
- Shell commands, delete/move prompts, messaging prompts, and open-ended GUI control are refused before execution.
- Verifier-backed recipes do not report success until outputs are checked on disk.

## Architecture

```text
SwiftUI MenuBarExtra
  -> AgentPanelModel
  -> AgentRunner
  -> Recipe registry
  -> PreparedTask dry run
  -> user confirms Run
  -> native macOS action
  -> verifier
  -> TaskEvent stream
  -> Truth Strip + Truth Card + Run History
```

Primary source files:

- `app/AgentUsesComputer/Views/AgentPanelView.swift`
- `app/AgentUsesComputer/Models/AgentPanelModel.swift`
- `cli/Sources/AgentCore/AgentRunner.swift`
- `cli/Sources/AgentCore/Recipes/`
- `cli/Sources/AgentCore/PathPolicy.swift`

## Verification Commands

```bash
cd cli
swift test
```

```bash
xcodebuild -project app/AgentUsesComputer.xcodeproj -scheme AgentUsesComputer -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

```bash
./script/build_and_run.sh --demo-verify
```

## Known Limits

- Prompt routing is deterministic, not open-ended LLM planning.
- DOCX conversion requires LibreOffice for real conversion.
- Mock DOCX mode is clearly labeled as demo-only.
- The generic lane opens safe targets only; it does not perform arbitrary app automation.
