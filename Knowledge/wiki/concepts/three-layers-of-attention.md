---
concept: Three layers of attention
last_compiled: 2026-04-29 (recompile r2)
topics_connected: [vision-and-north-star, notch-and-ambient-status, observability-and-truth-card, user-story-and-flow]
status: active
---

# Three layers of attention

## Pattern

The product surfaces don't compete for attention — they're matched to *layers* of attention. **Notch** = both *foreground intent* (when you're holding the hotkey, it's expanded as a capsule and you're looking at it briefly) and *peripheral truth* (when you're working in another app, the notch quietly shows progress without stealing focus). **Activity pane** = on-demand depth (you go here when you want forensic detail or history).

Each surface answers a different question: notch-as-capsule = "what do I want?" + "is it working?", pane = "what exactly happened?"

**LD-2 update (2026-04-29):** earlier drafts described three surfaces (capsule + notch + pane). The capsule and notch are now *one surface in different states* — one continuous Dynamic-Island-style state machine. So the concept is more accurately *two surfaces, three attentional functions*: foreground intent (notch listening state), peripheral truth (notch processing state), on-demand depth (activity pane). The function-to-attention mapping holds; the surface-to-attention mapping collapsed from 3-to-3 into 2-to-3.

## Instances

- **2026-04-29** in [[../topics/vision-and-north-star]]: "Three layers of observability matched to three layers of attention" framed as the architectural answer to the brief's "feel like work's getting done in the background."
- **2026-04-29** in [[../topics/notch-and-ambient-status]]: Notch state machine has explicit foreground (listening) and peripheral (processing) modes — same surface, different attentional registers.
- **2026-04-29** in [[../topics/observability-and-truth-card]]: Activity pane intentionally on-demand depth, not pushed at user. Truth Strip + full chain available when you click.
- **2026-04-29** in [[../topics/user-story-and-flow]]: The 30-second loop deliberately moves through all three attentional modes — foreground (speak), peripheral (work continues, notch shows arc), on-demand (click pane to verify if you want).

## What This Means

This is the user's design instinct against modal interruption. Most agent UX defaults to "show the user everything we're doing, all the time" — which is exhausting and steals focus. By matching surfaces to attention layers, the agent can be *highly observable* without being *intrusive*. Observability is opt-in by glance (notch processing state) or opt-in by click (pane), not pushed.

This also creates a graded "wow" path for the demo: most of the time the user just sees the notch progress arc (subtle wow). On completion, the notch briefly expands (small delight). For the rare deep dive, the activity pane reveals the chain of truth (technical wow). Each viewer sees the layer their attention deserves.

The post-LD-2 collapse of capsule + notch into one surface is *strictly an improvement*. Same attentional functions, fewer surfaces to keep in sync, simpler state model. The single `TaskState` published by `AgentRunner` is what makes this work — both views (notch + pane) bind to it; they can't drift.

The risk: with one surface doing two jobs (foreground intent + peripheral truth), state transitions matter more. The notch *expanding* must clearly signal "now I'm asking for your attention" vs *contracting with progress arc* signaling "back to peripheral." Animation curves and timing matter.

## Sources

- [[../topics/vision-and-north-star]]
- [[../topics/notch-and-ambient-status]]
- [[../topics/observability-and-truth-card]]
- [[../topics/user-story-and-flow]]
