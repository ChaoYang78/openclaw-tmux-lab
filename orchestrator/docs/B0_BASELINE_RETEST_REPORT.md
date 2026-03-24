# B0 Baseline Retest Report

Last updated: 2026-03-22 14:14 Asia/Shanghai
Status: in progress

## Purpose
This is the working report file for the B0 baseline retest.

Use this file to record the actual retest results based on:
- `B0_BASELINE_RETEST_PLAN.md`
- `B0_BASELINE_RETEST_REPORT_TEMPLATE.md`

This report should stay factual, compact, and execution-oriented.

---

# 1. Report Metadata

- Report date: 2026-03-22 14:14 Asia/Shanghai
- Operator: telegram-agent
- Environment / host: Stones-Office-Mac-mini2.local
- Branch / revision: `main` @ `c9ae539`
- Scope of retest: B0 mainline lifecycle spot-check covering done / failed / needs_input, artifact integrity, runtime/state alignment, light re-entry sanity, and one synthetic multi-round interaction visibility check

---

# 2. Executive Summary

## Overall baseline judgment
- Current system status:
  - [ ] Confirmed usable baseline
  - [x] Partially usable baseline
  - [ ] Unstable baseline
  - [ ] Inconclusive

## Short summary
- What definitely works:
  - dispatch → spawn → marker detection → reconcile → finalize → archive works on current deterministic done path
  - failed path can also be detected deterministically and archived cleanly
  - needs_input path is detected and retained in active state with waiting_input phase
  - per-task task files, marker spec files, prompt files, log files, history files, and event files were all produced for the sampled tasks
  - in the synthetic B0-07 sample, three interaction rounds were all externally visible in the raw log layer
- What partially works:
  - codex tasks remain in `booting` phase until reconcile observes final evidence; there is no intermediate phase advancement to `executing` during the sampled runs
  - needs_input sample was validated with `demo` worker rather than a real codex/claude blocked scenario
  - in the synthetic B0-07 sample, multi-round interaction visibility was strong in logs but weak in event/state preservation: only one `needs_input_detected` event was retained and only the latest `needsInput` survived in final task state
  - B0-07 final summary extraction succeeded functionally but still captured shell/zsh tail noise after closure
- What is clearly broken:
  - no new hard failure reproduced in this B0 pass
  - previously known race-condition / write-safety issues were not re-triggered in this small sample, so they remain carry-forward issues rather than newly reproduced breakage here
- What remains uncertain:
  - concurrent active-task write safety under real overlap is still not re-proven in this pass
  - tmux/session anomaly handling outside the happy-path samples is still not re-proven in this pass
  - worker non-response / missing final marker behavior was not yet re-sampled here

---

# 3. Retest Results by Area

## B0-01 Mainline Done Path

### Test description
- Task used: `code_agent-20260322-141259-gd99`
- Worker: `codex`
- Expected behavior: task dispatches, spawns tmux worker, runs unittest command, emits deterministic done marker and summary, gets finalized and archived

### Observed behavior
- Dispatch: successful; task id, branch, worktree, session, and nonce were created
- Spawn: successful; tmux session `code_agent-gd99` came up and log capture started
- Marker detection: deterministic done marker `:::OPENCLAW::jv4q1or2su::STATUS::DONE:::` detected by reconcile
- Reconcile: successful; task status moved from `running` to `done`, phase to `finalizing`
- Finalize: successful; summary extracted as `Repo briefly inspected; python3 -m unittest discover -s tests -q passed (1 test, OK).`
- Archive: successful; task moved into `tasks/history/` and removed from active index

### Artifact check
- per-task state file: initially created; later removed from active task area after archive
- active index: updated correctly; done task removed after archive
- marker spec: present
- prompt file: present
- tmux session: present during run, dead after finalize/archive
- pane log: present
- summary extraction: present and clean
- archive/history output: present and parseable

### Classification
- [x] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
- Event log shows `task_created` → `task_dispatched` → `session_started` → `final_status_detected` → `final_summary_detected` → `task_finalized` → `task_archived`
- Sample remained in `booting` phase until reconcile observed final status; no intermediate `executing` phase was recorded for this codex run

---

## B0-02 Failed Path

### Test description
- Task used: `code_agent-20260322-141317-35mz`
- Worker: `codex`
- Expected behavior: task dispatches, spawns, emits deterministic failed marker plus summary, gets finalized and archived

### Observed behavior
- Dispatch: successful
- Spawn: successful; tmux session `code_agent-35mz` came up and log capture started
- Marker detection: deterministic failed marker `:::OPENCLAW::4iaropc1rk::STATUS::FAILED:::` detected by reconcile
- Reconcile: successful; task status moved from `running` to `failed`, phase to `finalizing`
- Finalize: successful; summary extracted as `Intentional failure-path retest; no files were modified and this task is treated as blocked by design.`
- Archive: successful; task moved into `tasks/history/` and removed from active index

### Artifact check
- per-task state file: initially created; later removed from active task area after archive
- active index: updated correctly; failed task removed after archive
- marker spec: present
- prompt file: present
- tmux session: present during run, dead after finalize/archive
- pane log: present
- summary extraction: present and clean
- archive/history output: present and parseable

### Classification
- [x] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
- This was an intentional failed-path retest, not a naturally occurring worker/runtime failure
- Same observation as done path: codex run stayed in `booting` until reconcile saw final evidence

---

## B0-03 Needs Input Path

### Test description
- Task used: `code_agent-20260322-141317-dbmx`
- Worker: `demo`
- Expected behavior: task dispatches, spawns, emits deterministic needs_input marker, reconcile keeps task active in waiting_input state

### Observed behavior
- Dispatch: successful
- Spawn: successful; tmux session `code_agent-dbmx` came up and log capture started
- Marker detection: deterministic needs_input marker `:::OPENCLAW::m978d30jg5::NEEDS_INPUT::demo worker ready:::` detected by reconcile
- Reconcile: successful; task status moved from `running` to `needs_input`, phase from `executing` to `waiting_input`
- Finalize / transition: no finalize/archival; task remained active as expected for needs_input
- Archive / retained active state: retained in `active-tasks.json`

### Artifact check
- per-task state file: present and parseable
- active index: present and coherent; task retained as active
- marker spec: present
- prompt file: present
- tmux session: still alive
- pane log: present
- need/input extraction: present as `demo worker ready`
- archive/history output: not expected yet for this path and none created

### Classification
- [x] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
- This sample used the built-in `demo` worker, so it confirms the needs_input handling path but not yet a real codex/claude blocked interaction

---

## B0-04 Artifact Integrity Check

### Scope checked
- sampled artifacts from `code_agent-20260322-141259-gd99`, `code_agent-20260322-141317-35mz`, and `code_agent-20260322-141317-dbmx`

### Observed results
- parseability of per-task state files: yes for active tasks; archived tasks readable from `tasks/history/`
- parseability of active index: yes; currently contains only the needs_input task
- marker spec consistency: yes; markers and nonces align with detected log evidence
- prompt file presence: yes
- pane log presence: yes
- archive/history artifact coherence: yes for sampled done/failed tasks

### Classification
- [x] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
- Artifact integrity looked coherent in this small baseline sample
- This does not re-prove concurrent-write safety

---

## B0-05 Runtime / State Alignment Check

### Scope checked
- sampled runtime/session state for three B0 tasks after reconcile/finalize transitions

### Observed results
- running task vs live tmux session: yes for needs_input sample; `code_agent-dbmx` remained alive while task stayed active in `waiting_input`
- completed task vs cleaned session: yes for sampled done and failed tasks; `code_agent-gd99` and `code_agent-35mz` were dead after archive
- orphan session check: none observed in sampled tasks
- state/runtime mismatch observed: none obvious in sampled tasks after reconcile

### Classification
- [x] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
- This only covers sampled normal-path transitions, not abnormal tmux/session failures

---

## B0-06 Re-entry Sanity Check

### Scope checked
- repeated reconcile after needs_input state had already been established

### Observed results
- repeated reconcile behavior: rerun preserved `needs_input` / `waiting_input` state
- repeated finalize behavior: not directly re-invoked on archived tasks in this pass
- duplicate side effects observed: none obvious on repeated reconcile for active needs_input sample
- obvious inconsistency observed: none obvious in this light rerun

### Classification
- [ ] Confirmed Working
- [x] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
- This was intentionally light and does not count as full idempotency verification
- Archived-task repeated finalize/archive behavior still needs dedicated M1 treatment

---

## B0-07 Multi-round Interaction Visibility Check

### Scope checked
- synthetic task `b0-multiround-20260322-142437-7hyf`
- worker: `demo-multiround`
- design: one task emits 3 distinct `NEEDS_INPUT` rounds, then emits `STATUS::DONE` and `SUMMARY`

### Observed results
- number of interaction rounds observed: 3 in raw log output
- whether each round was visible in pane/log output: yes; log showed round-1 / round-2 / round-3 distinctly
- whether event history preserved the progression: no; event history retained only one `needs_input_detected` event, and it captured round-2 rather than a full 3-round progression
- whether task state stayed coherent across rounds: partially; task reached `needs_input` / `waiting_input`, later closed to done/archive, but only the latest `needsInput` value survived in final state (`round-3: provide third clarification`)
- whether worker/session stayed alive across rounds: yes
- whether clean closure after the interaction rounds succeeded: yes, but final summary extraction included shell/zsh tail noise after task closure

### Classification
- [ ] Confirmed Working
- [x] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
- This sample confirms your concern: single-shot interaction was too weak a proxy
- Current system can *see* multi-round interaction in logs, but does not yet preserve the full interaction sequence cleanly at the event/state layer
- This is a real M1-grade issue because future longer-running tasks will need externally visible multi-round progress and interaction traces

---

# 4. Confirmed Working Items

- Deterministic marker detection worked for done / failed / needs_input in this sample set
- Done and failed tasks finalized and archived cleanly with extracted summary
- Needs_input task stayed active with coherent waiting_input state and live tmux session
- Task artifacts (prompt, marker spec, log, events, task/history JSON) were produced coherently in this sample
- Runtime/file-state alignment was good for the sampled normal paths
- In B0-07, three interaction rounds were all visible from the raw log layer and the task still closed successfully afterward

---

# 5. Confirmed Weak Points

- Codex tasks remained in `booting` until final evidence was observed; intermediate execution-state visibility is weak
- Needs_input was only sampled through `demo`, not yet through a real blocked codex/claude path
- Re-entry sanity only received a light check; repeated finalize/archive convergence is still not proven here
- Worker-output noise remains structurally important even though current summary extraction succeeded on these samples
- In B0-07, multi-round interaction progression was not preserved cleanly in event history; only one `needs_input_detected` event survived
- In B0-07, state collapsed the interaction history into the latest `needsInput` snapshot instead of preserving the 3-round sequence
- In B0-07, final summary extraction still admitted shell/zsh tail contamination after task closure

---

# 6. Broken or High-Risk Items

- Previously known active-index write race remains a high-risk carry-forward item even though it was not re-triggered here
- Worker non-response / missing-final-marker abnormal path remains untested in this B0 pass
- tmux abnormal exit / orphan-session recovery remains untested in this B0 pass
- Multi-round interaction history is currently high-risk because the raw log is richer than the event/state layer; external reconcile can see evidence, but durable progression retention is incomplete

---

# 7. Uncertain Items Requiring More Evidence

- concurrent active-task updates under overlap
- repeated finalize/archive behavior on already-archived tasks
- real codex/claude needs_input behavior
- worker-side silence or partial-output handling
- whether multi-round interaction should be preserved primarily in event history, state snapshots, or both

---

# 8. M1 Carry-Forward Issues

List only issues that clearly belong to foundation hardening.

- harden worker-side status emission and abnormal output handling, especially worker non-response / missing final marker / partial output cases
- improve state-model clarity around codex `booting` vs `executing` visibility
- address active index safe-write / concurrency protection
- add stronger idempotency and recovery coverage for reconcile / finalize / archive
- extend tmux abnormal-state handling beyond happy-path samples
- define how multi-round interaction progression is durably represented so that external reconcile can see more than just the last `needsInput` snapshot
- prevent post-close shell/zsh noise from contaminating final summary extraction

---

# 9. Recommended Next Action

- [x] Proceed to M1 with current baseline understanding
- [ ] Run additional retest before entering M1
- [ ] Fix blocking issue before M1 starts

### Recommendation note
Proceed to M1, but treat this B0 pass as a factual baseline rather than a full proof. The system currently shows a usable low-level execution substrate with deterministic closure on sampled normal paths. B0-07 also confirmed that future multi-round interactive work is a real foundation concern: the raw log layer is already informative enough, but the event/state layer still compresses too much of the interaction history and summary closure still needs stricter tail filtering. M1 should now focus on hardening these already-visible weaknesses rather than re-arguing whether a baseline exists.

---

# 10. One-Paragraph Conclusion

The current system is not just a conceptual prototype; in this B0 retest it successfully completed a deterministic done path, a deterministic failed path, a retained needs_input path, and one synthetic three-round interaction sample that still closed successfully. That is enough to confirm a partially usable baseline exists. At the same time, the B0-07 sample exposed an important foundation weakness: multi-round interaction is visible in raw logs, but the event/state layer currently preserves only a compressed view of that progression, and summary closure still admits post-task shell noise. Together with the already-known risks around write safety, idempotent recovery, and tmux anomaly handling, these now stand as explicit M1 hardening inputs rather than vague historical concerns.
