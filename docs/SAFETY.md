# Safety Policy

Safety is based on allowlisted recipes, registered capability actions, a visible dry run, explicit user confirmation, and verification for artifact-producing or app-state-changing tasks.

## Principles

- Refuse unsupported or unsafe tasks before execution.
- Capture intent confidence and disable **Run** when required slots are missing.
- Prepare a dry run before any writes.
- Require the user to click **Run** before executing.
- Write only under managed output/workspace folders.
- Verify artifacts on disk before reporting success.
- Verify app state before reporting success for no-file capability actions such as Spotify playback.
- For visual extraction, preview OCR results before writing and require a separate **Save CSV** click.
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

Spotify track-name prompts can run without `SPOTIFY_CLIENT_ID` and `SPOTIFY_CLIENT_SECRET`. If credentials are present, the app resolves an exact `spotify:track:*` URI. If they are missing, the app uses a fixed local Spotify search flow and verifies the resulting current track. Playback uses fixed AppleScript/System Events templates only, never model-generated scripts. The local search fallback may require macOS Automation or Accessibility permission.

M5 adds a Spotify visual-extraction lane. It can only compose these registered actions:

- `spotify.library.openLikedSongs`
- `mac.window.capture`
- `mac.vision.ocrText`
- `spotify.library.extractVisibleTracks`
- `file.prepareCSVPreview`
- `file.writeCSV`
- `file.verifyCSV`

The **Run** action opens Spotify Liked Songs, captures only the Spotify window into a managed workspace screenshot, OCRs visible rows with Apple Vision, and shows an `ExtractionPreview`. It does not write the CSV. The separate **Save CSV** action writes under managed outputs and verifies header, row count, and non-empty titles. If fewer rows than requested are visible, the preview warns and the user can save only the visible subset.

Anything outside those allowlists returns:

```text
No verified recipe for that task yet.
```

Near misses can include a hint for a supported recipe, but they still do not execute unless the prompt matches that recipe's deterministic parser.

## Path policy

Input folders:

- `~` is expanded.
- The folder must exist and be readable.
- System roots are rejected, including `/System`, `/Library`, `/Applications`, `/bin`, `/sbin`, and `/usr`.

Outputs:

- Writes are allowed only under `~/AgentUsesComputer/Outputs/` or `~/AgentUsesComputer/workspace/`.
- Recipes never write back into the source folder.
- Demo data is created under `~/AgentUsesComputer/Outputs/DemoData/`.
- Run history is written to `~/AgentUsesComputer/Outputs/run-history.jsonl`.

## Confirmation model

Pressing Return prepares the task only. The app shows:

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
- `/usr/bin/zip`
- `/usr/bin/unzip`
- Hacker News network reachability
- LibreOffice availability or explicit mock converter mode
- Spotify app installation
- Spotify playback scripting support
- optional Spotify exact catalog-search credentials
- local Spotify search Accessibility permission readiness
- Spotify library extraction readiness
- Screen Recording permission readiness for window capture
- Apple Vision OCR availability

## Dependency handling

The `.docx` to `.pdf` recipe requires LibreOffice:

```bash
brew install --cask libreoffice
```

If LibreOffice is missing, the dry run warns the user and execution fails with an install message. Demo/test mode can be enabled with:

```bash
AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1
```

Mock mode writes minimal PDF-shaped files and is not a real document conversion path.

## Out of scope

This app does not sandbox subprocesses, inspect arbitrary shell commands, delete or move files, send messages, use private app data through OAuth, or execute arbitrary model-generated commands. Dynamic planning is limited to registered file actions, registered Spotify media actions, and registered Spotify visual extraction actions only. Spotify local search is one fixed Accessibility-style UI fallback; Spotify Liked Songs export is a fixed screenshot/OCR fallback. Verification must pass before success is reported.
