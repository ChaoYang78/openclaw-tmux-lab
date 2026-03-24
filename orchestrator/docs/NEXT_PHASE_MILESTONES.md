# Next Phase Milestones

Last updated: 2026-03-22 09:28 Asia/Shanghai

## Purpose
This document defines the next-phase roadmap for the tmux-based orchestrator project.

It is intentionally grounded in reality:
- this system is for a formal development project,
- the next goal is not "magic autonomous AI project management",
- the next goal is to build a **human-led, multi-agent development orchestration system** on top of a solid low-level execution foundation.

---

# 1. Current Foundation Assessment

## 1.1 What the current system already is
The current project is no longer a toy demo.
It already functions as a **low-level development task execution substrate V1**.

What is already present:
- script-based task dispatch
- worker/session spawn through tmux
- task-scoped deterministic completion markers (V2 protocol)
- reconcile / finalize / archive flow
- done / failed / needs_input lifecycle closure
- task state persisted as files
- prompt / marker spec / log / task json / history artifacts available
- real Codex end-to-end validation completed

This means the project has already crossed the line from "concept" into "working execution substrate".

## 1.2 What the foundation is built from
The current foundation is deliberately **script-first and file-first**.

Current characteristics:
- orchestration logic is mostly shell/Python scripts
- state is stored in files, not a database
- task persistence currently depends on:
  - active task index
  - per-task json snapshots
  - history archive files
  - marker spec files
  - prompt files
  - tmux pane logs
  - events/log append files

This is not an accident; it is currently the right direction.

### Why file-first remains the preferred direction for now
The expected concurrency level is limited:
- simultaneous parallel projects/tasks are not expected to be large-scale
- practical operating scale is roughly **<= 10 concurrent active items**

Because of that, the right problem to solve is **not** "introduce a database".
The right problem is:
- make script execution reliable,
- make file persistence consistent,
- make recovery/resume understandable,
- make project context durable across time gaps.

Current working assumption:
> For this stage, continue with **scripts + file persistence**, and do **not introduce a database**.

## 1.3 What makes the foundation valuable
The current architecture has several strong practical advantages:

### A. Simplicity and inspectability
Every important artifact is visible on disk.
Humans can inspect:
- prompts
- logs
- marker specs
- active state
- history state
- event traces

This is ideal for early-stage engineering and debugging.

### B. Low abstraction cost
The current system still allows direct iteration on:
- task lifecycle rules
- file layout
- worker integration behavior
- recovery logic
without paying a large infrastructure tax.

### C. Durable project memory through files
If work pauses and resumes later, the system can still reconstruct project state through files.
This is important.

A key design requirement is:
> after a long pause, the system must still be able to understand where the project is, by reading files.

That means project continuity should come primarily from:
- project status docs
- task state files
- history archives
- structured logs/events
- milestone / planning documents

not from ephemeral conversational memory alone.

## 1.4 What is not yet solid enough
Even though the foundation exists, it is **not yet hardened enough** for higher-level orchestration.

Known weak points:

### A. File persistence consistency is not yet robust enough
Real issue already observed:
- `active-tasks.json` suffered corruption through concatenated JSON arrays
- this indicates a real concurrent write / persistence integrity problem

Implication:
- the weakness is not the absence of a database
- the weakness is insufficiently hardened file-write semantics

### B. State consistency across artifacts is not yet formally guaranteed
The following are related but not yet proven consistent under all conditions:
- active index
- task detail json
- history archive
- events
- tmux runtime reality
- reconcile/finalize side effects

### C. Recovery after interruption is only partially engineered
The desired behavior after a long pause is:
- read files,
- understand where the project currently is,
- determine which tasks are still active,
- determine what has already completed,
- continue from the correct stage.

The current system has the raw materials for this, but the recovery model is not yet fully formalized.

### D. Exception-state handling is not yet mature enough
This is now a high-priority concern.

Important abnormal paths still need deliberate handling:
- tmux session failed to start
- tmux session exited unexpectedly
- tmux session is dead but task state still says running
- pane log is truncated or missing
- marker output is incomplete or malformed
- finalize/archive partially completed before interruption
- reconcile/finalize re-enter after partial state mutation

This matters more now than sophisticated interface design.

### E. Regression coverage is still below the level needed for a real orchestration core
Current validation is meaningful, but still not broad enough in:
- concurrent finalize/archive
- repeated reconcile loops
- multi-worker mixing
- interrupted sessions
- long-running pause/resume behavior
- recovery from partially inconsistent state
- tmux abnormal lifecycle cases

## 1.5 Foundation verdict
The current foundation can be described precisely as:

> The foundation is already formed, but it is not yet hardened enough to safely carry the next orchestration layer.

This is the key judgment.

- It is **more than a demo**.
- It is **less than a hardened orchestration core**.
- It is **good enough to continue**, but only if foundation hardening becomes the immediate next milestone.

---

# 2. Existing System Limitations

## 2.1 Low-level execution capability is ahead of orchestration capability
Right now the project is stronger at:
- running tasks
- observing workers
- detecting completion
- writing artifacts

than it is at:
- planning workflows
- coordinating multiple specialized agents
- managing stage transitions at a higher level
- tracking project-level intent

## 2.2 The current system is still closer to a task runner than an orchestrator
Even though the low-level control plane is improving, the system is still primarily:
- task-centric,
- execution-centric,
- file-and-script-centric,

rather than fully:
- workflow-centric,
- collaboration-centric,
- project-intent-centric.

## 2.3 Human-led direction is clear, but does not need over-design yet
The target is **not** a fantasy autonomous project manager.

The actual target is:
- human sets project direction,
- human controls important tradeoffs,
- program agent organizes flows,
- specialist agents contribute structured work.

At the current stage, this principle should guide architecture, but should **not** expand into overly detailed interaction design too early.

## 2.4 Agent-to-agent collaboration patterns are not yet formalized
Future flows may include:
- req + arch + program discussion loop
- code + test loop
- code + docs handoff
- program + harness agent execution
- stage-based refinement before task emission

These are not yet first-class workflow primitives.

---

# 3. Next-Phase Big Goal

The next-phase goal should be defined as:

> Evolve the current low-level execution substrate into a **human-led, multi-agent development orchestration core**.

Important clarifications:
- not autonomous project management,
- not "give one project goal and let the system fully self-run",
- not database-heavy infrastructure expansion at this stage.

The intended direction is:
- human-led
- script/file-based
- durable through files
- capable of multi-agent collaborative development workflows
- capable of resuming context after pauses by reading project files

---

# 4. Milestone 1 — Foundation Hardening

## Goal
Turn the current foundation from "working" into "reliable and resumable".

## Core work
- harden file persistence
- fix active index race/corruption risk
- define atomic write/update patterns
- improve recovery/resume logic
- document file source-of-truth rules
- add basic schema versioning for structured state files
- strengthen exception-path handling around tmux / partial writes / partial finalize
- extend regression coverage for real failure/concurrency cases

## Key engineering focus
At this stage, the emphasis should be on **abnormal-path handling**, not on premature interface design.

High-value scenarios to cover:
- tmux session creation failure
- tmux session unexpected death
- running-state task with dead tmux session
- missing or malformed marker output
- partial archive/finalize mutation
- repeated reconcile/finalize execution after interruption
- file corruption or partially written critical json files

## Acceptance criteria
- active index remains valid under realistic concurrency
- repeated reconcile/finalize does not corrupt state
- after pause/resume, project location and current state can be reconstructed from files
- file roles and source-of-truth boundaries are documented clearly
- structured task files include schema version markers
- tmux abnormal lifecycle cases have explicit handling rules

---

# 5. Milestone 2 — State Model and Control Plane

## Goal
Make the orchestration state model explicit and engineerable.

## Core work
- define lifecycle graph clearly
- separate execution state vs orchestration state vs interaction state
- define retry/cancel/resume/requeue semantics
- define human-input-required states at a practical level
- align implementation and documentation
- evaluate whether `active-tasks.json` should remain the primary active index form

## Architectural decision point
One specific design question should be evaluated during this milestone:

> Should the system continue using a central `active-tasks.json` style index, or shift toward per-task state files with directory-derived active views?

This should be treated as a deliberate decision point, not as a premature mandatory migration.

## Acceptance criteria
- a clear state model exists
- transitions and side effects are defined
- exceptional paths are intentionally handled
- control plane behavior becomes predictable
- active-state modeling decision is explicitly documented

---

# 6. Milestone 3a — Multi-Agent Communication and Delegation V1

## Goal
Enable the program agent to stably delegate work to specialized agents in a simple, controlled way.

## Clarification
This milestone is intentionally narrow.
It is **not** yet about complex dependency graphs or parallel orchestration.

## Core work
- define agent role boundaries
- define invocation and routing rules
- define basic input/output contract between program agent and specialized agents
- define stable handoff structure for single-step or serial delegation
- support representative simple flows such as:
  - program -> req
  - program -> arch
  - program -> code
  - program -> test
  - program -> docs
  - program -> harness-backed code execution

## Acceptance criteria
- representative single-delegation flows run end-to-end
- input/output contract is stable enough to reuse
- handoff artifacts are file/log/document friendly
- human can still steer at important points without heavy interface machinery

---

# 7. Milestone 3b — Multi-Agent Workflow Composition V1

## Goal
Move from single delegation to small composable multi-agent workflows.

## Core work
- support serial multi-step workflows
- support basic dependency ordering
- support simple fan-out/fan-in where justified
- define downstream handoff from req/arch results into implementation tasks
- define practical workflow traceability across multiple agents

## Acceptance criteria
- at least several multi-step workflows can run end-to-end
- agent handoff sequence is traceable
- basic workflow composition is stable enough for repeated use
- workflow complexity remains intentionally limited and understandable

---

# 8. Milestone 4 — Project-level Human-in-the-loop Orchestration V1

## Goal
Support project-level, staged collaboration around human-defined goals.

## Clarification
This milestone must **not** be misunderstood as:
- "user gives one goal and the system autonomously manages the whole project"

That is not the target.

The real target is:
- human provides project goal and direction
- human asks selected agents to discuss, critique, decompose, and shape the plan
- requirement analysis and architecture design themselves become manageable subflows
- resulting plans can then be turned into downstream implementation tasks

Example intended flow:
- human gives project/business goal
- human asks `req agent + arch agent + program agent` to discuss and shape the plan
- that discussion produces a more refined solution or decomposition
- human reviews / steers it
- then the system emits development tasks into lower layers

## Core work
- define project-level discussion-to-plan workflow
- define practical points of human steering and intervention
- define planning artifacts and phase summaries
- define project-level handoff/resume artifacts
- support staged progress tracking through files/docs

## Acceptance criteria
- system can support at least one real project-level discussion-to-plan-to-task flow
- human remains clearly in control
- plan artifacts are persistent and resumable
- project state after a pause can be recovered from files/docs

---

# 9. Strategic Principle

The strategic principle for the next phase is:

> Do not chase a fantasy of full autonomy.
> Build a durable, inspectable, human-led orchestration system.

That means:
- favor inspectable files over opaque state,
- favor explicit coordination over fake intelligence,
- favor resumability over hidden memory,
- favor engineering clarity over premature abstraction,
- favor abnormal-path hardening over premature feature expansion.

---

# 10. Immediate Recommendation

The immediate next action should be:

## Step 1
Use this document to continue discussion specifically on **Section 1: Current Foundation Assessment** and **Milestone 1**.

Because that is the real base question:
- what exactly is the current system resting on,
- what file/state model is already acceptable,
- what part of the foundation is still too fragile,
- what abnormal states must be covered before orchestration becomes credible,
- and what must be hardened before higher orchestration is worth building.

Only after this is sharpened should the team move deeper into later milestones.
