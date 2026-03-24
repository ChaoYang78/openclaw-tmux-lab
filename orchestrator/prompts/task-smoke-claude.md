Task ID: task-smoke-claude
Agent: claude
Description: Smoke test only: inspect repo briefly, then print exactly FINAL_STATUS: done and a one-line summary. Do not modify files.
Worktree: /Users/ShiXin/Documents/Workspace/develop/openclaw-tmux-lab/worktrees/smoke-claude
Branch: feat/smoke-claude

Protocol:
- Start by briefly inspecting the repo.
- Make only the requested change.
- Run tests with: python3 -m unittest discover -s tests -q
- If blocked or missing context, print a line that starts with: NEEDS_INPUT:
- When complete, print a line that starts with: FINAL_STATUS: done
- If you fail and cannot continue, print a line that starts with: FINAL_STATUS: failed
- End with a concise summary.
