#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 3 ]; then
  echo "Usage: $0 <agent_role> <repo_path> <task_description> [preferred_worker] [model] [source_inbox_id]" >&2
  exit 1
fi

ROLE="$1"
REPO_PATH="$2"
TASK_DESCRIPTION="$3"
PREFERRED_WORKER="${4:-auto}"
MODEL_OVERRIDE="${5:-}"
SOURCE_INBOX_ID="${6:-}"

LAB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORKTREES_DIR="$LAB_ROOT/worktrees"
STAMP="$(date +%Y%m%d-%H%M%S)"
RAND="$(python3 - <<'PY'
import random, string
print(''.join(random.choice(string.ascii_lowercase + string.digits) for _ in range(4)))
PY
)"
MARKER_NONCE="$(python3 - <<'PY'
import random, string
print(''.join(random.choice(string.ascii_lowercase + string.digits) for _ in range(10)))
PY
)"

choose_worker() {
  local role="$1" preferred="$2" desc="$3"
  if [ "$preferred" != "auto" ] && [ -n "$preferred" ]; then
    echo "$preferred"
    return
  fi
  case "$role" in
    test_agent|test) echo "codex" ;;
    docs_agent|docs) echo "claude" ;;
    arch_agent|arch|req_agent|req) echo "claude" ;;
    code_agent|code)
      if printf '%s' "$desc" | grep -Eiq 'refactor|design|architecture|plan|explain|analy[sz]e'; then
        echo "claude"
      else
        echo "codex"
      fi
      ;;
    *) echo "codex" ;;
  esac
}

WORKER="$(choose_worker "$ROLE" "$PREFERRED_WORKER" "$TASK_DESCRIPTION")"
TASK_ID="${ROLE}-${STAMP}-${RAND}"
SESSION="${ROLE}-${RAND}"
BRANCH="feat/${TASK_ID}"
WORKTREE_PATH="$WORKTREES_DIR/${TASK_ID}"

"$LAB_ROOT/orchestrator/scripts/spawn-agent.sh" \
  "$TASK_ID" "$SESSION" "$WORKER" "$REPO_PATH" "$WORKTREE_PATH" "$BRANCH" "$TASK_DESCRIPTION" "$MODEL_OVERRIDE" "$ROLE" "$SOURCE_INBOX_ID" "$MARKER_NONCE"

echo "role=$ROLE"
echo "worker=$WORKER"
echo "task_id=$TASK_ID"
echo "session=$SESSION"
echo "branch=$BRANCH"
echo "worktree=$WORKTREE_PATH"
echo "marker_nonce=$MARKER_NONCE"
