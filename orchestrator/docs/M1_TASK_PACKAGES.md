# M1 Task Packages

Last updated: 2026-03-24 Asia/Shanghai

---

## Purpose

This document converts the M1 architecture set into implementation-ready task packages.

It is narrower than the overview and narrower than the detailed design docs.
It exists for execution management.

Read order:
1. `M1_ARCHITECTURE_OVERVIEW.md`
2. `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
3. `M1_CHECKPOINT_PROTOCOL.md`
4. `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`
5. `M1_EXECUTION_CHECKLIST.md`
6. `M1_TASK_PACKAGES.md`

This document answers, for each package:
1. what is the goal
2. what must change
3. what outputs must exist
4. how we know it is done
5. what it depends on

---

## 1. Document Layering Rules

### Top-level architecture
- `M1_ARCHITECTURE_OVERVIEW.md` = canonical architecture entry point

### Detailed design
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md` = logic model, four layers, script boundaries
- `M1_CHECKPOINT_PROTOCOL.md` = consumed evidence, replay semantics, terminal resolution
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md` = runtime anomaly protocol, authority model, escalation whitelist

### Execution layer
- `M1_EXECUTION_CHECKLIST.md` = implementation alignment checklist
- `M1_TASK_PACKAGES.md` = execution packages only

### Related supporting material
- `M1_THREE_SCRIPT_ARCH_REVIEW_PACKET.md` = external review packet
- `B0_BASELINE_RETEST_REPORT.md` = pre-M1 verified baseline reality

Task packages must follow the architecture docs.  
If a package seems to conflict with the architecture docs, the package is wrong until clarified.

---

## 2. Package Writing Rules

Each package should contain only:
- Goal
- Scope
- Inputs
- Outputs
- Acceptance
- Dependencies
- Notes/Risks (only if necessary)

Do not mix in:
- broad architecture essays
- milestone restatement
- speculative future platform ideas beyond M1
- unrelated feature work

Stable IDs are fixed unless a split is necessary.
If split is needed, use suffixes such as `M1-04A`, `M1-04B`.

---

## 3. Execution Order Overview

### Required baseline
B0 baseline validation is already part of the M1 foundation context and must remain the factual reference.

### Architecture-aligned default order
1. M1-01 State ownership and authority model
2. M1-02 Safe writes for critical structured files
3. M1-03 Checkpoint protocol and schema introduction
4. M1-04 Reconcile evidence-consumption redesign
5. M1-05 Runtime / tmux anomaly classification
6. M1-06 Marker/log abnormal-path and terminal boundary handling
7. M1-07 Finalize / archive idempotency and convergence
8. M1-08 Schema versioning hardening and compatibility rule
9. M1-09 Pause/resume recovery procedure
10. M1-10 Regression matrix and failure fixtures

This order follows dependency logic rather than convenience.

---

## 4. Task Packages

## M1-01 — Define State Ownership and Authority Model

### Goal
Make the four-layer model operational by defining artifact roles and authority boundaries explicitly.

### Scope
- define current state authority
- define process-history authority
- define archive authority
- define whether active index is canonical or derived
- define mutation ownership by script
- define lifecycle-aware authority transitions

### Inputs
- `M1_ARCHITECTURE_OVERVIEW.md`
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`
- current task/state/index/archive artifacts

### Outputs
- state ownership table
- file role table
- mutation ownership table by script
- concise authority model note
- lifecycle stage authority note

### Acceptance
- current task truth location is explicit
- process history location is explicit
- archive meaning is explicit
- script write ownership is explicit and non-overlapping enough to guide implementation
- stage-based authority transitions are explicit

### Dependencies
- none

### Notes/Risks
This package anchors all later packages. If authority remains vague, later fixes drift.

---

## M1-02 — Harden Safe Writes for Critical Structured Files

### Goal
Remove corruption risk from critical structured state files and explicitly reduce multi-process rewrite hazards on shared derived files.

Reference stance:
- implementation should prefer established engineering patterns already used in production orchestration systems when they fit the current three-script architecture

### Scope
- implement tmp+rename atomic write pattern where required
- identify critical structured files
- define malformed-file detection behavior
- define minimum rebuild/repair strategy for active index
- protect shared `load -> modify -> write` paths on `active-tasks.json` with process-level locking or equivalent coordination
- document that `active-tasks.json` is a derived current-view index, not the canonical task authority

### Inputs
- M1-01 outputs
- known `active-tasks.json` corruption incident
- current write patterns in `task-state.py`

### Outputs
- standardized safe-write implementation/pattern
- protected-file list
- malformed-file handling rule
- active-index rebuild/repair note

### Acceptance
- critical files no longer rely on unsafe overwrite patterns where atomic replace is required
- malformed JSON detection exists for critical reads
- known active-index corruption risk is addressed with a defined repair path
- the team explicitly distinguishes between:
  - file corruption risk (handled by atomic write), and
  - lost-update risk on shared read-modify-write files (handled by process coordination / locking / rebuildable derived-index stance)
- `active-tasks.json` shared rewrite path is no longer left unguarded by default

### Dependencies
- M1-01

### Notes/Risks
Keep this focused on the critical path first.

---

## M1-03 — Introduce Checkpoint Protocol and Snapshot Extensions

### Goal
Make consumed-evidence tracking explicit so Layer 2 can function as observation history.

### Scope
- add `consumedEvidence` structure to task snapshot design
- add `interactionRound`
- define per-evidence-type checkpoint shape
- define evidence fingerprint requirements
- define replay/failure semantics contract
- define terminal resolution winner rule

### Inputs
- `M1_CHECKPOINT_PROTOCOL.md`
- M1-01 outputs
- current task state schema

### Outputs
- snapshot schema update plan
- checkpoint field structure
- fingerprint rule note
- replay/failure semantics note
- terminal ambiguity resolution rule
- backward-compatible snapshot defaulting rule for pre-M1 task files
- minimal deterministic fingerprint recipe for `needs_input`, `terminal_status`, and `summary`

### Acceptance
- consumed evidence is explicitly separated from current snapshot fields
- at least the evidence types `needs_input`, `terminal_status`, and `summary` are specified
- replay behavior is explicit rather than implied
- older task snapshots can be loaded without immediate one-off migration work by applying deterministic defaults for newly introduced checkpoint fields
- a concrete winner rule exists for terminal status so reconcile and finalize cannot both redefine terminal truth
- fingerprint inputs are concrete enough that implementation does not drift into ad-hoc per-call logic

### Dependencies
- M1-01
- M1-02

### Notes/Risks
This package is foundational. Without it, evidence-consumption language remains non-operational.

---

## M1-04 — Redesign Reconcile Around Evidence Consumption

### Goal
Refit reconcile so it emits process history from newly consumed evidence rather than from status diffs.

### Scope
- replace status-diff-driven event emission with evidence-vs-checkpoint logic
- preserve multi-round `needs_input` progression in event history
- keep snapshot latest-only semantics
- recognize terminal evidence explicitly for downstream finalize use

### Inputs
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_CHECKPOINT_PROTOCOL.md`
- M1-03 outputs
- current reconcile behavior

### Outputs
- updated reconcile logic design/implementation
- event trigger rule update
- multi-round progression handling rule
- terminal evidence output contract for finalize

### Acceptance
- a 3-round `needs_input` case produces 3 observation events
- latest snapshot keeps only current `needsInput` plus checkpoint/round state
- reconcile no longer depends on `PREV_STATUS != STATUS` as the primary event trigger
- terminal evidence consumption is fingerprint/checkpoint driven and no longer re-emits `final_status_detected` on repeated reconcile for the same terminal evidence
- finalize entry is gated by recognized terminal evidence plus `finalizeState`, not by loose repeated status transitions

### Current status
- **Substantially landed / verified**
- `needs_input` and `terminal_status` checkpoint wiring are implemented in `reconcile-tasks.sh`
- multi-round interaction progression and terminal dedupe were regression-verified
- `summary` remains deliberately deferred as a separate boundary concern; this package should be treated as complete for the reconcile evidence-consumption core, with summary handling continuing under later boundary-cleanup work

### Dependencies
- M1-01
- M1-02
- M1-03

### Notes/Risks
Do not let reconcile become a heavyweight parser. The goal is disciplined evidence consumption, not generalized interpretation.

---

## M1-05 — Define and Implement Runtime / tmux Anomaly Classification

### Goal
Make runtime anomalies explicit, classifiable, and recoverable without allowing reconcile to silently redefine terminal truth.

### Scope
- define runtime observation matrix
- replace direct `tmux dead -> failed` inference with `abnormal_exit -> bounded escalation`
- add lifecycle-aware authority ordering
- define runtime-vs-file mismatch handling rules
- define post-terminal anomaly family
- define dispatch/session-collision failure treatment
- define runtime terminalization whitelist and `terminal_source`

### Inputs
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`
- M1-01 outputs
- current runtime inspection logic
- known runtime mismatch incidents

### Outputs
- runtime observation matrix
- anomaly classification table
- mismatch handling rules
- lifecycle-aware authority rule
- `runtimeObservation` snapshot subtree
- abnormal-exit round-counting rule
- runtime-driven terminalization whitelist
- `terminal_source` write rule

### Acceptance
- common runtime anomalies are explicitly classified
- runtime/file mismatch no longer falls through as undefined behavior
- `tmux dead + running` no longer direct-jumps to failure; it must first classify into `abnormal_exit`
- RT-TERM-01 escalation uses reconcile rounds only and writes `terminal_source=runtime_inference`
- RT-TERM-02 dispatch/session creation failure writes `terminal_source=dispatch_failure`
- R9 mismatch family is split into index drift / state-reality divergence / terminal convergence anomaly
- post-terminal anomalies do not reopen or rewrite terminal truth

### Dependencies
- M1-01
- M1-02
- M1-04

### Notes/Risks
Keep this classification-oriented, not supervisor-heavy.
M1 explicitly excludes silent detection, auto-restart, tmux rebuild, prompt replay, watchdog supervision, and runtime metrics.

---

## M1-06 — Define Marker / Log Abnormal-Path Handling and Terminal Boundaries

### Goal
Handle missing, malformed, partial, or noisy output without heuristic drift.

### Scope
- define malformed marker and missing marker behavior
- define missing summary / partial summary behavior
- define protocol-boundary summary extraction direction
- define uncertain-terminal and no-marker classification behavior
- ensure finalize receives recognized terminal evidence instead of rediscovering broadly

### Inputs
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_CHECKPOINT_PROTOCOL.md`
- M1-04 outputs
- known tail-noise and malformed-output cases

### Outputs
- malformed-output handling rules
- terminal boundary rule set
- finalize terminal-input contract
- uncertain-terminal classification rule

### Acceptance
- summary cleanliness no longer depends on expanding heuristic skip lists
- missing or malformed terminal output becomes explicit classification instead of silent guesswork
- finalize input boundary is narrowed around recognized terminal evidence

### Dependencies
- M1-03
- M1-04
- M1-05

### Notes/Risks
This package is about boundary discipline, not parser cleverness.

---

## M1-07 — Make Finalize / Archive Re-entry-Safe and Convergent

### Goal
Ensure terminalization converges safely under repeated execution and recovery.

### Scope
- define side effects in finalize/archive
- add precondition and already-done checks where needed
- define repeated finalize behavior for same terminal evidence
- define archive convergence behavior
- ensure cleanup logic tolerates re-entry
- propagate `terminal_source` into archive

### Inputs
- `M1_THREE_SCRIPT_LOGIC_REDESIGN.md`
- `M1_CHECKPOINT_PROTOCOL.md`
- `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`
- M1-04 outputs
- M1-06 outputs

### Outputs
- finalize/archive side-effect table
- duplicate-effect prevention rules
- archive convergence rules
- finalize re-entry rule
- terminal-source propagation rule

### Acceptance
- repeated finalize with same recognized evidence converges to same terminal result
- repeated archive/cleanup does not fork truth or recreate active state
- recovery logic run twice does not make system state worse
- `pending` and `finalized` are both real durable intermediate states, not just artificial test presets
- `task_finalized` is emitted only on first crossing of the durable `finalized` boundary, not on later archive-convergence re-entry
- archive receives the same `terminal_source` decided at terminalization time

### Current status
- **Core contract already partially landed / verified early**
- `finalizeState` has been expanded into `pending -> finalized -> archived`
- fault-injection testing verified both `pending` recovery and `finalized` recovery as real runtime paths
- duplicate `task_finalized` emission on `finalized` re-entry was found and corrected
- remaining M1-07 work should now focus on documenting the side-effect table and checking for any remaining replay/idempotency tails, not on re-proving the already-verified core contract

### Dependencies
- M1-02
- M1-03
- M1-04
- M1-06

### Notes/Risks
This is a core M1 completion package, not optional polish.

---

## M1-08 — Add Schema Versioning and Compatibility Rules

### Goal
Provide a controlled evolution path for structured task files.

### Scope
- add `schema_version`
- define current version value
- define behavior for missing/older version
- align schema evolution with new checkpoint fields
- align schema evolution with `runtimeObservation` and `terminal_source`

### Inputs
- current task schema
- M1-03 outputs
- `TASK_STATE_SCHEMA.md`

### Outputs
- schema version update plan
- compatibility/read rule note

### Acceptance
- structured files include schema versioning
- behavior for absent/older schema is documented

### Dependencies
- M1-01
- M1-03
- M1-05

### Notes/Risks
Keep this lightweight and pragmatic.

---

## M1-09 — Formalize Pause / Resume Recovery Procedure

### Goal
Make it possible to recover current truth after interruption or delay without rereading everything manually.

### Scope
- define recovery read order
- define authority order across active index / task snapshot / archive / runtime check
- define active/completed/inconsistent classification flow
- define recovery when runtime and file state disagree
- define which mismatch classes may auto-repair and which are alert-only

### Inputs
- M1-01 outputs
- M1-05 outputs
- M1-07 outputs
- M1-08 outputs

### Outputs
- pause/resume recovery checklist
- recovery decision order
- inconsistency handling procedure
- repair-permission matrix

### Acceptance
- a human or script can resume current system understanding with a short deterministic procedure
- recovery no longer depends on rereading scattered artifacts ad hoc
- `active-tasks.json` drift can be repaired from stronger state
- terminal convergence anomalies are alert-only, not silently repaired

### Dependencies
- M1-01
- M1-05
- M1-07
- M1-08

### Notes/Risks
Keep this operational rather than essay-like.

---

## M1-10 — Build Regression Matrix and Failure Fixtures

### Goal
Prove M1 against realistic abnormal cases and architectural acceptance conditions.

### Scope
- define regression matrix
- define fixtures or fixture plan
- include file integrity, replay, runtime anomaly, marker anomaly, multi-round interaction, finalize re-entry, and archive re-entry scenarios

### Inputs
- outputs from M1-02 through M1-09
- B0 findings and real incidents

### Outputs
- M1 regression matrix
- abnormal-case fixtures or fixture plan
- pass/fail checklist for M1 exit

### Acceptance
- abnormal-path scenarios are explicitly covered
- a 3-round interaction case is included and verified against event history vs snapshot expectations
- finalize/archive re-entry is explicitly tested
- RT-TERM-01 abnormal-exit escalation is explicitly tested
- runtime terminal-source propagation is tested
- regression set is sufficient to support M1 completion judgment

### Dependencies
- M1-02
- M1-03
- M1-04
- M1-05
- M1-06
- M1-07
- M1-08
- M1-09

### Notes/Risks
Do not chase perfect coverage. Build a sharp, realistic baseline.

---

## 5. Suggested Tracking Fields

If these packages are tracked elsewhere, use a consistent minimum structure:
- Task ID
- Title
- Status (`todo`, `doing`, `blocked`, `done`)
- Owner
- Dependencies
- Deliverables
- Last updated
- Notes

Do not invent a second tracking taxonomy unless there is a strong reason.

---

## 6. M1 Completion Rule

M1 is complete only when:
- the architecture set is internally aligned,
- B0 remains the validated baseline reference,
- M1-01 through M1-10 are complete,
- outputs exist for each package,
- the system preserves multi-round observation history correctly,
- terminalization converges safely,
- runtime anomalies are classified before terminalization,
- runtime-driven terminalization remains whitelist-only,
- abnormal-path handling is covered by a realistic regression baseline.

---

## 7. One-Sentence Summary

This document turns the M1 architecture redesign into a controlled execution plan with stable package IDs, explicit dependencies, and implementation-facing outputs.
