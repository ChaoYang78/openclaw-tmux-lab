#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 11 ]; then
  echo "Usage: $0 <task_id> <session> <agent> <repo_path> <worktree_path> <branch> <task_description> <model> <role> <source_inbox_id> <marker_nonce>" >&2
  exit 1
fi

TASK_ID="$1"
SESSION="$2"
AGENT="$3"
REPO_PATH="$4"
WORKTREE_PATH="$5"
BRANCH="$6"
TASK_DESCRIPTION="${7:-Implement the requested change and run tests.}"
MODEL_OVERRIDE="${8:-}"
ROLE="${9:-$AGENT}"
SOURCE_INBOX_ID="${10:-}"
MARKER_NONCE="${11:-}"

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TASKS_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"
LOG_FILE="$LAB_ROOT/orchestrator/logs/${SESSION}.log"
PROMPT_FILE="$LAB_ROOT/orchestrator/prompts/${TASK_ID}.md"
STATUS_FILE="$LAB_ROOT/orchestrator/tasks/${TASK_ID}.json"
EVENTS_FILE="$LAB_ROOT/orchestrator/tasks/events/${TASK_ID}.jsonl"
MARKERS_FILE="$LAB_ROOT/orchestrator/tasks/markers/${TASK_ID}.env"
TASK_STATE="$LAB_ROOT/orchestrator/scripts/task-state.py"

mkdir -p \
  "$LAB_ROOT/orchestrator/logs" \
  "$LAB_ROOT/worktrees" \
  "$LAB_ROOT/orchestrator/prompts" \
  "$LAB_ROOT/orchestrator/tasks/history" \
  "$LAB_ROOT/orchestrator/tasks/events" \
  "$LAB_ROOT/orchestrator/tasks/markers"
[ -f "$TASKS_FILE" ] || printf '[]\n' > "$TASKS_FILE"
: > "$LOG_FILE"

if [ ! -d "$WORKTREE_PATH/.git" ]; then
  git -C "$REPO_PATH" worktree add "$WORKTREE_PATH" -b "$BRANCH"
fi

STATUS_DONE=":::OPENCLAW::${MARKER_NONCE}::STATUS::DONE:::"
STATUS_FAILED=":::OPENCLAW::${MARKER_NONCE}::STATUS::FAILED:::"
SUMMARY_PREFIX=":::OPENCLAW::${MARKER_NONCE}::SUMMARY::"
NEEDS_INPUT_PREFIX=":::OPENCLAW::${MARKER_NONCE}::NEEDS_INPUT::"

cat > "$MARKERS_FILE" <<EOF
MARKER_NONCE='$MARKER_NONCE'
STATUS_DONE='$STATUS_DONE'
STATUS_FAILED='$STATUS_FAILED'
SUMMARY_PREFIX='$SUMMARY_PREFIX'
NEEDS_INPUT_PREFIX='$NEEDS_INPUT_PREFIX'
EOF

cat > "$PROMPT_FILE" <<PROMPT
Task ID: $TASK_ID
Role: $ROLE
Agent: $AGENT
Description: $TASK_DESCRIPTION
Worktree: $WORKTREE_PATH
Branch: $BRANCH
Marker spec file: $MARKERS_FILE

Execution rules:
- Start by briefly inspecting the repo.
- Make only the requested change.
- Run tests with: python3 -m unittest discover -s tests -q
- Read the marker spec file for this task.
- Use the exact task-specific marker values from that file.
- Do not rewrite, paraphrase, or explain the markers.
- Emit each marker on its own line.
- If blocked or missing context, emit the exact needs-input marker prefix followed by one short single-line message.
- When complete, emit the exact status-done marker on its own line.
- If you fail and cannot continue, emit the exact status-failed marker on its own line.
- Always emit the exact summary marker prefix followed by one short single-line summary.
PROMPT

DEFAULT_MODEL=""
MODEL=""
RUN_CMD=""
case "$AGENT" in
  codex)
    DEFAULT_MODEL="gpt-5.4"
    MODEL="${MODEL_OVERRIDE:-$DEFAULT_MODEL}"
    RUN_CMD=$(cat <<RUNEOF
bash -lc 'echo "[worker:$AGENT] started task $TASK_ID"; echo "Prompt file: $PROMPT_FILE"; echo "Marker spec: $MARKERS_FILE"; echo "Model: $MODEL"; echo "Working dir: $WORKTREE_PATH"; WORKER_PROMPT=\$(cat "$PROMPT_FILE"); codex --model "$MODEL" "\$WORKER_PROMPT"; EXIT_CODE=$?; echo "[worker:$AGENT] exit code: \$EXIT_CODE"; exec bash'
RUNEOF
)
    ;;
  claude)
    DEFAULT_MODEL="claude-opus-4-5"
    MODEL="${MODEL_OVERRIDE:-$DEFAULT_MODEL}"
    RUN_CMD=$(cat <<RUNEOF
bash -lc 'echo "[worker:$AGENT] started task $TASK_ID"; echo "Prompt file: $PROMPT_FILE"; echo "Marker spec: $MARKERS_FILE"; echo "Model: $MODEL"; echo "Working dir: $WORKTREE_PATH"; WORKER_PROMPT=\$(cat "$PROMPT_FILE"); claude --model "$MODEL" --dangerously-skip-permissions -p "\$WORKER_PROMPT"; EXIT_CODE=$?; echo "[worker:$AGENT] exit code: \$EXIT_CODE"; exec bash'
RUNEOF
)
    ;;
  demo)
    DEFAULT_MODEL="demo-shell"
    MODEL="$DEFAULT_MODEL"
    RUN_CMD=$(cat <<RUNEOF
bash -lc 'echo "[worker:$AGENT] started task $TASK_ID"; echo "Prompt file: $PROMPT_FILE"; echo "Marker spec: $MARKERS_FILE"; echo "Model: $MODEL"; echo "Working dir: $WORKTREE_PATH"; . "$MARKERS_FILE"; python3 -m unittest discover -s tests -q; echo "\${NEEDS_INPUT_PREFIX}demo worker ready:::"; exec bash'
RUNEOF
)
    ;;
  *)
    echo "Unsupported agent: $AGENT" >&2
    exit 3
    ;;
esac

"$TASK_STATE" init \
  --task-path "$STATUS_FILE" \
  --active-path "$TASKS_FILE" \
  --events-path "$EVENTS_FILE" \
  --task-id "$TASK_ID" \
  --role "$ROLE" \
  --worker "$AGENT" \
  --model "$MODEL" \
  --repo-path "$REPO_PATH" \
  --worktree-path "$WORKTREE_PATH" \
  --branch "$BRANCH" \
  --tmux-session "$SESSION" \
  --task-description "$TASK_DESCRIPTION" \
  --prompt-file "$PROMPT_FILE" \
  --log-file "$LOG_FILE" \
  --source-inbox-id "$SOURCE_INBOX_ID" \
  --status queued \
  --phase dispatching \
  --marker-nonce "$MARKER_NONCE" \
  --markers-file "$MARKERS_FILE" >/dev/null

if tmux has-session -t "$SESSION" 2>/dev/null; then
  "$TASK_STATE" update \
    --task-path "$STATUS_FILE" \
    --active-path "$TASKS_FILE" \
    --events-path "$EVENTS_FILE" \
    --set "status=failed" \
    --set "phase=finalizing" \
    --set "terminal_source=dispatch_failure" \
    --event dispatch_failure \
    --session "$SESSION" \
    --note "tmux session collision" \
    --data-json '{"reason":"session_collision","class":"dispatch_failure.session_collision"}' >/dev/null
  "$TASK_STATE" archive \
    --task-path "$STATUS_FILE" \
    --active-path "$TASKS_FILE" \
    --events-path "$EVENTS_FILE" \
    --history-path "$LAB_ROOT/orchestrator/tasks/history/${TASK_ID}.json" >/dev/null
  echo "tmux session already exists: $SESSION" >&2
  exit 2
fi

if ! tmux new-session -d -s "$SESSION" -c "$WORKTREE_PATH" "$RUN_CMD"; then
  "$TASK_STATE" update \
    --task-path "$STATUS_FILE" \
    --active-path "$TASKS_FILE" \
    --events-path "$EVENTS_FILE" \
    --set "status=failed" \
    --set "phase=finalizing" \
    --set "terminal_source=dispatch_failure" \
    --event dispatch_failure \
    --session "$SESSION" \
    --note "tmux session creation failed" \
    --data-json '{"reason":"session_create_failed","class":"dispatch_failure"}' >/dev/null
  "$TASK_STATE" archive \
    --task-path "$STATUS_FILE" \
    --active-path "$TASKS_FILE" \
    --events-path "$EVENTS_FILE" \
    --history-path "$LAB_ROOT/orchestrator/tasks/history/${TASK_ID}.json" >/dev/null
  echo "failed to create tmux session: $SESSION" >&2
  exit 2
fi

tmux pipe-pane -o -t "$SESSION" "cat >> '$LOG_FILE'"

"$TASK_STATE" update \
  --task-path "$STATUS_FILE" \
  --active-path "$TASKS_FILE" \
  --events-path "$EVENTS_FILE" \
  --set "status=running" \
  --set "phase=booting" \
  --set "startedAt=$(python3 - <<'PY'
from datetime import datetime
print(datetime.now().astimezone().isoformat(timespec='seconds'))
PY
)" \
  --event session_started \
  --session "$SESSION" >/dev/null

if [ "$AGENT" != "codex" ]; then
  "$TASK_STATE" update \
    --task-path "$STATUS_FILE" \
    --active-path "$TASKS_FILE" \
    --events-path "$EVENTS_FILE" \
    --set "phase=executing" >/dev/null
fi

echo "spawned $TASK_ID in session $SESSION"
echo "log: $LOG_FILE"
