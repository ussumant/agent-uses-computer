---
topic: Distill Company Thesis
last_compiled: 2026-05-05 (manual r3)
sources_count: 6
status: active
time_sensitive: true
source_date_range: 2026-05-03 to 2026-05-05
---

# Distill Company Thesis

## Summary [coverage: high - 6 sources]

Distill is the evolution from Workflow Recorder into a broader agent company:

> **Distill turns repetitive work into reliable AI agents.**

The company is not a screen recorder, not a workflow-docs product, and not a generic computer-use agent. Distill records intentional work sessions, extracts the operator's process, turns that process into skills and evals, runs agents against those skills, and improves the next run through review.

**Core loop:**

1. Record the human doing recurring work.
2. Extract the workflow: steps, tools, decisions, checks, gotchas, edge cases, and success criteria.
3. Clarify intent through interview questions when the recording alone is ambiguous.
4. Generate a reusable skill/eval.
5. Let an agent attempt the workflow.
6. Review output and corrections.
7. Improve the next run.

The shift from "Workflow Recorder" to "Distill" matters. The value is not recording. The value is distilling messy operator work into reusable agent behavior.

## What Changed From Workflow Recorder [coverage: high - 5 sources]

Workflow Recorder originally centered on capture and shareable work artifacts:

- record AI/work sessions
- extract steps
- generate notes, recaps, or skill-like files
- make AI work visible and reusable

Distill moves the center of gravity to agent execution:

- record intentional operator workflows
- extract skills and evals
- run agents against those skills
- improve reliability through reviewed corrections
- become the system of record for work handed off to agents

**Old framing:** "Screen/workflow recorder that turns work into reusable skills."

**New framing:** "Distill turns operator workflows into reliable agents."

**Best YC one-liner:** "Distill turns repetitive work into reliable AI agents."

**Mechanism sentence:** "It records operators doing real workflows, extracts the steps and decisions, and promotes them into agents after review."

## Product Definition [coverage: high - 6 sources]

Distill records an intentional work session as the operator does the task, capturing:

- screenshots and OCR
- app/window/tool context
- steps and sequence
- decisions and intent
- edge cases and gotchas
- checks and success criteria
- corrections after failed/weak agent attempts

The deliverable is not an "agent-ready workflow" in the abstract. Be concrete:

- a structured workflow
- a skill/instruction artifact
- eval checks
- a reviewed agent run
- correction data for future runs

An agent can then use browser/computer control to repeat the workflow. Early autonomy should be review-gated. Do not overclaim "fully autonomous" too early. The believable sequence is:

> augment -> supervised agent -> trusted/autonomous agent.

## Day-One User Experience [coverage: medium - 4 sources]

The YC/application explanation should make the first minute of product use obvious:

1. User installs Distill.
2. User starts recording an intentional workflow.
3. User performs the task normally.
4. Distill extracts a workflow and asks a few clarifying questions.
5. User reviews the generated skill/eval.
6. User lets an agent attempt the same workflow.
7. User approves/corrects the output.
8. Distill updates the skill for the next run.

Avoid making day one sound like a vague knowledge graph, marketplace, or foundation model training pipeline.

## First Users [coverage: high - 5 sources]

The first users are operators who do recurring digital work themselves:

- founders running lean teams
- consultants and agencies serving many clients
- accounting/finance teams doing repetitive compliance or reporting work
- growth/ops teams running analytics, campaigns, follow-ups, and dashboards
- support, sales ops, recruiting, and customer success teams with repeated workflows

These users are not trying to build AI infrastructure. They want repetitive work to run reliably without spending as much time babysitting agents as doing the work manually.

**Buyer:** founder, team lead, agency owner, operations leader.

**Daily user:** operator/domain expert who records or reviews the workflow.

## Strongest Current Wedge [coverage: high - 4 sources]

The wedge should not be "automate all work."

Use:

> Record one recurring workflow and make the next agent attempt better.

The best early workflows are recurring, operator-led, and reviewable:

- user interview outreach from product events
- UXCam/session recording review
- metrics health checks
- onboarding/paywall instrumentation
- funnel analysis
- investor research / list expansion
- campaign monitoring
- recurring Slack/n8n updates

Do not make "power-user analysis" the public wedge. It is useful dogfood, but too niche as the headline.

## Progress Proof Points [coverage: high - 4 sources]

Current progress should be framed as two pieces that already work separately and now need to be unified:

1. **Recorder/extraction prototype:** working macOS prototype that records intentional sessions, captures screenshots/OCR/system context, extracts steps/tools/decisions/gotchas/edge cases/success criteria, and asks interview questions to clarify intent.

2. **Internal AI growth-ops agent system:** dogfood system that ran 250+ real tasks across metrics checks, funnel analysis, UXCam review, Slack/n8n updates, campaign monitoring, and ad hoc analytics.

This proved the exact missing layer Distill is productizing:

> Agents can do valuable operator work, but only after repeated context, review, and corrections.

3. **Design partner signal:** active startup design partner conversation for recurring growth/analytics workflows. Nish's call surfaced concrete workflows and objections.

**Crisp progress answer:**

> We have a working macOS prototype and are dogfooding it on real workflows. The app records an intentional work session, captures screenshots/OCR/system context, and extracts the workflow: steps, tools, decisions, gotchas, edge cases, and success criteria. It also has an interview mode to clarify operator intent.
>
> In dogfooding, I built an internal AI growth-ops agent system that ran 250+ real tasks across metrics checks, funnel analysis, UXCam review, Slack/n8n updates, campaign monitoring, and ad hoc analytics. It showed us the exact missing layer Distill is productizing: agents can do valuable operator work, but only after repeated context, review, and corrections.
>
> We have a startup design partner for recurring growth/analytics workflows. The next milestone is unifying the two pieces in Distill: record a workflow, generate the skill/eval, run the agent, review the output, and improve the next run.

## Nish Call Learnings [coverage: high - 1 source]

Nish is a useful design-partner proxy because he has real recurring operator work, already uses AI tools, and still does not fully trust agents.

### Useful objections

- He does not want a generic "clone" of himself for every task.
- For known work he does himself, automation is easier to trust because he can validate the output.
- For "known unknowns" he wants expert help, not merely his own clone.
- Too much context can hurt the current task; precise task context often beats dumping everything into Claude.
- He will hand work to humans when predictability matters or when platform behavior may punish bot-like activity.
- Trust depends on task stakes: low-stakes community updates can be half-good; investor emails and analytics need stronger review.

### Workflows he would offload

- UXCam/session recording review: time drain, useful but not always top priority.
- User interview outreach from product events: high-importance, repetitive, obvious automation candidate.
- Investor research and list expansion: low-stakes enough if it surfaces good leads, but needs fact checking.
- Metrics health and analytics checks: valuable, but correctness matters.
- TikTok/content experiment analytics: needs care because platform behavior and anti-bot signals matter.

### Strategic insight

There are two broad use cases:

1. **Automate what I already do.** Strong for freelancers, consultants, agencies, founders, and operators with repeated workflows. Easier to trust because the user can validate.

2. **Give me an expert workflow for something I do not know well.** Bigger long-term opportunity: a marketplace or library of expert workflows/agents. This is powerful but should not be the first YC pitch because it adds marketplace complexity.

Long-term possibility:

> experts can scale their expertise as agents; users can rent or subscribe to expert workflows.

Keep this as future expansion, not day-one wedge.

## Why Now [coverage: high - 5 sources]

Computer-use agents are finally capable enough to attempt real work, but still unreliable on company-specific workflows.

The missing layer is not just model intelligence. It is:

- workflow examples
- operator intent
- task-specific checks
- company context
- evals
- corrections over repeated runs

The Standard Intelligence FDM-1 paper is useful as conviction, not as a direct positioning template. It validates that long-horizon video/action data and eval infrastructure matter for computer action models. But Distill should not pitch itself as a foundation model lab.

Use this framing:

> Foundation labs are building general computer-use models. Distill makes them useful inside companies by capturing private, company-specific workflows, skills, evals, and corrections.

## Competitor Map [coverage: high - 4 sources]

Use category-based competitor framing:

- **Vertical agent companies:** automate one domain at a time, such as DevOps, accounting, sales, support.
- **n8n / Zapier / Bardeen:** user manually builds the workflow.
- **Loom / Scribe:** document workflows for humans, not agents.
- **Rewind / Omi / ambient memory tools:** capture broad context, but not intentional workflows that become automation.
- **Manus / Twin / browser agents:** execute tasks, but the user still has to describe and babysit the work.
- **LangSmith / Langfuse:** help developers observe/debug/evaluate agents, but do not learn from real operators doing work.
- **Claude Code / Codex / ChatGPT:** powerful one-off tools, but not a workflow handoff system for nontechnical operators.

Core insight:

> The scarce asset is not the model or the recording. It is the operator's tacit workflow knowledge: steps, decisions, edge cases, checks, and intent.

## Business Model [coverage: medium - 3 sources]

Do not anchor the company on tiny seat math.

Use:

- B2B SaaS
- usage-based agent execution
- $50-150/operator/month initially
- $10k-25k/year team plans for shared workflows, permissions, redaction, audit trails, integrations, and evaluated agent execution
- $100k+/year for larger customers with many workflows and agent execution volume

Strategic money line:

> Long term, Distill becomes the system of record for how company work gets handed off to agents: workflow recordings, skills, evals, corrections, and agent runs.

Market framing:

> The market is every recurring digital workflow currently done by humans that can be taught to an agent.

Avoid making the business sound like workshops or workflow consulting. If paid pilots exist, frame them as onboarding into annual software contracts.

## Terminology [coverage: high - 4 sources]

Use plain language first:

- repetitive work
- operator workflows
- recorded workflows
- intentional work sessions
- skills and evals
- reviewed agent runs
- workflow memory
- company-specific agents

Use carefully after defining:

- expert work traces
- golden traces
- failure traces
- training data

Avoid leading with:

- work trace
- screen recorder
- Strava for AI work
- shareable training log
- AI productivity tool
- workflow automation platform
- foundation model
- fully autonomous
- automate everything

## One-Liners [coverage: high - 3 sources]

Best:

> Distill turns repetitive work into reliable AI agents.

Other usable variants:

- Distill turns operator workflows into reliable agents.
- Distill records how people work and turns it into AI agents.
- Distill turns team workflows into reliable AI agents.
- Distill teaches AI agents by watching people work.

Avoid "work trace" in the one-liner. Users will not understand it at first glance.

## Product Architecture Implications [coverage: medium - 4 sources]

Distill needs the recorder and the agent runner to converge:

- recorder captures high-signal intentional sessions
- extractor creates workflow/skill/eval artifacts
- interview flow captures missing intent
- runner executes workflow using browser/computer use
- review layer captures corrections
- eval layer checks whether the agent actually completed the task
- memory/versioning layer tracks improvement over runs

This Knowledge base's existing agent-use architecture remains relevant:

- truth-over-claims
- verifier-gated completion
- task success rate / steps / time
- observability/truth cards
- safety and permissions
- preferred lanes / tool routing

Distill should inherit those principles but raise the product level from "single task executor" to "workflow-to-agent system."

## Open Questions [coverage: medium - 5 sources]

- Which first workflow will be the YC/demo wedge?
- Is the first customer an agency/operator team, a startup growth team, or a consultant?
- What is the exact day-one deliverable: skill file, eval checklist, agent run, or all three?
- What should the first agent runner use: Codex, Claude Code, browser-use, VM/headless browser, or a custom harness?
- How much autonomy is safe to show in the demo?
- How should Distill separate "automate what I know" from "give me an expert workflow for what I do not know"?
- Does the expert workflow marketplace become a future feature or a separate GTM wedge?

## Sources

- May 3 Sumant <> Harshit discussion: YC application and product direction
- May 4 Sumant <> Nish design-partner call
- YC application draft edits, May 5
- Distill naming/domain/one-liner discussion, May 5
- Standard Intelligence FDM-1 paper discussion
- Existing agent-uses-computer Knowledge base principles: verifier-gated execution, truth cards, metrics, safety

