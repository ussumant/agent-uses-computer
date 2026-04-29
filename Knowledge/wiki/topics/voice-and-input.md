---
topic: Voice & Input
last_compiled: 2026-04-29 (recompile r2)
sources_count: 3
status: active
time_sensitive: true
source_date_range: 2026-04-29 to 2026-04-29
---

# Voice & Input

## Summary [coverage: medium — 2 sources]

Voice = M4 (hackathon submission target). Hold-to-speak via global hotkey, OpenAI Whisper API for transcription, live audio waveform during recording, transcript flashes for ~500ms before dispatch (Wispr-style cancel window). Architecture has voice behind a `Transcriber` protocol so M5 can swap to local whisper.cpp without touching anything else.

Voice is highest-risk and most-replaceable, which is why it's M4. Everything below it (M1-M3) ships text-driven and remains usable if Whisper flakes.

## Current State [coverage: medium — 2 sources]

- M1-M3 explicitly text-driven; voice not in scope yet
- M4 will add `AudioCapture` + `OpenAIWhisperTranscriber`
- M5 will add `LocalWhisperTranscriber` (whisper.cpp) behind same `Transcriber` protocol
- Hackathon decision: API over local for M4 (half-day saved)

## Architecture & Code

**Hold-to-speak interaction (M4):**
1. Global hotkey held → capsule transitions to `listening` state
2. `AudioCapture` records 16kHz PCM via `AVAudioEngine`
3. Hotkey released → audio sent to `Transcriber.transcribe(audio)`
4. Transcript appears in capsule for ~500ms (cancel window)
5. Auto-dispatch to `IntentMatcher` → `AgentRunner`

**`Transcriber` protocol (planned):**
- `OpenAIWhisperTranscriber` (M4) — needs network + API key
- `LocalWhisperTranscriber` (M5) — whisper.cpp embedded, ~150MB ggml-base.en model, offline

Files (planned):
- `cli/Sources/AgentCore/Voice/AudioCapture.swift` (M4)
- `cli/Sources/AgentCore/Voice/Transcriber.swift` protocol (M4)
- `cli/Sources/AgentCore/Voice/OpenAIWhisperTranscriber.swift` (M4)
- `cli/Sources/AgentCore/Voice/LocalWhisperTranscriber.swift` (M5)

## Inspirations

- **Wispr Flow** — the interaction model. Hold-to-speak ritual, audio waveform during recording, transcript flashes briefly before commit so you can cancel a misheard input. Steal: hold-to-speak ritual, transcript-before-dispatch window. **Post-LD-2:** the capsule is the notch's expanded-downward listening state, not a separate floating window. See [[inspirations-interface-and-notch]].
- **Fazm** (from awesome-computer-use) — open-source voice-controlled AI agent for macOS using Accessibility APIs and ScreenCaptureKit. Closest cousin to what we're building. **Worth 30 min of code-reading before locking M4 voice architecture** to either steal patterns or confirm path is different.
- **Clicky** (Farza, github.com/farzaa/clicky + local `Coding/clicky/`) — voice + screen + ScreenCaptureKit + Cloudflare Worker proxy stack. Investigate worker architecture before M3-M4 — the proxy/billing pattern is reusable for productizing without exposing keys.

## Key Decisions

- 2026-04-29: Voice (hackathon) = OpenAI Whisper API. Half-day saved vs local. Cleaner accuracy. Cheap.
- 2026-04-29: Voice (post-hack) = whisper.cpp local. Real Wispr-Flow polish, offline. Behind same `Transcriber` protocol so swap is trivial.
- 2026-04-29: Voice deferred to M4. Highest risk + most replaceable. Demo never depends on STT working.

## Open Questions

- **Transcript confirm window?** Wispr shows transcript briefly before committing. Adds 500ms but catches misheard tasks. Lean: yes, ship the cancel window. See [[open-questions-and-decisions]].
- **Investigate Fazm before locking voice architecture** (pending todo).
- macOS dictation as fallback if no Whisper API key? Or just refuse to run voice mode?

## Gotchas

- Mic permission UX is jarring on first launch — onboarding screen in M3 explains why before voice arrives.
- Whisper API key required for M4 demo — ship `.env.example`, fall back to text input gracefully.

## Sources

- [[../../docs/THINKING]] §2, §6 (M4 section), §3
- [[../../docs/INSPIRATIONS]] (Input Surface section, awesome-computer-use entry)
