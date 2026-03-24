# Architecture Review Context

Last updated: 2026-03-22 09:05 Asia/Shanghai

## Purpose
This document packages the current design context for external architectural review.

It is intended to help an external architecture engineer quickly understand:
- what has already been built,
- what level of system maturity has been reached,
- what the next-stage goals are,
- what design conclusions have already been agreed,
- and which questions still deserve deeper review before the next build phase.

---

# 1. Executive Summary

The current project has already built a real low-level execution substrate for development tasks.
It is not a toy demo anymore.

What already works:
- task dispatch
- worker/session spawn in tmux
- deterministic completion detection through marker protocol V2
- reconcile / finalize / archive flow
- done / failed / needs_input closure
- real Codex mainline validation
- summary extraction cleanup for terminal wrapping and UI pollution

However, the system is still at the **low-level execution substrate** stage.
It is not yet a mature multi-agent orchestration system.

The next goal is **not** to build a fantasy autonomous project manager.
The next goal is to evolve this foundation into a **human-led, multi-agent development orchestration core**, while keeping the implementation simple, inspectable, script-first, and file-first.

At the current stage, the engineering emphasis should stay practical:
- do not over-design human interface mechanics too early,
- focus on reliability, resumability, and abnormal-path handling,
- especially around tmux lifecycle, partial state mutation, and recovery after interruption.

---

# 2. What the Previous Version Has Already Achieved

## 2.1 Low-level task lifecycle has been closed
A real task execution loop now exists:
- dispatch
- spawn
- reconcile
- finalize
- archive

This means tasks are no longer just launched; they can be observed, closed, and persisted.

## 2.2 Deterministic completion protocol has replaced ambiguous heuristics
A major architectural step has already happened.

Earlier versions relied on heuristic matching of output lines such as `FINAL_STATUS:`.
That approach was too fragile because:
- real worker output included bullets / indentation / presentation noise,
- looser regex matching began matching prompt instruction text instead of actual task output.

The system was then redesigned around a deterministic, task-scoped nonce marker protocol.

Protocol examples:
- `:::OPENCLAW::{NONCE}::STATUS::DONE:::`
- `:::OPENCLAW::{NONCE}::STATUS::FAILED:::`
- `:::OPENCLAW::{NONCE}::SUMMARY::{text}:::`
- `:::OPENCLAW::{NONCE}::NEEDS_INPUT::{text}:::`

This made completion detection structurally reliable instead of heuristically lucky.

## 2.3 Real worker validation has already happened
This is important.
The system has already been validated against real Codex task execution, not just mocked samples.

That validation proved:
- deterministic marker matching works on the main line,
- done / failed / needs_input paths can be closed,
- summary extraction can be made clean even when terminal output contains wrapping and TUI pollution.

## 2.4 Summary extraction problems were discovered and partially solved
Real worker output exposed practical terminal-layer issues:
- marker payload split by terminal wrapping,
- TUI status/prompt text mixed into payload,
- noisy same-line contamination from Codex UI.

The extraction logic was then improved to:
- join wrapped marker payload lines,
- strip generic TUI noise patterns,
- preserve clean user-facing summary text.

This matters because it shows the system has already moved from abstract design into real terminal-behavior engineering.

## 2.5 Documentation and milestone thinking have already started
The project already has roadmap-oriented documentation work started, including:
- project status / handoff documentation,
- next-phase milestone definition,
- discussion of system limitations,
- explicit framing of the foundation question.

---

# 3. Current System Characterization

The current system should be characterized as:

> A script-based, file-persisted, tmux-backed low-level development task execution substrate.

This wording is important.

It is **not yet**:
- a complete orchestration engine,
- a database-backed state platform,
- a project-level autonomous planning system.

But it **is already**:
- a real execution substrate,
- a real stateful task mechanism,
- a workable base for the next stage.

---

# 4. Next-Version Goal

## 4.1 Core goal
The next version should evolve the current substrate into a:

> human-led, multi-agent development orchestration core

## 4.2 Explicit non-goal
The target is **not**:
- fully autonomous project management,
- one-shot project decomposition by an all-knowing agent,
- replacing human architectural judgment.

The project direction is intentionally more realistic:
- human provides goals, control, and business judgment,
- the program agent organizes flows,
- specialized agents contribute within clear role boundaries,
- requirement analysis and architecture discussion themselves can become managed subflows,
- file-based artifacts remain the backbone of continuity and recoverability.

## 4.3 Human-in-the-loop is a first-class design principle
A crucial design conclusion already reached is:

> High-level orchestration should remain human-led.

The system should help structure, route, and persist collaboration.
It should not pretend to be a fully autonomous project owner.

At the current stage, this principle should guide direction, but does **not** need to expand into overly detailed interface design yet. The more immediate engineering value is in making the substrate robust under abnormal runtime conditions.

---

# 5. Agreed Design Conclusions So Far

This section captures the conclusions already aligned between Stone and the assistant.

## 5.1 Keep the system simple in the early stage
The current stage should avoid overdesign.

Why:
- early real usage is likely to involve only one project or a small number of active items,
- concurrency will exist but at limited scale,
- complexity introduced too early will likely create more risk than benefit.

Therefore the system should prefer:
- simple structure,
- inspectable state,
- explicit file layout,
- small-step hardening.

## 5.2 Continue with scripts + files; do not introduce a database yet
This is a deliberate design choice.

Expected operational scale:
- small
- likely one active project initially
- unlikely to exceed roughly 10 concurrent active items in the near stage

Because of that, the correct problem is not "how to scale to a database-backed distributed orchestration platform".
The correct problem is:
- how to make file persistence reliable,
- how to make file roles clear,
- how to make pause/resume understandable,
- how to keep debugging easy.

Conclusion:
> For this stage, continue with script-first and file-first architecture. Do not introduce a database.

## 5.3 There should be an active project index / table
A design direction explicitly agreed in discussion:
- there should be a file acting like an active table/index for currently running projects/tasks,
- analogous to the current `active-tasks.json` idea.

This index gives the system a compact current working set view.

## 5.4 Each project/task should have its own file-based state record
The agreed pattern is:
- one index/table-like file for active items,
- per-item files under structured directories,
- item identity determined by stable file/task IDs,
- each task/project persists its own state in its own file.

This is considered correct for the current stage.

## 5.5 File identity is the right current identity mechanism
Using file/task IDs to distinguish tasks is considered correct and acceptable for now.
It matches the current scale and keeps traceability simple.

## 5.6 Pause/resume continuity should come from files, not hidden memory
This is one of the most important design conclusions.

After a long pause, the system must still be able to answer:
- where the project currently is,
- which tasks are active,
- which tasks are completed,
- what happened before the pause,
- what should happen next.

The answer should come primarily from files, such as:
- project status documents,
- active index files,
- task state files,
- history archives,
- logs and event traces.

Not from conversational memory alone.

## 5.7 Source-of-truth clarity matters more than premature scaling
At this stage, the more important design issue is not high concurrency.
It is clarity of state ownership.

Questions like these matter immediately:
- which file is the main task truth,
- which file is only an index,
- which file is audit-only,
- which file is human summary,
- which scripts are allowed to mutate which files.

## 5.8 Engineering emphasis should be on low-cost, high-value safety
The current recommendation is not to add heavy infrastructure.
Instead, the early system should focus on a few high-value engineering properties:
- atomic writes for critical files,
- idempotent reconcile/finalize behavior,
- stable state transition ownership,
- easy manual inspection,
- small and clear directory structure,
- explicit handling of abnormal runtime conditions.

The most important abnormal conditions currently worth designing for are:
- tmux session failed to start,
- tmux session exited unexpectedly,
- task state says running but tmux runtime is already gone,
- pane log missing/truncated,
- marker output malformed or incomplete,
- finalize/archive only partially completed before interruption.

---

# 6. Proposed Early-Stage File Model

The following model reflects the current recommended direction and may be a useful review baseline.

## 6.1 Active index
A compact file analogous to `active-tasks.json`.

Role:
- current active working set index
- fast entry point for "what is running / pending / alive now"

Important note:
- likely an index/derived view, not the only source of truth

## 6.2 Per-task / per-item state files
Pattern:
- each task has its own file under a structured directory
- each file owns the detailed state of that task

Role:
- detailed task state
- timestamps / phase / worker / summary / references / file paths
- likely the main task-level truth record

## 6.3 History/archive files
Role:
- immutable or mostly immutable archived snapshots of completed items
- evidence of closure and prior results

## 6.4 Events/log traces
Role:
- audit/debug material
- useful for reconstruction and diagnosis
- should not necessarily be treated as the first source for everyday status lookup

## 6.5 Project status documents
Role:
- human-readable project continuity layer
- stage summary, decisions, next steps, open issues
- critical for recovering context after pauses

---

# 7. Why This Direction Is Reasonable

This design direction is considered strong for the current stage because it balances:
- simplicity,
- inspectability,
- recovery,
- low abstraction overhead,
- enough structure for the next orchestration layer.

It avoids two common early-stage mistakes:

## Mistake A: overdesigning for scale too early
For example:
- database too early,
- excessive abstraction layers,
- premature platformization.

## Mistake B: staying too informal for too long
For example:
- no source-of-truth rule,
- state scattered with no ownership,
- impossible pause/resume,
- unclear file roles.

The current direction sits in the middle:
- simple enough to move fast,
- structured enough to harden.

---

# 8. Main Open Risks / Questions for External Review

These are the areas where external architectural review would be most valuable.
The emphasis should stay on practical architecture questions, not on prematurely expanding interface complexity.

## 8.1 What should be the exact source-of-truth model?
Suggested question:
- should the per-task file be the canonical state,
- with active index as derived state,
- and history as archive snapshots?

This likely matters more than any other early-stage modeling decision.

## 8.2 How strict should file ownership be across scripts?
Suggested question:
- which script owns creation,
- which script owns transition detection,
- which script owns closure,
- which script owns archive mutation,
- how much write overlap is acceptable?

## 8.3 What is the minimum sufficient atomic-write discipline?
Suggested question:
- what level of temp-write + replace discipline is enough,
- whether advisory locking is needed yet,
- whether single-writer assumptions are acceptable in current scale.

## 8.4 How should pause/resume be formalized?
Suggested question:
- what files should be read first after a pause,
- what constitutes the minimal project continuity packet,
- how to avoid requiring deep log reading for ordinary resume.

## 8.5 Should projects and tasks be modeled with the same file pattern or separate layers?
This may become increasingly important as the system moves from task substrate to project-level orchestration.

## 8.6 Where is the right boundary between project docs and machine state?
Suggested question:
- which information belongs in `PROJECT_STATUS.md`-like files,
- which belongs in structured task state,
- how should human narrative and machine-readable state cooperate?

---

# 9. Recommended External Review Focus

If an external architecture engineer reviews this project, the most valuable focus areas would be:

1. validate the file-first direction for current stage
2. review the source-of-truth model
3. review active-index + per-item-file pattern
4. review pause/resume continuity design
5. review atomic write / idempotency / script ownership discipline
6. review whether any missing early-stage risk factors exist before Milestone 1 hardening begins

---

# 10. Immediate Next Step

The immediate next step is not to redesign the whole system.
It is to continue the discussion specifically around the foundation design.

Recommended next discussion topic:

> Define the exact early-stage source-of-truth model for projects and tasks.

That will anchor:
- file layout,
- write ownership,
- resume flow,
- hardening priorities,
- and later multi-agent orchestration design.

---

# 11. One-Sentence Summary

The current project has already built a real low-level task execution substrate, and the next step is to harden a simple, file-first, human-led foundation for future multi-agent development orchestration — without prematurely introducing database-heavy or over-automated architecture.
