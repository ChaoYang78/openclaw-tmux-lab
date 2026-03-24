# M1 Architecture Overview

Status: Canonical top-level design index  
Updated: 2026-03-22 23:14 Asia/Shanghai

---

## 1. Executive Summary

M1 is not a round of scattered bug fixing.

M1 is a structural correction of the orchestration kernel's three-script loop so that:
- raw evidence remains complete
- process history becomes machine-readable
- current state remains authoritative and simple
- terminal archive becomes convergent and idempotent

### Core problem statement

The current architecture direction is broadly correct, but Layer 2 has been implemented with the wrong semantics.

> Layer 2 should be an evidence-observation layer.  
> It has instead drifted into a state-change sidecar.

That semantic drift explains the current failures:
- multi-round `needs_input` progression is not preserved as process history
- raw logs remain stronger than machine-readable events
- reconcile and finalize can diverge in terminal interpretation
- summary extraction has historically depended on heuristic cleanup pressure
- idempotency and archive convergence are only partially reliable

### M1 target

M1 corrects this by formalizing:
- the four-layer information model
- the three-script responsibility boundaries
- the checkpoint protocol for evidence consumption
- the terminalization / archive convergence model

This document is the **top-level architecture entry point**.  
Detailed rules live in the linked subordinate documents.

---

## 1.1 External Engineering Reference Stance

This system is architecturally innovative at the product level, but most underlying reliability problems are standard engineering problems that have been encountered before.

Working rule for M1 and later milestones:
- do not treat concurrency, replay, checkpoint, archive convergence, or state/index separation as novel just because they appear inside this project
- actively consult prior art from official docs, mature community discussions, and production engineering writeups
- absorb stable patterns where they fit the three-script model, instead of re-inventing them from scratch

Current external research confirms several relevant baseline patterns:
- atomic write protects against file corruption, but not against lost-update races on shared read-modify-write paths
- shared structured files rewritten as a whole require process-level coordination such as file locking or equivalent serialization
- authoritative task state and derived indexes should be explicitly separated
- replay-safe orchestration is usually built around idempotent operations and checkpoint memory
- recovery and rebuild paths should be designed in, not treated as exceptional embarrassment cases

Reference report:
- `/Users/ShiXin/.openclaw/data/perplexity-search-results/m1-state-concurrency-patterns.md`

---

## 2. How to Read This Architecture Set

This document is designed using a top-down structure.

### Read order

#### If you need the overall picture
Read this file first:
- `M1_ARCHITECTURE_OVERVIEW.md`

#### If you need the three-script logic model
Then read:
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`

#### If you need checkpoint, replay, or evidence consumption rules
Then read:
- `M1_CHECKPOINT_PROTOCOL.md`

### Working rule

Use the overview to understand:
- what the system is trying to become
- why the redesign exists
- which module owns which concern

Only load the lower-level document when solving a concrete issue in that area.

This keeps the system understandable and prevents every implementation discussion from reopening the entire architecture surface.

### Method rule for later milestones

When a reliability, concurrency, replay, or recovery problem appears:
1. identify the exact engineering class of problem
2. check prior art from official docs / mature community discussions / production writeups
3. absorb the stable pattern into the current architecture vocabulary
4. only then decide what must remain custom to this project

The aim is not blind imitation. The aim is to avoid paying originality tax on already-solved engineering problems.

---

## 3. Architectural Goal

M1 upgrades the current tmux-driven orchestration loop from a fragile task runner into a more disciplined orchestration substrate.

It does **not** aim to make the system fully autonomous.

It aims to make the current orchestration core:
- more reliable
- more explainable
- more replay-safe
- more suitable for multi-round interaction tasks
- more ready for later higher-level project orchestration

---

## 4. System Model: Four Layers

The orchestration loop manages four different kinds of information.

## 4.1 Layer 1 — Raw Evidence

What the worker actually emitted.

Examples:
- tmux pane output
- captured logs
- protocol marker lines
- runtime liveness signals

This layer should be:
- complete
- noisy if necessary
- preserved
- minimally interpreted

Layer 1 is the answer to:  
**"What actually happened on the wire / terminal?"**

---

## 4.2 Layer 2 — Process History

What the orchestrator observed and consumed over time.

Examples:
- round 1 `needs_input_detected`
- round 2 `needs_input_detected`
- `terminal_status_detected`
- `session_died_no_marker`
- `boot_delay_detected`

This layer should be:
- event-oriented
- append-only
- machine-readable
- capable of preserving progression

Layer 2 is the answer to:  
**"What meaningful evidence did the system observe over time?"**

---

## 4.3 Layer 3 — Current State Snapshot

The latest authoritative machine state for a task.

Examples:
- current `status`
- current `phase`
- latest `needsInput`
- current `interactionRound`
- last consumed checkpoint values

This layer should be:
- current
- simple
- authoritative for orchestration decisions
- not overloaded with full history

Layer 3 is the answer to:  
**"What is the task's current authoritative state now?"**

---

## 4.4 Layer 4 — Terminal Frozen Result

Stable archive after task terminalization.

Examples:
- final status
- final summary
- final phase
- compact terminal metadata
- compact interaction count

This layer should be:
- frozen
- convergent
- re-entry-safe
- compact rather than history-heavy

Layer 4 is the answer to:  
**"What final result should future systems trust after closure?"**

---

## 5. Core Architectural Correction

The central correction M1 makes is this:

> process history must be driven by evidence consumption, not by status diffs.

### Current anti-pattern

A logic shape like:
- compare previous status to current status
- emit event if status changed

is insufficient.

Why:
- a task can remain in `needs_input` for multiple distinct rounds
- each round is new evidence
- but status may not change at all

That means status-based event emission collapses multi-round interaction visibility.

### Correct target shape

The system should behave like:
- identify candidate evidence
- compare it with consumed checkpoint state
- if evidence is new, consume it into process history
- then update snapshot accordingly

This is the conceptual center of the redesign.

---

## 6. Three-Script Architectural Roles

The three-script loop should be understood as three different architectural roles, not three overlapping piles of shell logic.

## 6.1 `task-state.py` — Persistence Primitive Layer

Owns durable state-writing primitives.

It should:
- write task snapshots safely
- append events safely
- write archives safely
- update active index safely
- provide atomic JSON write semantics

It should not:
- parse logs
- infer business meaning from evidence
- decide whether evidence is new
- decide when terminalization should occur

---

## 6.2 `reconcile-tasks.sh` — Evidence Observation Layer

Owns evidence reading, classification, and observation consumption.

It should:
- inspect raw evidence
- identify candidate evidence
- compare candidate evidence to checkpoint
- emit process-history events for newly consumed evidence
- update current snapshot
- recognize terminal evidence

It should not:
- reduce observation to `status changed`
- become a universal UI parser
- broadly rediscover terminal truth for all downstream consumers again and again

---

## 6.3 `finalize-task.sh` — Terminalization Layer

Owns terminal convergence.

It should:
- accept recognized terminal evidence
- extract terminal payloads within protocol-defined boundaries
- build terminal frozen result
- perform archive and cleanup logic
- remain safe under re-entry

It should not:
- act as a second independent evidence-discovery engine
- rely on expanding heuristic skip lists as the primary summary boundary defense
- redefine observation history

---

## 7. Architectural Principles

The following principles govern M1.

### Principle 1
**Event history is observation history, not status-change decoration.**

### Principle 2
**Snapshot stores current authority, not full progression.**

### Principle 3
**Archive stores terminal result, not a second copy of history.**

### Principle 4
**Summary boundary is protocol-defined, not heuristic-defined.**

### Principle 5
**The same evidence must not be treated as newly consumed without an explicit replay contract.**

### Principle 6
**Checkpoint update and observation emission must have explicit consistency semantics.**

### Principle 7
**The system must have a uniquely recognizable authority for current state and terminal result.**

---

## 8. Checkpoint as a First-Class Architectural Concept

Checkpoint is not just an implementation field.

It is the mechanism that separates:
- evidence merely present in raw output
- evidence already consumed into machine-readable process history

Without checkpoint semantics, Layer 2 collapses back into a state-change sidecar.

### Why this matters

A system cannot correctly support:
- multi-round interaction visibility
- replay-safe observation logic
- idempotent finalize behavior
- convergent archive behavior

unless it knows what evidence has already been consumed.

The detailed protocol is defined in:
- `M1_CHECKPOINT_PROTOCOL.md`

---

## 9. Terminalization and Archive Convergence

Terminalization must become a bounded and convergent operation.

### Required direction
- reconcile recognizes terminal evidence
- finalize consumes recognized terminal evidence
- archive writes terminal frozen state
- repeated entry converges rather than forks truth

### Important non-goal

M1 does not attempt to turn archive into a complete process-history mirror.

Process history remains in events.  
Archive remains a compact terminal record.

---

## 10. Priority Direction

M1 work should follow architectural dependency order rather than convenience order.

### Priority group P1
1. atomic write foundation in `task-state.py`
2. checkpoint protocol definition
3. evidence-vs-checkpoint reconcile behavior
4. recognized terminal evidence passed into finalize
5. summary boundary constrained to protocol-defined terminal boundaries

### Priority group P2
1. archive step idempotency checks
2. replay / failure semantics implementation hardening
3. terminal ambiguity resolution hardening

This order keeps later logic from being built on undefined state semantics.

---

## 11. Scope and Non-Scope

## In scope for M1
- three-script logic redesign
- checkpoint protocol introduction
- multi-round interaction visibility correction
- summary boundary cleanup by protocol rules
- finalize/archive idempotency direction

## Not in scope for M1
- full offset-driven evidence ledger
- heavyweight observability platform
- archive-as-full-history redesign
- generalized autonomous planning layer
- exact-once distributed guarantees

---

## 12. Document Map

This architecture set uses a total-overview -> module-detail structure.

### Top-level overview
- `M1_ARCHITECTURE_OVERVIEW.md`

### Supporting detailed design docs
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_CHECKPOINT_PROTOCOL.md`

### Related planning / execution docs
- `M1_EXECUTION_CHECKLIST.md`
- `M1_TASK_PACKAGES.md`
- `M1_THREE_SCRIPT_ARCH_REVIEW_PACKET.md`

### Earlier context / validation docs
- `B0_BASELINE_RETEST_PLAN.md`
- `B0_BASELINE_RETEST_REPORT.md`
- `TASK_PROTOCOL.md`
- `TASK_STATE_SCHEMA.md`

---

## 13. When to Load Which Document

### Use only the overview when
- onboarding someone into the M1 redesign
- aligning on architecture direction
- deciding whether a change belongs in M1
- explaining the system model at a high level

### Load `M1_THREE_SCRIPT_LOGIC_REDESIGN.md` when
- discussing script responsibility boundaries
- discussing Layer 1/2/3/4 separation
- discussing reconcile vs finalize division
- discussing summary boundary direction

### Load `M1_CHECKPOINT_PROTOCOL.md` when
- implementing consumed evidence tracking
- defining fingerprints
- discussing replay behavior
- discussing event/checkpoint failure semantics
- handling terminal ambiguity and convergence rules

This allows future work to stay modular and avoid dragging the full architecture stack into every local problem.

---

## 14. Final Architectural Sentence

M1 is the step where the orchestration loop stops behaving like a loosely patched task runner and starts behaving like a layered orchestration substrate.

The decisive shift is this:

> Layer 2 must become an evidence-consumption history, not a status-change sidecar.

Everything else in M1 follows from that correction.
