# M1 Three-Script Architecture Review Packet

Last updated: 2026-03-22 15:55 Asia/Shanghai
Status: draft for external architecture review

## Purpose
This packet is for external architecture review of the current low-level execution loop centered on three scripts:
- `orchestrator/scripts/task-state.py`
- `orchestrator/scripts/reconcile-tasks.sh`
- `orchestrator/scripts/finalize-task.sh`

The goal is not code-style review.
The goal is to review whether the current logic model is sound enough to support M1 hardening.

---

# 1. Executive Conclusion

## Top-level judgment
The current system already has a usable execution loop, but the logic boundary between **state**, **evidence**, and **finalized result** is still blurred.

That blur now shows up in three concrete ways:
1. **multi-round interaction is visible in raw logs but not durably represented in machine-readable history**
2. **`reconcile` is doing both observation and partial interpretation/state progression with thin memory of what it has already seen**
3. **`finalize` still acts partly as parser, partly as closer, and its summary boundary is not yet logically crisp**

So the core issue is not “three scripts have some bugs”.
The core issue is:

> the three-script loop does not yet have a fully explicit model for what belongs to raw evidence, what belongs to current state, and what belongs to final persisted outcome.

---

# 2. System Under Review

## Current three-script loop

### A. `task-state.py`
Current role in practice:
- create per-task state
- mirror task state into `active-tasks.json`
- append event lines
- archive completed task into history and remove active copy

### B. `reconcile-tasks.sh`
Current role in practice:
- normalize active tasks
- inspect current log + tmux runtime
- infer status / phase / needs_input / finalization trigger
- write state updates
- append selected events
- invoke finalize when terminal condition is detected

### C. `finalize-task.sh`
Current role in practice:
- resolve task from active index
- parse final summary / needs_input / exit code from log
- write terminal task state
- emit final summary event
- kill tmux session
- archive task

---

# 3. Logic Problem Statement

## 3.1 What is going wrong conceptually
The current implementation does not fully separate these four layers:

1. **Raw evidence**
   - pane log
   - tmux liveness
   - worker output markers

2. **Process history**
   - event log of what the orchestrator observed and when

3. **Current state snapshot**
   - per-task JSON
   - active index summary view

4. **Terminal frozen result**
   - archived history file for completed task

The current loop partly mixes them:
- logs are used both as raw evidence and as implicit process history
- task JSON stores only the latest `needsInput`, which collapses process history into a final snapshot
- events are appended, but only when certain state transitions happen, so repeated or multi-round interaction may be underrepresented
- finalize re-parses logs again and can absorb shell tail noise that should not belong to terminal summary

## 3.2 Why this matters now
This was tolerable when testing single-shot done/failed/needs_input.
It becomes structurally important once tasks are longer-running and interactive.

In B0-07, a synthetic task emitted three distinct `NEEDS_INPUT` rounds and then completed successfully.
Observed result:
- raw log preserved all three rounds clearly
- task state preserved only the latest `needsInput`
- event history preserved only one `needs_input_detected` event
- final summary was contaminated by post-task shell/zsh tail output

This proves the problem is architectural, not cosmetic.

---

# 4. Proposed Logical Model

## 4.1 Responsibility split

### Layer 1 — Raw Evidence
Authoritative for:
- what the worker actually emitted
- whether tmux session is alive
- whether terminal markers exist

Artifacts:
- pane log
- tmux runtime reality

### Layer 2 — Process History
Authoritative for:
- what the orchestrator observed
- what transitions it recognized
- what interaction rounds were externally acknowledged

Artifacts:
- event JSONL

### Layer 3 — Current State Snapshot
Authoritative for:
- what the system currently believes the task state is now

Artifacts:
- per-task JSON
- active index as derived current-view index

### Layer 4 — Final Frozen Result
Authoritative for:
- terminal task snapshot at close time
- terminal summary / error / exit code
- terminal last-known interaction snapshot if intentionally retained

Artifacts:
- archived task JSON in history

---

## 4.2 Script boundary proposal

### `task-state.py`
Should be a **state/event persistence tool**, not a policy engine.

It should:
- safely write structured task state
- safely update active index
- append events
- archive terminal snapshot

It should not:
- decide interpretation rules
- parse logs
- infer interaction rounds

### `reconcile-tasks.sh`
Should be an **observation + classification layer**.

It should:
- inspect tmux/runtime/log evidence
- decide current classification
- decide whether new process-history events need to be appended
- decide whether terminal closure should be triggered

It should not:
- silently collapse multi-round interaction into one event because state happened to already be `needs_input`
- rely on “status changed only once” as the sole trigger for interaction history emission

### `finalize-task.sh`
Should be a **terminalization layer**.

It should:
- resolve the final terminal state from already recognized terminal evidence
- extract terminal payloads within strict boundaries
- persist final task snapshot
- cleanup runtime
- archive

It should not:
- act as a broad fallback parser for ambiguous process history
- absorb post-task shell/TUI noise into summary

---

# 5. Concrete Architecture Questions

## Q1. Where should multi-round interaction history live?
Current options:
- only in raw logs
- event history only
- task state only
- both event history and latest state snapshot

Current recommendation:
- **raw log** = full raw evidence
- **event history** = durable machine-readable progression of each externally recognized round
- **task state** = latest snapshot only (e.g. latest `needsInput`, current phase, current status)

This gives a clean split:
- event history keeps process progression
- state keeps current truth snapshot

Open review question:
- Is this the right split, or should archived history also carry an interaction-round summary field?

---

## Q2. What should trigger `needs_input_detected` events?
Current behavior in reconcile:
- only emits `needs_input_detected` when status changes into `needs_input`

Observed weakness:
- if task remains `needs_input`, later rounds are invisible at event level

Possible better rule:
- emit a new `needs_input_detected` event whenever newly observed needs-input evidence differs from the last emitted needs-input evidence for that task
- do not require status transition as the only trigger

Open review question:
- Should this use exact evidence comparison, derived interaction sequence number, log offset checkpoint, or another mechanism?

---

## Q3. How should `reconcile` remember what it has already seen?
Current behavior:
- stateless scan of current log + current task snapshot
- little durable memory of which evidence has already been consumed into event history

This creates risk for:
- duplicate event emission
- under-emission
- inconsistent handling under repeated reconcile

Potential directions:
1. keep last-consumed evidence fingerprints in task state
2. keep last-processed log offset in task state
3. keep last-emitted marker fingerprints only for interaction/final markers
4. use event history as recovery source and compute last-seen evidence from there

Open review question:
- Which approach is simplest while preserving idempotency and explainability?

---

## Q4. What is the exact boundary rule for summary extraction?
Current weakness:
- even with deterministic markers, final summary extraction can overrun into shell tail output after task closure

Required logical rule:
- summary must stop at the logical end of the summary marker payload, not at “whenever the parser later encounters something that looks different enough”

Potential direction:
- treat `SUMMARY` as a bounded marker payload with explicit closure and no fallback concatenation past the marker end
- if marker is line-wrapped, join only lines that are provably part of the same wrapped payload; do not cross into worker exit line / shell prompt / TUI footer

Open review question:
- What is the cleanest deterministic boundary rule here without reintroducing fragile heuristics?

---

## Q5. What belongs in archived history?
Current history file includes:
- final status
- final summary
- latest needsInput snapshot
- full marker metadata
- runtime metadata

Open issue:
- if multi-round interaction matters, is “latest `needsInput` only” enough in archive?

Possible answer:
- yes, if event history is authoritative for process progression and archive is terminal snapshot only

Alternative answer:
- archive should also include a compact interaction summary list or count

Open review question:
- What terminal archive shape best balances clarity, compactness, and recoverability?

---

# 6. Current Failure Modes Seen in Code

## 6.1 `task-state.py`
### Observed logic weaknesses
- direct JSON overwrite via `write_text` is not atomic
- active index update is read-modify-write without locking
- event appends are cheap but there is no support for dedupe metadata or consumed-evidence checkpoints
- archive removes task from active index but does not explicitly encode schema/version or progression metadata policy

### Architecture significance
`task-state.py` is currently persistence glue, but M1 needs it to become explicit structured persistence with safe-write semantics and clearer state/event contracts.

---

## 6.2 `reconcile-tasks.sh`
### Observed logic weaknesses
- normalization pre-pass rewrites active/task state directly and may mask consistency issues rather than classify them
- event emission is coupled to state transitions (`PREV_STATUS != STATUS`) more than to newly observed evidence
- repeated `needs_input` rounds are therefore underrepresented
- status/phase inference mixes runtime observation with repair/defaulting behavior
- finalization trigger is tied to current classification but not to a formally defined consumed-evidence model

### Architecture significance
`reconcile` is currently both observer and partial repair engine. M1 should clarify whether it is:
- observer/classifier only, or
- observer/classifier + limited repair actor

---

## 6.3 `finalize-task.sh`
### Observed logic weaknesses
- re-parses log for summary payload independently of reconcile
- summary extraction still contains heuristic concatenation logic
- closure boundary is not strict enough, so shell tail output can leak into summary
- finalization depends on resolving the task again from active index rather than from a more explicit handoff contract

### Architecture significance
`finalize` currently mixes terminal state persistence with parser fallback logic. M1 should make it a stricter terminalization step with smaller parsing responsibility.

---

# 7. Proposed Review Frame for External Architect

Please review this system using the following frame.

## A. Boundary review
- Are the three script boundaries logically correct?
- Is the proposed split between raw evidence / process history / state snapshot / final frozen result sound?

## B. Interaction-history review
- Where should multi-round interaction progression be durably represented?
- Is event history + latest state snapshot the right combination?

## C. Idempotency review
- What is the simplest robust mechanism for ensuring repeated reconcile/finalize does not duplicate or collapse evidence incorrectly?

## D. Summary-boundary review
- What deterministic rule should govern final summary extraction so shell/TUI tail noise cannot leak in?

## E. Archive-shape review
- Should archive remain terminal snapshot only, or carry compact interaction progression metadata too?

---

# 8. Reviewer Questions (Direct)

1. Do you agree that the core problem is a blurred model between evidence, history, state, and terminal result?
2. Do you agree that multi-round interaction progression should be preserved primarily in event history, while task JSON remains latest snapshot?
3. What is the cleanest idempotent mechanism for “newly seen interaction round” detection?
4. Should `reconcile` keep consumed-evidence checkpoints in task state, or derive them from event history?
5. Should `finalize` trust already-detected terminal evidence from reconcile more strictly instead of reparsing broadly from the log?
6. What archive shape would you recommend for balancing compactness vs recoverability?
7. What is the minimum change set that preserves architectural clarity without overengineering M1?

---

# 9. Suggested M1 Focus Based on This Review Packet

## M1-03
Clarify runtime observation model for longer-running interactive tasks.

## M1-04
Define durable machine-readable representation for multi-round interaction and strict terminal payload boundaries.

## M1-05
Define idempotent evidence-consumption rules so repeated reconcile/finalize converges safely.

---

# 10. One-Sentence Summary

The three-script loop is already operational, but M1 must turn it from a loosely coupled parser-state-closer chain into a system with explicit boundaries between evidence, history, current state, and terminal result.
