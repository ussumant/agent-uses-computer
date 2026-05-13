# Interview Visuals

Use these diagrams when you need to explain the system out loud. The simplest mental model is:

> UI captures intent. AgentCore prepares a safe task. Recipes execute narrow actions. Verifiers decide truth.

For a focused Spotify-only flow, use `docs/SPOTIFY_TASKFLOW_VISUAL.md`.

## 1. Whole System Map

```mermaid
flowchart TB
    User["User prompt"]

    subgraph UI["Mac App UI"]
        FullPanel["Full menu-bar panel\nsetup, logs, proof, history"]
        FloatingBar["Floating command bar\nquick prompt, compact progress"]
        PanelModel["AgentPanelModel\nshared app state"]
        BarState["BarStateMachine\ncompact state adapter"]
    end

    subgraph Core["AgentCore"]
        Runner["AgentRunner\nprepare + run coordinator"]
        Recipes["Recipe registry\ndeterministic task handlers"]
        Planner["PlanningPipeline\nclarify or constrained dynamic plan"]
        Policy["PathPolicy\nread whitelist + managed writes"]
        Actions["ActionRegistry + CapabilityRegistry\nallowed action validation"]
        Context["AgentContext\ninjected services + roots"]
        Events["TaskEvent stream\nprogress + proof"]
        Summary["TaskRunSummary\nfinal verifier record"]
    end

    subgraph Services["Native / External Services"]
        Files["FileManager\nzip/unzip\nLibreOffice or mock"]
        HN["Hacker News API\nURLPresenter"]
        Vision["Window capture\nApple Vision OCR\noptional local CLI understanding"]
        Spotify["Spotify app services"]
    end

    User --> FullPanel
    User --> FloatingBar
    FloatingBar --> BarState --> PanelModel
    FullPanel --> PanelModel
    PanelModel --> Runner
    Runner --> Recipes
    Runner --> Planner
    Planner --> Actions
    Recipes --> Policy
    Planner --> Policy
    Policy --> Context
    Recipes --> Context
    Context --> Files
    Context --> HN
    Context --> Vision
    Context --> Spotify
    Recipes --> Events --> PanelModel
    Events --> Summary --> FullPanel
    Events --> BarState
```

Talk track:

- "The app has two UI surfaces, but one model."
- "`AgentRunner` is the coordinator."
- "Recipes and validators own the trust boundary."
- "The UI displays events; it does not decide success."

## 2. Prompt Lifecycle

```mermaid
sequenceDiagram
    participant U as User
    participant M as AgentPanelModel
    participant R as AgentRunner
    participant PP as PlanningPipeline
    participant RX as Recipe
    participant P as PathPolicy
    participant V as Verifier
    participant H as RunHistory

    U->>M: submitPrompt()
    M->>R: prepare(prompt)
    R->>R: reject empty / unsafe prompt
    R->>PP: preflightClarificationIfNeeded(prompt)
    alt missing slot or medium confidence
        PP-->>R: clarification PreparedTask
        R-->>M: non-executable task
        M-->>U: show review / clarification
    else clear enough
        R->>RX: prepare(prompt, context)
        RX->>P: validate readable inputs + output root
        P-->>RX: safe paths
        RX-->>R: PreparedTask
        R->>PP: attach canned IntentAnalysis + ExecutionPlan
        R-->>M: executable PreparedTask
        M->>R: run(task)
        R->>RX: run(task, emit)
        RX-->>M: TaskEvent stageChanged / progress
        RX->>V: verify real artifact or app state
        V-->>RX: pass or throw
        RX-->>M: verificationPassed + completed
        M->>H: append TaskRunSummary
        M-->>U: Truth Card + artifacts
    end
```

Talk track:

- "`prepare` is the dry-run contract."
- "`run` consumes a prepared task."
- "Ambiguity returns a non-executable task, not a risky guess."
- "Completion comes after verifier pass."

## 3. Safety Gate Stack

```mermaid
flowchart LR
    Prompt["Prompt"] --> Gate1{"Unsafe pattern?\nshell/delete/message/click/type"}
    Gate1 -- yes --> Refuse["Refuse before planning"]
    Gate1 -- no --> Gate2{"Known recipe\nor constrained plan?"}
    Gate2 -- no --> Guidance["Unsupported + nearest guidance"]
    Gate2 -- yes --> Gate3{"Inputs readable\nand whitelisted?"}
    Gate3 -- no --> Clarify["Clarify or block"]
    Gate3 -- yes --> Gate4{"Outputs under\nmanaged roots?"}
    Gate4 -- no --> Block["Block path"]
    Gate4 -- yes --> Gate5{"Action IDs\nregistered?"}
    Gate5 -- no --> Block
    Gate5 -- yes --> Gate6{"High confidence\nno missing slots?"}
    Gate6 -- no --> Clarify
    Gate6 -- yes --> Execute["Execute narrow native action"]
    Execute --> Gate7{"Verifier passed?"}
    Gate7 -- no --> Fail["Show failure"]
    Gate7 -- yes --> Done["Truth Card + run history"]
```

Talk track:

- "The trust model is layered."
- "The model never gets to invent an action that bypasses local validation."
- "Even after execution, verification is the last gate."

## 4. Recipe Mental Model

```mermaid
flowchart TB
    subgraph Contract["Recipe Contract"]
        Prepare["prepare(prompt, context)\nmatch intent\nresolve paths\npick outputs\ncreate metadata"]
        Prepared["PreparedTask\nimmutable handoff"]
        Run["run(task, context, emit)\nperform narrow side effect"]
        Verify["verifier\ninspect real output"]
    end

    Prepare --> Prepared --> Run --> Verify

    subgraph Examples["Examples"]
        Zip["LargestFilesZip\nscan files -> zip -> unzip verify"]
        Docx["DocxToPdf\nfind docs -> convert -> PDF structure verify"]
        HNews["HackerNewsToMarkdown\nopen HN -> API fetch -> Markdown link verify"]
        Visual["VisualExtraction\ncapture -> OCR -> preview -> explicit CSV save"]
    end

    Verify --> Zip
    Verify --> Docx
    Verify --> HNews
    Verify --> Visual
```

Talk track:

- "A recipe is a tiny compiler from prompt to verified native action."
- "The prepared task is the boundary between plan and side effect."
- "Each recipe owns its verifier because each artifact has different truth conditions."

## 5. UI State Mental Model

```mermaid
stateDiagram-v2
    [*] --> Minimised
    Minimised --> Idle: hotkey/show
    Idle --> Understanding: submit prompt
    Understanding --> Planned: high-confidence executable task
    Understanding --> NeedsReview: missing slot / medium confidence
    Understanding --> Refused: unsafe or unsupported
    Planned --> Running: auto-run or Run
    NeedsReview --> Understanding: apply clarification
    Running --> PreviewReady: visual extraction preview
    Running --> Done: verifier passed
    Running --> Refused: verifier failed / execution error
    PreviewReady --> Done: Save CSV verified
    Done --> Minimised: auto-dismiss
    Refused --> Idle: edit prompt
```

Talk track:

- "The floating bar is just a projection of shared model state."
- "It cannot skip review because the executable flag lives on the prepared task."
- "Preview-ready is separate from done for visual extraction because CSV write is a second commit."

## 6. The One Diagram To Draw On A Whiteboard

```text
Prompt
  |
  v
Prepare
  |-- reject unsafe
  |-- clarify missing slots
  |-- resolve paths
  |-- build Intent + Plan
  v
PreparedTask
  |
  v
Run narrow action
  |
  v
Verify real artifact
  |
  v
Truth Card
```

Say this:

> The whole system is a compiler and verifier. Natural language compiles into a constrained task. The runtime performs one narrow action. The verifier, not the model, decides whether it worked.

## 7. Spotify Track Playback

```mermaid
flowchart TB
    Prompt["play Shoot to Thrill on Spotify"]
    Parse["PlanningPipeline.mediaPlaybackTask\nparse Spotify app + track query"]
    Installed{"Spotify installed\nand scriptable?"}
    DirectURI{"Prompt contains\nspotify:track:* URI?"}
    Creds{"Spotify API credentials\nconfigured?"}
    API["SpotifyCatalogResolver\nclient credentials token\n/v1/search?type=track&limit=1"]
    APIOK{"API resolved\ntrack URI?"}
    A11y{"Accessibility trusted?"}
    Clarify["Return clarification task\nRun disabled"]
    ExactPlan["PreparedTask exact URI plan\nresolve -> open -> play URI -> verify"]
    LocalPlan["PreparedTask local search plan\nopen -> search/play top result -> verify"]
    Open["LiveSpotifyAppClient.open\n/usr/bin/open -a Spotify"]
    PlayURI["AppleScript to Spotify\nplay track spotify:track:..."]
    LocalSearch["AppleScript + System Events\nactivate Spotify\nCmd+L\nCmd+A\ntype query\nDown arrow\nReturn"]
    Verify["currentPlayback AppleScript\nplayer state + current track + artist + uri"]
    Done["verificationPassed\nSpotify is playing expected track"]

    Prompt --> Parse --> Installed
    Installed -- no --> Clarify
    Installed -- yes --> DirectURI
    DirectURI -- yes --> ExactPlan
    DirectURI -- no --> Creds
    Creds -- yes --> API --> APIOK
    APIOK -- yes --> ExactPlan
    APIOK -- no --> A11y
    Creds -- no --> A11y
    A11y -- no --> Clarify
    A11y -- yes --> LocalPlan
    ExactPlan --> Open --> PlayURI --> Verify --> Done
    LocalPlan --> Open --> LocalSearch --> Verify --> Done
```

Talk track:

- "There are two playback lanes: exact URI and local UI search."
- "If the app has Spotify API credentials, it resolves the query to a `spotify:track:*` URI and uses Spotify AppleScript playback."
- "If credentials are missing or API resolution fails, it falls back to a fixed local Spotify search flow."
- "The fallback is the typing/search path: activate Spotify, focus search with Cmd+L, select existing text with Cmd+A, type the cleaned query, move to the first result, press Return."
- "That fallback is blocked unless Accessibility is trusted, because System Events keystrokes need macOS permission."
- "Either lane ends with `currentPlayback()` verification. The app checks Spotify reports `playing`, then matches URI or track/artist."

Whiteboard shorthand:

```text
play X on Spotify
  |
  |-- has spotify:track URI? -> play URI via Spotify AppleScript
  |
  |-- else has API creds? -> /v1/search -> play resolved URI
  |
  |-- else Accessibility granted? -> type into Spotify search -> play top result
  |
  v
currentPlayback verifier
```
