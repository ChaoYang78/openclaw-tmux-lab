# B0 Baseline Retest Plan

Last updated: 2026-03-22 09:59 Asia/Shanghai

## Purpose
This document defines the baseline retest step that must happen before Milestone 1 hardening work begins.

Its purpose is simple:

> confirm the current real capability boundary of the system before changing the foundation.

This is not a hardening document.
This is not a future-design document.
This is a reality-check document.

---

# 1. Baseline Step Objective

The team must first answer:
- what the current system can still do today,
- which flows are genuinely stable,
- which flows only worked in prior sessions but are not yet trustworthy,
- what the current known weak points are.

The baseline step exists to prevent a common failure mode:
- writing better and better plans,
- while drifting away from the actual present state of the system.

---

# 2. Out of Scope

This step does **not** aim to:
- redesign the architecture
- harden the implementation
- fix every discovered problem immediately
- expand feature scope

Its job is only:
- re-test,
- record,
- classify,
- establish the real current baseline.

---

# 3. Retest Questions

B0 should answer these questions clearly:

1. Can the current mainline task lifecycle still run end-to-end?
2. Which lifecycle paths are currently confirmed working?
3. Which paths are only partially working?
4. Which paths are broken or uncertain?
5. Which artifacts are reliably produced?
6. Which runtime/state mismatches can already be observed?
7. Which issues should be carried into M1 as confirmed foundation work?

---

# 4. Retest Scope

## 4.1 Core lifecycle scope
Retest the current low-level execution substrate, including:
- dispatch
- worker/session spawn
- marker emission/detection
- reconcile
- finalize
- archive

## 4.2 Path coverage
The minimum practical path set should include:
- done path
- failed path
- needs_input path

## 4.3 Artifact coverage
Confirm whether these artifacts are produced correctly where expected:
- per-task state file
- active index entry/update
- marker spec file
- prompt file
- tmux runtime session
- pane log
- summary extraction result
- archive/history output

## 4.4 Runtime reality checks
Confirm current behavior for:
- live tmux session during active task
- post-completion session cleanup behavior
- task state vs tmux reality alignment

---

# 5. Retest Method

## 5.1 Use the current system as-is
The baseline retest should use the current implementation before new hardening changes are introduced.

## 5.2 Prefer representative real flows
Where practical, use representative real or near-real task flows rather than purely synthetic checks.

## 5.3 Record facts, not theories
During baseline retest, record:
- what happened
- what artifacts appeared
- what state changed
- what failed
- what remained ambiguous

Do not immediately convert observations into redesign discussion inside the same note.

## 5.4 Classify outcomes simply
Every retested item should be classified as one of:
- Confirmed Working
- Partially Working
- Broken
- Uncertain / Needs More Evidence

---

# 6. Retest Matrix

## B0-01 — Mainline Done Path

### Goal
Confirm current end-to-end behavior for a normal successful task.

### Observe
- task creation
- task state initialization
- worker/session spawn
- marker detection
- summary extraction
- finalize behavior
- archive behavior
- active index update
- tmux cleanup behavior

### Output classification
- Confirmed Working / Partially Working / Broken / Uncertain

---

## B0-02 — Failed Path

### Goal
Confirm current end-to-end behavior for an explicit failed task.

### Observe
- failed status detection
- summary behavior if applicable
- finalize/archive behavior
- active index removal/update
- tmux cleanup behavior

### Output classification
- Confirmed Working / Partially Working / Broken / Uncertain

---

## B0-03 — Needs Input Path

### Goal
Confirm current handling of a task that requires human input.

### Observe
- needs_input status detection
- summary/need text extraction
- task state after closure/transition
- whether active index and task file remain aligned
- current tmux/session behavior after needs_input

### Output classification
- Confirmed Working / Partially Working / Broken / Uncertain

---

## B0-04 — Artifact Integrity Check

### Goal
Confirm which expected artifacts are reliably generated and coherent.

### Observe
For each representative task run:
- per-task state file exists and is parseable
- active index is parseable and coherent
- marker spec exists if expected
- prompt file exists if expected
- pane log exists if expected
- archive/history artifact exists if expected

### Output classification
- Confirmed Working / Partially Working / Broken / Uncertain

---

## B0-05 — Runtime/State Alignment Check

### Goal
Confirm current alignment between tmux runtime reality and file state.

### Observe
- running task with live session
- completed task with dead/cleaned session
- unexpected mismatch if any exists
- orphan session if any exists

### Output classification
- Confirmed Working / Partially Working / Broken / Uncertain

---

## B0-06 — Re-entry Sanity Check

### Goal
Perform a light sanity check on repeated reconcile/finalize behavior before M1 hardening.

### Observe
- whether repeated reconcile produces obvious duplicate effects
- whether repeated finalize causes obvious archive/index inconsistency
- whether repeated inspection exposes known weak points immediately

### Output classification
- Confirmed Working / Partially Working / Broken / Uncertain

### Note
This is not the full idempotency test program. It is only a baseline sanity check.

---

## B0-07 — Multi-round Interaction Visibility Check

### Goal
Confirm that a longer-running task with multiple interaction rounds can be observed externally through logs, events, and state transitions.

### Observe
- a single task emits at least 3 distinct interaction rounds
- each round is externally visible from the log layer
- reconcile can repeatedly read the evolving evidence without collapsing it into a single opaque state
- event history preserves the interaction progression rather than only the last visible snapshot
- task state remains coherent while the worker stays alive across rounds
- the task can still close cleanly after the interaction rounds complete

### Output classification
- Confirmed Working / Partially Working / Broken / Uncertain

### Note
This check exists because single-shot `needs_input` is too weak a proxy for future real development work. The system must demonstrate that multi-round interaction remains visible and traceable from the outside.

---

# 7. Required Baseline Outputs

The baseline step should produce three concrete outputs.

## 7.1 Baseline retest report
A concise report of what was re-tested and what happened.

## 7.2 Current capability summary
A short summary answering:
- what definitely works now
- what partially works now
- what is known weak now

## 7.3 M1 carry-forward issue list
A distilled list of confirmed foundation issues that should feed directly into Milestone 1 work.

---

# 8. Suggested Report Structure

The retest report should stay compact and use this structure:

## Section A — Tested paths
- done path
- failed path
- needs_input path
- artifact integrity
- runtime/state alignment
- re-entry sanity

## Section B — Confirmed working
Short bullet list.

## Section C — Confirmed weak points
Short bullet list.

## Section D — Uncertain items
Short bullet list.

## Section E — M1 carry-forward items
Only issues that clearly belong to foundation hardening.

---

# 9. Completion Criteria for B0

B0 should be treated as complete only when:
- the main current lifecycle has been re-tested,
- the three core paths (done/failed/needs_input) have been classified,
- artifact integrity has been checked,
- runtime/state alignment has been checked,
- a concise baseline report exists,
- M1 inputs are based on this retest rather than memory alone.

---

# 10. Relationship to Milestone 1

B0 is a required pre-step.
It is not a substitute for Milestone 1.

Relationship:
- B0 tells us what the system can currently do
- M1 hardens the foundation based on that verified baseline

A key M1 design direction already agreed:
- outer reconcile/state reading should stay relatively simple
- robustness should be invested more heavily in worker-side status output and its abnormal branches
- especially around worker non-response, missing final status, incomplete output, and missing summary/need payload cases

In short:
- first re-test reality
- then harden the foundation
- then evolve upward

---

# 11. One-Sentence Summary

B0 exists to make sure Milestone 1 begins from verified present reality rather than from stale assumptions, memory, or document momentum.
