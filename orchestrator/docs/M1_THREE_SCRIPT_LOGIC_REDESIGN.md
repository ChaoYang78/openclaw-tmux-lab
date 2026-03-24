# M1 Three-Script Logic Redesign

Status: Draft baseline for implementation  
Updated: 2026-03-22 22:45 Asia/Shanghai

---

## 1. Executive Summary

The current four-layer direction is correct, but Layer 2 has been implemented with the wrong semantics.

**Target semantics:** Layer 2 should be an evidence-observation layer.  
**Current semantics:** Layer 2 behaves like a state-change log.

This mismatch is the root cause behind several visible failures:
- multi-round `needs_input` progression is lost
- event history is weaker than raw logs
- reconcile and finalize can form different views of terminal truth
- archive convergence depends on heuristics rather than protocol boundaries
- idempotency is partial and fragile

### Core redesign statement

> Reconcile must not emit process history because status changed.  
> Reconcile must emit process history because **new evidence was observed and consumed**.

This document defines the target logic model for the three-script loop:
- `scripts/task-state.py`
- `scripts/reconcile-tasks.sh`
- `scripts/finalize-task.sh`

It also defines the implementation direction for M1-03 / M1-04 / M1-05.

---

## 1.1 Research-Informed Constraints

External engineering guidance reviewed during M1 reinforces that the current design problem is a standard multi-process orchestration problem, not a one-off anomaly.

Practical implications for this redesign:
- `load -> modify -> write` on a shared structured file is a concurrency boundary, not just a coding pattern
- atomic write is required for physical file integrity, but atomic write alone is insufficient for semantic correctness under concurrent writers
- shared whole-file rewrites should be serialized by process-level coordination when they cannot yet be replaced with a stronger persistence substrate
- derived views should not be promoted into hidden authority just because they are convenient to read
- replay and recovery should assume at-least-once style re-entry and therefore require idempotent consumers and bounded checkpoint semantics

This matters because the three-script loop is not a single-threaded in-memory state machine. It is a coordination system composed of multiple independent OS processes and worker runtimes.

---

## 2. Problem Statement

The current loop mixes four different information types:

1. raw evidence
2. process history
3. current state snapshot
4. terminal frozen result

The most damaging mix-up is between **process history** and **state snapshot**.

### Current failure mode

`reconcile-tasks.sh` currently scans logs, recognizes markers, and often emits events under a rule equivalent to:

- if `PREV_STATUS != STATUS`, emit event

That rule is too weak.

A task may remain in `needs_input` status across multiple rounds while still producing **different evidence**:
- round 1 prompt for clarification
- round 2 refined request
- round 3 final clarification

Under a status-diff rule, only one round is visible to the system, while the raw log contains all rounds.

### Consequence

The event layer degrades into a status transition sidecar.  
It no longer acts as a machine-readable observation history.

That is the architectural defect M1 must correct.

---

## 3. Four-Layer Model

### Layer 1 — Raw Evidence

Source of truth for what the worker actually emitted.

Examples:
- tmux pane output
- captured log files
- marker-bearing protocol lines
- worker exit state / session liveness signals

Properties:
- append-oriented
- noisy by nature
- may contain spinner noise, shell tail noise, wrapped marker lines, prompts, etc.
- should remain complete, not normalized into business meaning

Layer 1 is for **preservation**, not interpretation.

---

### Layer 2 — Process History

Machine-readable record of what the orchestrator observed and consumed over time.

Examples:
- `needs_input_detected` round 1
- `needs_input_detected` round 2
- `terminal_status_detected` = failed
- `session_died_no_marker`
- `boot_delay_detected`

Properties:
- event-oriented
- append-only
- records observation progression
- should preserve repeated rounds when evidence is distinct
- should not be reduced to status transitions only

Layer 2 is for **observation history**.

---

### Layer 3 — Current State Snapshot

Single latest machine state for the task.

Research-aligned clarification:
- the per-task snapshot is the authoritative current task state for orchestration decisions
- convenience views such as `active-tasks.json` should be treated as derived current-view indexes, not as hidden competing authority
- if a derived index becomes stale or damaged, rebuild/recovery should flow from the authoritative task snapshots rather than the reverse

Examples:
- `status=needs_input`
- `phase=waiting_input`
- `needsInput="round-3: provide third clarification"`
- `interactionRound=3`
- `consumedEvidence.needs_input.fingerprint=...`

Properties:
- overwrite / latest-value oriented
- exactly one current view per task
- optimized for orchestration decisions, not historical reconstruction

Layer 3 is for **latest authoritative task snapshot**.

---

### Layer 4 — Terminal Frozen Result

Archived result after the task has reached a resolved terminal path.

Examples:
- final status
- final summary
- final branch / runtime metadata
- compact interaction metadata such as `interactionRounds: N`

Properties:
- frozen
- stable under re-entry
- compact, not a second copy of full history

Layer 4 is for **terminal convergence**.

---

## 4. Three-Script Responsibility Boundaries

## 4.1 `task-state.py`

### Correct role

`task-state.py` is a **state persistence primitive layer**.

It should provide atomic persistence operations such as:
- `write-snapshot`
- `append-event`
- `write-archive`
- `update-active-index`
- `atomic-write-json`

### It should do
- perform tmp+rename style atomic JSON writes
- append event entries safely
- update task snapshot safely
- write archive artifacts safely
- keep active index consistent
- apply process-level coordination for shared rewrite-style artifacts when multiple orchestrator processes may touch them concurrently

### It should not do
- parse logs
- infer status from evidence
- decide whether evidence is new
- emit events automatically based on heuristics
- decide when finalize should run

### Important clarification

`append-event`, `write-snapshot`, and `write-archive` have different caller semantics.  
They should remain distinct primitives, not hidden behind ambiguous helpers.

---

## 4.2 `reconcile-tasks.sh`

### Correct role

`reconcile-tasks.sh` is the **evidence observation and classification layer**.

### It should do
- read raw runtime evidence from log / pane / runtime state
- identify candidate evidence units
- compute evidence identity / fingerprint where needed
- compare candidate evidence against checkpoint state
- emit process-history events only for newly observed evidence
- update current task snapshot
- classify terminal evidence when present
- surface terminal evidence to downstream finalize logic

### It should not do
- use `PREV_STATUS != STATUS` as the primary event trigger
- treat status changes as a substitute for observation history
- perform broad task-state rewriting without checkpoint semantics
- become a heavyweight progression parser for every possible UI noise pattern
- directly own the full finalize control loop as if finalize were a private subroutine

### Clarified boundary

Reconcile may **recognize terminal evidence**.  
It should not be the long-term owner of terminalization policy.

In other words:
- reconcile identifies terminal facts
- finalize consumes recognized terminal facts
- orchestration control should remain decoupled enough that finalize is not just hidden inside reconcile semantics

---

## 4.3 `finalize-task.sh`

### Correct role

`finalize-task.sh` is the **terminalization layer**.

### It should do
- accept already-recognized terminal evidence as input
- extract terminal payloads within protocol-defined boundaries
- build terminal frozen result
- perform runtime cleanup
- perform archive convergence checks
- be safe under re-entry

### It should not do
- rediscover terminal truth independently from scratch
- maintain expanding heuristic skip lists as primary protection
- act as a second observation engine
- reinterpret non-terminal evidence broadly

### Key boundary

Finalize may still read bounded evidence for payload extraction, but only inside a **narrow protocol-defined terminal boundary**.  
It must not depend on open-ended rescanning logic to rediscover what reconcile already recognized.

### Terminal authority clarification

For M1, terminal status winner selection belongs to the reconcile recognition step, not to finalize heuristic freedom.

That means:
- reconcile recognizes protocol-valid terminal evidence
- finalize consumes that recognized terminal evidence
- finalize may enrich the archive with summary and terminal metadata
- finalize may report payload extraction failure, but should not silently rewrite the recognized terminal status based on wider rescans

---

## 5. Evidence Consumption Model

This is the core redesign.

### 5.1 Observation must be evidence-driven, not state-diff-driven

A process-history event is emitted when:
- a valid evidence unit is observed
- that evidence unit is determined to be new relative to checkpoint state

A process-history event is **not** emitted merely because:
- `status` differs from the previous snapshot

Status transitions remain useful, but they are a consequence of evidence consumption, not the trigger for observation history.

---

### 5.2 Distinguish snapshot from checkpoint

These are different concepts.

#### Snapshot answers:
- what is the task's current state now?

#### Checkpoint answers:
- which evidence has already been consumed by the system?

Example:

- `needsInput = "round-3: provide third clarification"` is snapshot
- `consumedEvidence.needs_input.fingerprint = abc123` is checkpoint

Do not collapse them into one field.

---

### 5.3 First implementation target: per-task consumed evidence

First implementation should keep checkpoint state inside the task snapshot.

Suggested structure:

```json
{
  "interactionRound": 3,
  "consumedEvidence": {
    "needs_input": {
      "fingerprint": "...",
      "payload": "round-3: provide third clarification",
      "seenAt": "2026-03-22T14:24:46+08:00",
      "round": 3
    },
    "terminal_status": {
      "fingerprint": "...",
      "status": "done",
      "seenAt": "..."
    },
    "summary": {
      "fingerprint": "...",
      "payload": "three interaction rounds emitted and worker closed cleanly",
      "seenAt": "..."
    }
  }
}
```

This structure is intentionally modest:
- per-task
- per-evidence-type
- stored with the snapshot

It is enough for M1 and avoids prematurely building a full offset engine.

---

### 5.4 Multi-round interaction model

Multi-round `needs_input` progression should be represented like this:

#### Layer 1
raw log contains all emitted rounds

#### Layer 2
one event per newly observed round

#### Layer 3
latest `needsInput` snapshot + `interactionRound`

#### Layer 4
compact terminal summary such as `interactionRounds: 3`

This prevents the current failure mode where only the last snapshot survives and the progression vanishes from machine-readable state.

---

## 6. Checkpoint Consistency Model

### 6.1 Why this matters

The statement "same evidence is consumed only once" is incomplete unless the system defines how:
- event emission
- snapshot update
- checkpoint update

relate under failure.

Without that definition, a crash between steps can re-emit the same evidence.

---

### 6.2 Required design rule

Checkpoint update and event emission must have **explicit consistency semantics**.

M1 does **not** need to claim perfect distributed exactly-once semantics.  
But M1 must define the contract.

### Recommended M1 contract

Use this practical contract:

> observation processing is **at-least-once**, and downstream consumers must be idempotent by evidence fingerprint.

Why:
- multiple scripts / processes are involved
- exact once semantics are expensive and brittle here
- evidence fingerprint + idempotent handling is realistic and sufficient for M1

### Implication

When possible, a reconcile consumption cycle should update in one bounded step:
- append event
- update snapshot
- update consumed evidence checkpoint

If all three cannot be made fully atomic, failure semantics must be documented and replay-safe.

---

## 7. Runtime Observation Matrix (M1-03)

M1-03 should define runtime signal classification rather than only ad hoc bug handling.

Illustrative matrix:

| Runtime Signal | Interpretation | Event / Result |
| --- | --- | --- |
| tmux alive + task queued too long | boot anomaly | `boot_delay_detected` |
| tmux alive + worker silent beyond threshold | stalled execution suspicion | `worker_silent_too_long` |
| tmux dead + no terminal marker | abnormal termination | `session_died_no_marker` |
| tmux dead + still running snapshot | unexpected worker death | `session_died_unexpectedly` |
| terminal marker recognized | terminal evidence available | terminal event emitted |
| finalizing too long | archive/finalize anomaly | `finalize_stalled` |

This layer must stay classification-oriented, not heuristic-heavy.

---

## 8. Summary Boundary Model (M1-04)

### 8.1 Principle

Summary boundary must be defined by the marker protocol, not by skip-list heuristics.

That means:
- summary extraction may perform bounded joining of wrapped protocol payloads
- summary extraction may normalize protocol-safe line wrapping
- summary extraction must not depend on blacklists such as shell prompts, model names, spinner phrases, zsh notices, etc. as the primary rule

### 8.2 Operational consequence

Finalize should receive recognized terminal evidence from reconcile.  
Only then should finalize extract summary payload inside a protocol-defined boundary.

If finalize must first rediscover summary evidence by rescanning noisy output, heuristic creep returns immediately.

### 8.3 Missing marker cases

If terminal marker is absent, do not silently fabricate a clean terminal summary.

Use explicit classifications such as:
- `uncertain_terminal`
- `session_died_no_marker`

This preserves auditability.

---

## 9. Terminal Resolution Model

Terminal evidence is not always guaranteed to be singular or clean.

Possible real-world cases:
- multiple terminal-looking markers
- conflicting terminal markers
- summary appears without final status
- worker dies after partial terminal text

M1 must therefore define a simple **terminal resolution protocol**.

### Proposed first version

1. explicit terminal status markers outrank all inferred terminal signals
2. summary is only authoritative if paired with a recognized terminal status context
3. conflicting terminal status evidence must resolve by a fixed rule, not by ad hoc heuristics
4. no explicit terminal marker means classify as uncertain rather than pretending certainty

The exact winner rule can be specified in the checkpoint protocol doc.

---

## 10. Idempotent Finalize / Archive Model (M1-05)

### 10.1 Reconcile idempotency

Same evidence fingerprint must not create duplicate observation history unless the system explicitly allows at-least-once delivery and the consumer contract absorbs duplicates.

### 10.2 Finalize idempotency

The externally visible contract matters most here:

> if finalize is called more than once with the same recognized terminal evidence, the result must converge to the same archive outcome.

### 10.3 Archive convergence

Archive should be implemented as a sequence of re-entry-safe checks, for example:
- if archive already exists, reuse/verify instead of duplicating
- if active index still contains task, remove safely
- if task file already moved, do not fail destructively
- if cleanup already happened, treat it as converged

The goal is safe repeatability, not one-shot optimism.

---

## 11. Priority Plan

## P1

### P1-1 — Atomic write foundation
Refactor `task-state.py` JSON writes to tmp+rename atomic pattern.

**Why:** existing active-index corruption proves the current write model is unsafe.

### P1-2 — Checkpoint protocol specification
Formally define checkpoint ownership, structure, update semantics, and failure semantics.

**Why:** M1-04 cannot stand on principle alone.

### P1-3 — Finalize receives recognized terminal evidence from reconcile
Pass terminal evidence into finalize instead of letting finalize rediscover it broadly.

**Why:** this removes dual-truth parsing.

### P1-4 — Summary extraction switches to marker-boundary protocol
Once terminal evidence is passed in explicitly, finalize can extract summary from protocol-defined boundaries only.

**Why:** removes tail-noise dependence.

---

## P2

### P2-1 — Archive step idempotency checks
Make archive convergence explicit and safe under re-entry.

### P2-2 — Implement checkpoint/event failure contract
Document and implement the chosen replay semantics.

### P2-3 — Terminal ambiguity resolution protocol
Define how conflicting terminal evidence is resolved.

---

## 12. Non-Goals for M1

M1 should explicitly avoid the following:

- building a heavy full-log offset engine
- turning reconcile into a universal UI parser
- copying full interaction history into archive
- introducing observability infrastructure beyond current scope
- claiming exact-once guarantees the system cannot truly uphold

---

## 13. Final Design Sentence

The redesign can be summarized in one sentence:

> Layer 2 must stop being a state-change sidecar and become an evidence-consumption history.

If that shift is implemented correctly, the following issues all begin to converge:
- multi-round interaction visibility
- snapshot/history separation
- terminal summary cleanliness
- reconcile/finalize consistency
- archive idempotency
