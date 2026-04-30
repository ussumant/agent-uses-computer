# Loom Demo Script

## Setup

1. Run the submission verifier:

   ```bash
   ./script/verify_submission.sh
   ```

2. For recording, launch in demo mode so DOCX conversion is deterministic:

   ```bash
   ./script/build_and_run.sh --demo-verify
   ```

## Recording beats

1. Open the menu-bar app.
2. Show **Setup + Permissions**. Explain that macOS permissions are granted post-install by the user, not silently by the app.
3. Point to the Doctor checklist: outputs, zip/unzip, network, DOCX converter/mock mode, Spotify, Apple Events, Accessibility, Screen Recording, and Vision OCR.
4. Click **Demo Data** and point out that sample inputs are created under managed outputs.
5. Click **Continue** to show the normal agent panel.
6. Run **Largest files**:
   - Load the prompt.
   - Press Return and explain this prepares the plan only.
   - Click **Run**.
   - Show Truth Strip, Event Log, Truth Card, and Reveal in Finder.
7. Run **DOCX mock**:
   - Load the prompt.
   - Mention mock mode is documented and explicit.
   - Click **Run** and reveal generated PDFs.
8. Run **Hacker News**:
   - Load the prompt.
   - Show Hacker News opening, API-backed Markdown output, verification, and reveal.
9. Run a no-write generic action:
   - Use `open outputs folder`.
   - Explain this lane is intentionally labeled differently because it verifies macOS accepted the open request, not an artifact.
10. Optional bonus if permissions are ready:
    - `play Shoot to Thrill on Spotify`
    - `export first 10 Spotify liked songs to csv`
    - For visual extraction, show the preview-first card and **Save CSV**.
11. Close with architecture:
    - SwiftUI input -> AgentRunner -> IntentAnalysis + ExecutionPlan -> dry run -> user confirmation -> native action -> verifier -> Truth Card.
    - Safety model: allowlisted capabilities, path policy, managed outputs, no arbitrary shell/model-generated UI actions.
