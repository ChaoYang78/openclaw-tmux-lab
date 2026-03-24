#!/usr/bin/env bash
set -euo pipefail

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TASKS_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"

python3 - "$TASKS_FILE" <<'PY'
import json, pathlib, subprocess, sys
path = pathlib.Path(sys.argv[1])
if not path.exists() or not path.read_text().strip():
    print("[]")
    raise SystemExit(0)

tasks = json.loads(path.read_text())
for task in tasks:
    session = task.get("tmuxSession")
    alive = subprocess.run(["tmux", "has-session", "-t", session], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    task["tmuxAlive"] = alive.returncode == 0
    task["derivedStatus"] = task.get("status", "running")
    log_file = pathlib.Path(task.get("logFile", ""))
    if log_file.exists():
        text = log_file.read_text(errors="replace")
        if "FINAL_STATUS: done" in text:
            task["derivedStatus"] = "done"
        elif "FINAL_STATUS: failed" in text:
            task["derivedStatus"] = "failed"
        elif "NEEDS_INPUT:" in text:
            task["derivedStatus"] = "needs_input"
        elif "auto-confirmed codex trust prompt" in text:
            task["derivedStatus"] = task.get("status", "running")
        elif not task["tmuxAlive"] and task["derivedStatus"] == "running":
            task["derivedStatus"] = "failed"
print(json.dumps(tasks, indent=2, ensure_ascii=False))
PY
