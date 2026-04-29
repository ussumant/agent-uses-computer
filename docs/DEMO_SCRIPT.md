# Demo Script

## Setup

1. Build the app:

   ```bash
   xcodebuild -project app/AgentUsesComputer.xcodeproj -scheme AgentUsesComputer -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
   ```

2. Prepare a folder with a few files and a folder with `.docx` samples.
3. If LibreOffice is not installed, launch with mock conversion:

   ```bash
   AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1 open /path/to/AgentUsesComputer.app
   ```

## Recording beats

1. Open the menu-bar app.
2. Click **Doctor** and show the preflight checks.
3. Click **Demo** and point out that sample input folders are created under managed outputs.
4. Click the **Largest files** demo prompt.
5. Press Return and point out that this only prepares a dry run.
6. Click **Run**.
7. Show the Truth Strip ticking through scan, zip, verify.
8. Show the Truth Card and reveal the verified zip artifact.
9. Click the **Hacker News** demo prompt and run it.
10. Show Hacker News opening, the Markdown output, and the Truth Card.
11. Click the **DOCX mock** prompt.
12. Show the LibreOffice/mock-mode warning, then run and reveal PDFs.
13. End with the safety model: allowlisted recipes, managed outputs, dry run, explicit Run, verifier-backed completion, and persisted recent runs.
