#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <task_id|session> [done|failed|needs_input] [note]" >&2
  exit 1
fi

TARGET="$1"
FINAL_STATUS="${2:-}"
NOTE="${3:-}"
LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TASKS_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"
HISTORY_DIR="$LAB_ROOT/orchestrator/tasks/history"
TASKS_DIR="$LAB_ROOT/orchestrator/tasks"
TASK_STATE="$LAB_ROOT/orchestrator/scripts/task-state.py"
mkdir -p "$HISTORY_DIR"

RESOLVED=$(python3 - "$TARGET" "$TASKS_FILE" <<'PY'
import json, pathlib, sys

target, tasks_file = sys.argv[1:3]
path = pathlib.Path(tasks_file)
items = json.loads(path.read_text()) if path.exists() and path.read_text().strip() else []
for item in items:
    if item.get("taskId") == target or item.get("id") == target or item.get("tmuxSession") == target:
        print(json.dumps(item, ensure_ascii=False))
        raise SystemExit(0)
raise SystemExit(f"Task/session not found: {target}")
PY
)

TASK_ID=$(printf '%s' "$RESOLVED" | python3 -c 'import sys,json; o=json.loads(sys.stdin.read()); print(o.get("taskId") or o.get("id"))')
SESSION=$(printf '%s' "$RESOLVED" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read())["tmuxSession"])')
LOG_FILE=$(printf '%s' "$RESOLVED" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read())["logFile"])')
MARKERS_JSON=$(printf '%s' "$RESOLVED" | python3 -c 'import sys,json; print(json.dumps(json.loads(sys.stdin.read()).get("markers") or {}))')
STATUS_FILE="$TASKS_DIR/${TASK_ID}.json"
EVENTS_FILE="$TASKS_DIR/events/${TASK_ID}.jsonl"
HISTORY_FILE="$HISTORY_DIR/${TASK_ID}.json"

if [ -z "$FINAL_STATUS" ]; then
  echo "FINAL_STATUS required" >&2
  exit 1
fi

NEEDS_PREFIX=$(printf '%s' "$MARKERS_JSON" | python3 -c 'import sys,json; print((json.loads(sys.stdin.read()).get("needsInputPrefix") or ""))')
SUMMARY_PREFIX=$(printf '%s' "$MARKERS_JSON" | python3 -c 'import sys,json; print((json.loads(sys.stdin.read()).get("summaryPrefix") or ""))')

if [ "$FINAL_STATUS" = "needs_input" ]; then
  NEEDS_TEXT=$(python3 - "$LOG_FILE" "$NEEDS_PREFIX" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(errors='replace') if pathlib.Path(sys.argv[1]).exists() else ''
prefix = sys.argv[2]
if prefix:
    found = ''
    for line in text.replace('\r', '').splitlines():
        if prefix in line:
            payload = line.split(prefix, 1)[1]
            if payload.endswith(':::'):
                payload = payload[:-3]
            found = payload.strip()
    print(found)
else:
    matches = re.findall(r'NEEDS_INPUT:\s*(.*)', text)
    print(matches[-1].strip() if matches else '')
PY
)
  "$TASK_STATE" update \
    --task-path "$STATUS_FILE" \
    --active-path "$TASKS_FILE" \
    --events-path "$EVENTS_FILE" \
    --set "status=needs_input" \
    --set "phase=waiting_input" \
    --set "needsInput=$NEEDS_TEXT" \
    --event needs_input_detected \
    --session "$SESSION" \
    --note "$NOTE" >/dev/null
  cat "$STATUS_FILE"
  exit 0
fi

EXIT_CODE=$(python3 - "$LOG_FILE" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(errors='replace') if pathlib.Path(sys.argv[1]).exists() else ''
matches = re.findall(r'\[worker:[^\]]+\] exit code: (\d+)', text)
print(matches[-1] if matches else 'null')
PY
)
SUMMARY=$(python3 - "$LOG_FILE" "$SUMMARY_PREFIX" <<'PY'
import pathlib, re, sys
ANSI_RE = re.compile(r'\x1b\[[0-9;?]*[ -/]*[@-~]')
path = pathlib.Path(sys.argv[1])
prefix = sys.argv[2]
if not path.exists():
    print('')
    raise SystemExit(0)
text = ANSI_RE.sub('', path.read_text(errors='replace')).replace('\r', '')
if prefix:
    lines = text.splitlines()
    found = ''
    marker_head = ':::OPENCLAW::'
    for i, line in enumerate(lines):
        if prefix in line:
            payload = line.split(prefix, 1)[1].strip()
            j = i + 1
            while j < len(lines):
                nxt = lines[j].strip()
                if not nxt:
                    j += 1
                    continue
                if marker_head in nxt:
                    break
                if nxt.startswith('›') or 'gpt-5.4 default' in nxt or 'Find and fix a bug in @filename' in nxt:
                    j += 1
                    continue
                if nxt.startswith(('• ', '╭', '╰', '│', 'Tip:', '>_ ', 'Task ID:', 'Role:', 'Agent:', 'Description:', 'Worktree:', 'Branch:', 'Marker spec file:', 'Execution rules:')):
                    j += 1
                    continue
                payload = (payload + ' ' + nxt).strip()
                j += 1
            if payload.endswith(':::'):
                payload = payload[:-3]
            payload = re.sub(r'›\s*[^\n]*@filename', ' ', payload)
            payload = re.sub(r'\b(?:gpt-[^\s]+|claude-[^\s]+) default · 100% left · ~[^\s]*', ' ', payload)
            payload = re.sub(r'\s*…\s*', ' ', payload)
            found = re.sub(r'\s+', ' ', payload).strip(' :-')
    print(found)
else:
    matches = re.findall(r'(?m)^[\s•>*-]*FINAL_SUMMARY:\s*(.*)$', text)
    print(matches[-1].strip() if matches else '')
PY
)

if [ -n "$SUMMARY" ]; then
  SUMMARY_DATA_JSON=$(printf '%s%s:::' "$SUMMARY_PREFIX" "$SUMMARY" | python3 -c 'import sys,json; print(json.dumps({"evidence": sys.stdin.read()[:240]}))')
  "$TASK_STATE" update \
    --task-path "$STATUS_FILE" \
    --active-path "$TASKS_FILE" \
    --events-path "$EVENTS_FILE" \
    --event final_summary_detected \
    --session "$SESSION" \
    --data-json "$SUMMARY_DATA_JSON" >/dev/null
fi

if [ "$FINAL_STATUS" = "failed" ] && [ -z "$NOTE" ]; then
  NOTE="finalized as failed"
fi

PREV_FINALIZE_STATE=$(python3 - "$STATUS_FILE" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
obj = json.loads(path.read_text()) if path.exists() and path.read_text().strip() else {}
print(obj.get("finalizeState") or "")
PY
)

UPDATE_ARGS=(
  --task-path "$STATUS_FILE"
  --active-path "$TASKS_FILE"
  --events-path "$EVENTS_FILE"
  --set "status=$FINAL_STATUS"
  --set "phase=finalizing"
  --set "finalizeState=finalized"
  --set "finalizedAt=$(python3 - <<'PY'
from datetime import datetime
print(datetime.now().astimezone().isoformat(timespec='seconds'))
PY
)"
  --set "completedAt=$(python3 - <<'PY'
from datetime import datetime
print(datetime.now().astimezone().isoformat(timespec='seconds'))
PY
)"
  --set "exitCode=$EXIT_CODE"
  --set "summary=$SUMMARY"
  --set "error=$NOTE"
)

if [ "$PREV_FINALIZE_STATE" != "finalized" ] && [ "$PREV_FINALIZE_STATE" != "archived" ]; then
  UPDATE_ARGS+=(--event task_finalized --session "$SESSION" --note "$NOTE")
fi

"$TASK_STATE" update "${UPDATE_ARGS[@]}" >/dev/null

session_was_alive=false
cleanup_incomplete=false
if tmux has-session -t "$SESSION" 2>/dev/null; then
  session_was_alive=true
  tmux kill-session -t "$SESSION" || true
  if tmux has-session -t "$SESSION" 2>/dev/null; then
    cleanup_incomplete=true
  fi
else
  "$TASK_STATE" update \
    --task-path "$STATUS_FILE" \
    --active-path "$TASKS_FILE" \
    --events-path "$EVENTS_FILE" \
    --event worker_exited \
    --session "$SESSION" >/dev/null
fi

"$TASK_STATE" archive \
  --task-path "$STATUS_FILE" \
  --active-path "$TASKS_FILE" \
  --events-path "$EVENTS_FILE" \
  --history-path "$HISTORY_FILE" >/dev/null

if [ "$cleanup_incomplete" = "true" ]; then
  CLEANUP_DATA_JSON=$(python3 - <<PY
import json
print(json.dumps({
  "family": "post_terminal_anomaly",
  "subtype": "cleanup_incomplete",
  "session": ${SESSION@Q},
  "terminalStatus": ${FINAL_STATUS@Q},
  "terminalSource": __import__('json').loads(open(${HISTORY_FILE@Q}).read()).get('terminal_source')
}, ensure_ascii=False))
PY
)
  "$TASK_STATE" event \
    --events-path "$EVENTS_FILE" \
    --task-id "$TASK_ID" \
    --event post_terminal_anomaly \
    --session "$SESSION" \
    --note "tmux session still alive after finalize cleanup" \
    --data-json "$CLEANUP_DATA_JSON" >/dev/null
fi

ORPHAN_DATA_JSON=$(python3 - <<PY
import json, pathlib
history = json.loads(pathlib.Path(${HISTORY_FILE@Q}).read_text())
active = json.loads(pathlib.Path(${TASKS_FILE@Q}).read_text()) if pathlib.Path(${TASKS_FILE@Q}).exists() and pathlib.Path(${TASKS_FILE@Q}).read_text().strip() else []
artifacts = []
if pathlib.Path(${STATUS_FILE@Q}).exists():
    artifacts.append('task_snapshot')
if any((item.get('taskId') or item.get('id')) == ${TASK_ID@Q} for item in active):
    artifacts.append('active_index')
if artifacts:
    print(json.dumps({
      'family': 'post_terminal_anomaly',
      'subtype': 'orphan_artifact',
      'artifacts': artifacts,
      'terminalStatus': history.get('status'),
      'terminalSource': history.get('terminal_source')
    }, ensure_ascii=False))
PY
)
if [ -n "$ORPHAN_DATA_JSON" ]; then
  "$TASK_STATE" event \
    --events-path "$EVENTS_FILE" \
    --task-id "$TASK_ID" \
    --event post_terminal_anomaly \
    --session "$SESSION" \
    --note "terminal task left orphan artifacts after archive" \
    --data-json "$ORPHAN_DATA_JSON" >/dev/null
fi

cat "$HISTORY_FILE"
