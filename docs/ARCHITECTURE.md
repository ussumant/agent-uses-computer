# Architecture

![Agent Uses Computer V1 architecture](images/agent-uses-computer-v1-excalidraw.png)

The app has two layers:

- `AgentCore` in `cli/`: deterministic recipes, hybrid planning, capability actions, native execution, safety policy, and verification.
- `AgentUsesComputer` in `app/`: SwiftUI menu-bar panel plus an optional floating command bar. Both share one `AgentPanelModel`; the full panel renders setup, permissions, logs, previews, history, and proof, while the floating bar handles quick command entry and compact progress.

`AgentCore` is the truth source. The app never decides whether a task succeeded; it only displays `TaskEvent` values emitted by `AgentRunner`.

```text
SwiftUI MenuBarExtra + floating command bar
  -> AgentPanelModel
  -> AgentRunner
  -> Recipe registry or PlanningPipeline
  -> IntentAnalysis + ExecutionPlan
  -> PathPolicy + ActionRegistry + CapabilityRegistry
  -> native action / registered capability action
  -> optional UnderstandingConnector for screenshot interpretation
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
- `VisualExtraction` for Spotify desktop-window capture, Apple Vision OCR, optional local Codex/Claude screenshot understanding, preview-first CSV export, and CSV verification after explicit save

This keeps the safety story concrete while making natural prompts feel less brittle. Artifact-producing recipes still own real verifiers; the generic lane is explicitly limited to opening folders, paths, URLs, web searches, and known apps. Dynamic file workflows can only use registered actions such as `listFiles`, `filterFiles`, `sortFiles`, `selectFiles`, `zipFiles`, `convertDocxToPdf`, `writeMarkdownSummary`, and `writeJSONSummary`. Spotify playback can only use namespaced media actions such as `media.spotify.resolveTrack`, `media.spotify.openApp`, `media.spotify.playTrackURI`, `media.spotify.searchAndPlayTopResult`, and `media.spotify.verifyPlayback`. Visual extraction can only use registered actions such as `spotify.library.openLikedSongs`, `mac.window.capture`, `mac.vision.ocrText`, `spotify.library.extractVisibleTracks`, `file.prepareCSVPreview`, `file.writeCSV`, and `file.verifyCSV`.

## Proof Objects

V1 now has explicit proof objects for the demo surface:

- `RecipeDescriptor` improves near-miss prompt guidance without enabling open-ended execution.
- `IntentAnalysis` records understood intent, confidence, missing slots, risk, reasons, and whether the UI may enable **Run**.
- `ExecutionPlan` records the allowlisted action steps shown in the Intent + Plan card.
- `ActionRegistry` validates every dynamic step before execution.
- `CapabilityRegistry` records namespaced action domains, starting with file workflows and Spotify media playback.
- `UnderstandingConnector` gives visual extraction a reusable understanding layer. Codex is preferred, Claude is fallback, and both are constrained to structured JSON interpretation rather than execution.
- `ExtractionPreview` carries visible OCR rows, semantic confidence, rejected OCR, retry guidance, screenshot proof, and the proposed CSV path between the core and the SwiftUI preview card.
- `PermissionFlowItem` records Familiar-style onboarding state for each macOS permission: checking, ready, requesting, waiting, nudging, granted, failed, or skipped.
- `ScreenCapturePermissionProbe` prevents false-positive Screen Recording status by requiring a real probe screenshot before Doctor marks capture ready.
- `TaskStageState` turns recipe stage labels and events into the live Truth Strip.
- `TaskRunSummary` powers the final Truth Card and persisted run history.
- `DoctorReport` makes preflight checks visible before the user records the demo.
- `DemoDataSet` creates safe sample input folders under managed outputs.
- `BarStateMachine` adapts the shared panel model into compact floating-bar states: idle, understanding, needs review, running, preview ready, done, and refused.

## Diagram Notes

The diagram is intentionally simpler than the implementation. It highlights the V1 promise:

- `Prompt` enters either the full menu-bar panel or the floating bar.
- `AgentRunner` prepares a deterministic plan.
- If a deterministic recipe does not match, `PlanningPipeline` can prepare a dynamic file plan, Spotify media plan, Spotify visual extraction plan, or clarification task.
- `PathPolicy` guards readable inputs and managed outputs.
- `Verified Recipes` or registered capability actions execute native Mac actions.
- Visual extraction has two commits: **Run** creates a preview only; **Save CSV** writes and verifies the CSV. Blocked previews can be retried and cannot be saved.
- `Verifier` checks real artifacts or app state before the app reports completion.
- The UI gets progress and final summary events back from the core.
