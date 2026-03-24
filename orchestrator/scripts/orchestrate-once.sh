#!/usr/bin/env bash
set -euo pipefail

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
INBOX_FILE="$LAB_ROOT/orchestrator/tasks/inbox.json"
ACTIVE_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"
DISPATCH="$LAB_ROOT/orchestrator/scripts/dispatch-task.sh"
RECONCILE="$LAB_ROOT/orchestrator/scripts/reconcile-tasks.sh"
RECOVER="$LAB_ROOT/orchestrator/scripts/recover-orphans.sh"
LIST="$LAB_ROOT/orchestrator/scripts/list-tasks.sh"

mkdir -p "$LAB_ROOT/orchestrator/tasks"
[ -f "$INBOX_FILE" ] || printf '[]\n' > "$INBOX_FILE"
[ -f "$ACTIVE_FILE" ] || printf '[]\n' > "$ACTIVE_FILE"

"$RECONCILE" >/tmp/openclaw-orchestrate-reconcile.out 2>/tmp/openclaw-orchestrate-reconcile.err || true
"$RECOVER" >/tmp/openclaw-orchestrate-recover.out 2>/tmp/openclaw-orchestrate-recover.err || true

TMP_QUEUE="$(mktemp)"
python3 - "$INBOX_FILE" "$ACTIVE_FILE" <<'PY' > "$TMP_QUEUE"
import json, pathlib, sys
inbox = pathlib.Path(sys.argv[1])
active = pathlib.Path(sys.argv[2])
inbox_items = json.loads(inbox.read_text()) if inbox.exists() and inbox.read_text().strip() else []
active_items = json.loads(active.read_text()) if active.exists() and active.read_text().strip() else []
active_ids = {x.get('sourceInboxId') for x in active_items if x.get('sourceInboxId')}
for item in inbox_items:
    if item.get('status') == 'queued' and not item.get('dispatchedTaskId') and item.get('id') not in active_ids:
        print(json.dumps(item, ensure_ascii=False))
PY

while IFS= read -r line; do
  [ -z "$line" ] && continue
  ROLE=$(printf '%s' "$line" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read()).get("role","code_agent"))')
  REPO_PATH=$(printf '%s' "$line" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read())["repoPath"])')
  DESCRIPTION=$(printf '%s' "$line" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read())["taskDescription"])')
  PREFERRED=$(printf '%s' "$line" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read()).get("preferredWorker","auto"))')
  MODEL=$(printf '%s' "$line" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read()).get("model",""))')
  INBOX_ID=$(printf '%s' "$line" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read())["id"])')

  TMP_OUT=$(mktemp)
  "$DISPATCH" "$ROLE" "$REPO_PATH" "$DESCRIPTION" "$PREFERRED" "$MODEL" "$INBOX_ID" | tee "$TMP_OUT"
  TASK_ID=$(awk -F= '/^task_id=/{print $2}' "$TMP_OUT")

  python3 - "$INBOX_FILE" "$INBOX_ID" "$TASK_ID" <<'PY2'
import json, os, pathlib, sys, tempfile, time

def write_json_atomic(path, data):
    p = pathlib.Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    payload = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    fd, tmp_path = tempfile.mkstemp(prefix=f'.{p.name}.', suffix='.tmp', dir=str(p.parent))
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, p)
    except Exception:
        try:
            os.unlink(tmp_path)
        except FileNotFoundError:
            pass
        raise

inbox_path = pathlib.Path(sys.argv[1])
inbox_id = sys.argv[2]
task_id = sys.argv[3]

inbox_items = json.loads(inbox_path.read_text()) if inbox_path.exists() and inbox_path.read_text().strip() else []
for item in inbox_items:
    if item.get('id') == inbox_id:
        item['status'] = 'dispatched'
        item['dispatchedTaskId'] = task_id
        item['dispatchedAt'] = int(time.time() * 1000)
write_json_atomic(inbox_path, inbox_items)
PY2
  rm -f "$TMP_OUT"
done < "$TMP_QUEUE"

rm -f "$TMP_QUEUE"

echo '=== ORCHESTRATOR SNAPSHOT ==='
echo '-- inbox --'
cat "$INBOX_FILE"
echo
echo '-- active --'
"$LIST"
