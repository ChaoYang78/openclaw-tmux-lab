# M1 Runtime / tmux Anomaly Classification

Status: Implemented protocol baseline, regression-covered  
Updated: 2026-03-24 Asia/Shanghai

---

## 1. Purpose

This document defines the M1-05 protocol boundary for runtime / tmux anomaly classification.

Its purpose is to prevent `reconcile` from drifting back into a guess-heavy inference engine.

The project has already corrected the main task protocol from status-diff driven behavior toward evidence-consumption driven behavior. M1-05 is the next step: make runtime observations explicit, classify anomalies clearly, and define exactly when runtime facts may and may not mutate task state.

This document therefore does four things:
1. records the current runtime observation surface
2. defines the accepted anomaly classification matrix
3. freezes the protocol rules for runtime-driven escalation and authority ordering
4. defines what M1-05 explicitly does **not** include

---

## 2. Core Framing

### 2.1 Runtime observation is not terminal truth by default

Runtime facts such as tmux disappearance, trust prompt appearance, or cleanup leftovers first enter the system as **runtime observations**.

They do **not** become terminal truth unless the protocol explicitly allows it.

### 2.2 Classification before terminalization

The governing rule for M1-05 is:

> classify runtime anomalies first, then terminalize only by explicit whitelisted rules.

This is the main correction to the older implicit behavior where `tmux dead + task still running` was directly pushed into `failed/finalizing`.

### 2.3 Terminal evidence outranks runtime implication

If protocol-defined terminal evidence has already been recognized and checkpoint-confirmed, that evidence wins over weaker runtime implication.

Runtime disappearance does not override checkpoint-confirmed terminal truth.

### 2.4 M1-05 is a classification protocol, not a supervisor system

M1-05 defines:
- runtime anomaly vocabulary
- authority-aware mismatch handling
- bounded escalation rules

M1-05 does **not** introduce a heavyweight worker supervisor.

---

## 3. Current Runtime Observation Surface

At present, the runtime observation surface is intentionally narrow.

### 3.1 Signals currently observed

Current scripts observe mainly:
- whether `tmux has-session -t <session>` succeeds
- whether worker logs contain protocol markers
- whether the Codex trust prompt appears
- whether finalize cleanup can still find the tmux session

### 3.2 Signals not yet modeled

The current system does **not** model:
- pane process inspection
- worker PID lifecycle
- heartbeat from worker process
- wall-clock health scoring
- runtime metrics aggregation
- watchdog-style supervision

### 3.3 Design consequence

Because runtime observation is sparse, M1-05 should stay narrow:
- explicit classification
- bounded state mutation
- no speculative health engine

---

## 4. Current Implemented Runtime Behavior

This section records the current implementation surface that M1-05 must normalize.

### 4.1 Spawn path

`spawn-agent.sh` currently does the following:
- initialize task snapshot as `status=queued`, `phase=dispatching`
- create tmux session
- attach pane pipe to log file
- update task to `status=running`, `phase=booting`
- emit `session_started`
- for non-Codex workers, move phase to `executing`

Implication:
- `dispatching`, `booting`, and `executing` already exist as runtime-facing phases
- dispatch failure exists operationally, but was not yet fully normalized into protocol form

### 4.2 Trust prompt path

`reconcile-tasks.sh` recognizes the Codex trust prompt by log content.
When seen while tmux is alive and not already confirmed, it:
- sets `phase=trust_prompt`
- emits `trust_prompt_detected`
- auto-confirms via `tmux send-keys ... Enter`
- appends a confirmation line to the log
- emits `trust_prompt_confirmed`
- moves phase to `executing`

Implication:
- `trust_prompt` is already a real runtime sub-state

### 4.3 Legacy strong inference branch

The older implementation included this branch:
- if `tmux_alive == false`
- and current task status is `running`
- and no marker-based terminal / needs_input path won first
- then push task to:
  - `status=failed`
  - `phase=finalizing`
  - note similar to `tmux session exited unexpectedly`

M1-05 replaces this direct jump with a bounded abnormal-exit protocol.

### 4.4 Finalize cleanup path

`finalize-task.sh` currently:
- writes durable terminal state
- attempts to kill the tmux session
- may emit cleanup-side events if session is already absent
- archives the task afterward

Implication:
- finalize cleanup anomalies must be represented separately from terminal truth

---

## 5. Accepted Protocol Principles

The following principles are now treated as accepted protocol direction.

### Principle 1 — Runtime observation ≠ terminal truth

Runtime observation may drive classification.
It may drive terminalization only through explicit whitelisted rules.

### Principle 2 — Runtime-driven terminalization is whitelist-only

M1 accepts only a narrow explicit whitelist of runtime-driven terminalization rules.
No other runtime anomaly may silently become terminal truth.

### Principle 3 — Anomaly escalation must be bounded

If a runtime anomaly may upgrade into stronger state mutation, the upgrade must be bounded by explicit protocol conditions.

For M1, bounded escalation for abnormal exit uses **reconcile round counting**, not wall-clock time.

### Principle 4 — Authority is lifecycle-aware

Authority is not a single static order across all moments.
It depends on whether the task is active, finalizing, or already archived.

### Principle 5 — Cleanup/orphan anomalies are orthogonal to terminal truth

Cleanup or orphan runtime artifacts do not reopen archived truth and do not rewrite terminal truth.

### Principle 6 — Active index is always derived

`active-tasks.json` is never stronger than durable per-task state.
It may drift and may be repaired, but it is not authority.

---

## 6. Lifecycle Stages and Authority Model

### 6.1 Lifecycle stage definitions

#### Active
A task is in the **active** stage when:
- `status ∉ {done, failed}`
- or `finalizeState` is null / absent

#### Terminalizing
A task is in the **terminalizing** stage when:
- `status ∈ {done, failed}`
- and `phase = finalizing`
- and archive does not exist

#### Terminal complete
A task is in the **terminal complete** stage when:
- `history/<taskId>.json` exists

### 6.2 Authority by lifecycle stage

#### Active stage
1. per-task snapshot
2. runtime observation
3. active index

#### Terminalizing stage
1. per-task snapshot
2. runtime observation
3. active index

Archive is not expected to exist here. If it appears, that becomes part of mismatch / anomaly analysis rather than a normal authority handoff.

#### Terminal complete stage
1. archive snapshot
2. per-task snapshot (reference only)
3. runtime observation
4. active index

### 6.3 Important rule

`active-tasks.json` is always a derived view and may be repaired from stronger durable state.

---

## 7. Snapshot Additions and Protocol Fields

M1-05 introduces or freezes the following protocol fields.

### 7.1 New phase enum
- `abnormal_exit`

### 7.2 New snapshot subtree
- `runtimeObservation`

This subtree is parallel to `consumedEvidence`.
It does **not** participate in evidence fingerprint calculation.

### 7.3 New runtime observation field
- `runtimeObservation.abnormalExit.consecutiveRounds`

Meaning:
- integer count of consecutive reconcile rounds in which abnormal exit is observed

### 7.4 New terminal source field
- `terminal_source`

Accepted enum values:
- `protocol_evidence`
- `runtime_inference`
- `dispatch_failure`

Write timing:
- write to per-task snapshot at terminal decision time
- copy into archive at archive materialization time
- snapshot is the authority at decision time; archive is the durable terminal-complete materialization

### 7.5 New config items
- `abnormal_exit_max_rounds` (default: `3`)
- `cleanup_grace_rounds` (default: `5`)

---

## 8. Event Types Introduced / Frozen by M1-05

### 8.1 Runtime abnormal exit event chain

The abnormal-exit escalation path uses a three-step event chain:

1. `runtime_abnormal_exit_detected`
   - emitted on first observation when consecutiveRounds moves from `0` to `1`

2. `runtime_abnormal_exit_persisted`
   - emitted on later reconcile rounds when abnormal exit is still observed and consecutiveRounds increments further

3. `runtime_exit_promoted_to_failure`
   - emitted when consecutiveRounds reaches `abnormal_exit_max_rounds` and RT-TERM-01 upgrades to terminal failure

### 8.2 Existing runtime events retained

The following existing runtime-adjacent events remain valid where applicable:
- `session_started`
- `trust_prompt_detected`
- `trust_prompt_confirmed`

M1 does not require a broader runtime event family beyond what is needed for the accepted anomaly protocol.

---

## 9. Accepted Runtime / tmux Classification Matrix

## R1 — Dispatch failure

### Trigger shape
- task initialized or dispatch attempted
- tmux session creation fails
- or startup cannot proceed because session ownership / startup contract is already broken

### Classification
- class: `dispatch_failure`
- terminal source: `dispatch_failure`

### Handling
- explicit failure path
- should not remain ambiguously queued / dispatching

### Notes
R10 session collision is treated as a subtype of dispatch failure, not as a recoverable attach/claim flow.

---

## R2 — Booting normally

### Trigger shape
- tmux session exists
- task just started
- no trust prompt / marker / stable executing evidence yet

### Classification
- class: `booting`
- nature: normal transient runtime phase

### Handling
- no anomaly event required by default

---

## R3 — Trust prompt waiting

### Trigger shape
- tmux alive
- Codex trust prompt appears in log

### Classification
- class: `trust_prompt`
- nature: actionable runtime sub-state

### Handling
- keep current model
- remains a valid classified runtime state

---

## R4 — Alive but silent / stalled

### M1 decision
M1 does **not** implement silent detection.

### Consequence
- no `executing_silent` phase is introduced in M1
- no silence threshold logic is delivered in M1
- the concept may be reserved for later milestones, but not activated here

---

## R5 — Runtime dead, terminal evidence already recognized

### Trigger shape
- tmux session no longer exists
- checkpoint-confirmed terminal evidence already exists

### Classification
- class: `terminal_observed_runtime_dead`
- nature: terminal convergence case

### Handling
- terminal evidence drives convergence
- runtime disappearance does not override already-confirmed terminal truth

---

## R6 — Runtime dead, no terminal evidence

### Trigger shape
- tmux session no longer exists
- task snapshot still implies active execution
- no recognized terminal marker
- no recognized needs_input marker

### Accepted protocol split

#### R6a — `abnormal_exit`
First classified abnormal state.

Handling:
- keep `status=running`
- set `phase=abnormal_exit`
- initialize or increment `runtimeObservation.abnormalExit.consecutiveRounds`
- emit:
  - `runtime_abnormal_exit_detected` on first observation
  - `runtime_abnormal_exit_persisted` on subsequent observations

#### R6b — RT-TERM-01 escalation
Whitelisted runtime-driven terminalization rule.

Rule:
- if task remains in `abnormal_exit`
- and `consecutiveRounds >= abnormal_exit_max_rounds`
- and no protocol terminal evidence has appeared
- then promote to terminal failure

Effects:
- set terminal failure path
- emit `runtime_exit_promoted_to_failure`
- write `terminal_source=runtime_inference`

### Important rule
R6b escalation is **mandatory once the threshold is met**.
It is not optional policy drift.

### Reference implementation shape
Legacy direct jump:

```python
elif not tmux_alive and item.get('status') == 'running':
    desired_status = 'failed'
    desired_phase = 'finalizing'
```

Required protocol-aligned shape:

```python
if current_phase == 'abnormal_exit' and abnormal_rounds >= MAX_ABNORMAL_ROUNDS:
    # RT-TERM-01: promote to terminal failure
    desired_status = 'failed'
    evidence['terminalSource'] = 'runtime_inference'
elif current_phase != 'abnormal_exit':
    # first observation: classify, do not terminalize
    desired_status = 'running'
    desired_phase = 'abnormal_exit'
```

---

## R7 / R8 — Post-terminal anomaly family

R7 and R8 are normalized into a shared family:
- family: `post_terminal_anomaly`

### Subtypes
- `cleanup_incomplete`
- `orphan_artifact`

### Rule
Post-terminal anomalies:
- do not reopen archived tasks
- do not rewrite terminal truth
- do not change `terminal_source`
- are tracked as orthogonal cleanup / audit anomalies

---

## R9 — Structured mismatch family

R9 is split into three explicit subtypes.

### R9a — `index_drift`
Definition:
- `active-tasks.json` and per-task snapshot disagree on existence or indexable fields

Repair policy:
- auto-repair allowed
- stronger durable state may overwrite active index

### R9b — `state_reality_divergence`
Definition:
- snapshot `status/phase` and tmux runtime reality contradict each other

Implemented minimal handling:
- active-state contradiction with tmux absent is first classified into `running + abnormal_exit`
- `state_reality_divergence` event is recorded alongside the runtime abnormal-exit path
- if tmux runtime later reappears while snapshot remains `abnormal_exit`, reconcile may resolve back to `running + executing`

Repair policy:
- limited automatic handling allowed
- may classify into `abnormal_exit`
- may resolve `abnormal_exit -> executing` when runtime reality returns
- may **not** directly terminalize unless a whitelisted runtime terminalization rule applies

### R9c — `terminal_convergence_anomaly`
Definition:
- terminal information differs across durable persistence locations
- example: snapshot/archive disagree on terminal status or `terminal_source`

Implemented minimal handling:
- reconcile performs an audit-only comparison when both residual snapshot and archive exist
- mismatch is recorded as `terminal_convergence_anomaly`
- event payload includes per-field mismatch detail

Repair policy:
- no automatic repair
- alert + audit only
- do not rewrite residual snapshot truth
- do not rewrite archived truth

---

## R10 — Concurrent session collision

### Trigger shape
- dispatch encounters an already-existing conflicting tmux session
- ownership cannot be safely claimed by current task contract

### Classification
- class: `dispatch_failure.session_collision`
- terminal source: `dispatch_failure`

### Handling
- fail directly
- do not claim / attach existing session

### Authority note
Binding-key authority order:
1. `taskId`
2. `markerNonce`
3. `tmuxSession`

---

## 10. Runtime-Driven Terminalization Whitelist

M1 allows only the following runtime-driven terminalization rules.

### RT-TERM-01
Condition:
- task in `abnormal_exit`
- no protocol terminal evidence
- `runtimeObservation.abnormalExit.consecutiveRounds >= abnormal_exit_max_rounds`

Terminal path:
- `failed`

terminal_source:
- `runtime_inference`

### RT-TERM-02
Condition:
- dispatch-stage tmux/session creation failure

Terminal path:
- `failed`

terminal_source:
- `dispatch_failure`

### Negative rule
No other runtime anomaly may directly drive terminalization in M1.

---

## 11. Snapshot / Archive Conflict Rules

### 11.1 Normal transitional dual presence
If snapshot and archive both exist briefly and terminal information matches, this is **not** by itself an anomaly.

### 11.2 Orphan snapshot
If archive exists and snapshot remains beyond cleanup grace window, classify as post-terminal anomaly / orphan artifact.

### 11.3 Terminal information disagreement
If snapshot and archive disagree on terminal status or `terminal_source`, classify as `R9c terminal_convergence_anomaly`.

Handling:
- strong alert
- no automatic repair

---

## 12. Immediate Implementation Boundaries

M1-05 implementation should now follow the protocol above.

### Implemented baseline in current repo
- `abnormal_exit` phase added and used by reconcile
- `runtimeObservation` subtree added with abnormal-exit round tracking
- bounded abnormal-exit round counting implemented
- old direct runtime-death-to-failure branch replaced with R6a → RT-TERM-01 flow
- `terminal_source` written at terminal decision time and retained into archive
- R9 mismatch handling minimally implemented:
  - R9a `index_drift` repair
  - R9b `state_reality_divergence` classification / recovery-to-executing
  - R9c `terminal_convergence_anomaly` audit-only detection
- post-terminal anomalies normalized to family + subtype
- regression coverage exists in `scripts/run-m1-05-regression.sh`

### Not allowed implementation drift
- reintroducing direct unbounded runtime death → failure shortcut
- inventing additional runtime-driven terminalization rules outside whitelist
- adding silent-timeout failure behavior in M1
- quietly turning M1 into worker supervision / restart logic

---

## 13. Explicit M1-05 Non-Goals

M1-05 explicitly does **not** include:
- automatic worker restart
- automatic tmux session rebuild
- automatic prompt replay
- watchdog / daemon-style runtime supervision
- silence-based active probing
- automatic reopen of archived tasks
- cross-task anomaly correlation
- runtime metric collection / aggregation

---

## 14. One-Sentence Summary

M1-05 defines a narrow, authority-aware runtime anomaly protocol in which runtime facts are classified first, terminalization is allowed only by explicit whitelist rules, and cleanup/orphan anomalies remain orthogonal to terminal truth.
