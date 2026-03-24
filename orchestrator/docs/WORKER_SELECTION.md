# Worker Selection V1

## Default routing
- `code_agent` → `codex`
- `test_agent` → `codex`
- `docs_agent` → `claude`
- `arch_agent` → `claude`
- `req_agent` → `claude`

## Heuristic override
When role is `code_agent`, route to `claude` if the task description contains planning-heavy words such as:
- `refactor`
- `design`
- `architecture`
- `plan`
- `explain`
- `analyze` / `analyse`

Otherwise keep `code_agent -> codex`.

## Why
- `codex`: direct implementation, patching, test execution, tight repo work
- `claude`: planning, architecture discussion, longer synthesis, documentation-style outputs

## Constraint
Selection is only a default. Caller may force a worker explicitly via `dispatch-task.sh ... [preferred_worker]`.
