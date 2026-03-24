#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <task_id|session>" >&2
  exit 1
fi

TARGET="$1"
LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TASKS_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"

python3 - "$TARGET" "$TASKS_FILE" <<'PY'
import json, pathlib, subprocess, sys

target = sys.argv[1]
path = pathlib.Path(sys.argv[2])
items = json.loads(path.read_text()) if path.exists() and path.read_text().strip() else []
match = None
for item in items:
    current_id = item.get("taskId") or item.get("id")
    if current_id == target or item.get("tmuxSession") == target:
        match = item
        break
if not match:
    raise SystemExit(f"Task/session not found: {target}")

session = match["tmuxSession"]
log_file = pathlib.Path(match.get("logFile", ""))
log_tail = ""
if log_file.exists():
    lines = log_file.read_text(errors="replace").splitlines()
    log_tail = "\n".join(lines[-30:])

alive = subprocess.run(["tmux", "has-session", "-t", session], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
tmux_alive = alive.returncode == 0
pane = ""
if tmux_alive:
    pane = subprocess.check_output(["tmux", "capture-pane", "-pt", session, "-S", "-50"], text=True, errors="replace")

runtime_observation = match.get("runtimeObservation") or {}
abnormal_exit = runtime_observation.get("abnormalExit") or {}

summary = {
    "taskId": match.get("taskId") or match.get("id"),
    "role": match.get("role"),
    "worker": match.get("worker") or match.get("agent"),
    "model": match.get("model"),
    "status": match.get("status"),
    "phase": match.get("phase"),
    "terminalSource": match.get("terminal_source"),
    "finalizeState": match.get("finalizeState"),
    "runtimeObservation": runtime_observation,
    "abnormalExitRounds": abnormal_exit.get("consecutiveRounds") or 0,
    "abnormalExitLastSeenAt": abnormal_exit.get("lastSeenAt"),
    "tmuxSession": session,
    "tmuxAlive": tmux_alive,
    "branch": match.get("branch"),
    "worktreePath": match.get("worktreePath"),
    "updatedAt": match.get("updatedAt"),
    "needsInput": match.get("needsInput"),
    "summary": match.get("summary"),
    "error": match.get("error"),
    "logTail": log_tail,
    "paneTail": pane,
}
print(json.dumps(summary, indent=2, ensure_ascii=False))
PY
