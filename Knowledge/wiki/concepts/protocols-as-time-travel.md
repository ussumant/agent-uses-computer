---
concept: Protocols as time travel
last_compiled: 2026-04-29
topics_connected: [architecture-truth-loop, milestones-and-scope, executors-claude-code-and-codex, voice-and-input, recipes-and-verifiers]
status: active
---

# Protocols as time travel

## Pattern

Every load-bearing seam in this project is a Swift protocol introduced in M1, with a single concrete implementation, then *new implementations* slot in at later milestones — never rewrites. `CLIExecutor` ships with `ClaudeCodeExecutor` (M1) and gains `CodexExecutor` (M5). `Transcriber` ships with `OpenAIWhisperTranscriber` (M4) and gains `LocalWhisperTranscriber` (M5). `IntentMatcher` ships with `RegexMatcher` (M1) and gains `LLMRouter` (M5+). `Recipe` ships with three built-ins (M1) and gains user-defined recipes (M6).

The protocols are how M5's user gets to time-travel: they buy the future-features without anyone rewriting the past.

## Instances

- **2026-04-29** in [[../topics/architecture-truth-loop]]: Five protocols introduced in M1; new implementations slot in across M4-M6 with zero rewrite.
- **2026-04-29** in [[../topics/milestones-and-scope]]: "No throwaway code" elevated to build philosophy. Each milestone wraps the previous.
- **2026-04-29** in [[../topics/executors-claude-code-and-codex]]: `CLIExecutor` protocol enables M5 Codex with no M1 rewrite.
- **2026-04-29** in [[../topics/voice-and-input]]: `Transcriber` protocol enables hackathon-Whisper-API → post-hack-whisper.cpp swap.
- **2026-04-29** in [[../topics/recipes-and-verifiers]]: `Recipe` protocol enables user-defined recipes in M6 (Mint marketplace tie-in).

## What This Means

The user has explicitly committed to "no throwaway code" as a build philosophy — but the *mechanism* for honoring that commitment is protocols. Without protocols, the no-throwaway promise becomes wishful thinking. With protocols, it becomes structural.

This is a concrete answer to the common hackathon-MVP critique: "you'll have to rewrite this anyway." The protocol seams *are* the answer. M5 doesn't rewrite M1 — it adds a sibling to an interface M1 already exposes.

The risk: too many protocols, especially speculative ones, become abstraction overhead. The countervailing principle is that every protocol introduced in M1 has a concrete second implementation already named (Codex, whisper.cpp, LLMRouter, user-defined recipes). No speculative protocols. If we can't name the second implementation, we don't introduce the protocol.

## Sources

- [[../topics/architecture-truth-loop]]
- [[../topics/milestones-and-scope]]
- [[../topics/executors-claude-code-and-codex]]
- [[../topics/voice-and-input]]
- [[../topics/recipes-and-verifiers]]
