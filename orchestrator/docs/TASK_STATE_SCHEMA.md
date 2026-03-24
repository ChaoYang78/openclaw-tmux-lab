# TASK_STATE_SCHEMA.md

Version: v2
Status: implemented baseline
Purpose: Define the canonical task state model for the tmux/worktree coding orchestrator.

---

## 1. Design Principles

### 1.1 Single source of truth
Each task has exactly one canonical state file:

- `orchestrator/tasks/<task_id>.json`

This file is the **state source of truth**.

Other artifacts are not authoritative for task state:
- tmux session state = runtime fact source
- pane/log transcript = evidence source
- `active-tasks.json` = active index / view
- `history/<task_id>.json` = archived snapshot

### 1.2 Append-only event history
Each task also has an append-only event stream:

- `orchestrator/tasks/events/<task_id>.jsonl`

This file is the **history of task state transitions and key lifecycle events**.

### 1.3 Observation vs conclusion
- logs / tmux / pane capture provide observations
- reconciler writes conclusions into task json
- readers should prefer task json over raw transcript guessing

---

## 2. Canonical Task File

Path:

- `orchestrator/tasks/<task_id>.json`

Required top-level structure:

```json
{
  "taskId": "code_agent-20260320-220000-abcd",
  "sourceInboxId": null,
  "role": "code_agent",
  "worker": "codex",
  "model": "gpt-5.4",
  "repoPath": "/abs/path/to/repo",
  "worktreePath": "/abs/path/to/worktree",
  "branch": "feat/code_agent-20260320-220000-abcd",
  "tmuxSession": "code_agent-abcd",
  "status": "queued",
  "phase": "created",
  "createdAt": "2026-03-20T22:00:00+08:00",
  "startedAt": null,
  "updatedAt": "2026-03-20T22:00:00+08:00",
  "completedAt": null,
  "exitCode": null,
  "summary": null,
  "needsInput": null,
  "error": null
}
```

---

## 3. Field Definitions

### Identity / routing
- `taskId`: unique task identifier. Immutable.
- `sourceInboxId`: optional inbox item id used for idempotent binding / recovery.
- `role`: logical role, e.g. `code_agent`, `docs_agent`, `test_agent`.
- `worker`: execution worker, e.g. `codex`, `claude`.
- `model`: worker model string, if specified.

### Repo / execution location
- `repoPath`: canonical repo root for the task.
- `worktreePath`: task-specific worktree path.
- `branch`: task-specific git branch.
- `tmuxSession`: tmux session name used by the worker.

### Canonical lifecycle state
- `status`: high-level task state.
- `phase`: more detailed execution phase.

### Timestamps
- `createdAt`: when task metadata was first created.
- `startedAt`: when worker execution actually started.
- `updatedAt`: last canonical state update timestamp.
- `completedAt`: when task reached terminal state (`done` or `failed`).

### Outcome / operator-facing fields
- `exitCode`: process exit code if known.
- `summary`: final or interim task summary text.
- `needsInput`: structured or plain-text operator input request.
- `error`: final or current error description.

### Compatibility / runtime fields
These may exist during migration and are still useful runtime metadata:
- `id`
- `agent`
- `taskDescription`
- `promptFile`
- `logFile`
- `note`

`id` should equal `taskId`, and `agent` should equal `worker` for compatibility.

### Runtime observation / terminal metadata
The current implemented baseline also carries protocol metadata beyond the original minimal lifecycle fields:
- `finalizeState`: finalize progress marker such as `pending`, `finalized`, `archived`
- `finalizeRequestedAt`: when terminal evidence requested finalize entry
- `finalizedAt`: durable finalized-boundary timestamp
- `interactionRound`: monotonic operator interaction round for repeated `needs_input`
- `terminal_source`: terminal decision source (`protocol_evidence`, `runtime_inference`, `dispatch_failure`)
- `consumedEvidence.*`: checkpointed evidence-consumption metadata
- `runtimeObservation.*`: runtime anomaly observation metadata that does not participate in evidence fingerprinting

---

## 4. Status Enum

Allowed `status` values:
- `queued`
- `running`
- `needs_input`
- `done`
- `failed`

Terminal states:
- `done`
- `failed`

---

## 5. Phase Enum

Allowed `phase` values:
- `created`
- `dispatching`
- `booting`
- `trust_prompt`
- `executing`
- `waiting_input`
- `abnormal_exit`
- `finalizing`
- `archived`

---

## 6. Recommended Status/Phase Pairings

Examples:
- `queued` + `created`
- `queued` + `dispatching`
- `running` + `booting`
- `running` + `trust_prompt`
- `running` + `executing`
- `running` + `abnormal_exit`
- `needs_input` + `waiting_input`
- `done` + `finalizing`
- `failed` + `finalizing`
- `done` + `archived`
- `failed` + `archived`

---

## 7. State Transition Rules

Canonical task state may only be updated by orchestrator scripts, especially:
- `dispatch-task.sh`
- `spawn-agent.sh`
- `reconcile-tasks.sh`
- `finalize-task.sh`
- future: `reply-task.sh`, `cancel-task.sh`, `retry-task.sh`

Typical transitions:
- `queued/created` -> `queued/dispatching`
- `queued/dispatching` -> `running/booting`
- `running/booting` -> `running/trust_prompt`
- `running/trust_prompt` -> `running/executing`
- `running/executing` -> `needs_input/waiting_input`
- `needs_input/waiting_input` -> `running/executing`
- `running/executing` -> `running/abnormal_exit`
- `running/abnormal_exit` -> `failed/finalizing` (runtime-inference whitelist only)
- `running/executing` -> `done/finalizing`
- `running/executing` -> `failed/finalizing`
- `done/finalizing` -> `done/archived`
- `failed/finalizing` -> `failed/archived`

Terminal state requirements:
- `completedAt` should be set
- `updatedAt` must be updated
- `summary` should be set when available
- `error` should be set for failures when available
- `terminal_source` should be set at terminal decision time
- archive materialization should preserve terminal decision metadata without later rewrite

---

## 8. Protocol Metadata Subtrees

### `consumedEvidence`
Purpose:
- checkpoint which protocol evidence has already been consumed
- prevent repeated event emission on identical evidence
- separate observation consumption from state diff heuristics

Current implemented branches include:
- `consumedEvidence.needs_input`
  - `fingerprint`
  - `payload`
  - `seenAt`
  - `round`
- `consumedEvidence.terminal_status`
  - `fingerprint`
  - `status`
  - `seenAt`

### `runtimeObservation`
Purpose:
- carry runtime anomaly observations without elevating them to protocol evidence
- support bounded runtime classification and recovery behavior
- remain orthogonal to `consumedEvidence`

Current implemented branch:
- `runtimeObservation.abnormalExit`
  - `consecutiveRounds`
  - `lastSeenAt`

Rules:
- `runtimeObservation` is observation-state, not durable terminal truth
- `runtimeObservation` does not participate in evidence fingerprinting
- runtime-driven terminalization still requires explicit whitelist rules

## 9. Event Stream

Path:
- `orchestrator/tasks/events/<task_id>.jsonl`

Format:
- one JSON object per line
- append-only
- no in-place mutation

Minimum event shape:

```json
{
  "ts": "2026-03-20T22:00:00+08:00",
  "taskId": "code_agent-20260320-220000-abcd",
  "type": "task_created"
}
```

Recommended fields:
- `ts`
- `taskId`
- `type`
- `from`
- `to`
- `session`
- `note`
- `data`

---

## 10. Event Types (current baseline)

Allowed event types for current rollout:
- `task_created`
- `task_dispatched`
- `session_started`
- `dispatch_failure`
- `trust_prompt_detected`
- `trust_prompt_confirmed`
- `status_changed`
- `phase_changed`
- `needs_input_detected`
- `runtime_abnormal_exit_detected`
- `runtime_abnormal_exit_persisted`
- `runtime_exit_promoted_to_failure`
- `state_reality_divergence`
- `terminal_convergence_anomaly`
- `worker_exited`
- `task_finalized`
- `task_archived`
- `task_recovered`
- `legacy_match`
- `index_drift`
- `post_terminal_anomaly`

---

## 11. Supporting Files

### `active-tasks.json`
Purpose:
- active task index / lookup helper
- not canonical state

### `history/<task_id>.json`
Purpose:
- archived terminal snapshot
- copied from canonical task state at archive time
- carries terminal decision metadata such as `terminal_source`
- becomes authority once terminal-complete stage is reached

### transcript / logs
Purpose:
- raw audit trail
- debugging and evidence
- not authoritative for current state

---

## 12. Reconciliation Policy

`reconcile-tasks.sh` may inspect:
- tmux session liveness
- pane content
- transcript log markers

But reconciliation must:
- write conclusions back into task json
- emit event entries when state changes
- avoid leaving state only implied in logs

---

## 13. Compatibility Notes

During migration from v1:
- legacy markers such as `FINAL_STATUS:` and `NEEDS_INPUT:` may still be read
- reconciler should translate them into canonical task state + events
- new scripts should write canonical task state first, and legacy markers only as compatibility artifacts if still needed
