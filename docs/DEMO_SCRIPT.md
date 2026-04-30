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

1. Open the menu-bar app and explain the two surfaces: full panel for setup/proof, floating bar for quick command entry.
2. Show **Core Setup**. Explain that the assignment path only needs folder access, managed outputs, zip/unzip, network, and DOCX converter/mock mode.
3. Point to the Doctor checklist: outputs, readable folder whitelist, zip/unzip, Hacker News network, and DOCX converter/mock mode. Mention that Spotify/OCR permissions are optional advanced capabilities, not required for grading.
4. Open Settings briefly and show that advanced app-control/OCR permissions are separated under **Advanced Capabilities**.
5. Click **Demo Data** and point out that sample inputs are created under managed outputs.
6. Click **Continue** to show the normal agent panel.
7. Optional speed beat: press **Control+Space** to show the floating bar, type or paste a high-confidence prompt, and point out that it uses the same verified agent pipeline as the full panel.
8. Run **Largest files**:
   - Load the prompt.
   - Press Return and explain the app prepares the plan in the background, auto-runs because confidence is high, and still shows the plan as proof.
   - Show Truth Strip, Event Log, Truth Card, and Reveal in Finder.
9. Run **DOCX mock**:
   - Load the prompt.
   - Mention mock mode is documented and explicit.
   - Press Return and reveal generated PDFs.
10. Run **Hacker News**:
   - Load the prompt.
   - Show Hacker News opening, API-backed Markdown output, verification, and reveal.
11. Run a no-write generic action:
   - Use `open outputs folder`.
   - Explain this lane is intentionally labeled differently because it verifies macOS accepted the open request, not an artifact.
12. Optional bonus: mention dynamic file workflows, Spotify playback, and visual extraction as capability packs, but keep the recorded happy path on the three assignment tasks.
13. Close with architecture:
    - SwiftUI input from either surface -> shared AgentPanelModel -> AgentRunner -> IntentAnalysis + ExecutionPlan -> auto-run if safe/high-confidence or clarify/block -> native action -> verifier -> Truth Card.
    - Safety model: allowlisted capabilities, path policy, managed outputs, core preflight, optional advanced permissions, no arbitrary shell/model-generated UI actions.
