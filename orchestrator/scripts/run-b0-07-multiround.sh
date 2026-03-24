#!/usr/bin/env bash
set -euo pipefail

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TASK_STATE="$LAB_ROOT/orchestrator/scripts/task-state.py"
TASKS_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"
LOGS_DIR="$LAB_ROOT/orchestrator/logs"
PROMPTS_DIR="$LAB_ROOT/orchestrator/prompts"
TASKS_DIR="$LAB_ROOT/orchestrator/tasks"
EVENTS_DIR="$TASKS_DIR/events"
MARKERS_DIR="$TASKS_DIR/markers"
WORKTREES_DIR="$LAB_ROOT/worktrees"
REPO_PATH="$LAB_ROOT/repo"

mkdir -p "$LOGS_DIR" "$PROMPTS_DIR" "$TASKS_DIR/history" "$EVENTS_DIR" "$MARKERS_DIR" "$WORKTREES_DIR"
[ -f "$TASKS_FILE" ] || printf '[]\n' > "$TASKS_FILE"

STAMP="$(date +%Y%m%d-%H%M%S)"
RAND="$(python3 - <<'PY'
import random, string
print(''.join(random.choice(string.ascii_lowercase + string.digits) for _ in range(4)))
PY
)"
NONCE="$(python3 - <<'PY'
import random, string
print(''.join(random.choice(string.ascii_lowercase + string.digits) for _ in range(10)))
PY
)"

TASK_ID="b0-multiround-${STAMP}-${RAND}"
SESSION="b0-multiround-${RAND}"
BRANCH="feat/${TASK_ID}"
WORKTREE_PATH="$WORKTREES_DIR/${TASK_ID}"
LOG_FILE="$LOGS_DIR/${SESSION}.log"
PROMPT_FILE="$PROMPTS_DIR/${TASK_ID}.md"
STATUS_FILE="$TASKS_DIR/${TASK_ID}.json"
EVENTS_FILE="$EVENTS_DIR/${TASK_ID}.jsonl"
MARKERS_FILE="$MARKERS_DIR/${TASK_ID}.env"

STATUS_DONE=":::OPENCLAW::${NONCE}::STATUS::DONE:::"
STATUS_FAILED=":::OPENCLAW::${NONCE}::STATUS::FAILED:::"
SUMMARY_PREFIX=":::OPENCLAW::${NONCE}::SUMMARY::"
NEEDS_INPUT_PREFIX=":::OPENCLAW::${NONCE}::NEEDS_INPUT::"

if [ ! -d "$WORKTREE_PATH/.git" ]; then
  git -C "$REPO_PATH" worktree add "$WORKTREE_PATH" -b "$BRANCH" >/dev/null
fi

cat > "$MARKERS_FILE" <<EOF
MARKER_NONCE='$NONCE'
STATUS_DONE='$STATUS_DONE'
STATUS_FAILED='$STATUS_FAILED'
SUMMARY_PREFIX='$SUMMARY_PREFIX'
NEEDS_INPUT_PREFIX='$NEEDS_INPUT_PREFIX'
EOF

cat > "$PROMPT_FILE" <<EOF
B0-07 multi-round interaction visibility simulation.
This task is intentionally synthetic and exists to verify whether three externally visible interaction rounds can be observed and reconciled from outside the worker session.
EOF

: > "$LOG_FILE"

"$TASK_STATE" init \
  --task-path "$STATUS_FILE" \
  --active-path "$TASKS_FILE" \
  --events-path "$EVENTS_FILE" \
  --task-id "$TASK_ID" \
  --role "code_agent" \
  --worker "demo-multiround" \
  --model "demo-shell" \
  --repo-path "$REPO_PATH" \
  --worktree-path "$WORKTREE_PATH" \
  --branch "$BRANCH" \
  --tmux-session "$SESSION" \
  --task-description "B0-07 multi-round interaction visibility simulation" \
  --prompt-file "$PROMPT_FILE" \
  --log-file "$LOG_FILE" \
  --status queued \
  --phase dispatching \
  --marker-nonce "$NONCE" \
  --markers-file "$MARKERS_FILE" >/dev/null

if tmux has-session -t "$SESSION" 2>/dev/null; then
  echo "tmux session already exists: $SESSION" >&2
  exit 2
fi

RUN_CMD=$(cat <<RUNEOF
bash -lc '
  . "$MARKERS_FILE"
  echo "[worker:demo-multiround] started task $TASK_ID"
  echo "Prompt file: $PROMPT_FILE"
  echo "Marker spec: $MARKERS_FILE"
  echo "Model: demo-shell"
  echo "Working dir: $WORKTREE_PATH"
  echo "[demo] phase=setup"
  sleep 2
  echo "\${NEEDS_INPUT_PREFIX}round-1: provide first clarification:::"
  echo "[demo] interaction-round=1 emitted"
  sleep 3
  echo "\${NEEDS_INPUT_PREFIX}round-2: provide second clarification:::"
  echo "[demo] interaction-round=2 emitted"
  sleep 3
  echo "\${NEEDS_INPUT_PREFIX}round-3: provide third clarification:::"
  echo "[demo] interaction-round=3 emitted"
  sleep 3
  echo "\${STATUS_DONE}"
  echo "\${SUMMARY_PREFIX}three interaction rounds emitted and worker closed cleanly:::"
  echo "[worker:demo-multiround] exit code: 0"
  exec bash
'
RUNEOF
)

tmux new-session -d -s "$SESSION" -c "$WORKTREE_PATH" "$RUN_CMD"
tmux pipe-pane -o -t "$SESSION" "cat >> '$LOG_FILE'"

"$TASK_STATE" update \
  --task-path "$STATUS_FILE" \
  --active-path "$TASKS_FILE" \
  --events-path "$EVENTS_FILE" \
  --set "status=running" \
  --set "phase=executing" \
  --set "startedAt=$(python3 - <<'PY'
from datetime import datetime
print(datetime.now().astimezone().isoformat(timespec='seconds'))
PY
)" \
  --event session_started \
  --session "$SESSION" >/dev/null

echo "task_id=$TASK_ID"
echo "session=$SESSION"
echo "log=$LOG_FILE"
echo "status_file=$STATUS_FILE"
echo "events_file=$EVENTS_FILE"
echo "markers_file=$MARKERS_FILE"
