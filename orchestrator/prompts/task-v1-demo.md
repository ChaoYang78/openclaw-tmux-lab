Task ID: task-v1-demo
Agent: demo
Description: Demo protocol validation
Worktree: /Users/ShiXin/Documents/Workspace/develop/openclaw-tmux-lab/worktrees/v1-demo
Branch: feat/v1-demo

Protocol:
- Start by briefly inspecting the repo.
- Make only the requested change.
- Run tests with: python3 -m unittest discover -s tests -q
- If blocked or missing context, print a line that starts with: NEEDS_INPUT:
- When complete, print a line that starts with: FINAL_STATUS: done
- If you fail and cannot continue, print a line that starts with: FINAL_STATUS: failed
- End with a concise summary.
