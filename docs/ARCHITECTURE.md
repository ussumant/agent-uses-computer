# Architecture

![Agent Uses Computer V1 architecture](images/agent-uses-computer-v1-excalidraw.png)

The app has two layers:

- `AgentCore` in `cli/`: deterministic task preparation, native execution, safety policy, and filesystem verification.
- `AgentUsesComputer` in `app/`: SwiftUI menu-bar panel that renders dry runs, progress events, and artifact reveal actions.

`AgentCore` is the truth source. The app never decides whether a task succeeded; it only displays `TaskEvent` values emitted by `AgentRunner`.

```text
SwiftUI MenuBarExtra
  -> AgentPanelModel
  -> AgentRunner
  -> PathPolicy + Doctor
  -> Recipe
  -> native action
  -> verifier
  -> TaskEvent stream
  -> Truth Strip + Truth Card + Run History
```

Supported execution lanes are intentionally narrow:

- `LargestFilesZip`
- `DocxToPdf`
- `HackerNewsToMarkdown`
- `GenericMacAction` for no-write open/search actions

This keeps the safety story concrete for V1 while making natural prompts feel less brittle. Artifact-producing recipes still own real verifiers; the generic lane is explicitly limited to opening folders, paths, URLs, web searches, and known apps.

## Proof Objects

V1 now has explicit proof objects for the demo surface:

- `RecipeDescriptor` improves near-miss prompt guidance without enabling open-ended execution.
- `TaskStageState` turns recipe stage labels and events into the live Truth Strip.
- `TaskRunSummary` powers the final Truth Card and persisted run history.
- `DoctorReport` makes preflight checks visible before the user records the demo.
- `DemoDataSet` creates safe sample input folders under managed outputs.

## Diagram Notes

The diagram is intentionally simpler than the implementation. It highlights the V1 promise:

- `Prompt` enters the menu-bar app.
- `AgentRunner` prepares a deterministic plan.
- `PathPolicy` guards readable inputs and managed outputs.
- `Verified Recipes` execute native Mac actions.
- `Verifier` checks real artifacts before the app reports completion.
- The UI gets progress and final summary events back from the core.
