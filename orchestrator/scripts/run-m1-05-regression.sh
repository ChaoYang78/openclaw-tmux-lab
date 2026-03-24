#!/usr/bin/env bash
set -euo pipefail

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SRC_ROOT="$LAB_ROOT/orchestrator"
TMP_ROOT="$(mktemp -d /tmp/openclaw-m105-regression.XXXXXX)"
TEST_ROOT="$TMP_ROOT/orchestrator"

cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

cp -R "$SRC_ROOT" "$TEST_ROOT"
cd "$TEST_ROOT"

mkdir -p tasks/events tasks/history tasks/markers logs prompts
printf '[]\n' > tasks/active-tasks.json

pass() {
  printf '[PASS] %s\n' "$1"
}

fail() {
  printf '[FAIL] %s\n' "$1" >&2
  exit 1
}

reset_state() {
  rm -f tasks/*.json tasks/events/*.jsonl tasks/history/*.json logs/* prompts/* tasks/markers/* || true
  mkdir -p tasks/events tasks/history tasks/markers logs prompts
  printf '[]\n' > tasks/active-tasks.json
}

assert_json() {
  local file="$1"
  local code="$2"
  python3 - "$file" "$code" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
code = sys.argv[2]
obj = json.loads(path.read_text())
ns = {"obj": obj}
exec(code, ns, ns)
PY
}

run_case_abnormal_exit_promotion() {
  reset_state

  local task_id="t-abnormal"
  local session="t-abnormal-session"
  local log_file="$TEST_ROOT/logs/${session}.log"
  local status_file="$TEST_ROOT/tasks/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"
  local prompt_file="$TEST_ROOT/prompts/${task_id}.md"
  local markers_file="$TEST_ROOT/tasks/markers/${task_id}.env"
  local nonce="nonceab1234"

  echo test > "$prompt_file"
  : > "$log_file"

  ./scripts/task-state.py init \
    --task-path "$status_file" \
    --active-path tasks/active-tasks.json \
    --events-path "$events_file" \
    --task-id "$task_id" \
    --role code_agent \
    --worker codex \
    --model gpt-5.4 \
    --repo-path "$TEST_ROOT" \
    --worktree-path "$TEST_ROOT" \
    --branch test \
    --tmux-session "$session" \
    --task-description test \
    --prompt-file "$prompt_file" \
    --log-file "$log_file" \
    --status running \
    --phase executing \
    --marker-nonce "$nonce" \
    --markers-file "$markers_file" >/dev/null

  ./scripts/reconcile-tasks.sh >/dev/null
  assert_json "$status_file" "assert obj['status']=='running'; assert obj['phase']=='abnormal_exit'; assert obj['runtimeObservation']['abnormalExit']['consecutiveRounds']==1"
  pass 'abnormal_exit first detection'

  ./scripts/reconcile-tasks.sh >/dev/null
  assert_json "$status_file" "assert obj['status']=='running'; assert obj['phase']=='abnormal_exit'; assert obj['runtimeObservation']['abnormalExit']['consecutiveRounds']==2"
  pass 'abnormal_exit persistence round 2'

  ./scripts/reconcile-tasks.sh >/dev/null
  local history_file="$TEST_ROOT/tasks/history/${task_id}.json"
  [ -f "$history_file" ] || fail 'abnormal_exit promotion should archive task'
  assert_json "$history_file" "assert obj['status']=='failed'; assert obj['phase']=='archived'; assert obj['terminal_source']=='runtime_inference'"
  pass 'abnormal_exit promoted to runtime_inference failure and archived'
}

run_case_protocol_evidence_wins() {
  reset_state

  local task_id="t-terminal"
  local session="t-terminal-session"
  local log_file="$TEST_ROOT/logs/${session}.log"
  local status_file="$TEST_ROOT/tasks/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"
  local prompt_file="$TEST_ROOT/prompts/${task_id}.md"
  local markers_file="$TEST_ROOT/tasks/markers/${task_id}.env"
  local nonce="noncecd5678"
  local status_done=":::OPENCLAW::${nonce}::STATUS::DONE:::"
  local summary_prefix=":::OPENCLAW::${nonce}::SUMMARY::"

  echo test > "$prompt_file"
  cat > "$log_file" <<EOF
${status_done}
${summary_prefix}done summary:::
[worker:codex] exit code: 0
EOF

  ./scripts/task-state.py init \
    --task-path "$status_file" \
    --active-path tasks/active-tasks.json \
    --events-path "$events_file" \
    --task-id "$task_id" \
    --role code_agent \
    --worker codex \
    --model gpt-5.4 \
    --repo-path "$TEST_ROOT" \
    --worktree-path "$TEST_ROOT" \
    --branch test \
    --tmux-session "$session" \
    --task-description test \
    --prompt-file "$prompt_file" \
    --log-file "$log_file" \
    --status running \
    --phase executing \
    --marker-nonce "$nonce" \
    --markers-file "$markers_file" >/dev/null

  ./scripts/reconcile-tasks.sh >/dev/null
  local history_file="$TEST_ROOT/tasks/history/${task_id}.json"
  [ -f "$history_file" ] || fail 'protocol evidence case should archive task'
  assert_json "$history_file" "assert obj['status']=='done'; assert obj['phase']=='archived'; assert obj['terminal_source']=='protocol_evidence'"
  pass 'protocol evidence wins and archives with protocol_evidence terminal_source'
}

run_case_dispatch_session_collision() {
  reset_state

  local repo_root
  repo_root="$(cd "$TEST_ROOT/.." && pwd)"
  local repo_path="$repo_root/repo"
  local worktrees_dir="$repo_root/worktrees"
  mkdir -p "$repo_path" "$worktrees_dir"
  if [ ! -d "$repo_path/.git" ]; then
    git -C "$repo_path" init -q
    git -C "$repo_path" config user.name regression
    git -C "$repo_path" config user.email regression@example.com
    echo ok > "$repo_path/.gitignore"
    git -C "$repo_path" add .gitignore
    git -C "$repo_path" commit -qm init
  fi

  local session="t-collision-session"
  tmux new-session -d -s "$session" -c "$repo_path" "bash -lc 'sleep 30'"

  set +e
  ./scripts/spawn-agent.sh \
    "t-collision" "$session" demo "$repo_path" "$worktrees_dir/t-collision" "feat/t-collision" "collision test" "" code_agent "" "noncecolli1" >/tmp/m105-collision.out 2>/tmp/m105-collision.err
  local rc=$?
  set -e
  tmux kill-session -t "$session" >/dev/null 2>&1 || true

  [ "$rc" -eq 2 ] || fail 'session collision should exit 2'
  local history_file="$TEST_ROOT/tasks/history/t-collision.json"
  [ -f "$history_file" ] || fail 'session collision should archive task'
  assert_json "$history_file" "assert obj['status']=='failed'; assert obj['phase']=='archived'; assert obj['terminal_source']=='dispatch_failure'"
  python3 - <<'PY'
from pathlib import Path
text = Path('tasks/events/t-collision.jsonl').read_text()
assert 'dispatch_failure' in text
assert 'session_collision' in text
PY
  pass 'session collision becomes dispatch_failure and archives'
}

run_case_observation_surfaces_abnormal_exit() {
  reset_state

  local task_id="t-observe"
  local session="t-observe-session"
  local log_file="$TEST_ROOT/logs/${session}.log"
  local status_file="$TEST_ROOT/tasks/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"
  local prompt_file="$TEST_ROOT/prompts/${task_id}.md"
  local markers_file="$TEST_ROOT/tasks/markers/${task_id}.env"
  local nonce="nonceobs123"

  echo test > "$prompt_file"
  : > "$log_file"

  ./scripts/task-state.py init \
    --task-path "$status_file" \
    --active-path tasks/active-tasks.json \
    --events-path "$events_file" \
    --task-id "$task_id" \
    --role code_agent \
    --worker codex \
    --model gpt-5.4 \
    --repo-path "$TEST_ROOT" \
    --worktree-path "$TEST_ROOT" \
    --branch test \
    --tmux-session "$session" \
    --task-description test \
    --prompt-file "$prompt_file" \
    --log-file "$log_file" \
    --status running \
    --phase executing \
    --marker-nonce "$nonce" \
    --markers-file "$markers_file" >/dev/null

  ./scripts/reconcile-tasks.sh >/dev/null

  python3 - <<'PY'
import json, subprocess
raw = subprocess.check_output(['./scripts/list-tasks.sh'], text=True)
items = json.loads(raw)
assert len(items) == 1
item = items[0]
assert item['phase'] == 'abnormal_exit'
assert item['abnormalExitRounds'] == 1
assert item['terminalSource'] is None
PY

  python3 - <<'PY'
import json, subprocess
raw = subprocess.check_output(['./scripts/capture-status.sh', 't-observe'], text=True)
obj = json.loads(raw)
assert obj['phase'] == 'abnormal_exit'
assert obj['abnormalExitRounds'] == 1
assert obj['runtimeObservation']['abnormalExit']['consecutiveRounds'] == 1
assert obj['terminalSource'] is None
PY
  pass 'list/capture surfaces expose abnormal_exit observation state'
}

run_case_archived_truth_not_rewritten() {
  reset_state

  local task_id="t-archived-truth"
  local history_file="$TEST_ROOT/tasks/history/${task_id}.json"
  local active_file="$TEST_ROOT/tasks/active-tasks.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"

  cat > "$history_file" <<'EOF'
{
  "taskId": "t-archived-truth",
  "status": "done",
  "phase": "archived",
  "terminal_source": "protocol_evidence",
  "summary": "archived truth",
  "finalizeState": "archived"
}
EOF

  printf '[]\n' > "$active_file"
  : > "$events_file"

  ./scripts/reconcile-tasks.sh >/dev/null

  python3 - <<'PY'
import json
from pathlib import Path
obj = json.loads(Path('tasks/history/t-archived-truth.json').read_text())
assert obj['status'] == 'done'
assert obj['phase'] == 'archived'
assert obj['terminal_source'] == 'protocol_evidence'
assert obj['summary'] == 'archived truth'
PY

  python3 - <<'PY'
from pathlib import Path
p = Path('tasks/events/t-archived-truth.jsonl')
text = p.read_text() if p.exists() else ''
assert 'runtime_exit_promoted_to_failure' not in text
assert 'task_recovered' not in text
PY
  pass 'archived terminal truth is not rewritten by later reconcile pass'
}

run_case_post_terminal_cleanup_incomplete() {
  reset_state

  local task_id="t-cleanup-incomplete"
  local session="t-cleanup-incomplete-session"
  local log_file="$TEST_ROOT/logs/${session}.log"
  local status_file="$TEST_ROOT/tasks/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"
  local prompt_file="$TEST_ROOT/prompts/${task_id}.md"
  local markers_file="$TEST_ROOT/tasks/markers/${task_id}.env"
  local nonce="noncecln123"
  local fakebin="$TEST_ROOT/fakebin-cleanup"

  mkdir -p "$fakebin"
  cat > "$fakebin/tmux" <<'EOF'
#!/usr/bin/env bash
cmd="$1"
shift || true
case "$cmd" in
  has-session)
    exit 0
    ;;
  kill-session)
    exit 0
    ;;
  *)
    command tmux "$cmd" "$@"
    ;;
esac
EOF
  chmod +x "$fakebin/tmux"

  echo test > "$prompt_file"
  cat > "$log_file" <<EOF
:::OPENCLAW::${nonce}::STATUS::DONE:::
:::OPENCLAW::${nonce}::SUMMARY::cleanup anomaly:::
[worker:codex] exit code: 0
EOF

  ./scripts/task-state.py init \
    --task-path "$status_file" \
    --active-path tasks/active-tasks.json \
    --events-path "$events_file" \
    --task-id "$task_id" \
    --role code_agent \
    --worker codex \
    --model gpt-5.4 \
    --repo-path "$TEST_ROOT" \
    --worktree-path "$TEST_ROOT" \
    --branch test \
    --tmux-session "$session" \
    --task-description test \
    --prompt-file "$prompt_file" \
    --log-file "$log_file" \
    --status done \
    --phase finalizing \
    --marker-nonce "$nonce" \
    --markers-file "$markers_file" >/dev/null

  PATH="$fakebin:$PATH" ./scripts/finalize-task.sh "$task_id" done >/dev/null

  local history_file="$TEST_ROOT/tasks/history/${task_id}.json"
  [ -f "$history_file" ] || fail 'cleanup_incomplete case should archive task'
  python3 - <<'PY'
import json
from pathlib import Path
obj = json.loads(Path('tasks/history/t-cleanup-incomplete.json').read_text())
assert obj['status'] == 'done'
assert obj['phase'] == 'archived'
assert obj['terminal_source'] is None or obj['terminal_source'] in {'protocol_evidence', 'runtime_inference', 'dispatch_failure'}
text = Path('tasks/events/t-cleanup-incomplete.jsonl').read_text()
assert 'post_terminal_anomaly' in text
assert 'cleanup_incomplete' in text
PY
  pass 'cleanup_incomplete recorded as post_terminal_anomaly without rewriting truth'
}

run_case_post_terminal_orphan_artifact() {
  reset_state

  local task_id="t-orphan-artifact"
  local session="t-orphan-artifact-session"
  local log_file="$TEST_ROOT/logs/${session}.log"
  local status_file="$TEST_ROOT/tasks/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"
  local prompt_file="$TEST_ROOT/prompts/${task_id}.md"
  local markers_file="$TEST_ROOT/tasks/markers/${task_id}.env"
  local nonce="nonceorph12"
  local task_state_bak="$TEST_ROOT/scripts/task-state.py.bak.m105"

  cp "$TEST_ROOT/scripts/task-state.py" "$task_state_bak"
  python3 - <<'PY'
from pathlib import Path
p = Path('scripts/task-state.py')
text = p.read_text()
needle = "        with file_lock(index_lock_path(args.active_path)):\n            items = load_json(args.active_path, [])\n            task_id = task[\"taskId\"]\n            items = [x for x in items if (x.get(\"taskId\") or x.get(\"id\")) != task_id]\n            write_json(args.active_path, items)\n"
replacement = "        with file_lock(index_lock_path(args.active_path)):\n            items = load_json(args.active_path, [])\n            task_id = task[\"taskId\"]\n            orphan_items = list(items)\n            for x in orphan_items:\n                current_id = x.get(\"taskId\") or x.get(\"id\")\n                if current_id == task_id:\n                    x[\"phase\"] = \"finalizing\"\n            write_json(args.active_path, orphan_items)\n        write_json(args.task_path, task)\n"
if needle not in text:
    raise SystemExit('archive monkeypatch anchor not found')
p.write_text(text.replace(needle, replacement))
PY

  echo test > "$prompt_file"
  cat > "$log_file" <<EOF
:::OPENCLAW::${nonce}::STATUS::DONE:::
:::OPENCLAW::${nonce}::SUMMARY::orphan anomaly:::
[worker:codex] exit code: 0
EOF

  ./scripts/task-state.py init \
    --task-path "$status_file" \
    --active-path tasks/active-tasks.json \
    --events-path "$events_file" \
    --task-id "$task_id" \
    --role code_agent \
    --worker codex \
    --model gpt-5.4 \
    --repo-path "$TEST_ROOT" \
    --worktree-path "$TEST_ROOT" \
    --branch test \
    --tmux-session "$session" \
    --task-description test \
    --prompt-file "$prompt_file" \
    --log-file "$log_file" \
    --status done \
    --phase finalizing \
    --marker-nonce "$nonce" \
    --markers-file "$markers_file" >/dev/null

  ./scripts/finalize-task.sh "$task_id" done >/dev/null
  mv "$task_state_bak" "$TEST_ROOT/scripts/task-state.py"

  local history_file="$TEST_ROOT/tasks/history/${task_id}.json"
  [ -f "$history_file" ] || fail 'orphan_artifact case should archive task'
  python3 - <<'PY'
import json
from pathlib import Path
history = json.loads(Path('tasks/history/t-orphan-artifact.json').read_text())
assert history['status'] == 'done'
assert history['phase'] == 'archived'
text = Path('tasks/events/t-orphan-artifact.jsonl').read_text()
assert 'post_terminal_anomaly' in text
assert 'orphan_artifact' in text
active = json.loads(Path('tasks/active-tasks.json').read_text())
assert any((item.get('taskId') or item.get('id')) == 't-orphan-artifact' for item in active)
assert Path('tasks/t-orphan-artifact.json').exists()
PY
  pass 'orphan_artifact recorded as post_terminal_anomaly without rewriting archived truth'
}

run_case_r9a_snapshot_rebuilds_active_index() {
  reset_state

  local task_id="t-r9a-snapshot"
  local status_file="$TEST_ROOT/tasks/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"

  cat > "$status_file" <<'EOF'
{
  "taskId": "t-r9a-snapshot",
  "id": "t-r9a-snapshot",
  "role": "code_agent",
  "worker": "codex",
  "status": "running",
  "phase": "executing",
  "tmuxSession": "t-r9a-snapshot-session",
  "taskDescription": "snapshot only active repair"
}
EOF
  printf '[]\n' > tasks/active-tasks.json
  : > "$events_file"

  ./scripts/reconcile-tasks.sh >/dev/null

  python3 - <<'PY'
import json
from pathlib import Path
active = json.loads(Path('tasks/active-tasks.json').read_text())
assert any((item.get('taskId') or item.get('id')) == 't-r9a-snapshot' for item in active)
text = Path('tasks/events/t-r9a-snapshot.jsonl').read_text()
assert 'index_drift' in text
assert 'rebuild_active_index_from_snapshot' in text
PY
  pass 'R9a repairs missing active index entry from snapshot authority'
}

run_case_r9a_active_rebuilds_snapshot() {
  reset_state

  local events_file="$TEST_ROOT/tasks/events/t-r9a-active.jsonl"
  cat > tasks/active-tasks.json <<'EOF'
[
  {
    "taskId": "t-r9a-active",
    "id": "t-r9a-active",
    "role": "docs_agent",
    "worker": "codex",
    "status": "running",
    "phase": "executing",
    "tmuxSession": "t-r9a-active-session",
    "taskDescription": "active only snapshot repair"
  }
]
EOF
  : > "$events_file"

  ./scripts/reconcile-tasks.sh >/dev/null

  python3 - <<'PY'
import json
from pathlib import Path
snap = json.loads(Path('tasks/t-r9a-active.json').read_text())
assert snap['taskId'] == 't-r9a-active'
assert snap['status'] == 'running'
assert snap['phase'] in {'executing', 'abnormal_exit'}
text = Path('tasks/events/t-r9a-active.jsonl').read_text()
assert 'index_drift' in text
assert 'rebuild_snapshot_from_active_index' in text
PY
  pass 'R9a repairs missing snapshot from active index when no stronger durable state exists'
}

run_case_r9b_dead_runtime_classifies_not_terminalizes() {
  reset_state

  local task_id="t-r9b-dead-runtime"
  local status_file="$TEST_ROOT/tasks/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"

  cat > "$status_file" <<'EOF'
{
  "taskId": "t-r9b-dead-runtime",
  "id": "t-r9b-dead-runtime",
  "role": "code_agent",
  "worker": "codex",
  "status": "running",
  "phase": "executing",
  "tmuxSession": "t-r9b-dead-runtime-session",
  "taskDescription": "r9b dead runtime classification",
  "runtimeObservation": {
    "abnormalExit": {
      "consecutiveRounds": 0,
      "lastSeenAt": null
    }
  }
}
EOF
  cat > tasks/active-tasks.json <<'EOF'
[
  {
    "taskId": "t-r9b-dead-runtime",
    "id": "t-r9b-dead-runtime",
    "role": "code_agent",
    "worker": "codex",
    "status": "running",
    "phase": "executing",
    "tmuxSession": "t-r9b-dead-runtime-session",
    "taskDescription": "r9b dead runtime classification"
  }
]
EOF
  : > "$events_file"

  ./scripts/reconcile-tasks.sh >/dev/null

  python3 - <<'PY'
import json
from pathlib import Path
snap = json.loads(Path('tasks/t-r9b-dead-runtime.json').read_text())
assert snap['status'] == 'running'
assert snap['phase'] == 'abnormal_exit'
assert (snap.get('runtimeObservation') or {}).get('abnormalExit', {}).get('consecutiveRounds') == 1
text = Path('tasks/events/t-r9b-dead-runtime.jsonl').read_text()
assert 'state_reality_divergence' in text
assert 'runtime_abnormal_exit_detected' in text
assert 'runtime_exit_promoted_to_failure' not in text
assert 'task_archived' not in text
PY
  pass 'R9b dead runtime contradiction classifies to abnormal_exit without direct terminalization'
}

run_case_r9b_runtime_recovery_resolves_divergence() {
  reset_state

  local task_id="t-r9b-runtime-recovery"
  local session="t-r9b-runtime-recovery-session"
  local status_file="$TEST_ROOT/tasks/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"
  local fakebin="$TEST_ROOT/fakebin-r9b"

  mkdir -p "$fakebin"
  cat > "$fakebin/tmux" <<'EOF'
#!/usr/bin/env bash
cmd="$1"
shift || true
case "$cmd" in
  has-session)
    exit 0
    ;;
  *)
    command tmux "$cmd" "$@"
    ;;
esac
EOF
  chmod +x "$fakebin/tmux"

  cat > "$status_file" <<'EOF'
{
  "taskId": "t-r9b-runtime-recovery",
  "id": "t-r9b-runtime-recovery",
  "role": "code_agent",
  "worker": "codex",
  "status": "running",
  "phase": "abnormal_exit",
  "tmuxSession": "t-r9b-runtime-recovery-session",
  "taskDescription": "r9b runtime recovery",
  "runtimeObservation": {
    "abnormalExit": {
      "consecutiveRounds": 2,
      "lastSeenAt": "2026-03-24T00:00:00+08:00"
    }
  }
}
EOF
  cat > tasks/active-tasks.json <<EOF
[
  {
    "taskId": "$task_id",
    "id": "$task_id",
    "role": "code_agent",
    "worker": "codex",
    "status": "running",
    "phase": "abnormal_exit",
    "tmuxSession": "$session",
    "taskDescription": "r9b runtime recovery"
  }
]
EOF
  : > "$events_file"

  PATH="$fakebin:$PATH" ./scripts/reconcile-tasks.sh >/dev/null

  python3 - <<'PY'
import json
from pathlib import Path
snap = json.loads(Path('tasks/t-r9b-runtime-recovery.json').read_text())
assert snap['status'] == 'running'
assert snap['phase'] == 'executing'
assert (snap.get('runtimeObservation') or {}).get('abnormalExit', {}).get('consecutiveRounds') == 0
text = Path('tasks/events/t-r9b-runtime-recovery.jsonl').read_text()
assert 'state_reality_divergence' in text
assert 'runtime_exit_promoted_to_failure' not in text
PY
  pass 'R9b runtime recovery resolves abnormal_exit back to executing without terminalization'
}

run_case_r9c_terminal_convergence_anomaly_is_audit_only() {
  reset_state

  local task_id="t-r9c-terminal-mismatch"
  local snapshot_file="$TEST_ROOT/tasks/${task_id}.json"
  local history_file="$TEST_ROOT/tasks/history/${task_id}.json"
  local events_file="$TEST_ROOT/tasks/events/${task_id}.jsonl"

  cat > "$snapshot_file" <<'EOF'
{
  "taskId": "t-r9c-terminal-mismatch",
  "id": "t-r9c-terminal-mismatch",
  "role": "code_agent",
  "worker": "codex",
  "status": "failed",
  "phase": "finalizing",
  "finalizeState": "finalized",
  "terminal_source": "runtime_inference",
  "completedAt": "2026-03-24T01:00:00+08:00",
  "finalizedAt": "2026-03-24T01:00:00+08:00",
  "summary": "snapshot side",
  "error": "tmux session exited unexpectedly"
}
EOF
  cat > "$history_file" <<'EOF'
{
  "taskId": "t-r9c-terminal-mismatch",
  "id": "t-r9c-terminal-mismatch",
  "role": "code_agent",
  "worker": "codex",
  "status": "done",
  "phase": "archived",
  "finalizeState": "archived",
  "terminal_source": "protocol_evidence",
  "completedAt": "2026-03-24T01:00:00+08:00",
  "finalizedAt": "2026-03-24T01:00:00+08:00",
  "summary": "archive side",
  "error": null
}
EOF
  printf '[]\n' > tasks/active-tasks.json
  : > "$events_file"

  local snapshot_before history_before
  snapshot_before="$(cat "$snapshot_file")"
  history_before="$(cat "$history_file")"

  ./scripts/reconcile-tasks.sh >/dev/null

  python3 - <<'PY'
import json
from pathlib import Path
text = Path('tasks/events/t-r9c-terminal-mismatch.jsonl').read_text()
assert 'terminal_convergence_anomaly' in text
assert 'runtime_inference' in text
assert 'protocol_evidence' in text
assert 'snapshot/archive terminal truth mismatch detected; no automatic repair applied' in text
PY
  [ "$snapshot_before" = "$(cat "$snapshot_file")" ] || fail 'R9c should not rewrite snapshot truth'
  [ "$history_before" = "$(cat "$history_file")" ] || fail 'R9c should not rewrite archived truth'
  pass 'R9c terminal convergence anomaly is audit-only and does not rewrite truth'
}

main() {
  bash -n scripts/spawn-agent.sh
  bash -n scripts/reconcile-tasks.sh
  bash -n scripts/finalize-task.sh
  bash -n scripts/list-tasks.sh
  bash -n scripts/recover-orphans.sh
  bash -n scripts/orchestrate-once.sh
  bash -n scripts/capture-status.sh
  python3 -m py_compile scripts/task-state.py
  pass 'static validation'

  run_case_abnormal_exit_promotion
  run_case_protocol_evidence_wins
  run_case_dispatch_session_collision
  run_case_observation_surfaces_abnormal_exit
  run_case_archived_truth_not_rewritten
  run_case_post_terminal_cleanup_incomplete
  run_case_post_terminal_orphan_artifact
  run_case_r9a_snapshot_rebuilds_active_index
  run_case_r9a_active_rebuilds_snapshot
  run_case_r9b_dead_runtime_classifies_not_terminalizes
  run_case_r9b_runtime_recovery_resolves_divergence
  run_case_r9c_terminal_convergence_anomaly_is_audit_only

  printf '\nM1-05 regression: OK\n'
}

main "$@"
