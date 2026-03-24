# B0 Baseline Retest Report Template

Last updated: 2026-03-22 10:06 Asia/Shanghai

## Purpose
This template is used to record the B0 baseline retest in a consistent way.

Use it after running the baseline retest defined in `B0_BASELINE_RETEST_PLAN.md`.

---

# 1. Report Metadata

- Report date:
- Operator:
- Environment / host:
- Branch / revision:
- Scope of retest:

---

# 2. Executive Summary

## Overall baseline judgment
- Current system status:
  - [ ] Confirmed usable baseline
  - [ ] Partially usable baseline
  - [ ] Unstable baseline
  - [ ] Inconclusive

## Short summary
- What definitely works:
- What partially works:
- What is clearly broken:
- What remains uncertain:

---

# 3. Retest Results by Area

## B0-01 Mainline Done Path

### Test description
- Task used:
- Expected behavior:

### Observed behavior
- Dispatch:
- Spawn:
- Marker detection:
- Reconcile:
- Finalize:
- Archive:

### Artifact check
- per-task state file:
- active index:
- marker spec:
- prompt file:
- tmux session:
- pane log:
- summary extraction:
- archive/history output:

### Classification
- [ ] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
-

---

## B0-02 Failed Path

### Test description
- Task used:
- Expected behavior:

### Observed behavior
- Dispatch:
- Spawn:
- Marker detection:
- Reconcile:
- Finalize:
- Archive:

### Artifact check
- per-task state file:
- active index:
- marker spec:
- prompt file:
- tmux session:
- pane log:
- summary extraction:
- archive/history output:

### Classification
- [ ] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
-

---

## B0-03 Needs Input Path

### Test description
- Task used:
- Expected behavior:

### Observed behavior
- Dispatch:
- Spawn:
- Marker detection:
- Reconcile:
- Finalize / transition:
- Archive / retained active state:

### Artifact check
- per-task state file:
- active index:
- marker spec:
- prompt file:
- tmux session:
- pane log:
- need/input extraction:
- archive/history output:

### Classification
- [ ] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
-

---

## B0-04 Artifact Integrity Check

### Scope checked
-

### Observed results
- parseability of per-task state files:
- parseability of active index:
- marker spec consistency:
- prompt file presence:
- pane log presence:
- archive/history artifact coherence:

### Classification
- [ ] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
-

---

## B0-05 Runtime / State Alignment Check

### Scope checked
-

### Observed results
- running task vs live tmux session:
- completed task vs cleaned session:
- orphan session check:
- state/runtime mismatch observed:

### Classification
- [ ] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
-

---

## B0-06 Re-entry Sanity Check

### Scope checked
-

### Observed results
- repeated reconcile behavior:
- repeated finalize behavior:
- duplicate side effects observed:
- obvious inconsistency observed:

### Classification
- [ ] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
-

---

## B0-07 Multi-round Interaction Visibility Check

### Scope checked
-

### Observed results
- number of interaction rounds observed:
- whether each round was visible in pane/log output:
- whether event history preserved the progression:
- whether task state stayed coherent across rounds:
- whether worker/session stayed alive across rounds:
- whether clean closure after the interaction rounds succeeded:

### Classification
- [ ] Confirmed Working
- [ ] Partially Working
- [ ] Broken
- [ ] Uncertain / Needs More Evidence

### Notes
-

---

# 4. Confirmed Working Items

- 
- 
- 

---

# 5. Confirmed Weak Points

- 
- 
- 

---

# 6. Broken or High-Risk Items

- 
- 
- 

---

# 7. Uncertain Items Requiring More Evidence

- 
- 
- 

---

# 8. M1 Carry-Forward Issues

List only issues that clearly belong to foundation hardening.

- 
- 
- 

---

# 9. Recommended Next Action

- [ ] Proceed to M1 with current baseline understanding
- [ ] Run additional retest before entering M1
- [ ] Fix blocking issue before M1 starts

### Recommendation note
-

---

# 10. One-Paragraph Conclusion

-
