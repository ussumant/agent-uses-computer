# Agent Uses Computer V1 Submission

## One-Line Story

Agent Uses Computer is a tiny macOS app with a full menu-bar panel and a floating command bar. It turns natural-language requests into confidence-gated native actions: understand intent, prepare a safe plan in the background, auto-run when confidence is high, stop for missing details when needed, verify, and summarize the proof.

## Recommended Demo Path

Start the app in demo mode so DOCX conversion uses the documented mock converter:

```bash
./script/build_and_run.sh --demo-verify
```

Then click the menu-bar sparkle icon. For the quick-command surface, press **Control+Space** after launch.

Run this sequence:

1. Show the first-run **Setup + Permissions** card.
2. Point out Doctor runs automatically, then click **Demo Data**.
3. Run the generated **Largest files** prompt.
4. Run the generated **DOCX mock** prompt.
5. Run the generated **Hacker News** prompt.
6. Run one generic no-write prompt, such as `open outputs folder`.
7. Optional bonus: run `play Shoot to Thrill on Spotify` or `export first 10 Spotify liked songs to csv` if local permissions are already granted.

Each artifact-producing run should show:

- Intent + Plan proof generated before execution
- frictionless **Run** entry point, with automatic blocking for missing permissions, missing folders, weak confidence, or unsafe actions
- optional floating bar entry for quick commands, backed by the same shared model and verifier flow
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

M3 adds a constrained dynamic file-workflow lane:

- `DynamicFileWorkflow`: compose registered actions such as list/filter/sort/select/zip or file-extension summaries. It can use OpenAI structured planning when `OPENAI_API_KEY` is present, but every step is still locally validated against the action registry and path policy.

M4 adds the first media capability:

- `MediaPlayback`: open Spotify, play an exact track URI or use fixed local Spotify search, and verify Spotify reports the expected track is playing.

M5 adds the first visual extraction capability:

- `VisualExtraction`: open Spotify Liked Songs, capture only the Spotify window, OCR visible rows, preview them, and write a verified CSV only after **Save CSV**.

M6 adds submission onboarding:

- `Setup + Permissions`: first-launch preflight, Familiar-style permission repair, macOS Privacy shortcuts, request/wait/nudge states, real Screen Recording probe verification, demo-data creation, diagnostics copy, and optional setup dismissal for returning users.

M7 adds a reusable understanding connector:

- `UnderstandingConnector`: Apple Vision remains the OCR layer, while local Codex/Claude CLI connectors classify screenshot evidence, reject wrong-region Spotify text, and produce retry/save guidance. The connectors never execute native actions.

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

Dynamic file workflows:

```text
find PDFs over 10MB in ~/Downloads and zip them
summarize files in ~/Desktop by extension
```

Spotify playback:

```text
play Shoot to Thrill on Spotify
play spotify:track:<track-id> on Spotify
```

Visual extraction:

```text
go to my liked songs and create a csv of my first 10 liked songs on Spotify
export first 10 Spotify liked songs to csv
```

## Safety Model

The safety model is allowlisted and confidence-gated.

- Pressing Return runs the prompt. The app prepares and validates the plan in the background first, then auto-runs only when the plan is high-confidence and executable.
- The user must click **Run** before execution.
- Medium-confidence plans keep **Run** disabled until clarified.
- Artifact recipes write only under `~/AgentUsesComputer/Outputs/`.
- Dynamic file plans may only use registered file-workflow actions.
- Spotify playback may only use registered `media.spotify.*` actions and fixed AppleScript/System Events templates.
- Spotify visual extraction may only use registered screenshot/OCR/CSV actions and has a preview-before-save step.
- Input folders must exist and be readable.
- System roots are rejected.
- Shell commands, delete/move prompts, messaging prompts, and open-ended GUI control are refused before execution.
- Verifier-backed recipes do not report success until outputs are checked on disk.
- First launch surfaces setup and permission state instead of hiding failures inside a run.

## Architecture

```text
SwiftUI MenuBarExtra or floating command bar
  -> AgentPanelModel
  -> AgentRunner
  -> Recipe registry or PlanningPipeline
  -> IntentAnalysis + ExecutionPlan
  -> PreparedTask background plan
  -> auto-run if high confidence; otherwise clarify/block
  -> native macOS action
  -> verifier or preview
  -> TaskEvent stream
  -> Truth Strip + Preview/Truth Card + Run History
```

Primary source files:

- `app/AgentUsesComputer/Views/AgentPanelView.swift`
- `app/AgentUsesComputer/Models/AgentPanelModel.swift`
- `cli/Sources/AgentCore/AgentRunner.swift`
- `cli/Sources/AgentCore/Planning/`
- `cli/Sources/AgentCore/Services/SpotifyServices.swift`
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

```bash
./script/verify_submission.sh
```

## Known Limits

- OpenAI planning is optional and constrained to structured file-workflow plans.
- DOCX conversion requires LibreOffice for real conversion.
- Mock DOCX mode is clearly labeled as demo-only.
- The generic lane opens safe targets only; it does not perform arbitrary app automation.
- Spotify track-name search can run without developer credentials by using the local Spotify app search flow; exact URI resolution remains optional. Local search is blocked until Accessibility permission is granted.
- Spotify Liked Songs CSV uses visible OCR, so it extracts what is currently visible and may require the user to scroll and rerun for more rows.
- Reddit/web extraction and Safari multi-step browser control remain out of scope.

## Loom Checklist

- Show setup/preflight and explain permissions are user-approved post-install.
- Show plan/proof before or during execution, while preserving a one-click **Run** path for high-confidence tasks.
- Run the three assignment tasks and reveal artifacts.
- Explain managed outputs, path policy, allowlisted actions, and verifier-backed completion.
- End by mentioning bonus capability packs: dynamic file workflows, Spotify playback, and visual extraction.
