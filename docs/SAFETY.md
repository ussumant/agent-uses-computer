# Safety Policy

V1 safety is based on deterministic allowlisted recipes, a visible dry run, explicit user confirmation, and filesystem verification for artifact-producing tasks.

## Principles

- Refuse unsupported or unsafe tasks before execution.
- Prepare a dry run before any writes.
- Require the user to click **Run** before executing.
- Write only under managed output/workspace folders.
- Verify artifacts on disk before reporting success.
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

- detected recipe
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

V1 does not sandbox subprocesses, inspect arbitrary shell commands, control GUI apps through Accessibility, delete or move files, send messages, use private app data, or run open-ended LLM-generated plans.
