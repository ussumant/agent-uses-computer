# Architecture

![Agent Uses Computer V1 architecture](images/agent-uses-computer-v1-excalidraw.png)

The app has two layers:

- `AgentCore` in `cli/`: deterministic recipes, hybrid planning, capability actions, native execution, safety policy, and verification.
- `AgentUsesComputer` in `app/`: SwiftUI menu-bar panel that renders dry runs, progress events, and artifact reveal actions.

`AgentCore` is the truth source. The app never decides whether a task succeeded; it only displays `TaskEvent` values emitted by `AgentRunner`.

```text
SwiftUI MenuBarExtra
  -> AgentPanelModel
  -> AgentRunner
  -> Recipe registry or PlanningPipeline
  -> IntentAnalysis + ExecutionPlan
  -> PathPolicy + ActionRegistry + CapabilityRegistry
  -> native action / registered capability action
  -> verifier
  -> TaskEvent stream
  -> Truth Strip + Truth Card + Run History
```

Supported execution lanes are intentionally narrow:

- `LargestFilesZip`
- `DocxToPdf`
- `HackerNewsToMarkdown`
- `GenericMacAction` for no-write open/search actions
- `DynamicFileWorkflow` for confidence-gated file plans composed from registered actions
- `MediaPlayback` for Spotify playback composed from registered media actions
- `VisualExtraction` for Spotify desktop-window capture, Apple Vision OCR, preview-first CSV export, and CSV verification after explicit save

This keeps the safety story concrete while making natural prompts feel less brittle. Artifact-producing recipes still own real verifiers; the generic lane is explicitly limited to opening folders, paths, URLs, web searches, and known apps. Dynamic file workflows can only use registered actions such as `listFiles`, `filterFiles`, `sortFiles`, `selectFiles`, `zipFiles`, `convertDocxToPdf`, `writeMarkdownSummary`, and `writeJSONSummary`. Spotify playback can only use namespaced media actions such as `media.spotify.resolveTrack`, `media.spotify.openApp`, `media.spotify.playTrackURI`, `media.spotify.searchAndPlayTopResult`, and `media.spotify.verifyPlayback`. Visual extraction can only use registered actions such as `spotify.library.openLikedSongs`, `mac.window.capture`, `mac.vision.ocrText`, `spotify.library.extractVisibleTracks`, `file.prepareCSVPreview`, `file.writeCSV`, and `file.verifyCSV`.

## Proof Objects

V1 now has explicit proof objects for the demo surface:

- `RecipeDescriptor` improves near-miss prompt guidance without enabling open-ended execution.
- `IntentAnalysis` records understood intent, confidence, missing slots, risk, reasons, and whether the UI may enable **Run**.
- `ExecutionPlan` records the allowlisted action steps shown in the Intent + Plan card.
- `ActionRegistry` validates every dynamic step before execution.
- `CapabilityRegistry` records namespaced action domains, starting with file workflows and Spotify media playback.
- `ExtractionPreview` carries visible OCR rows, warnings, screenshot proof, and the proposed CSV path between the core and the SwiftUI preview card.
- `TaskStageState` turns recipe stage labels and events into the live Truth Strip.
- `TaskRunSummary` powers the final Truth Card and persisted run history.
- `DoctorReport` makes preflight checks visible before the user records the demo.
- `DemoDataSet` creates safe sample input folders under managed outputs.

## Diagram Notes

The diagram is intentionally simpler than the implementation. It highlights the V1 promise:

- `Prompt` enters the menu-bar app.
- `AgentRunner` prepares a deterministic plan.
- If a deterministic recipe does not match, `PlanningPipeline` can prepare a dynamic file plan, Spotify media plan, Spotify visual extraction plan, or clarification task.
- `PathPolicy` guards readable inputs and managed outputs.
- `Verified Recipes` or registered capability actions execute native Mac actions.
- Visual extraction has two commits: **Run** creates a preview only; **Save CSV** writes and verifies the CSV.
- `Verifier` checks real artifacts or app state before the app reports completion.
- The UI gets progress and final summary events back from the core.
