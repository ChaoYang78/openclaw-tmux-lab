#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "Usage: $0 <session> <message>" >&2
  exit 1
fi

SESSION="$1"
shift
MESSAGE="$*"

tmux send-keys -t "$SESSION" "$MESSAGE" Enter
