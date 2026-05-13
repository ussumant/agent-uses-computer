# Interview Guide

Use this as the prep sheet for explaining how Agent Uses Computer was built, why the architecture is intentionally constrained, and how to answer follow-up questions without sounding hand-wavy.

For diagrams and whiteboard-friendly explanations, use `docs/INTERVIEW_VISUALS.md`.

## 30-Second Pitch

Agent Uses Computer is a Mac-native command surface for turning natural-language requests into verified local actions. The key design choice is that it does not give an LLM unrestricted computer control. Instead, it routes prompts into allowlisted recipes, prepares an Intent + Plan, runs only high-confidence tasks, writes artifacts to managed output folders, and verifies the real result before saying the task is done.

The product has two UI surfaces: a full menu-bar panel for setup, proof, history, and debugging, and a floating command bar for quick execution. Both use the same `AgentPanelModel` and the same `AgentCore` runner, so the compact surface is not a separate shortcut path.

## One-Minute Architecture Walkthrough

```text
SwiftUI menu-bar panel or floating command bar
  -> AgentPanelModel
  -> AgentRunner.prepare(prompt)
  -> deterministic Recipe registry or constrained PlanningPipeline
  -> PathPolicy + ActionRegistry + CapabilityRegistry validation
  -> PreparedTask with IntentAnalysis + ExecutionPlan
  -> AgentRunner.run(task)
  -> native action or registered capability action
  -> verifier / preview
  -> TaskEvent stream
  -> Truth Strip + Truth Card + Run History
```

The important split is:

- `app/AgentUsesComputer/`: SwiftUI and AppKit shell, menu-bar app, floating bar, hotkey, setup, settings, run history.
- `cli/Sources/AgentCore/`: the actual task engine: prompt understanding, recipes, planning, path policy, native execution, verification, Doctor, and tests.

If someone asks "where is the brain?", say: `AgentRunner` is the coordinator, but the "truth" lives in recipes, path policy, and verifiers. The UI only reflects events from the core.

## What It Can Do Today

Core assignment tasks:

- Zip the largest files in a folder.
- Convert `.docx` files to `.pdf`.
- Open Hacker News, fetch top stories, and save Markdown.

Extra capability packs:

- Safe generic open/search actions.
- Dynamic file workflows composed from registered actions.
- Spotify playback with exact URI or fixed local search fallback.
- Spotify Liked Songs visual extraction: open Spotify, capture the window, OCR visible rows, preview CSV, then save only after verification.

## Design Principles

### 1. Verify before claiming success

The product promise is: "the agent says done only when truth on disk says it is."

Examples:

- Zip recipe verifies archive entries with `unzip -Z1` and checks archive integrity.
- DOCX recipe verifies each PDF exists, is non-empty, starts with `%PDF`, and has PDF structure markers.
- Hacker News recipe verifies the Markdown contains the expected number of valid links.
- Spotify CSV save verifies schema, row count, non-empty titles, and screenshot proof.

### 2. Keep autonomy narrow

This is not open-ended GUI computer use. `AgentRunner.prepare` rejects prompts that look like arbitrary shell execution, delete/move operations, messaging, or generic click/type/control requests. Dynamic plans must use registered actions and pass local validation before becoming executable.

### 3. Separate planning from execution

`prepare` turns a prompt into a `PreparedTask` with:

- resolved inputs
- expected outputs
- safety warnings
- stage labels
- `IntentAnalysis`
- `ExecutionPlan`

`run` executes only a prepared task. This makes the UI able to show proof before action and lets ambiguous prompts stop at clarification.

### 4. Managed filesystem boundaries

Inputs are limited by the readable-folder whitelist. Writes are limited to:

- `~/AgentUsesComputer/Outputs/`
- `~/AgentUsesComputer/workspace/`

`PathPolicy` enforces this and rejects system roots like `/System`, `/Library`, `/Applications`, `/bin`, `/sbin`, and `/usr`.

### 5. One core, two surfaces

The full panel and floating bar both share `AgentPanelModel`. The floating bar uses `BarStateMachine` to derive compact UI states from model state: idle, understanding, planned, needs review, running, preview ready, done, and refused.

## Main Files To Know

- `cli/Sources/AgentCore/AgentRunner.swift`: orchestration, unsafe prompt rejection, prepare/run split, event stream.
- `cli/Sources/AgentCore/Recipe.swift`: recipe protocol: `prepare` plus async `run`.
- `cli/Sources/AgentCore/Recipes/`: deterministic recipes.
- `cli/Sources/AgentCore/Planning/PlanningPipeline.swift`: constrained dynamic plans, clarifications, media and visual extraction routing.
- `cli/Sources/AgentCore/Planning/ActionRegistry.swift`: allowlist for dynamic file actions.
- `cli/Sources/AgentCore/Planning/CapabilityRegistry.swift`: capability-domain validation.
- `cli/Sources/AgentCore/PathPolicy.swift`: readable input and managed output guardrails.
- `cli/Sources/AgentCore/Doctor.swift`: preflight readiness checks.
- `app/AgentUsesComputer/Models/AgentPanelModel.swift`: SwiftUI-facing state machine and async task lifecycle.
- `app/AgentUsesComputer/State/BarStateMachine.swift`: floating bar state adapter.
- `cli/Tests/AgentCoreTests/AgentCoreTests.swift`: broad unit coverage for recipes, policy, planner validation, Doctor, and advanced capabilities.

## Deep Technical Map

### Core protocols and data objects

The core abstraction is `Recipe`:

```swift
public protocol Recipe {
    var name: String { get }
    var descriptor: RecipeDescriptor { get }

    func prepare(prompt: String, context: AgentContext) throws -> PreparedTask?

    func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL]
}
```

The shape is deliberate:

- `prepare` is a dry-run contract. It may inspect files, resolve folders, choose output paths, and produce metadata, but it should not perform the final side effect.
- `run` consumes only the prepared metadata and emits structured progress.
- Returning `nil` from `prepare` means "this recipe does not match"; throwing means "this looked like my recipe but is invalid."

`PreparedTask` is the immutable handoff between planning and execution. It includes `recipeName`, `prompt`, `inputSummary`, `outputPaths`, `dryRunSummary`, `safetyWarnings`, `stageLabels`, string metadata, optional `IntentAnalysis`, optional `ExecutionPlan`, and optional `ClarificationRequest`.

`TaskEvent` is the runtime event bus. Event kinds are `started`, `stageChanged`, `log`, `progress`, `verificationPassed`, `verificationFailed`, `cancelled`, and `completed`. The UI does not need to know recipe internals; it renders this stream.

`IntentAnalysis.canExecute` is the gating rule. It requires:

- high confidence
- no missing slots
- risk not high or blocked
- recommended action equals `run`

This is why medium-confidence plans can be visible but still not executable.

### Dependency injection boundary

`AgentContext` carries all side-effecting dependencies:

- filesystem roots: `workspaceRoot`, `outputRoot`, `allowedReadRoots`
- safety: `PathPolicy`
- native services: `DocConverter`, `HackerNewsClient`, `URLPresenter`
- Spotify services
- window capture, OCR, and screenshot understanding
- macOS permission checks
- CSV writer
- date provider

This makes `AgentCore` testable. Tests inject fake converters, fake HN clients, fake presenters, fake Spotify clients, fake OCR, and deterministic dates. The live app builds `AgentContext.live()`, which picks managed directories under `~/AgentUsesComputer`, chooses LibreOffice or mock DOCX conversion, loads safety settings, and selects the local understanding connector.

### Planner precedence

`AgentRunner.prepare` uses this order:

1. Trim and reject empty prompt.
2. Reject unsafe/open-ended prompts by regex before touching recipes.
3. Ensure managed directories exist.
4. Ask `PlanningPipeline.preflightClarificationIfNeeded` whether the prompt is too broad.
5. Try deterministic recipes in registry order:
   - `LargestFilesZip`
   - `DocxToPdf`
   - `HackerNewsToMarkdown`
   - `DynamicFileWorkflow`
   - `MediaPlayback`
   - `VisualExtraction`
   - `GenericMacAction`
6. If a deterministic recipe matches, attach a canned high-confidence plan.
7. If no recipe matches, ask `PlanningPipeline.prepare`.
8. If still no match, return nearest recipe guidance or unsupported.

The interview-safe wording: deterministic recipes win before LLM planning. The LLM path is fallback and constrained, not the default execution engine.

### Dynamic planning validation

The dynamic file planner is bounded by `ActionRegistry`. Supported file actions include:

- `listFiles`
- `filterFiles`
- `sortFiles`
- `selectFiles`
- `zipFiles`
- `convertDocxToPdf`
- `writeMarkdownSummary`
- `writeJSONSummary`
- `revealPath`

Validation checks:

- plan has at least one step
- every `actionID` exists
- required arguments are present
- `folderPath` is a readable folder
- `path` is readable, except `revealPath`, which must point to managed output
- `outputPath` and `outputDirectory` stay under managed roots

`CapabilityRegistry` adds another layer for namespaced capability domains like media and visual extraction. So even if an LLM invents a plausible-looking action, it cannot pass local validation unless the app has registered that action.

### Concurrency and cancellation

The SwiftUI-facing model is `@MainActor AgentPanelModel`. It owns separate `Task<Void, Never>` handles for prepare, run, save, and permission watches. The important pattern is:

- before starting a new operation, call `cancelActiveOperation()`
- create a new operation UUID
- after awaits, check `isCurrentOperation(operationID)` and `Task.isCancelled`
- only then write back to `@Published` UI state

This avoids stale async results overwriting newer UI state. `AgentRunner.run` returns an `AsyncStream<TaskEvent>` and sets `continuation.onTermination` to cancel the worker task. If the user cancels or the stream consumer stops, the producer is cancelled too.

### UI state architecture

The full panel directly observes `AgentPanelModel`.

The floating bar uses `BarStateMachine` so the compact UI does not inspect a pile of optional properties. It derives an enum:

- `minimised`
- `idle`
- `understanding`
- `planned`
- `needsReview`
- `running`
- `previewReady`
- `done`
- `refused`

This reduces view complexity and makes transitions explicit. It also keeps the floating bar honest: it cannot invent a success state because it only reacts to model state and final `TaskRunSummary`.

### Verification mechanics by recipe

`LargestFilesZip`:

- `prepare` recursively enumerates regular files, skips package descendants, skips symlinks, sorts by size descending, and stores expected relative entries in metadata.
- `run` invokes `/usr/bin/zip` from the source folder using relative paths.
- verifier uses `/usr/bin/unzip -Z1` to compare exact entry set, then `/usr/bin/unzip -tqq` for archive integrity, then reads compression stats with `/usr/bin/unzip -lv`.

`DocxToPdf`:

- `prepare` accepts either a folder or an exact `.docx` file.
- folder mode intentionally only reads direct children, skipping hidden files and Word lock files prefixed with `~$`.
- converter is an injected `DocConverter`.
- verifier checks existence, non-empty file size, `%PDF` header, `startxref`, and `%%EOF`.

`HackerNewsToMarkdown`:

- `prepare` chooses count and output path.
- `run` opens `https://news.ycombinator.com` through `URLPresenter` for visible demo feedback.
- data comes from `HackerNewsClient`, usually the Firebase API, to avoid brittle scraping.
- verifier counts Markdown list links and validates their URLs.

`VisualExtraction`:

- Run opens Spotify Liked Songs, captures only the Spotify window, OCRs it with Apple Vision, and prepares a preview.
- Run does not write the CSV.
- Save CSV is a second commit step through `saveExtractionPreview`.
- blocked previews cannot be saved.

### Test strategy

The main test file has broad coverage rather than just happy-path checks. It covers:

- path policy and readable roots
- recipe routing and prompt variants
- verifier-backed archive/PDF/Markdown creation
- unsupported prompt refusal
- generic no-write actions
- task summaries and stage state derivation
- cancellation of the event producer
- Doctor core and advanced checks
- dynamic planner rejection of unknown actions and unsafe paths
- fake LLM planning
- Spotify playback verification
- visual extraction preview/save behavior
- local Codex/Claude understanding connector arguments

If asked about confidence, say the tests are strongest around `AgentCore` because that is where the safety and execution semantics live. The UI is thinner and mostly reflects model state.

## How A Prompt Runs

Example prompt:

```text
find the 3 largest files in ~/Downloads and zip them
```

Flow:

1. UI sets `model.prompt` and calls `submitPrompt()`.
2. `AgentPanelModel` calls `runner.prepare(prompt:)`.
3. `AgentRunner` rejects obviously unsafe/open-ended prompts first.
4. `PathPolicy` resolves and validates the folder.
5. `LargestFilesZipRecipe.prepare` scans the folder, selects candidates, creates output path metadata, and returns a `PreparedTask`.
6. `PlanningPipeline.cannedPlan` attaches high-confidence intent and plan proof.
7. If executable, `AgentPanelModel` automatically calls `run(task:)`.
8. `LargestFilesZipRecipe.run` creates the zip and emits stage events.
9. The verifier checks exact archive entries and integrity.
10. `TaskRunSummary` records prompt, recipe, inputs, artifacts, verifier result, and timestamps.

## Likely Questions And Strong Answers

### "Why not just let Codex or Claude control the computer?"

Because the assignment needs reliable Mac actions, not an impressive but brittle agent loop. General computer-use agents can click the wrong thing or claim success based on their own narration. This app narrows the action space to recipes and registered capabilities, then verifies real artifacts. It trades breadth for trust.

### "Where does AI actually come in?"

The core assignment path is deterministic. Natural language is parsed into known recipes. There is an optional structured OpenAI planning path for dynamic file workflows, but it is constrained: the model can only propose registered actions, and the app locally validates action IDs, required arguments, input paths, and output paths before execution. For visual extraction, local Codex or Claude can classify screenshot evidence into structured JSON, but they do not execute native actions.

### "How do you prevent dangerous actions?"

There are several layers:

- Early prompt rejection for shell commands, delete/move/copy/rename, messaging, and open-ended click/type/control.
- Input whitelist through `PathPolicy`.
- Output-only writes under managed folders.
- Registered action validation for dynamic plans.
- Capability-domain validation for media and visual extraction plans.
- Verifier-backed completion before success is shown.
- Doctor preflight so missing dependencies show up before the demo.

### "What happens with an ambiguous prompt?"

The prepare phase can return a clarification task instead of executing. For broad prompts like "zip files on Desktop", `PromptUnderstanding` can ask for the specific folder or scope. The UI shows a review/clarification state and keeps execution disabled until the missing slot is resolved.

### "How does the UI stay responsive?"

`AgentPanelModel` uses Swift concurrency tasks for prepare, run, save, and Doctor. `AgentRunner.run` returns an `AsyncStream<TaskEvent>`, so the UI can append progress events as they arrive. The model also tracks operation IDs so stale async results do not update the UI after cancellation or a newer run.

### "How is the floating bar connected?"

The floating bar is not a second implementation. It binds to the same `AgentPanelModel` as the full panel. `BarStateMachine` converts model properties into compact states for the bar, including understanding, running stage, preview ready, done, and refused.

### "How did you handle DOCX conversion?"

Real conversion uses LibreOffice through the `DocConverter` abstraction. If LibreOffice is missing or demo mode is requested, the app uses a clearly labeled mock converter allowed for the assignment demo. The UI and safety warnings disclose this, and the verifier still checks that generated files are valid demo PDFs.

### "Why does Hacker News open in the browser but also use the API?"

Opening the browser gives visible demo feedback for the "open Hacker News" part of the prompt. Fetching story metadata through the Firebase API is more reliable than scraping a web page. It is a deliberate split: visible native action plus deterministic data source.

### "How would you add a new task?"

For a deterministic task:

1. Add a new `Recipe`.
2. Implement `prepare` to detect intent, resolve inputs, create output paths, and produce a `PreparedTask`.
3. Implement `run` to emit stage events and perform the native action.
4. Add a verifier that checks real artifacts or app state.
5. Register the recipe in `AgentRunner`.
6. Add tests for happy path, missing inputs, unsafe paths, and verifier failure.

For a dynamic task, add registered actions and capability validation first, then allow the planner to compose only those actions.

### "What was the hardest part?"

The hard part was not launching a command; it was making the product trustworthy. Natural language can be vague, macOS permissions are stateful, external dependencies like LibreOffice can be missing, and agents can overclaim. The architecture handles that by making preparation explicit, surfacing Doctor checks, constraining execution, and treating verification as a first-class product event.

### "What would you improve next?"

Good next steps:

- Use a bounded top-N heap for very large largest-file scans instead of sorting all files.
- Add more granular cancellation/progress inside long scans and conversion loops.
- Make LibreOffice diagnostics more visible in the Intent + Plan card.
- Expand the recipe library without relaxing the safety model.
- Add aggregate success-rate metrics from run history.
- Package advanced capability packs behind clearer onboarding.

## Deep Technical Drill Questions

### "Why is recipe matching before LLM planning?"

Deterministic recipes are more auditable and easier to verify. For the core assignment tasks, the app does not need an LLM to decide how to zip files or convert documents. The LLM path is reserved for cases where composition is useful, and even there it returns structured plans that must pass `ActionRegistry`, `CapabilityRegistry`, and `PathPolicy`.

### "Is `prepare` allowed to touch the filesystem?"

Yes, but only for validation and dry-run selection. For example, largest-files needs to scan files during prepare so the user can see which files will be zipped before execution. The boundary is that final side effects like writing archives, PDFs, Markdown files, or CSV files happen in `run` or explicit save.

### "Why store recipe metadata as `[String: String]` instead of strongly typed associated data?"

It keeps `PreparedTask` serializable-ish, UI-friendly, and recipe-agnostic. The tradeoff is that each recipe must validate its own required metadata at run time. A production hardening step would be typed task payloads per recipe, but for this project the string metadata kept the common UI and history layer simple.

### "What if a file changes between prepare and run?"

The current architecture treats prepare as a dry-run snapshot, then verifies after execution. If a selected file disappears before zip creation, the native command fails and the run reports failure. For more robust production behavior, I would add version/mtime checks or revalidate metadata immediately before side effects.

### "Why use shell tools like zip/unzip?"

For the assignment task, `/usr/bin/zip` and `/usr/bin/unzip` are stable native macOS tools and give a simple external verifier. The app is not running model-generated shell commands; it invokes fixed binaries with controlled arguments derived from validated paths and dry-run metadata.

### "How do you avoid path traversal inside zips?"

The recipe runs `zip` with relative paths from the validated source folder. The expected entry list is produced by relativizing scanned file URLs against that folder, and verification compares the archive entries to that expected set. Writes still go only to managed output.

### "What are the weak spots?"

Largest-files currently sorts all candidates, so very large folders should use a bounded heap. DOCX conversion depends on LibreOffice for real output. Visual extraction is limited to visible Spotify rows because OCR sees only the current window. The current path policy is intentionally simple; a production version should think harder about symlink resolution, security-scoped bookmarks, and TOCTOU behavior.

### "How do you test without doing real Mac side effects?"

`AgentContext` injects the side-effecting dependencies. Tests use fake clients for HN, URL opening, Spotify, OCR, and conversion where appropriate. The core recipes can run in temporary folders with deterministic output roots, so verifier behavior is tested against real files without touching user data.

### "How does failure propagate?"

Recipes throw `AgentError` values. `AgentRunner.run` catches errors, emits a `verificationFailed` event with a displayable message, then emits a final `completed` event with stage `failed` so the stream always finishes cleanly. The model turns verification failures into `errorMessage` and still builds summaries for non-preview runs.

### "Why have Doctor instead of just failing during run?"

Doctor makes setup and dependency problems visible before the user records or demos. It checks managed outputs, readable whitelist, zip/unzip, HN network, DOCX converter mode, and optional advanced capability permissions. That moves failure from surprise runtime errors into preflight UX.

### "How would you productionize this?"

I would add typed recipe payloads, stronger filesystem race protection, security-scoped bookmark support for user-selected folders, structured logging/metrics from `TaskEvent`, UI integration tests for the panel/bar state transitions, and a plugin-style registry for new recipes with explicit safety manifests.

## Demo Talk Track

1. Start with Core Setup: "Before the app runs actions, it checks outputs, readable folders, zip/unzip, network, and DOCX conversion mode."
2. Run largest files: "This prepares the plan, picks files in dry run, writes one archive, and verifies exact entries."
3. Run DOCX to PDF: "This uses LibreOffice if present, otherwise explicit demo mode; either way the output is verified."
4. Run Hacker News: "The browser opens for visible Mac action, but data comes from the reliable Firebase API."
5. Show Truth Card: "This is the important product object: prompt, recipe, inputs, artifacts, verifier result."
6. Show floating bar: "Same core, faster command surface. It is not a bypass."
7. Close with safety: "The system is useful because it is narrow, auditable, and honest about completion."

## Short Answers To Keep Ready

- Built in Swift and SwiftUI for macOS, with a separate Swift package-style core under `cli/`.
- Uses deterministic recipes first; optional LLM planning is schema-constrained and locally validated.
- Does not run arbitrary shell commands from user prompts.
- Writes only to managed outputs/workspaces.
- Verifies artifacts before marking success.
- Uses `AsyncStream<TaskEvent>` for progress updates.
- Uses Doctor checks to make demo dependencies explicit.
- Uses a shared model so full panel and floating bar stay behaviorally consistent.

## Interview Framing

The strongest framing is:

> I built a small Mac agent, but the real project was designing the trust boundary. Instead of asking an LLM to freely use my computer, I made natural language compile into a constrained, inspectable, verified action plan. That made the demo reliable and gave the UI something honest to show: not just "the model said done," but "the artifact was checked."
