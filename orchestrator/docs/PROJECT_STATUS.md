# Project Status / Handoff

Last updated: 2026-03-24 14:45 Asia/Shanghai

## Project scope
This is a formal development project for a tmux-based multi-worker orchestrator.
Current focus is no longer just "make task completion work once", but to build toward a higher-level, more robust orchestration capability for real development workflows.

---

## What this phase accomplished

### 1. Completion protocol was redesigned from heuristic parsing to deterministic task-scoped markers
Previous problem:
- Reconcile/finalize originally depended on loose log parsing heuristics.
- Real Codex output in tmux/TUI format caused ambiguity.
- Looser regex fixes created false matches against prompt/instruction text.

Architectural decision:
- Stop patching heuristics.
- Introduce task-scoped nonce-based completion markers.
- Store exact marker values in task state / marker spec file, not inline in prompt text.

Canonical V2 markers:
- `:::OPENCLAW::{NONCE}::STATUS::DONE:::`
- `:::OPENCLAW::{NONCE}::STATUS::FAILED:::`
- `:::OPENCLAW::{NONCE}::SUMMARY::{text}:::`
- `:::OPENCLAW::{NONCE}::NEEDS_INPUT::{text}:::`

Reference spec:
- `orchestrator/TASK_PROTOCOL.md`

### 2. Core implementation refactor completed
Main files refactored in this phase:
- `scripts/task-state.py`
- `scripts/dispatch-task.sh`
- `scripts/spawn-agent.sh`
- `scripts/reconcile-tasks.sh`
- `scripts/finalize-task.sh`
- `TASK_PROTOCOL.md`

Core result:
- Reconcile/finalize now primarily consume task-scoped markers from task JSON.
- The system is protocol-first, state-centric, and deterministic.

### 3. Main-line regression passed
Regression validated all three paths:
- `done`
- `failed`
- `needs_input`

This confirmed that the V2 deterministic marker protocol works in normal paths.

### 4. Real Codex stuck-running / stuck-booting main issue was cleared
After baseline cleanup and retest:
- A fresh real Codex task successfully dispatched
- Reconcile detected completion
- Finalize archived task
- Active index returned to empty

Conclusion:
- The earlier main issue of "real Codex task stuck in running/booting and not closing" did **not** reproduce after the V2 protocol refactor and cleanup.
- Main task lifecycle is currently working end-to-end.

### 5. Real Codex summary contamination was diagnosed and patched
A follow-up issue appeared after the main lifecycle passed:
- `SUMMARY` extraction for real Codex was polluted by tmux/TUI UI fragments.
- The summary marker payload could be split across lines.
- Codex UI prompt/status-bar text could leak into the extracted summary.

Fix applied in `scripts/finalize-task.sh`:
- Reassemble wrapped summary payload lines
- Stop when next OpenClaw marker is encountered
- Strip common Codex TUI noise patterns such as:
  - `› ... @filename`
  - model/status-bar residue like `gpt-... default · 100% left · ...`
- Normalize whitespace

Validated result:
- Historical replay case produced a clean summary
- Fresh real Codex retest also produced a clean summary

Current conclusion:
- Summary extraction is now good enough for current real Codex usage.

---

## Important bugs discovered during this phase

### A. `active-tasks.json` race condition remains a real issue
During cleanup, `active-tasks.json` was found corrupted as concatenated JSON arrays.
This exposed a real concurrency/race-condition problem in task index writing.

Impacted area:
- likely `task-state.py` index writing / ensure-task-index / write-json path

Observed consequence:
- concurrent finalize/archive operations can corrupt the active index

Current state:
- baseline was manually repaired
- active index was rebuilt cleanly
- stale tasks were archived
- **the underlying write race is still a real bug unless separately fixed/hardened**

This is still an engineering risk even though the task lifecycle now works in clean runs.

### B. There may still be broader TUI/log-shape edge cases
Although current real Codex summary contamination was patched successfully, more UI variants may exist.
What is fixed now is the observed real sample class, not a proof of universal correctness for all future terminal rendering patterns.

---

## Current state summary

### Working now
- V2 deterministic marker protocol
- task-scoped marker generation
- prompt/spec separation
- done/failed/needs_input detection
- real Codex end-to-end completion flow
- summary extraction for observed Codex TUI cases
- baseline cleanup and archive recovery

### Known risks still present
- active index concurrent write corruption (`active-tasks.json` race)
- future unobserved terminal/TUI formatting edge cases
- orchestration capability is still low-level; not yet a mature higher-level workflow skill

---

## Recommended next phase
The next phase should move upward in abstraction.

### Immediate next engineering priority
1. **Harden state/index persistence**
   - Fix concurrent write corruption in active task index
   - Prefer atomic write + replace and/or file locking
   - Ensure finalize/archive/reconcile cannot interleave into malformed JSON

2. **Add stronger regression coverage**
   - multi-task concurrent finalize/archive
   - repeated reconcile loops
   - mixed worker modes (Codex / Claude / demo)
   - summary and needs_input extraction under wrapped terminal output

3. **Define higher-level orchestration skill requirements**
   The next real project milestone is not another parsing patch.
   It is to design a higher-level development orchestration capability, such as:
   - task decomposition
   - multi-role execution planning
   - worker selection policy
   - routing by task type / risk / repo scope
   - richer state transitions for real dev workflows
   - better handoff / retry / escalation model

### Product-level next step
Build toward a higher-level **development task orchestration skill**, not just a tmux runner.
This means the orchestrator should eventually support:
- broader task classes
- more execution scenarios
- more explicit workflow semantics
- more robust multi-step development coordination

In short:
> This phase stabilized the low-level completion protocol.
> The next phase should raise the system into a more capable development orchestration layer.

---

## Suggested next-session startup checklist
When resuming work next time:

1. Read this file first:
   - `orchestrator/docs/PROJECT_STATUS.md`

2. Re-read the frozen runtime protocol and state model:
   - `orchestrator/docs/M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md`
   - `orchestrator/docs/TASK_STATE_SCHEMA.md`
   - `orchestrator/TASK_PROTOCOL.md`

3. Reconfirm regression baseline before editing runtime logic:
   - `orchestrator/scripts/run-m1-05-regression.sh`

4. Inspect current implementation surfaces:
   - `orchestrator/scripts/reconcile-tasks.sh`
   - `orchestrator/scripts/finalize-task.sh`
   - `orchestrator/scripts/task-state.py`

5. Inspect operator / observation surfaces if the next work touches visibility or recovery:
   - `orchestrator/scripts/list-tasks.sh`
   - `orchestrator/scripts/capture-status.sh`
   - `orchestrator/scripts/recover-orphans.sh`

6. Then choose the next workstream explicitly from the stabilized baseline:
   - **Path A:** continue M1 work beyond runtime anomaly classification
   - **Path B:** harden remaining persistence / recovery / operator surfaces
   - **Path C:** only after A/B, move upward into higher-level orchestration behavior

Recommended default next branch:
- **Path A or B**, depending on whether the next gap is protocol-adjacent implementation or operational hardening

Reason:
- the core anomaly protocol is now implemented and regression-covered, so continuation should start from the current baseline rather than reopening earlier design debates.

---

## New completion update (2026-03-23)

### What was completed after the earlier handoff
The project moved beyond baseline architecture planning and completed the first real evidence-consumption correction loop across `task-state.py`, `reconcile-tasks.sh`, and `finalize-task.sh`.

### Confirmed landed work
- `task-state.py`
  - atomic write pattern introduced for structured state writes
  - malformed JSON now fails loudly instead of silently defaulting
  - process-level locking added for shared active-index rewrite path
  - snapshot schema extended with `consumedEvidence`, `interactionRound`, and finalize-state fields
  - deterministic fingerprint helper added for `needs_input`, `terminal_status`, and `summary`
- `reconcile-tasks.sh`
  - `needs_input` moved from status-edge trigger to fingerprint/checkpoint consumption
  - terminal recognition moved from status-edge trigger to fingerprint/checkpoint consumption
  - finalize entry is now gated by recognized terminal evidence plus `finalizeState`
- `finalize-task.sh`
  - finalize contract now uses `pending -> finalized -> archived`
  - `task_finalized` event semantics tightened so recovery re-entry does not re-emit it after the durable `finalized` boundary has already been crossed

### What was empirically verified
Regression and targeted fault injection established all of the following:
- multi-round `needs_input` progression is preserved in observation history
- repeated reconcile on the same terminal evidence does not duplicate `final_status_detected`
- `pending` is a real durable intermediate state and recovers correctly
- `finalized` is a real durable intermediate state and converges correctly to `archived`
- archive convergence works after interrupted finalize paths
- `task_finalized` no longer duplicates during `finalized -> archived` recovery re-entry

### Current architectural judgment
The system has now materially crossed from a status-diff-driven task runner into an evidence-consumption-driven orchestration substrate for the core reconcile/finalize path. This is no longer only a design claim; it is backed by fault-injection evidence.

### Suggested next step
Treat the reconcile/finalize correction loop as closed for now and move to the next M1 item. The current next focus is M1-05 runtime / tmux anomaly classification. A first draft has been produced in `M1_RUNTIME_TMUX_ANOMALY_CLASSIFICATION.md` and is ready for architecture discussion before deeper implementation hardening.

## New completion update (2026-03-24)

### What was completed after the previous handoff
M1-05 runtime / tmux anomaly classification moved from reviewed protocol into implemented baseline code, and the R9 mismatch family was closed at the minimal protocol-complete level.

### Confirmed landed work
- `scripts/reconcile-tasks.sh`
  - old shortcut `tmux dead + running => failed/finalizing` was removed
  - bounded abnormal-exit handling now implements:
    - first observation -> `running/abnormal_exit`
    - later persistence rounds
    - threshold promotion to `failed/finalizing` with `terminal_source=runtime_inference`
  - runtime-inference promotion now correctly enters finalize/archive flow
  - R9a `index_drift` repair is implemented for derived-view recovery
  - R9b `state_reality_divergence` is implemented as limited contradiction handling:
    - active contradiction may classify into `abnormal_exit`
    - runtime recovery may resolve `abnormal_exit -> executing`
    - no direct terminalization outside the explicit whitelist
  - R9c `terminal_convergence_anomaly` is implemented as audit-only detection when residual snapshot and archive disagree on terminal truth
- `scripts/task-state.py`
  - snapshot defaults include `terminal_source`
  - snapshot defaults include `runtimeObservation.abnormalExit.*`
  - append-only event support exists for post-terminal anomaly recording without reopening archived state
- `scripts/finalize-task.sh`
  - continues durable finalize/archive flow
  - emits post-terminal anomaly events for `cleanup_incomplete` and `orphan_artifact`
  - preserves terminal truth and does not reopen archived tasks
- observation / ops surfaces updated:
  - `scripts/list-tasks.sh`
  - `scripts/capture-status.sh`
  - `scripts/recover-orphans.sh`
  - `scripts/orchestrate-once.sh`
- regression coverage consolidated in:
  - `scripts/run-m1-05-regression.sh`

### What is now empirically covered by regression
- abnormal-exit first detection, persistence, and threshold promotion
- protocol evidence winning over runtime death
- runtime-inference terminalization entering finalize/archive correctly
- dispatch/session collision converging to `dispatch_failure`
- archive retention of `terminal_source`
- observation surfaces exposing abnormal-exit state
- archived terminal truth not being rewritten by later reconcile passes
- post-terminal anomalies being audit-only
- R9a `index_drift` repair paths
- R9b contradiction classification and runtime recovery back to `executing`
- R9c terminal mismatch audit-only detection without truth rewrite

### Current architectural judgment
M1-05 is no longer just a reviewed protocol draft. The runtime anomaly model is now present in code with regression guardrails, and the mismatch family has the intended authority boundaries:
- R9a can repair only derived/indexable views
- R9b can classify active contradictions but cannot invent new terminal truth
- R9c can only alert/audit and cannot repair durable terminal disagreement

### Current recommended next step
With R9 family closed, the next useful work is no longer protocol invention. The highest-value continuation is to either:
1. continue M1 items beyond anomaly classification, or
2. harden any remaining operator / schema / recovery surfaces that still lag behind implemented behavior

## One-sentence project status
Low-level deterministic completion and M1-05 runtime anomaly handling now sit on a regression-covered evidence-consumption core; the next meaningful milestone is to continue post-M1-05 hardening from this stabilized baseline.
