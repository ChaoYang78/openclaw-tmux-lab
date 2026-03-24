# M1 Execution Checklist

Last updated: 2026-03-24 Asia/Shanghai

---

## Purpose

This document converts the M1 architecture set into an execution-facing checklist.

It sits **below** the architecture overview and **above** the task packages.

Read order:
1. `M1_ARCHITECTURE_OVERVIEW.md` — top-level architecture and document map
2. `M1_THREE_SCRIPT_LOGIC_REDESIGN.md` — three-script logic model and four-layer redesign
3. `M1_CHECKPOINT_PROTOCOL.md` — checkpoint, replay, fingerprint, and terminal resolution rules
4. `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md` — runtime anomaly protocol and authority model
5. `M1_EXECUTION_CHECKLIST.md` — execution checklist for implementation alignment
6. `M1_TASK_PACKAGES.md` — concrete implementation packages and dependency order

This document does not restate all rationale. It translates the architecture into implementation checkpoints.

---

## 1. M1 Objective

M1 is the phase where the current tmux-based task runner is corrected into a more disciplined orchestration substrate.

### Core architectural correction

> Layer 2 must become an evidence-consumption history, not a state-change sidecar.

### Runtime-side companion correction

> Runtime anomalies must be classified before they are allowed to terminalize.

### M1 therefore must achieve all of the following:
- preserve raw evidence without over-parsing it
- preserve process history as machine-readable observation events
- keep current state simple and authoritative
- make terminalization and archive convergence bounded and re-entry-safe
- support multi-round interaction tasks without collapsing progression into one opaque state
- make runtime anomaly handling explicit, bounded, and authority-aware

---

## 2. Scope Boundaries

## In scope
- three-script responsibility alignment
- evidence-vs-checkpoint reconcile behavior
- checkpoint protocol introduction into task state
- safe writes for critical structured files
- tmux/runtime anomaly classification
- bounded abnormal-exit escalation
- lifecycle-aware authority ordering
- terminal source recording
- marker/log abnormal-path classification
- finalize input boundary cleanup
- summary boundary cleanup via protocol-defined rules
- reconcile/finalize/archive idempotency
- terminal ambiguity handling rule
- schema versioning for structured task files
- pause/resume recovery path
- regression coverage for the above

## Out of scope
- high-level multi-agent project orchestration
- heavy observability platform
- database introduction
- full offset-based evidence ledger
- archive as a full process-history mirror
- exact-once distributed guarantees
- watchdog / daemon-style runtime supervision
- automatic worker restart / tmux rebuild / prompt replay
- silence-based active probing
- runtime metric collection / aggregation

---

## 3. Architecture Alignment Checks

Before implementation starts, the team should be able to answer yes to all of the following.

### 3.1 Top-level model
- Is the four-layer model accepted as the canonical information model?
- Is Layer 2 explicitly treated as observation history rather than status-change decoration?
- Is Layer 3 explicitly treated as latest snapshot rather than history?
- Is Layer 4 explicitly treated as compact terminal result rather than copied progression?

### 3.2 Script boundaries
- Is `task-state.py` treated as a persistence primitive layer, not a parser?
- Is `reconcile-tasks.sh` treated as evidence observation and classification, not a generic state mutator?
- Is `finalize-task.sh` treated as terminalization, not a second evidence-discovery engine?

### 3.3 Checkpoint semantics
- Is checkpoint treated as a first-class protocol instead of a convenience field?
- Is consumed evidence separated from current snapshot?
- Is replay behavior explicitly defined rather than assumed?

### 3.4 Runtime anomaly semantics
- Is `classification before terminalization` accepted as the governing runtime rule?
- Is runtime-driven terminalization limited to explicit whitelist rules only?
- Is lifecycle-aware authority ordering accepted?
- Is `active-tasks.json` explicitly treated as derived rather than authoritative?

If any answer is no, implementation should pause and return to the architecture docs before patching code.

---

## 4. Workstream A — State Ownership and File Roles

## Goal
Align all structured artifacts to the four-layer model and define write ownership clearly.

## Must be explicit
- what file or artifact is authoritative for current task state
- whether `active-tasks.json` is canonical or derived
- what history archive means
- what logs/events mean
- which script is allowed to write which artifact class
- how lifecycle stage changes authority order

## Required outputs
- state ownership table
- file role table
- mutation ownership table by script
- concise explanation of current authority vs archive authority
- lifecycle-aware authority note

## Acceptance signal
A new engineer can answer, without guessing:
- where current task truth lives
- where observation history lives
- what archive means
- who is allowed to write each artifact
- when archive becomes stronger than current snapshot

## Primary references
- `M1_ARCHITECTURE_OVERVIEW.md`
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`

---

## 5. Workstream B — Safe Writes and Structured File Integrity

## Goal
Remove corruption risk from critical structured state files.

Engineering-reference note:
- this workstream intentionally follows mature prior-art patterns for multi-process orchestration reliability instead of treating shared-file coordination as a novel local problem

## Must include
- tmp+rename atomic write pattern for critical JSON files
- malformed JSON detection behavior
- minimum rebuild/repair strategy for `active-tasks.json`
- explicit distinction between overwrite-style writes and append-style writes
- explicit recognition that atomic write solves file-corruption risk but does **not** by itself solve multi-process lost-update risk in `load -> modify -> write`
- process-level locking or equivalent protection for shared derived artifacts that are rewritten as a whole, especially `active-tasks.json`
- a forward path for backward-compatible schema introduction so reliability work does not stall on one-shot migration pressure

## Critical files first
Priority 1:
- active task index
- per-task state files

Priority 2:
- archive snapshots
- machine-read structured event artifacts if introduced or hardened later

## Acceptance signal
Under repeated writes or interruption, critical structured files remain parseable or fail loudly and recoverably.

For shared derived files such as `active-tasks.json`, the system also has an explicit concurrency stance:
- treat the file as a derived current-view index rather than task authority
- protect its read-modify-write path with process-level coordination
- document rebuild/repair as part of normal recovery instead of pretending the file is self-sufficient authority

## Primary references
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_CHECKPOINT_PROTOCOL.md`

---

## 6. Workstream C — Checkpoint Protocol Introduction

## Goal
Introduce a concrete checkpoint protocol so evidence consumption becomes real, not rhetorical.

## Must be defined
- where checkpoint state is stored
- checkpoint granularity
- evidence fingerprint model
- event/checkpoint/snapshot update relationship
- replay/failure semantics
- terminal evidence resolution rule

## Required outputs
- `consumedEvidence` structure in task snapshot design
- `interactionRound` current-state rule
- fingerprint-bearing event shape rule
- failure semantics statement
- terminal ambiguity winner rule

## Acceptance signal
The team can explain exactly how the system distinguishes:
- evidence merely present in raw logs
- evidence already consumed into machine history

## Primary references
- `M1_CHECKPOINT_PROTOCOL.md`

---

## 7. Workstream D — Reconcile as Evidence Observation Layer

## Goal
Refit reconcile so it consumes evidence by checkpoint diff instead of by status diff.

## Must change
- event trigger basis: from `status changed` to `new evidence consumed`
- multi-round `needs_input` behavior: one event per newly observed round
- snapshot update behavior: latest snapshot remains latest only
- terminal recognition behavior: terminal evidence becomes explicit output, not hidden inference

## Must not happen
- reconcile becoming a heavyweight universal parser
- reconcile collapsing repeated visible interaction rounds into a single state artifact
- reconcile owning all finalize behavior implicitly

## Acceptance signal
For at least a 3-round `needs_input` sample:
- Layer 1 preserves raw output
- Layer 2 records 3 distinct observation events
- Layer 3 keeps only the latest snapshot plus round/checkpoint state

## Primary references
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_CHECKPOINT_PROTOCOL.md`

---

## 8. Workstream E — Runtime and tmux Abnormal-State Classification

Current protocol reference:
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`

## Goal
Classify runtime anomalies explicitly rather than letting them drift into ambiguous state.

## Cases that must be classified
- session creation failure
- worker never properly starts
- tmux dead while task snapshot still implies running
- runtime dead after terminal evidence already recognized
- finalize complete but cleanup incomplete
- orphan runtime artifacts after archival
- active index drift vs durable state
- runtime reality divergence vs snapshot state
- terminal convergence disagreement across snapshot/archive
- concurrent tmux session collision during dispatch

## M1-specific required rules
- `tmux dead + no terminal evidence` must first become `abnormal_exit`, not direct failure
- abnormal-exit escalation must use **reconcile round counting**, not wall-clock time
- `runtimeObservation.abnormalExit.consecutiveRounds` must live in snapshot and not affect evidence fingerprinting
- runtime-driven terminalization must be restricted to:
  - `RT-TERM-01` abnormal-exit bounded escalation
  - `RT-TERM-02` dispatch failure
- `terminal_source` must be written at terminal decision time

## Required outputs
- runtime observation matrix
- anomaly classification table
- mismatch handling rules
- lifecycle-aware authority rule
- runtime-driven terminalization whitelist
- post-terminal anomaly rule

## Acceptance signal
- common runtime anomalies are classified deliberately instead of becoming silent drift
- runtime/file mismatch no longer falls through as undefined behavior
- `tmux dead + running` no longer direct-jumps to failure without bounded abnormal classification first
- post-terminal cleanup/orphan anomalies no longer rewrite terminal truth

## Primary references
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`

---

## 9. Workstream F — Marker / Log Abnormal-State Handling

## Goal
Define how the system behaves when output artifacts are missing, malformed, incomplete, or noisy.

## Must cover
- marker missing
- summary missing
- malformed marker
- partial/truncated marker output
- wrapped marker payloads
- terminal-looking noise after task close
- log content conflicting with snapshot state
- no explicit terminal marker but suspicious tail output

## Required design direction
- worker-side explicitness is preferred over parser cleverness
- summary boundary is protocol-defined, not skip-list-defined
- missing terminal evidence becomes explicit classification, not silent guesswork

## Acceptance signal
The system no longer depends on heuristic tail skipping to decide whether summary is clean.

## Primary references
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_CHECKPOINT_PROTOCOL.md`

---

## 10. Workstream G — Finalize / Archive Idempotency and Convergence

## Goal
Make terminalization safe under re-entry and repeated recovery attempts.

## Must hold
- repeated reconcile does not multiply observation history incorrectly
- repeated finalize with the same recognized terminal evidence converges to the same result
- repeated archive/cleanup does not fork truth or recreate active state
- archive remains compact terminal result rather than second history store

## Required outputs
- side-effect table for reconcile/finalize/archive
- duplicate-effect prevention rules
- archive convergence checks
- finalize re-entry rule
- terminal source propagation rule into archive

## Acceptance signal
Running recovery logic twice does not produce a worse system state than running it once.

## Primary references
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_CHECKPOINT_PROTOCOL.md`
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`

---

## 11. Workstream H — Schema Versioning

## Goal
Add a lightweight controlled evolution path for structured task files.

## Must include
- `schema_version` field
- current schema version value
- behavior when schema is missing or older
- compatibility stance for newly added runtime observation fields

## Acceptance signal
Structured file evolution no longer relies on silent drift.

## Primary references
- `TASK_STATE_SCHEMA.md`
- `M1_CHECKPOINT_PROTOCOL.md`

---

## 12. Workstream I — Pause / Resume Recovery

## Goal
Make it possible to recover current truth after interruption or time gap without rereading everything manually.

## Must define
- recovery read order
- authority order between active index / task snapshot / archive / runtime check
- how to classify active vs completed vs inconsistent tasks
- what to do when runtime and structured state disagree
- what mismatch classes are auto-repairable vs alert-only

## Acceptance signal
A human or script can resume system understanding by following a short deterministic procedure.

## Primary references
- `M1_ARCHITECTURE_OVERVIEW.md`
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`

---

## 13. Workstream J — Regression and Failure Testing

## Goal
Prove M1 against abnormal-path reality, not just happy-path demos.

## Test categories
### A. File integrity
- repeated writes
- interrupted writes
- malformed JSON detection

### B. Checkpoint / observation replay
- repeated reconcile on same evidence
- duplicate fingerprint replay behavior
- evidence re-read after partial failure

### C. Runtime anomalies
- dispatch failure
- abnormal_exit first detection
- abnormal_exit persistence across reconcile rounds
- RT-TERM-01 promotion at threshold
- terminal evidence outranking runtime death
- orphan artifact / cleanup incomplete
- index drift / state reality divergence / terminal convergence anomaly
- session collision

### D. Marker / output anomalies
- missing summary
- malformed marker
- truncated terminal output
- no terminal marker
- tail noise after close

### E. Multi-round interaction visibility
- at least 3 rounds of distinct `needs_input`
- verify event history preserves progression
- verify snapshot keeps latest only
- verify archive stays compact

### F. Finalize / archive re-entry
- double finalize
- archive interrupted then rerun
- cleanup already performed then rerun
- terminal_source copied correctly into archive

### Current repo regression entry
- `scripts/run-m1-05-regression.sh`
- current automated coverage:
  - `tmux dead + no terminal marker` -> `abnormal_exit` -> bounded promotion -> finalize/archive with `terminal_source=runtime_inference`
  - terminal marker present -> protocol terminalization wins -> archive with `terminal_source=protocol_evidence`
  - tmux session collision at spawn time -> `dispatch_failure` -> archive with `terminal_source=dispatch_failure`
  - observation surfaces (`list-tasks.sh`, `capture-status.sh`) expose `abnormal_exit` and runtimeObservation fields coherently
  - archived terminal truth is not rewritten by later reconcile pass
  - post-terminal `cleanup_incomplete` is recorded as anomaly only, without rewriting archived truth
  - post-terminal `orphan_artifact` is recorded as anomaly only, without rewriting archived truth
  - R9a `index_drift`: snapshot can rebuild missing active index entry, and active index can rebuild missing snapshot only when no stronger durable state exists
  - R9b `state_reality_divergence`: active-state runtime contradiction classifies to `abnormal_exit` first, and runtime recovery can resolve `abnormal_exit -> executing` without direct terminalization
  - R9c `terminal_convergence_anomaly`: snapshot/archive terminal mismatch is audit-only, records anomaly, and rewrites neither residual snapshot truth nor archived truth

## Acceptance signal
Abnormal-path scenarios are part of the regression baseline and pass criteria for M1 completion.

---

## 14. Recommended Implementation Order

This is the architecture-aligned execution order.

1. state ownership and file roles
2. safe-write hardening
3. checkpoint protocol introduction
4. reconcile evidence-vs-checkpoint behavior
5. runtime/tmux anomaly classification
6. marker/log abnormal-path handling
7. finalize/archive idempotency and convergence
8. schema versioning
9. pause/resume recovery procedure
10. regression matrix and fixtures

This order should be treated as default unless a dependency-driven reason exists to change it.

---

## 15. M1 Exit Criteria

M1 is done only when all of the following are true:

1. architecture-aligned file roles are documented clearly
2. critical structured files use safe write/update patterns
3. checkpoint protocol is implemented clearly enough to support consumed-evidence semantics
4. reconcile emits process history from evidence consumption rather than status diffs
5. multi-round interaction visibility is preserved in event history
6. runtime anomalies follow classification-before-terminalization discipline
7. runtime-driven terminalization is restricted to explicit whitelist rules
8. summary extraction is governed by protocol-defined boundaries
9. finalize/archive are re-entry-safe and convergent
10. schema evolution has a controlled path
11. pause/resume recovery is documented and usable
12. abnormal-path regression coverage exists and passes

If these are not true, M1 is not complete.

---

## 16. Current Execution Conclusion (2026-03-24)

### Confirmed landed in code
- M1-02 safe writes: atomic write pattern, malformed JSON loud failure, and process-level locking for `active-tasks.json`
- M1-03 checkpoint protocol foundation: `consumedEvidence`, `interactionRound`, backward-compatible defaults, and deterministic fingerprint helper/CLI
- M1-04 core reconcile shift: `needs_input` and `terminal_status` are now checkpoint/fingerprint-driven instead of `PREV_STATUS != STATUS`
- M1-07 partial convergence work already landed early: finalize re-entry contract now distinguishes `pending`, `finalized`, and `archived`

### Confirmed by regression / fault injection
- multi-round `needs_input` progression is preserved as repeated evidence consumption rather than collapsed into one status edge
- terminal evidence is consumed once per fingerprint; repeated reconcile on same terminal evidence does not duplicate `final_status_detected`
- `pending` is a real durable intermediate state and recovers correctly after injected failure
- `finalized` is a real durable intermediate state and converges to `archived` after injected failure
- `task_finalized` semantics have been tightened: it now emits only once on first crossing of the durable `finalized` boundary, and no longer re-emits during `finalized -> archived` recovery re-entry
- M1-05 architecture has now completed two review rounds and is frozen at the protocol level: abnormal exit, runtimeObservation subtree, runtime-driven terminalization whitelist, terminal_source, and lifecycle-aware authority are now implementation targets rather than open design questions

### Practical status judgment
The main architectural correction for reconcile/finalize is now real, not just documented: the system has moved from status-diff-driven behavior toward evidence-consumption-driven behavior, with bounded recovery across terminalization.

The next implementation focus is to align runtime/tmux handling with the now-frozen M1-05 protocol, replacing direct runtime-disappearance inference with bounded abnormal-exit classification and explicit runtime terminal-source recording.

---

## 17. One-Sentence Summary

M1 execution is the disciplined translation of the architecture redesign into implementation checkpoints so the system can preserve observation history, maintain clean current state, classify runtime anomalies before terminalization, and converge safely at terminalization.
