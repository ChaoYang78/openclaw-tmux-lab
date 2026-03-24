#!/usr/bin/env bash
set -euo pipefail

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
INBOX_FILE="$LAB_ROOT/orchestrator/tasks/inbox.json"
ACTIVE_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"

python3 - "$INBOX_FILE" "$ACTIVE_FILE" <<'PY'
import json, os, pathlib, sys, tempfile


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
active_path = pathlib.Path(sys.argv[2])
inbox_items = json.loads(inbox_path.read_text()) if inbox_path.exists() and inbox_path.read_text().strip() else []
active_items = json.loads(active_path.read_text()) if active_path.exists() and active_path.read_text().strip() else []

changed = False
for inbox in inbox_items:
    if inbox.get('dispatchedTaskId'):
        continue
    if inbox.get('status') not in {'queued', 'dispatched'}:
        continue
    matches = []
    for active in active_items:
        if active.get('sourceInboxId'):
            continue
        if active.get('repoPath') != inbox.get('repoPath'):
            continue
        if active.get('taskDescription') != inbox.get('taskDescription'):
            continue
        matches.append(active)
    if len(matches) == 1:
        match = matches[0]
        inbox['status'] = 'dispatched'
        inbox['dispatchedTaskId'] = match['id']
        if match.get('startedAt'):
            inbox['dispatchedAt'] = match['startedAt']
        match['sourceInboxId'] = inbox['id']
        changed = True

if changed:
    write_json_atomic(inbox_path, inbox_items)
    write_json_atomic(active_path, active_items)

print(json.dumps({
    'recovered': changed,
    'inboxCount': len(inbox_items),
    'activeCount': len(active_items)
}, indent=2, ensure_ascii=False))
PY
