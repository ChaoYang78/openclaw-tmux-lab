# Task Protocol V2

## Core principle
Completion detection is **task-scoped deterministic protocol match**, not heuristic parsing.

- Task JSON is the source of truth.
- Logs / tmux pane are evidence only.
- Prompt instruction text must not expose the exact task marker literals.
- Reconcile matches only the current task's scoped markers.

## Status enum
- `queued`: task record created, not yet started in tmux
- `running`: tmux session started and worker launched
- `needs_input`: worker explicitly requests more context
- `done`: worker explicitly reports completion
- `failed`: worker explicitly reports failure, or tmux exits unexpectedly while running

## Marker design
Each task gets a unique `markerNonce` generated at dispatch time.

Canonical task-scoped markers:
- `:::OPENCLAW::{NONCE}::STATUS::DONE:::`
- `:::OPENCLAW::{NONCE}::STATUS::FAILED:::`
- `:::OPENCLAW::{NONCE}::SUMMARY::{text}:::`
- `:::OPENCLAW::{NONCE}::NEEDS_INPUT::{text}:::`

Rules:
- Markers must be emitted on their own line.
- `SUMMARY` payload must be one line.
- `NEEDS_INPUT` payload must be one line.
- Worker must use the exact task-specific marker values from the marker spec / task state.
- Worker must not paraphrase the markers.

## Task JSON additions
Each task JSON should include:

```json
{
  "markerNonce": "a3f7x9k2",
  "markersFile": "orchestrator/tasks/markers/<task_id>.env",
  "markers": {
    "statusDone": ":::OPENCLAW::a3f7x9k2::STATUS::DONE:::",
    "statusFailed": ":::OPENCLAW::a3f7x9k2::STATUS::FAILED:::",
    "summaryPrefix": ":::OPENCLAW::a3f7x9k2::SUMMARY::",
    "needsInputPrefix": ":::OPENCLAW::a3f7x9k2::NEEDS_INPUT::"
  }
}
```

## Worker prompt contract
Prompt should describe behavior only:
- read the task-specific marker spec
- use exact marker values from that spec
- emit each marker on its own line

Prompt should **not** inline the exact task marker literals.

## Detection strategy
### Primary path
Reconcile / finalize match only the current task's scoped markers from task JSON.

### Legacy compatibility path
Short-term only: the runtime may still recognize legacy markers:
- `NEEDS_INPUT: ...`
- `FINAL_STATUS: done|failed`
- `FINAL_SUMMARY: ...`

If legacy markers are matched, emit a `legacy_match` warning event.
This compatibility path should be removed after all workers are migrated.

## Files
- `tasks/active-tasks.json`: active index
- `tasks/<task_id>.json`: current task detail snapshot
- `tasks/history/<task_id>.json`: finalized archive
- `tasks/events/<task_id>.jsonl`: append-only events
- `tasks/markers/<task_id>.env`: task-scoped marker spec
- `logs/<session>.log`: tmux pane log
- `prompts/<task_id>.md`: prompt given to worker
