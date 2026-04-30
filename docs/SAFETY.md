# Safety Policy

Safety is based on allowlisted recipes, registered capability actions, background plan validation, confidence gating, and verification for artifact-producing or app-state-changing tasks.

## Principles

- Refuse unsupported or unsafe tasks before execution.
- Capture intent confidence and disable **Run** when required slots are missing.
- Prepare and validate a plan before any writes, even when that step happens in the background.
- Require the user to click **Run** before executing.
- Read file workflow inputs only from user-managed whitelisted folders.
- Write only under managed output/workspace folders.
- Verify artifacts on disk before reporting success.
- Verify app state before reporting success for no-file capability actions such as Spotify playback.
- For visual extraction, preview OCR results before writing and require a separate **Save CSV** click.
- Keep local Codex/Claude connectors in the understanding lane only; they classify screenshot evidence but never execute Mac actions.
- Surface missing dependencies and path failures clearly.
- Persist run summaries only after the verifier has reported a result.

## Allowlisted actions

V1 runs these verifier-backed recipe families:

- find N largest files in a readable user folder and zip them
- convert `.docx` files in a readable user folder to `.pdf`
- fetch Hacker News top headlines and save Markdown

V1 also has a constrained generic Mac-action lane for no-write tasks:

- open a readable user folder or path
- open the managed outputs folder
- open an explicit URL or simple website domain
- open a web search in the default browser
- open a known app from a fixed allowlist

Generic actions do not write files and do not claim artifact verification. They emit a confirmation event only after macOS accepts the open request.

M3 adds a dynamic file-workflow lane. It can only compose these registered actions:

- `listFiles`
- `filterFiles`
- `sortFiles`
- `selectFiles`
- `zipFiles`
- `convertDocxToPdf`
- `writeMarkdownSummary`
- `writeJSONSummary`
- `revealPath`

Dynamic plans are rejected if they include unknown action ids, missing required arguments, source-folder writes, system paths, high/blocked risk, or medium/low confidence. OpenAI planning is optional and only accepted after schema decoding plus local validation against `ActionRegistry` and `PathPolicy`.

M4 adds a Spotify media-playback lane. It can only compose these registered actions:

- `media.spotify.resolveTrack`
- `media.spotify.openApp`
- `media.spotify.playTrackURI`
- `media.spotify.searchAndPlayTopResult`
- `media.spotify.verifyPlayback`

Spotify track-name prompts can run without `SPOTIFY_CLIENT_ID` and `SPOTIFY_CLIENT_SECRET`. If credentials are present, the app resolves an exact `spotify:track:*` URI. If they are missing, the app uses a fixed local Spotify search flow and verifies the resulting current track. Playback uses fixed AppleScript/System Events templates only, never model-generated scripts. The local search fallback requires macOS Accessibility permission before **Run** is enabled, because macOS blocks fixed keystroke automation otherwise.

M5 adds a Spotify visual-extraction lane. It can only compose these registered actions:

- `spotify.library.openLikedSongs`
- `mac.window.capture`
- `mac.vision.ocrText`
- `spotify.library.extractVisibleTracks`
- `file.prepareCSVPreview`
- `file.writeCSV`
- `file.verifyCSV`

The **Run** action opens Spotify Liked Songs, captures only the Spotify window into a managed workspace screenshot, OCRs visible rows with Apple Vision, and asks the local understanding layer to classify whether the visible rows are actual liked-song rows. Codex CLI is preferred when installed/authenticated because it can receive the screenshot through `--image`; Claude Code CLI is fallback using OCR text and bounding boxes. If neither CLI is available, the app uses local OCR heuristics. It does not write the CSV. The separate **Save CSV** action writes under managed outputs and verifies header, row count, and non-empty titles. Blocked previews cannot be saved; low-confidence previews require an explicit **Save Anyway** click.

Anything outside those allowlists returns:

```text
No verified recipe for that task yet.
```

Near misses can include a hint for a supported recipe, but they still do not execute unless the prompt matches that recipe's deterministic parser.

## Path policy

Input folders:

- `~` is expanded.
- The folder must exist and be readable.
- The folder must be under the Settings > Safety Whitelist readable roots.
- System roots are rejected, including `/System`, `/Library`, `/Applications`, `/bin`, `/sbin`, and `/usr`.

Outputs:

- Writes are allowed only under `~/AgentUsesComputer/Outputs/` or `~/AgentUsesComputer/workspace/`.
- Recipes never write back into the source folder.
- Demo data is created under `~/AgentUsesComputer/Outputs/DemoData/`.
- Run history is written to `~/AgentUsesComputer/Outputs/run-history.jsonl`.

## Confirmation model

Pressing Return submits the task. The app prepares and validates the plan in the background, auto-runs high-confidence executable tasks, and otherwise shows:

- detected recipe or dynamic plan
- confidence band and reasons
- missing slots when clarification is required
- resolved input folder or web source
- exact output path(s)
- dry-run action list
- safety warning

Execution starts only after **Run** is clicked.

## Preflight

The app's **Doctor** button checks:

- managed output folder writability
- readable input whitelist configuration
- `/usr/bin/zip`
- `/usr/bin/unzip`
- Hacker News network reachability
- LibreOffice availability or explicit mock converter mode
- Spotify app installation
- Spotify playback scripting support
- optional Spotify exact catalog-search credentials
- local Spotify search Accessibility permission readiness
- Spotify library extraction readiness
- Screen Recording permission readiness for window capture, including a real probe screenshot before the check can pass
- Apple Vision OCR availability
- Codex CLI and Claude Code CLI installation/auth readiness for screenshot understanding
- selected screenshot understanding mode: `Vision + Codex`, `Vision + Claude`, or `Vision-only fallback`

## Dependency handling

The `.docx` to `.pdf` recipe requires LibreOffice:

```bash
brew install --cask libreoffice
```

If LibreOffice is missing, plan validation warns the user and execution fails with an install message. Demo/test mode can be enabled with:

```bash
AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1
```

Mock mode writes minimal PDF-shaped files and is not a real document conversion path.

## Out of scope

This app does not inspect arbitrary shell commands, delete or move files, send messages, use private app data through OAuth, or execute arbitrary model-generated commands. Dynamic planning is limited to registered file actions, registered Spotify media actions, and registered Spotify visual extraction actions only. File workflow reads are limited to the user-managed Settings whitelist; writes remain limited to managed outputs/workspaces. Spotify local search is one fixed Accessibility-style UI fallback and is blocked until permission is present; Spotify Liked Songs export is a fixed screenshot/OCR/understanding fallback. Screen Recording is not considered ready until a functional capture probe writes a screenshot under the managed workspace. Local Codex/Claude subprocesses are launched with read-only, no-tools, schema-output constraints where supported. Verification must pass before success is reported.
