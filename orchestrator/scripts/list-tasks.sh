#!/usr/bin/env bash
set -euo pipefail

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TASKS_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"

python3 - "$TASKS_FILE" <<'PY'
import json, pathlib, subprocess, sys


path = pathlib.Path(sys.argv[1])
if not path.exists() or not path.read_text().strip():
    print('[]')
    raise SystemExit(0)

items = json.loads(path.read_text())
out = []
for item in items:
    session = item.get('tmuxSession')
    alive = subprocess.run(['tmux', 'has-session', '-t', session], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    runtime_observation = item.get('runtimeObservation') or {}
    abnormal_exit = runtime_observation.get('abnormalExit') or {}
    out.append({
        'taskId': item.get('taskId') or item.get('id'),
        'sourceInboxId': item.get('sourceInboxId'),
        'role': item.get('role'),
        'worker': item.get('worker') or item.get('agent'),
        'status': item.get('status'),
        'phase': item.get('phase'),
        'terminalSource': item.get('terminal_source'),
        'finalizeState': item.get('finalizeState'),
        'abnormalExitRounds': abnormal_exit.get('consecutiveRounds') or 0,
        'abnormalExitLastSeenAt': abnormal_exit.get('lastSeenAt'),
        'tmuxSession': session,
        'tmuxAlive': alive.returncode == 0,
        'branch': item.get('branch'),
        'worktreePath': item.get('worktreePath'),
        'updatedAt': item.get('updatedAt'),
    })

print(json.dumps(out, indent=2, ensure_ascii=False))
PY
