#!/usr/bin/env python3
import argparse
import fcntl
import hashlib
import json
import os
import pathlib
import tempfile
from contextlib import contextmanager
from datetime import datetime


def now_iso():
    return datetime.now().astimezone().isoformat(timespec='seconds')


def normalize_checkpoint_payload(value):
    if value is None:
        return ""
    if not isinstance(value, str):
        value = json.dumps(value, ensure_ascii=False, sort_keys=True)
    return "\n".join(line.rstrip() for line in value.strip().splitlines()).strip()


def make_evidence_fingerprint(evidence_type, *, payload="", nonce="", status="", source_line=""):
    normalized_payload = normalize_checkpoint_payload(payload)
    normalized_source_line = normalize_checkpoint_payload(source_line)
    pieces = [evidence_type]
    if evidence_type == "needs_input":
        pieces.append(normalized_payload)
    elif evidence_type == "terminal_status":
        pieces.extend([nonce or "", status or "", normalized_source_line])
    elif evidence_type == "summary":
        pieces.extend([nonce or "", normalized_payload])
    else:
        pieces.extend([nonce or "", status or "", normalized_payload, normalized_source_line])
    digest_input = "::".join(pieces)
    digest = hashlib.sha256(digest_input.encode("utf-8")).hexdigest()[:16]
    return f"{evidence_type}:{digest}"


def load_json(path, default):
    p = pathlib.Path(path)
    if not p.exists():
        return default
    text = p.read_text(encoding="utf-8").strip()
    if not text:
        return default
    try:
        return json.loads(text)
    except json.JSONDecodeError as e:
        raise SystemExit(f"Malformed JSON in {p}: {e}") from e


def write_json(path, data):
    p = pathlib.Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    payload = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    fd, tmp_path = tempfile.mkstemp(prefix=f".{p.name}.", suffix=".tmp", dir=str(p.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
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


@contextmanager
def file_lock(lock_path):
    p = pathlib.Path(lock_path)
    p.parent.mkdir(parents=True, exist_ok=True)
    with p.open("a+", encoding="utf-8") as f:
        fcntl.flock(f.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(f.fileno(), fcntl.LOCK_UN)


def index_lock_path(active_path):
    p = pathlib.Path(active_path)
    return p.parent / f".{p.name}.lock"


def ensure_task_index(active_path, task):
    with file_lock(index_lock_path(active_path)):
        items = load_json(active_path, [])
        task_id = task["taskId"]
        replaced = False
        for i, item in enumerate(items):
            current_id = item.get("taskId") or item.get("id")
            if current_id == task_id:
                items[i] = task
                replaced = True
                break
        if not replaced:
            items.append(task)
        write_json(active_path, items)


def append_event(events_path, task_id, event_type, **kwargs):
    event = {
        "ts": now_iso(),
        "taskId": task_id,
        "type": event_type,
    }
    for key, value in kwargs.items():
        if value is None:
            continue
        if key == "from_":
            key = "from"
        event[key] = value
    p = pathlib.Path(events_path)
    p.parent.mkdir(parents=True, exist_ok=True)
    with p.open("a", encoding="utf-8") as f:
        f.write(json.dumps(event, ensure_ascii=False) + "\n")


def load_task(task_path):
    task = load_json(task_path, {})
    if not task:
        return {}
    return ensure_snapshot_defaults(task)


def ensure_snapshot_defaults(task):
    task.setdefault("schemaVersion", 1)
    task.setdefault("interactionRound", 0)
    task.setdefault("finalizeState", None)
    task.setdefault("finalizeRequestedAt", None)
    task.setdefault("finalizedAt", None)
    task.setdefault("terminal_source", None)
    consumed = task.setdefault("consumedEvidence", {})
    runtime_observation = task.setdefault("runtimeObservation", {})

    abnormal_exit = runtime_observation.setdefault("abnormalExit", {})
    abnormal_exit.setdefault("consecutiveRounds", 0)
    abnormal_exit.setdefault("lastSeenAt", None)


    needs_input = consumed.setdefault("needs_input", {})
    needs_input.setdefault("fingerprint", None)
    needs_input.setdefault("payload", None)
    needs_input.setdefault("seenAt", None)
    needs_input.setdefault("round", 0)

    terminal_status = consumed.setdefault("terminal_status", {})
    terminal_status.setdefault("fingerprint", None)
    terminal_status.setdefault("status", None)
    terminal_status.setdefault("seenAt", None)

    summary = consumed.setdefault("summary", {})
    summary.setdefault("fingerprint", None)
    summary.setdefault("payload", None)
    summary.setdefault("seenAt", None)

    return task


def save_task(task_path, active_path, task):
    task = ensure_snapshot_defaults(task)
    write_json(task_path, task)
    ensure_task_index(active_path, task)


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)

    init_p = sub.add_parser("init")
    init_p.add_argument("--task-path", required=True)
    init_p.add_argument("--active-path", required=True)
    init_p.add_argument("--events-path", required=True)
    init_p.add_argument("--task-id", required=True)
    init_p.add_argument("--role", required=True)
    init_p.add_argument("--worker", required=True)
    init_p.add_argument("--model", default="")
    init_p.add_argument("--repo-path", required=True)
    init_p.add_argument("--worktree-path", required=True)
    init_p.add_argument("--branch", required=True)
    init_p.add_argument("--tmux-session", required=True)
    init_p.add_argument("--task-description", required=True)
    init_p.add_argument("--prompt-file", required=True)
    init_p.add_argument("--log-file", required=True)
    init_p.add_argument("--source-inbox-id", default="")
    init_p.add_argument("--status", default="queued")
    init_p.add_argument("--phase", default="created")
    init_p.add_argument("--marker-nonce", required=True)
    init_p.add_argument("--markers-file", default="")

    upd_p = sub.add_parser("update")
    upd_p.add_argument("--task-path", required=True)
    upd_p.add_argument("--active-path", required=True)
    upd_p.add_argument("--events-path", required=True)
    upd_p.add_argument("--set", action="append", default=[])
    upd_p.add_argument("--event")
    upd_p.add_argument("--note")
    upd_p.add_argument("--session")
    upd_p.add_argument("--data-json")

    arch_p = sub.add_parser("archive")
    arch_p.add_argument("--task-path", required=True)
    arch_p.add_argument("--active-path", required=True)
    arch_p.add_argument("--events-path", required=True)
    arch_p.add_argument("--history-path", required=True)

    fp_p = sub.add_parser("fingerprint")
    fp_p.add_argument("--type", required=True)
    fp_p.add_argument("--payload", default="")
    fp_p.add_argument("--nonce", default="")
    fp_p.add_argument("--status", default="")
    fp_p.add_argument("--source-line", default="")

    evt_p = sub.add_parser("event")
    evt_p.add_argument("--events-path", required=True)
    evt_p.add_argument("--task-id", required=True)
    evt_p.add_argument("--event", required=True)
    evt_p.add_argument("--note")
    evt_p.add_argument("--session")
    evt_p.add_argument("--data-json")

    args = parser.parse_args()

    if args.cmd == "init":
        ts = now_iso()
        source_inbox_id = args.source_inbox_id or None
        nonce = args.marker_nonce
        task = {
            "taskId": args.task_id,
            "id": args.task_id,
            "schemaVersion": 1,
            "sourceInboxId": source_inbox_id,
            "role": args.role,
            "worker": args.worker,
            "agent": args.worker,
            "model": args.model or None,
            "repoPath": args.repo_path,
            "worktreePath": args.worktree_path,
            "branch": args.branch,
            "tmuxSession": args.tmux_session,
            "status": args.status,
            "phase": args.phase,
            "createdAt": ts,
            "startedAt": None,
            "updatedAt": ts,
            "completedAt": None,
            "exitCode": None,
            "summary": None,
            "needsInput": None,
            "interactionRound": 0,
            "finalizeState": None,
            "finalizeRequestedAt": None,
            "finalizedAt": None,
            "terminal_source": None,
            "runtimeObservation": {
                "abnormalExit": {
                    "consecutiveRounds": 0,
                    "lastSeenAt": None,
                }
            },
            "error": None,
            "taskDescription": args.task_description,
            "promptFile": args.prompt_file,
            "logFile": args.log_file,
            "markerNonce": nonce,
            "markersFile": args.markers_file or None,
            "markers": {
                "statusDone": f":::OPENCLAW::{nonce}::STATUS::DONE:::",
                "statusFailed": f":::OPENCLAW::{nonce}::STATUS::FAILED:::",
                "summaryPrefix": f":::OPENCLAW::{nonce}::SUMMARY::",
                "needsInputPrefix": f":::OPENCLAW::{nonce}::NEEDS_INPUT::",
            },
            "consumedEvidence": {
                "needs_input": {
                    "fingerprint": None,
                    "payload": None,
                    "seenAt": None,
                    "round": 0,
                },
                "terminal_status": {
                    "fingerprint": None,
                    "status": None,
                    "seenAt": None,
                },
                "summary": {
                    "fingerprint": None,
                    "payload": None,
                    "seenAt": None,
                },
            },
        }
        save_task(args.task_path, args.active_path, task)
        pathlib.Path(args.events_path).parent.mkdir(parents=True, exist_ok=True)
        pathlib.Path(args.events_path).touch()
        append_event(args.events_path, args.task_id, "task_created")
        append_event(args.events_path, args.task_id, "task_dispatched")
        print(json.dumps(task, ensure_ascii=False))
        return

    if args.cmd == "update":
        task = load_task(args.task_path)
        if not task:
            raise SystemExit(f"Task file not found or empty: {args.task_path}")
        before_status = task.get("status")
        before_phase = task.get("phase")
        for item in args.set:
            if "=" not in item:
                raise SystemExit(f"Invalid --set value: {item}")
            key, raw = item.split("=", 1)
            if raw == "null":
                value = None
            elif raw == "true":
                value = True
            elif raw == "false":
                value = False
            else:
                try:
                    value = json.loads(raw)
                except json.JSONDecodeError:
                    value = raw
            target = task
            parts = key.split('.')
            for part in parts[:-1]:
                if part not in target or not isinstance(target[part], dict):
                    target[part] = {}
                target = target[part]
            target[parts[-1]] = value
        task["updatedAt"] = now_iso()
        save_task(args.task_path, args.active_path, task)
        if task.get("status") != before_status:
            append_event(args.events_path, task["taskId"], "status_changed", from_=before_status, to=task.get("status"))
        if task.get("phase") != before_phase:
            append_event(args.events_path, task["taskId"], "phase_changed", from_=before_phase, to=task.get("phase"))
        if args.event:
            data = json.loads(args.data_json) if args.data_json else None
            append_event(args.events_path, task["taskId"], args.event, note=args.note, session=args.session, data=data)
        print(json.dumps(task, ensure_ascii=False))
        return

    if args.cmd == "archive":
        task = load_task(args.task_path)
        if not task:
            raise SystemExit(f"Task file not found or empty: {args.task_path}")
        task["phase"] = "archived"
        task["finalizeState"] = "archived"
        task["updatedAt"] = now_iso()
        write_json(args.history_path, task)
        task_path = pathlib.Path(args.task_path)
        if task_path.exists():
            task_path.unlink()
        with file_lock(index_lock_path(args.active_path)):
            items = load_json(args.active_path, [])
            task_id = task["taskId"]
            items = [x for x in items if (x.get("taskId") or x.get("id")) != task_id]
            write_json(args.active_path, items)
        append_event(args.events_path, task_id, "phase_changed", from_="finalizing", to="archived")
        append_event(args.events_path, task_id, "task_archived")
        print(json.dumps(task, ensure_ascii=False))
        return

    if args.cmd == "fingerprint":
        print(make_evidence_fingerprint(
            args.type,
            payload=args.payload,
            nonce=args.nonce,
            status=args.status,
            source_line=args.source_line,
        ))
        return

    if args.cmd == "event":
        data = json.loads(args.data_json) if args.data_json else None
        append_event(args.events_path, args.task_id, args.event, note=args.note, session=args.session, data=data)
        print(json.dumps({
            "taskId": args.task_id,
            "event": args.event,
            "ok": True,
        }, ensure_ascii=False))
        return


if __name__ == "__main__":
    main()
