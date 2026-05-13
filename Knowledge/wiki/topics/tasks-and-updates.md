# AUC Tasks and Updates

Status: active
Last updated: 2026-05-06

This is the running intake log for Agent Uses Computer / AUC. Use it for quick task dumps, decisions, follow-ups, product notes, and implementation updates that should not disappear into a chat thread.

## Open Tasks

| Date | Task | Context | Status | Owner/Next Step |
|------|------|---------|--------|-----------------|
| 2026-05-06 | Add LLM-backed prompt repair after messy prompt failures | The current flow for messy prompts and suggestions is broken. If a prompt fails or cannot be planned cleanly, AUC should use an LLM to suggest a better prompt the user can run. | open | Design failure recovery path that captures the failed intent, asks LLM for a cleaner prompt, and shows it as a suggestion without auto-running unsafe work. |
| 2026-05-06 | Reveal all generated files, not only one | The reveal-file behavior currently shows only one file when there are three relevant files. It should surface all 3 files. | open | Inspect reveal/open output handling and make multi-file results visible. |
| 2026-05-06 | Center the pill animation origin | The pill/capsule is not centered during its animation. It should animate from the center so expansion and collapse feel anchored and intentional. | done | Debug build passed after anchoring panel resizing around the current horizontal center. |
| 2026-05-06 | Implement improved safe file search | Build a general safe file search/resolution layer for planner tools, inspired by Sol but adapted to AUC's `allowedReadRoots` and verifier/safety model. Saved prompt: [Improved File Search](#improved-file-search). | done | Implemented recursive scan-only v1 with `file.search`, ranked candidates, ambiguity detection, and Go coverage. |
| 2026-05-06 | Show execution steps in the expanded progress indicator | Current expanded progress indicator jumps from 0% to 100% without showing the actions being taken. The expanded state should expose the step-by-step work, not only aggregate completion. | done | Running bar now carries live task events and renders step status/messages while expanded. |
| 2026-05-06 | Fix text wrapping in the prompt/input surface | Screenshot shows long prompt text wrapping awkwardly inside the large floating input panel, with repeated text and long tokens causing poor line breaks. Screenshot: `/Users/sumant/Desktop/Screenshot 2026-05-06 at 9.11.22 PM.png`. | done | Floating input now uses a vertical multiline prompt field with stable action controls. |
| 2026-05-06 | Maintain AUC task/update list | Sumant wants to keep dumping tasks and updates here. | active | Append new dumps below and promote concrete work into this table. |

## Updates

### 2026-05-06

- Created this running AUC task/update log.
- Default handling rule: preserve raw dumps first, then extract concrete open tasks, decisions, blockers, and shipped updates when useful.
- Implemented the hardening batch for planner runtime and floating bar UX:
  - Added recursive scan-only safe file search for v1 instead of SQLite/FSEvents, keeping indexing ephemeral and bounded to allowed roots.
  - Added `file.search` plus shared resolution for local PDF import and latest-file lookup.
  - Fixed latest-file-open planning so `file.open` uses the resolved file from the prior step rather than the folder or a guessed path.
  - Wired running task events into the expanded progress pill so live steps and messages are visible.
  - Reworked the floating prompt input for capped multiline wrapping and stable controls.
  - Adjusted floating panel resize math to preserve horizontal center during morphs.
- Updated planner model policy for speed plus accuracy:
  - Default model remains `gpt-5.5`.
  - Normal planning uses medium reasoning by default.
  - High-risk, email/send, and financial/PDF-query prompts can escalate to high reasoning automatically.
  - `OPENAI_REASONING_EFFORT` sets the normal baseline; `OPENAI_FORCE_REASONING_EFFORT` can pin an exact effort for debugging.

## Raw Intake

### 2026-05-06

> capture: the current flow for a messy prompt and suggestion is messed up and doesn't work -> use an LLM to suggest a better prompt if it fails

> one more: the reveal file shows only one file - we need to show all 3

> capture: make sure the pill animates from the center- right now the pill is not centered

> let's add improved File search - save this prompt

> capture another one: The progress indictor on expand should show the steps - right now it;'s 0 to 100% directly without showing the actions it's taking

> just add this to the tasks list - we should fix text wraping in the for this
>
> Screenshot: `/Users/sumant/Desktop/Screenshot 2026-05-06 at 9.11.22 PM.png`

> maintain a list of tasks and updates for the auc I'll keep dumping it here

## Decisions

- Keep the log inside `Knowledge/wiki/topics` so it sits next to product context and can be linked from the wiki index.

## Saved Prompts

### Improved File Search

Implement good file search for Agent Uses Computer, using Sol's architecture as inspiration but adapting it to AUC's safety model.

Context:
- Repo: `/Users/sumant/dev/personalos/Coding/agent-uses-computer`
- AUC currently has narrow local file handling in `/Users/sumant/dev/personalos/Coding/agent-uses-computer/go-planner/main.go`:
  - `file.importLocal` only supports PDFs.
  - `resolveNamedPDFInAllowedRoots` / `searchAllowedRootsForPDF` only searches direct children of allowed roots and only `.pdf` files.
  - `file.findLatest` only finds the newest top-level regular file in a folder.
- Sol's useful pattern is:
  - persistent SQLite file index
  - user-configured folders
  - recursive indexing
  - hidden-file skipping
  - FSEvents watcher
  - fuzzy scoring
  - native search primitive returning `path` / `name` / `isFolder`
- Do not copy Sol blindly. Build the AUC version around `allowedReadRoots` and verifier/safety constraints.

Goal:

Create a general, safe file search/resolution layer for AUC that planner tools can use to resolve named local files under allowed input folders.

Requirements:

1. Add a file search/index abstraction for AUC.
   - Index only paths under `context.allowedReadRoots` / `commandInput.AllowedReadRoots`.
   - Persist index under AUC-managed storage, not arbitrary user folders.
   - Store at least: `path`, `name`, `stem`, `extension`, `parentPath`, `isDirectory`, `size`, `modifiedAt`, `indexedAt`.
   - Skip hidden files/folders, system-ish folders, package/bundle internals where appropriate, and unreadable paths.
   - Make indexing resilient: unreadable folders should not fail the entire scan.

2. Add a search API usable by the Go planner.
   - It should support queries like:
     - "northstar"
     - "northstar pdf"
     - "latest northstar statement"
     - "open the file called invoice"
     - "find the csv in downloads"
   - It should return ranked candidates, not just one string.
   - Ranking should prefer:
     - exact basename/stem
     - prefix matches
     - token matches across filename/path
     - extension match when requested
     - fuzzy/acronym-ish matches
     - recency as a tie-breaker
   - Detect ambiguity when top candidates are too close.

3. Integrate with existing planner behavior.
   - Replace or generalize `searchAllowedRootsForPDF`.
   - Keep existing PDF query/import tests passing.
   - `file.importLocal` may remain PDF-only for execution if that is the current safety boundary, but source resolution should use the new general search layer with an extension/type constraint.
   - Add or prepare for a new planner tool like `file.search` or `file.resolveLocal`, but keep the first implementation minimal and compatible with current tools.
   - For "latest/newest/most recent file" prompts, prefer the search layer so it can work recursively and optionally within a named folder.

4. Keep AUC safety intact.
   - Never resolve files outside `allowedReadRoots`.
   - Never use search results as permission to write outside `outputRoot` / `workspaceRoot`.
   - If a prompt says "the file" or "a file" and multiple plausible files exist, return `needs_clarification` with candidate names.
   - Do not silently choose private-looking files unless the user gave a meaningful filename/token or requested latest in a specific allowed folder.
   - Preserve the existing explicit mention checks or replace them with an equivalent safer policy.

5. Tests:
   - Add focused Go tests in `/Users/sumant/dev/personalos/Coding/agent-uses-computer/go-planner/main_test.go`.
   - Cover:
     - partial filename resolves recursively under an allowed root
     - extension-constrained search chooses PDF/CSV correctly
     - ambiguous close matches produce clarification
     - disallowed-root matches are ignored
     - hidden files are ignored
     - latest file search works recursively and returns a file, not a folder
     - existing northstar PDF tests still pass

6. Be careful with the current dirty work.

## Done

| Date | Update |
|------|--------|
| 2026-05-06 | Started the AUC task/update log. |
| 2026-05-06 | Shipped recursive scan-only file search, `file.search`, latest-file-open fix, running-step UI, prompt wrapping, and centered pill resize behavior. |
| 2026-05-06 | Updated OpenAI planner policy to use `gpt-5.5` with medium normal reasoning and automatic high-reasoning escalation for high-risk/PDF-query work. |
