#!/usr/bin/env bash
set -euo pipefail

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TASKS_FILE="$LAB_ROOT/orchestrator/tasks/active-tasks.json"
FINALIZE="$LAB_ROOT/orchestrator/scripts/finalize-task.sh"
TASK_STATE="$LAB_ROOT/orchestrator/scripts/task-state.py"
TASKS_DIR="$LAB_ROOT/orchestrator/tasks"
EVENTS_DIR="$TASKS_DIR/events"

mkdir -p "$TASKS_DIR" "$EVENTS_DIR"
[ -f "$TASKS_FILE" ] || printf '[]\n' > "$TASKS_FILE"

python3 - "$TASKS_FILE" "$TASKS_DIR" "$EVENTS_DIR" <<'PY' >/dev/null
import json, pathlib, sys
from datetime import datetime


def now_iso():
    return datetime.now().astimezone().isoformat(timespec='seconds')


def append_event(events_path: pathlib.Path, task_id: str, event: str, note=None, data=None):
    events_path.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        'ts': now_iso(),
        'taskId': task_id,
        'event': event,
    }
    if note:
        payload['note'] = note
    if data is not None:
        payload['data'] = data
    with events_path.open('a', encoding='utf-8') as f:
        f.write(json.dumps(payload, ensure_ascii=False) + '\n')


active_path = pathlib.Path(sys.argv[1])
tasks_dir = pathlib.Path(sys.argv[2])
events_dir = pathlib.Path(sys.argv[3])
history_dir = tasks_dir / 'history'
items = json.loads(active_path.read_text()) if active_path.exists() and active_path.read_text().strip() else []
normalized = []
normalized_ids = set()
active_by_id = {}


def terminal_projection(task: dict):
    return {
        'status': task.get('status'),
        'terminal_source': task.get('terminal_source'),
        'finalizeState': task.get('finalizeState'),
        'completedAt': task.get('completedAt'),
        'finalizedAt': task.get('finalizedAt'),
        'summary': task.get('summary'),
        'error': task.get('error'),
    }


def check_terminal_convergence(task_id: str, snapshot_path: pathlib.Path):
    history_path = history_dir / f'{task_id}.json'
    if not snapshot_path.exists() or not history_path.exists():
        return
    if not snapshot_path.read_text().strip() or not history_path.read_text().strip():
        return
    snapshot = json.loads(snapshot_path.read_text())
    history = json.loads(history_path.read_text())
    snapshot_terminal = terminal_projection(snapshot)
    history_terminal = terminal_projection(history)
    if snapshot_terminal == history_terminal:
        return
    mismatches = {}
    for key in sorted(set(snapshot_terminal) | set(history_terminal)):
        if snapshot_terminal.get(key) != history_terminal.get(key):
            mismatches[key] = {
                'snapshot': snapshot_terminal.get(key),
                'archive': history_terminal.get(key),
            }
    append_event(
        events_dir / f'{task_id}.jsonl',
        task_id,
        'terminal_convergence_anomaly',
        note='snapshot/archive terminal truth mismatch detected; no automatic repair applied',
        data={
            'family': 'terminal_convergence_anomaly',
            'subtype': 'terminal_convergence_anomaly',
            'mismatches': mismatches,
        }
    )

for item in items:
    task_id = item.get('taskId') or item.get('id')
    if not task_id:
        continue
    active_by_id[task_id] = item
    if item.get('phase') == 'archived':
        continue
    status = item.get('status', 'running')
    phase = item.get('phase') or (
        'waiting_input' if status == 'needs_input'
        else 'executing' if status == 'running'
        else 'finalizing' if status in {'done', 'failed'}
        else 'created'
    )
    task_path = tasks_dir / f'{task_id}.json'
    if task_path.exists() and task_path.read_text().strip():
        task = json.loads(task_path.read_text())
    else:
        task = dict(item)
        task['taskDescription'] = task.get('taskDescription') or 'repaired legacy active task'
        append_event(
            events_dir / f'{task_id}.jsonl',
            task_id,
            'index_drift',
            note='active index entry had no task snapshot; snapshot rebuilt from active index',
            data={'subtype': 'index_drift', 'repair': 'rebuild_snapshot_from_active_index'}
        )
    task['taskId'] = task.get('taskId') or task_id
    task['id'] = task.get('id') or task['taskId']
    task['worker'] = task.get('worker') or task.get('agent')
    task['agent'] = task.get('agent') or task.get('worker')
    task['status'] = task.get('status') or status
    task['phase'] = task.get('phase') or phase
    task['updatedAt'] = task.get('updatedAt') or now_iso()
    task.setdefault('markerNonce', None)
    task.setdefault('markersFile', None)
    task.setdefault('markers', {})
    task_path.write_text(json.dumps(task, indent=2, ensure_ascii=False) + '\n')
    (events_dir / f'{task_id}.jsonl').touch(exist_ok=True)
    check_terminal_convergence(task_id, task_path)
    normalized.append(task)
    normalized_ids.add(task['taskId'])

for task_path in sorted(tasks_dir.glob('*.json')):
    if task_path.name in {'active-tasks.json', 'inbox.json'}:
        continue
    task_id = task_path.stem
    if task_id in normalized_ids:
        continue
    if not task_path.read_text().strip():
        continue
    if history_dir.joinpath(f'{task_id}.json').exists():
        check_terminal_convergence(task_id, task_path)
        continue
    task = json.loads(task_path.read_text())
    phase = task.get('phase')
    if phase == 'archived':
        continue
    task['taskId'] = task.get('taskId') or task_id
    task['id'] = task.get('id') or task['taskId']
    task['worker'] = task.get('worker') or task.get('agent')
    task['agent'] = task.get('agent') or task.get('worker')
    task['updatedAt'] = task.get('updatedAt') or now_iso()
    task.setdefault('markerNonce', None)
    task.setdefault('markersFile', None)
    task.setdefault('markers', {})
    normalized.append(task)
    normalized_ids.add(task['taskId'])
    append_event(
        events_dir / f'{task_id}.jsonl',
        task_id,
        'index_drift',
        note='task snapshot existed without active index entry; active index rebuilt from snapshot',
        data={'subtype': 'index_drift', 'repair': 'rebuild_active_index_from_snapshot'}
    )
    check_terminal_convergence(task_id, task_path)

active_path.write_text(json.dumps(normalized, indent=2, ensure_ascii=False) + '\n')
PY

TMP_RECONCILE="$(mktemp)"
python3 - "$TASKS_FILE" <<'PY' > "$TMP_RECONCILE"
import json, pathlib, subprocess, sys, re

ANSI_RE = re.compile(r'\x1b\[[0-9;?]*[ -/]*[@-~]')
LEGACY_PREFIX = r'[\s•>*-]*'

def clean_text(text: str) -> str:
    return ANSI_RE.sub('', text).replace('\r', '')

def last_match(text: str, pattern: str):
    matches = re.findall(pattern, text, re.MULTILINE)
    return matches[-1].strip() if matches else None

def last_prefixed_payload(text: str, prefix: str):
    found = None
    for line in text.splitlines():
        if prefix in line:
            payload = line.split(prefix, 1)[1]
            if payload.endswith(':::'):
                payload = payload[:-3]
            found = payload.strip()
    return found

path = pathlib.Path(sys.argv[1])
if not path.exists() or not path.read_text().strip():
    raise SystemExit(0)

items = json.loads(path.read_text())
for item in items:
    session = item.get('tmuxSession')
    task_id = item.get('taskId') or item.get('id')
    if item.get('phase') == 'archived':
        continue
    worker = item.get('worker') or item.get('agent')
    task_path = pathlib.Path(item.get('taskFile') or (path.parent / f"{task_id}.json"))
    task_snapshot = json.loads(task_path.read_text()) if task_path.exists() and task_path.read_text().strip() else dict(item)
    consumed = task_snapshot.get('consumedEvidence') or {}
    needs_checkpoint = consumed.get('needs_input') or {}
    terminal_checkpoint = consumed.get('terminal_status') or {}
    interaction_round = task_snapshot.get('interactionRound') or 0
    finalize_state = task_snapshot.get('finalizeState')
    current_phase = task_snapshot.get('phase') or item.get('phase') or 'executing'
    runtime_observation = task_snapshot.get('runtimeObservation') or {}
    abnormal_exit = runtime_observation.get('abnormalExit') or {}
    abnormal_rounds = abnormal_exit.get('consecutiveRounds') or 0
    log_text = ''
    log_file_raw = item.get('logFile') or task_snapshot.get('logFile') or ''
    log_file = pathlib.Path(log_file_raw) if log_file_raw else None
    if log_file and log_file.is_file():
        log_text = log_file.read_text(errors='replace')
    clean_log = clean_text(log_text)
    alive = subprocess.run(['tmux', 'has-session', '-t', session], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    tmux_alive = alive.returncode == 0

    desired_status = item.get('status', 'running')
    desired_phase = item.get('phase', 'executing')
    needs_input = item.get('needsInput')
    note = None
    auto_confirm_trust = False
    evidence = {}
    match_mode = 'deterministic'
    abnormal_action = 'none'
    next_abnormal_rounds = 0
    terminal_source = ''
    divergence_detected = False

    trust_prompt_visible = 'Do you trust the contents of this directory' in clean_log
    trust_prompt_confirmed = '[orchestrator] auto-confirmed codex trust prompt' in clean_log

    markers = item.get('markers') or {}
    status_done = markers.get('statusDone')
    status_failed = markers.get('statusFailed')
    summary_prefix = markers.get('summaryPrefix')
    needs_prefix = markers.get('needsInputPrefix')

    final_done = status_done in clean_log if status_done else False
    final_failed = status_failed in clean_log if status_failed else False
    needs_line = last_prefixed_payload(clean_log, needs_prefix) if needs_prefix else None

    if not any([final_done, final_failed, needs_line is not None]) and not item.get('markerNonce'):
        match_mode = 'legacy'
        final_done = bool(last_match(clean_log, LEGACY_PREFIX + r'FINAL_STATUS:\s*(done)\s*$'))
        final_failed = bool(last_match(clean_log, LEGACY_PREFIX + r'FINAL_STATUS:\s*(failed)\s*$'))
        needs_line = last_match(clean_log, LEGACY_PREFIX + r'NEEDS_INPUT:\s*(.*)$')

    if final_done:
        desired_status = 'done'
        desired_phase = 'finalizing'
        evidence['finalStatus'] = status_done or 'FINAL_STATUS: done'
    elif final_failed:
        desired_status = 'failed'
        desired_phase = 'finalizing'
        evidence['finalStatus'] = status_failed or 'FINAL_STATUS: failed'
    else:
        if needs_line is not None:
            desired_status = 'needs_input'
            desired_phase = 'waiting_input'
            needs_input = needs_line.strip()
            evidence['needsInput'] = (needs_prefix or 'NEEDS_INPUT: ') + needs_input
        elif worker == 'codex' and tmux_alive and trust_prompt_visible and not trust_prompt_confirmed:
            desired_status = 'running'
            desired_phase = 'trust_prompt'
            auto_confirm_trust = True
            evidence['trustPrompt'] = 'Do you trust the contents of this directory'
        elif not tmux_alive and item.get('status') == 'running':
            if current_phase in {'booting', 'trust_prompt', 'executing', 'abnormal_exit'}:
                divergence_detected = True
            if current_phase == 'abnormal_exit':
                desired_status = 'running'
                desired_phase = 'abnormal_exit'
                abnormal_action = 'persisted'
                next_abnormal_rounds = abnormal_rounds + 1
                evidence['abnormalExit'] = 'tmux session exited unexpectedly'
            else:
                desired_status = 'running'
                desired_phase = 'abnormal_exit'
                abnormal_action = 'detected'
                next_abnormal_rounds = 1
                evidence['abnormalExit'] = 'tmux session exited unexpectedly'
        elif tmux_alive and item.get('status') == 'running' and current_phase == 'abnormal_exit':
            divergence_detected = True
            desired_status = 'running'
            desired_phase = 'executing'
            next_abnormal_rounds = 0
        elif tmux_alive and item.get('status') in {'queued', 'running'}:
            desired_status = 'running'
            next_abnormal_rounds = 0
            if item.get('phase') not in {'booting', 'trust_prompt', 'executing'}:
                desired_phase = 'executing'

    if abnormal_action in {'detected', 'persisted'} and next_abnormal_rounds >= 3:
        desired_status = 'failed'
        desired_phase = 'finalizing'
        note = 'tmux session exited unexpectedly'
        abnormal_action = 'promoted'
        terminal_source = 'runtime_inference'

    print(json.dumps({
        'taskId': task_id,
        'taskPath': str(task_path),
        'eventsPath': str(path.parent / 'events' / f'{task_id}.jsonl'),
        'session': session,
        'prevStatus': item.get('status', 'running'),
        'prevPhase': item.get('phase', 'executing'),
        'status': desired_status,
        'phase': desired_phase,
        'needsInput': needs_input,
        'note': note,
        'finalize': desired_status in {'done', 'failed'},
        'autoConfirmTrust': auto_confirm_trust,
        'evidence': evidence,
        'matchMode': match_mode,
        'legacyMatch': match_mode == 'legacy' and any([final_done, final_failed, needs_line is not None]),
        'markerNonce': task_snapshot.get('markerNonce') or item.get('markerNonce') or '',
        'interactionRound': interaction_round,
        'needsCheckpointFingerprint': needs_checkpoint.get('fingerprint'),
        'needsCheckpointPayload': needs_checkpoint.get('payload'),
        'needsCheckpointRound': needs_checkpoint.get('round') or 0,
        'terminalCheckpointFingerprint': terminal_checkpoint.get('fingerprint'),
        'terminalCheckpointStatus': terminal_checkpoint.get('status'),
        'finalizeState': finalize_state or '',
        'currentPhase': current_phase,
        'abnormalAction': abnormal_action,
        'abnormalRounds': abnormal_rounds,
        'nextAbnormalRounds': next_abnormal_rounds,
        'terminalSource': terminal_source,
        'divergenceDetected': divergence_detected,
        'tmuxAlive': tmux_alive,
    }, ensure_ascii=False))
PY

while IFS= read -r line; do
  [ -z "$line" ] && continue
  eval "$(printf '%s' "$line" | python3 -c 'import json, shlex, sys; obj=json.loads(sys.stdin.read()); evidence=obj.get("evidence") or {}; fields={"TASK_ID": obj["taskId"], "TASK_PATH": obj["taskPath"], "EVENTS_PATH": obj["eventsPath"], "SESSION": obj["session"], "PREV_STATUS": obj.get("prevStatus") or "", "PREV_PHASE": obj.get("prevPhase") or "", "STATUS": obj["status"], "PHASE": obj["phase"], "NEEDS_INPUT": obj.get("needsInput") or "", "NOTE": obj.get("note") or "", "FINALIZE_FLAG": "true" if obj["finalize"] else "false", "AUTO_CONFIRM_TRUST": "true" if obj.get("autoConfirmTrust") else "false", "TRUST_EVIDENCE": (evidence.get("trustPrompt") or "")[:240], "NEEDS_EVIDENCE": (evidence.get("needsInput") or "")[:240], "FINAL_EVIDENCE": (evidence.get("finalStatus") or "")[:240], "ABNORMAL_EVIDENCE": (evidence.get("abnormalExit") or "")[:240], "MATCH_MODE": obj.get("matchMode") or "deterministic", "LEGACY_MATCH": "true" if obj.get("legacyMatch") else "false", "MARKER_NONCE": obj.get("markerNonce") or "", "INTERACTION_ROUND": obj.get("interactionRound") or 0, "NEEDS_CHECKPOINT_FINGERPRINT": obj.get("needsCheckpointFingerprint") or "", "NEEDS_CHECKPOINT_PAYLOAD": obj.get("needsCheckpointPayload") or "", "NEEDS_CHECKPOINT_ROUND": obj.get("needsCheckpointRound") or 0, "TERMINAL_CHECKPOINT_FINGERPRINT": obj.get("terminalCheckpointFingerprint") or "", "TERMINAL_CHECKPOINT_STATUS": obj.get("terminalCheckpointStatus") or "", "FINALIZE_STATE": obj.get("finalizeState") or "", "CURRENT_PHASE": obj.get("currentPhase") or "", "ABNORMAL_ACTION": obj.get("abnormalAction") or "none", "ABNORMAL_ROUNDS": obj.get("abnormalRounds") or 0, "NEXT_ABNORMAL_ROUNDS": obj.get("nextAbnormalRounds") or 0, "TERMINAL_SOURCE": obj.get("terminalSource") or "", "DIVERGENCE_DETECTED": "true" if obj.get("divergenceDetected") else "false", "TMUX_ALIVE": "true" if obj.get("tmuxAlive") else "false"}; [print(f"{k}={shlex.quote(str(v))}") for k,v in fields.items()]')"

  UPDATE_ARGS=(
    --task-path "$TASK_PATH"
    --active-path "$TASKS_FILE"
    --events-path "$EVENTS_PATH"
    --set "status=$STATUS"
    --set "phase=$PHASE"
    --set "needsInput=$NEEDS_INPUT"
    --set "runtimeObservation.abnormalExit.consecutiveRounds=$NEXT_ABNORMAL_ROUNDS"
  )

  if [ "$ABNORMAL_ACTION" = "detected" ] || [ "$ABNORMAL_ACTION" = "persisted" ]; then
    UPDATE_ARGS+=(--set "runtimeObservation.abnormalExit.lastSeenAt=$(python3 - <<'PY'
from datetime import datetime
print(datetime.now().astimezone().isoformat(timespec='seconds'))
PY
)")
  fi

  if [ -n "$TERMINAL_SOURCE" ]; then
    UPDATE_ARGS+=(--set "terminal_source=$TERMINAL_SOURCE")
  fi

  "$TASK_STATE" update "${UPDATE_ARGS[@]}" >/dev/null

  if [ "$LEGACY_MATCH" = "true" ]; then
    LEGACY_JSON=$(python3 -c 'import json; print(json.dumps({"warning": "legacy marker matched; upgrade worker to task-scoped deterministic markers"}))')
    "$TASK_STATE" update \
      --task-path "$TASK_PATH" \
      --active-path "$TASKS_FILE" \
      --events-path "$EVENTS_PATH" \
      --event legacy_match \
      --session "$SESSION" \
      --data-json "$LEGACY_JSON" >/dev/null
  fi

  if [ "$AUTO_CONFIRM_TRUST" = "true" ] && [ "$PREV_PHASE" != "trust_prompt" ]; then
    TRUST_DATA_JSON=$(printf '%s' "$TRUST_EVIDENCE" | python3 -c 'import sys,json; print(json.dumps({"evidence": sys.stdin.read()}))')
    "$TASK_STATE" update \
      --task-path "$TASK_PATH" \
      --active-path "$TASKS_FILE" \
      --events-path "$EVENTS_PATH" \
      --event trust_prompt_detected \
      --session "$SESSION" \
      --data-json "$TRUST_DATA_JSON" >/dev/null
    tmux send-keys -t "$SESSION" Enter
    LOG_FILE=$(python3 - "$TASK_PATH" <<'PY'
import json, pathlib, sys
print(json.loads(pathlib.Path(sys.argv[1]).read_text()).get('logFile', ''))
PY
)
    [ -n "$LOG_FILE" ] && echo "[orchestrator] auto-confirmed codex trust prompt" >> "$LOG_FILE"
    "$TASK_STATE" update \
      --task-path "$TASK_PATH" \
      --active-path "$TASKS_FILE" \
      --events-path "$EVENTS_PATH" \
      --set "phase=executing" \
      --event trust_prompt_confirmed \
      --session "$SESSION" \
      --data-json "$TRUST_DATA_JSON" >/dev/null
    continue
  fi

  if [ "$ABNORMAL_ACTION" = "detected" ] || [ "$ABNORMAL_ACTION" = "persisted" ] || [ "$ABNORMAL_ACTION" = "promoted" ]; then
    ABNORMAL_DATA_JSON=$(python3 - <<PY
import json
print(json.dumps({
  "family": "state_reality_divergence" if ${DIVERGENCE_DETECTED@Q} == 'true' else "runtime_abnormal_exit",
  "subtype": "state_reality_divergence" if ${DIVERGENCE_DETECTED@Q} == 'true' else "tmux_session_absent",
  "evidence": ${ABNORMAL_EVIDENCE@Q},
  "previousPhase": ${CURRENT_PHASE@Q},
  "phase": ${PHASE@Q},
  "previousRounds": int(${ABNORMAL_ROUNDS@Q}),
  "rounds": int(${NEXT_ABNORMAL_ROUNDS@Q})
}, ensure_ascii=False))
PY
)
    if [ "$ABNORMAL_ACTION" = "detected" ]; then
      "$TASK_STATE" update \
        --task-path "$TASK_PATH" \
        --active-path "$TASKS_FILE" \
        --events-path "$EVENTS_PATH" \
        --event runtime_abnormal_exit_detected \
        --session "$SESSION" \
        --note "tmux session exited unexpectedly" \
        --data-json "$ABNORMAL_DATA_JSON" >/dev/null
    elif [ "$ABNORMAL_ACTION" = "persisted" ]; then
      "$TASK_STATE" update \
        --task-path "$TASK_PATH" \
        --active-path "$TASKS_FILE" \
        --events-path "$EVENTS_PATH" \
        --event runtime_abnormal_exit_persisted \
        --session "$SESSION" \
        --note "tmux session still absent during reconcile" \
        --data-json "$ABNORMAL_DATA_JSON" >/dev/null
    else
      "$TASK_STATE" update \
        --task-path "$TASK_PATH" \
        --active-path "$TASKS_FILE" \
        --events-path "$EVENTS_PATH" \
        --event runtime_exit_promoted_to_failure \
        --session "$SESSION" \
        --note "tmux session exited unexpectedly" \
        --data-json "$ABNORMAL_DATA_JSON" >/dev/null
    fi
  fi

  if [ "$DIVERGENCE_DETECTED" = "true" ]; then
    DIVERGENCE_DATA_JSON=$(python3 - <<PY
import json
print(json.dumps({
  "family": "state_reality_divergence",
  "subtype": "state_reality_divergence",
  "snapshotStatus": ${PREV_STATUS@Q},
  "snapshotPhase": ${CURRENT_PHASE@Q},
  "runtimeTmuxAlive": True if ${TMUX_ALIVE@Q} == 'true' else False,
  "resolvedStatus": ${STATUS@Q},
  "resolvedPhase": ${PHASE@Q}
}, ensure_ascii=False))
PY
)
    "$TASK_STATE" update \
      --task-path "$TASK_PATH" \
      --active-path "$TASKS_FILE" \
      --events-path "$EVENTS_PATH" \
      --event state_reality_divergence \
      --session "$SESSION" \
      --data-json "$DIVERGENCE_DATA_JSON" >/dev/null
  fi

  if [ "$STATUS" = "needs_input" ] && [ -n "$NEEDS_EVIDENCE" ]; then
    NEEDS_FINGERPRINT=$("$TASK_STATE" fingerprint --type needs_input --payload "$NEEDS_INPUT")
    if [ "$NEEDS_FINGERPRINT" != "$NEEDS_CHECKPOINT_FINGERPRINT" ]; then
      NEXT_ROUND=$((INTERACTION_ROUND + 1))
      NEEDS_DATA_JSON=$(python3 - <<PY
import json
print(json.dumps({
  "evidence": ${NEEDS_EVIDENCE@Q},
  "payload": ${NEEDS_INPUT@Q},
  "fingerprint": ${NEEDS_FINGERPRINT@Q},
  "previousFingerprint": ${NEEDS_CHECKPOINT_FINGERPRINT@Q},
  "previousPayload": ${NEEDS_CHECKPOINT_PAYLOAD@Q},
  "round": $NEXT_ROUND
}, ensure_ascii=False))
PY
)
      "$TASK_STATE" update \
        --task-path "$TASK_PATH" \
        --active-path "$TASKS_FILE" \
        --events-path "$EVENTS_PATH" \
        --set "interactionRound=$NEXT_ROUND" \
        --set "consumedEvidence.needs_input.fingerprint=$NEEDS_FINGERPRINT" \
        --set "consumedEvidence.needs_input.payload=$NEEDS_INPUT" \
        --set "consumedEvidence.needs_input.seenAt=$(python3 - <<'PY'
from datetime import datetime
print(datetime.now().astimezone().isoformat(timespec='seconds'))
PY
)" \
        --set "consumedEvidence.needs_input.round=$NEXT_ROUND" \
        --event needs_input_detected \
        --session "$SESSION" \
        --data-json "$NEEDS_DATA_JSON" >/dev/null
    fi
  fi

  SHOULD_FINALIZE=false
  if [ "$FINALIZE_FLAG" = "true" ] && [ "$TERMINAL_SOURCE" = "runtime_inference" ]; then
    SHOULD_FINALIZE=true
  fi
  if [ "$FINALIZE_FLAG" = "true" ] && [ -n "$FINAL_EVIDENCE" ]; then
    TERMINAL_FINGERPRINT=$("$TASK_STATE" fingerprint --type terminal_status --nonce "$MARKER_NONCE" --status "$STATUS" --source-line "$FINAL_EVIDENCE")
    if [ "$TERMINAL_FINGERPRINT" != "$TERMINAL_CHECKPOINT_FINGERPRINT" ]; then
      EFFECTIVE_TERMINAL_SOURCE="$TERMINAL_SOURCE"
      if [ -z "$EFFECTIVE_TERMINAL_SOURCE" ]; then
        EFFECTIVE_TERMINAL_SOURCE="protocol_evidence"
      fi
      FINAL_DATA_JSON=$(python3 - <<PY
import json
print(json.dumps({
  "evidence": ${FINAL_EVIDENCE@Q},
  "fingerprint": ${TERMINAL_FINGERPRINT@Q},
  "previousFingerprint": ${TERMINAL_CHECKPOINT_FINGERPRINT@Q},
  "previousStatus": ${TERMINAL_CHECKPOINT_STATUS@Q},
  "status": ${STATUS@Q},
  "matchMode": ${MATCH_MODE@Q},
  "terminalSource": ${EFFECTIVE_TERMINAL_SOURCE@Q}
}, ensure_ascii=False))
PY
)
      "$TASK_STATE" update \
        --task-path "$TASK_PATH" \
        --active-path "$TASKS_FILE" \
        --events-path "$EVENTS_PATH" \
        --set "consumedEvidence.terminal_status.fingerprint=$TERMINAL_FINGERPRINT" \
        --set "consumedEvidence.terminal_status.status=$STATUS" \
        --set "consumedEvidence.terminal_status.seenAt=$(python3 - <<'PY'
from datetime import datetime
print(datetime.now().astimezone().isoformat(timespec='seconds'))
PY
)" \
        --set "terminal_source=$EFFECTIVE_TERMINAL_SOURCE" \
        --set "finalizeState=pending" \
        --set "finalizeRequestedAt=$(python3 - <<'PY'
from datetime import datetime
print(datetime.now().astimezone().isoformat(timespec='seconds'))
PY
)" \
        --event final_status_detected \
        --session "$SESSION" \
        --data-json "$FINAL_DATA_JSON" >/dev/null
      SHOULD_FINALIZE=true
    elif [ "$FINALIZE_STATE" = "pending" ] || [ "$FINALIZE_STATE" = "finalized" ]; then
      SHOULD_FINALIZE=true
    fi
  fi

  if [ "$SHOULD_FINALIZE" = "true" ]; then
    "$FINALIZE" "$TASK_ID" "$STATUS" "$NOTE" >/dev/null
  fi
done < "$TMP_RECONCILE"

rm -f "$TMP_RECONCILE"
"$LAB_ROOT/orchestrator/scripts/list-tasks.sh"
