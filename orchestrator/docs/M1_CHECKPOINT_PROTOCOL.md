# M1 Checkpoint Protocol

Status: Draft baseline for implementation  
Updated: 2026-03-22 22:45 Asia/Shanghai

---

## 1. Purpose

This document defines the checkpoint protocol required by the M1 redesign.

Without a checkpoint protocol, the following design goal is incomplete:

> emit process-history events only when newly observed evidence is consumed

That goal depends on a reliable answer to this question:

> which evidence has already been consumed by the orchestrator?

The checkpoint protocol defines:
- ownership
- storage location
- granularity
- fingerprint model
- update semantics
- failure semantics
- terminal evidence resolution

---

## 2. Scope

This protocol applies to the three-script loop:
- `scripts/task-state.py`
- `scripts/reconcile-tasks.sh`
- `scripts/finalize-task.sh`

It governs only **machine-visible evidence consumption**.  
It does not redefine the worker marker protocol itself.

---

## 2.1 Research-Informed Baseline

External engineering guidance reviewed during M1 confirms that checkpointing should be treated as a recovery and replay protocol, not as an incidental helper field.

Implications adopted here:
- checkpoint memory exists to support replay-safe evidence consumption under process re-entry, not just to decorate the current snapshot
- recovery should assume that reconcile or finalize may re-enter after partial progress
- repeated observation loops should be modeled closer to at-least-once delivery with idempotent consumption than to a naive exactly-once fantasy
- checkpoint state must be explicit enough that a restart can distinguish "latest snapshot value" from "already consumed evidence"

---

## 3. Design Goals

### G1 — Preserve multi-round interaction visibility
Repeated `needs_input` rounds must remain visible as distinct process-history observations.

### G2 — Separate latest snapshot from consumed evidence
The latest snapshot must not be used as the only memory of what has already been consumed.

### G3 — Keep implementation modest for M1
Do not introduce a heavyweight full-log offset engine.

### G4 — Support replay-safe behavior
If reconcile or finalize re-enters after partial failure, system behavior must remain explainable and bounded.

### G5 — Support terminal consistency
Terminal evidence used by finalize must align with what reconcile recognized.

---

## 4. Ownership Model

## 4.1 Authority by concern

### Reconcile owns evidence recognition
`reconcile-tasks.sh` is responsible for:
- identifying candidate evidence from raw output
- assigning evidence type
- computing evidence fingerprint where applicable
- deciding whether evidence is new relative to checkpoint

### Task state owns persisted checkpoint memory
`task-state.py` persists the checkpoint state as part of the task snapshot.

### Finalize consumes recognized terminal evidence
`finalize-task.sh` must not independently invent terminal truth.  
It should receive already-recognized terminal evidence as input.

---

## 4.2 Why ownership matters

The checkpoint protocol fails if all three scripts mutate checkpoint semantics differently.

Therefore:
- reconcile decides **what evidence means**
- task-state persists **what has been consumed**
- finalize trusts **recognized terminal evidence** instead of rediscovering broadly

---

## 5. Storage Location

## 5.1 M1 storage rule

Checkpoint state is stored **per task, inside the task snapshot JSON**.

Rationale:
- keeps implementation close to existing architecture
- avoids a second persistence substrate during M1
- aligns checkpoint lifecycle with task lifecycle
- makes debugging easier because snapshot + checkpoint live together
- follows the engineering pattern of keeping replay memory adjacent to authoritative task state instead of attaching it to a derived index

---

## 5.2 Non-goal

M1 does **not** introduce:
- separate checkpoint files
- cross-task shared checkpoint tables
- full byte-offset persistence for all logs

These may be considered later if M1 evidence types outgrow the task-snapshot model.

---

## 6. Granularity Model

## 6.1 Per-task, per-evidence-type

Checkpoint state should be tracked per task and per evidence type.

Minimum required evidence types for M1:
- `needs_input`
- `terminal_status`
- `summary`

Optional future evidence types:
- `runtime_anomaly`
- `session_state`
- `terminal_resolution`

---

## 6.2 Why not a single global checkpoint field

A single field like `lastConsumedPayload` is too weak because:
- `needs_input` and `summary` are semantically different
- terminal status and summary do not share the same replay rules
- later extensions become brittle

Per-evidence-type grouping keeps the protocol extensible without making it heavy.

---

## 7. Suggested Snapshot Shape

```json
{
  "status": "needs_input",
  "phase": "waiting_input",
  "needsInput": "round-3: provide third clarification",
  "interactionRound": 3,
  "consumedEvidence": {
    "needs_input": {
      "fingerprint": "ni:8df0...",
      "payload": "round-3: provide third clarification",
      "seenAt": "2026-03-22T14:24:46+08:00",
      "round": 3
    },
    "terminal_status": {
      "fingerprint": null,
      "status": null,
      "seenAt": null
    },
    "summary": {
      "fingerprint": null,
      "payload": null,
      "seenAt": null
    }
  }
}
```

Notes:
- `needsInput` remains latest snapshot state
- `interactionRound` remains latest current round counter
- `consumedEvidence.*` stores last-consumed checkpoint memory

Snapshot and checkpoint are intentionally adjacent but not conflated.

## 7.1 Backward-compatible introduction rule

M1 should introduce checkpoint fields in a backward-compatible way.

Operational rule:
- older task snapshots that predate checkpoint fields should load successfully
- missing checkpoint fields should be populated by deterministic defaults at load/save time
- introducing checkpoint structure must not require an immediate one-shot repository-wide migration before the rest of M1 logic can be developed and tested

This keeps the schema introduction step modest while preserving a clear path for later schema-version hardening.

---

## 8. Evidence Fingerprint Model

## 8.1 Purpose of fingerprint

Fingerprint exists to answer:

> is this newly observed evidence meaningfully the same as what was already consumed?

It is a **deduplication identity**, not a business meaning.

---

## 8.2 M1 fingerprint rule

For M1, use a simple deterministic fingerprint derived from:
- evidence type
- normalized payload
- when relevant, marker status / round context

Examples:
- `needs_input`: fingerprint of normalized payload text
- `terminal_status`: fingerprint of status marker + nonce + normalized source line
- `summary`: fingerprint of normalized summary payload within protocol boundary

A content-derived fingerprint is sufficient for M1 as long as normalization is stable.

---

## 8.3 M1 normalization constraints

Normalization may include:
- trimming protocol-safe wrapping artifacts
- joining wrapped marker payload lines when unambiguously inside marker boundary
- stripping ANSI when the protocol layer already defines that output is display noise

Normalization must **not** depend on open-ended heuristic blacklists.

## 8.4 M1 concrete fingerprint recipe

M1 should keep fingerprinting intentionally simple and deterministic.

Recommended recipe:
- normalize the payload into a stable string
- build a compact fingerprint input string prefixed by evidence type
- hash that input string using a stable digest
- store the digest with a short evidence-type prefix for debugging readability

Reference inputs by evidence type:
- `needs_input` → `needs_input::{normalized_payload}`
- `terminal_status` → `terminal_status::{nonce}::{status}::{normalized_source_line}`
- `summary` → `summary::{nonce}::{normalized_payload}`

Practical rule:
- the fingerprint should depend on protocol-bounded content, not on incidental log position or current wall-clock time
- if the same semantic evidence is seen again on replay, it should produce the same fingerprint
- if distinct rounds of `needs_input` produce different payloads, they should naturally produce different fingerprints

## 8.5 Non-goals for M1 fingerprinting

M1 does not require:
- byte-offset checkpointing
- full log-range hashing
- cryptographic attestation semantics
- perfect resistance to every conceivable collision scenario

The goal is deterministic replay-safe deduplication, not heavyweight provenance.

---

## 9. Observation Flow

## 9.1 Needs-input flow

1. reconcile reads raw evidence
2. reconcile identifies `needs_input` payload candidate
3. reconcile computes fingerprint
4. reconcile compares fingerprint with `consumedEvidence.needs_input.fingerprint`
5. if same: no new observation event
6. if different:
   - increment `interactionRound`
   - append `needs_input_detected` event with round + fingerprint
   - update snapshot `needsInput`
   - update `consumedEvidence.needs_input`

---

## 9.2 Terminal flow

1. reconcile identifies terminal status evidence
2. reconcile computes terminal fingerprint
3. reconcile compares with `consumedEvidence.terminal_status`
4. if new:
   - append terminal observation event
   - update snapshot to terminal-recognized state
   - update terminal checkpoint
   - pass recognized terminal evidence into finalize entry
5. finalize receives terminal evidence and performs terminalization
6. summary extraction occurs inside protocol-defined boundary
7. archive snapshot is written

## 9.2.1 Terminal winner rule

M1 needs an explicit winner rule so reconcile and finalize do not compete to define terminal truth.

Rule:
- terminal status authority begins with reconcile recognition of a protocol-valid terminal marker
- finalize may consume that recognized terminal evidence and derive terminal archive artifacts from it
- finalize must not replace the recognized terminal status with a newly invented status from broader heuristic rescanning

Practical consequences:
- if reconcile recognized `DONE`, finalize may extract summary and archive under the `done` terminal path
- if reconcile recognized `FAILED`, finalize may extract failure summary/context and archive under the `failed` terminal path
- if finalize cannot extract a clean summary, terminal status still remains the reconcile-recognized winner; summary absence is handled as missing payload, not as terminal-status reversal

Tie-break stance for M1:
- protocol-valid terminal marker beats non-marker terminal hints
- recognized terminal status beats later broad heuristic reinterpretation
- missing summary is not a reason to demote a recognized terminal status

---

## 9.3 Delivery semantics stance

M1 does not assume a magical exactly-once observation channel.

The practical stance is:
- evidence may be re-seen across reconcile loops
- finalize may re-enter after partial work
- a task may be resumed after interruption with partially updated snapshot state

Therefore the checkpoint protocol is designed around:
- at-least-once style observation
- idempotent consumption by fingerprint comparison
- bounded replay, where re-entry re-checks checkpoint memory before emitting new process-history events

## 10. Update Semantics

## 10.1 Required property

Checkpoint update and event emission must have an explicit consistency model.

The system must never rely on an undefined in-between state and hope it works.

---

## 10.2 M1 practical contract

M1 adopts this contract:

> observation handling is **at-least-once**, and consumers must tolerate duplicate evidence by fingerprint.

Why this contract:
- three scripts / multiple process boundaries exist
- exact once semantics would require stronger transactional guarantees than current architecture provides
- replay-safe idempotency is achievable without excessive complexity

---

## 10.3 Desired write grouping

When a new non-terminal observation is consumed, the ideal grouped update is:
- append event
- update current snapshot
- update consumed checkpoint

When a new terminal observation is consumed, the grouped update is:
- append terminal event
- update current snapshot to terminal-recognized
- update consumed terminal checkpoint
- invoke finalize with recognized terminal evidence

The exact internal implementation may vary, but failure semantics must honor the at-least-once + idempotent replay contract.

---

## 11. Failure Semantics

## 11.1 Reconcile crashes after event append but before checkpoint update

Allowed M1 behavior:
- same evidence may be observed again on replay
- duplicate observation may be emitted unless deduplicated by fingerprint-aware handling

Required mitigation:
- event payloads should include evidence fingerprint
- downstream logic should treat repeated identical fingerprints as replay, not new progression

---

## 11.2 Reconcile crashes after checkpoint update but before event append

This is more dangerous because evidence may become silently consumed.

Preferred design guidance:
- avoid checkpoint-first blind consumption
- favor grouped update semantics where event append and checkpoint update are treated as one logical observation commit

If implementation cannot make this impossible, it must at least document whether such a path can occur and how operators detect it.

---

## 11.3 Finalize re-entry

If finalize is called more than once with the same recognized terminal evidence:
- result must converge
- archive must not split into multiple truths
- cleanup must tolerate already-cleaned runtime state

This is an external idempotency requirement, not just an internal nicety.

---

## 12. Terminal Evidence Resolution Protocol

Terminal evidence may be ambiguous.

Examples:
- multiple terminal markers
- conflicting terminal markers
- terminal-looking summary without final status marker
- dead session with no marker but suggestive tail output

M1 therefore needs a winner rule.

## 12.1 Proposed M1 terminal precedence

1. explicit terminal status marker
2. explicit summary associated with explicit terminal status context
3. runtime abnormal termination classification (`session_died_no_marker`, `uncertain_terminal`)
4. free-text terminal-looking output (non-authoritative)

---

## 12.2 Conflict rule

If multiple terminal status evidences conflict, use a **fixed protocol rule** rather than ad hoc heuristics.

M1 should choose one of the following and document it explicitly:
- first valid terminal wins
- last valid terminal wins

The exact choice can be finalized during implementation, but the choice must be singular and documented.

---

## 12.3 No-marker rule

If no explicit terminal status marker exists:
- do not manufacture `done` or `failed` certainty from suggestive text
- classify as `uncertain_terminal` or `session_died_no_marker`

This preserves system honesty.

---

## 13. Event Shape Requirements

To support replay-safe semantics, observation events should carry enough identity.

Suggested minimum fields:

```json
{
  "type": "needs_input_detected",
  "taskId": "...",
  "round": 3,
  "fingerprint": "ni:8df0...",
  "payload": "round-3: provide third clarification",
  "observedAt": "2026-03-22T14:24:46+08:00"
}
```

For terminal events:

```json
{
  "type": "terminal_status_detected",
  "taskId": "...",
  "fingerprint": "ts:12ab...",
  "status": "done",
  "observedAt": "..."
}
```

The exact field names can change, but fingerprint-bearing events are strongly recommended.

---

## 14. Archive Shape Guidance

Archive is not a second process-history store.

Recommended terminal archive contents:
- final status
- final summary
- final phase
- compact metadata such as `interactionRounds`
- possibly last `needsInput` snapshot if useful

Archive should **not** duplicate the full progression log.

Process history remains in the event layer.

---

## 15. Non-Goals

This protocol does not attempt to provide:
- distributed exact-once guarantees
- byte-perfect replay offsets for all log streams
- full historical reconstruction from snapshot alone
- heuristic parsing of arbitrary shell/TUI text beyond protocol-defined boundaries

---

## 16. M1 Implementation Checklist

### Required for M1
- add `consumedEvidence` structure to task snapshot
- add `interactionRound`
- make `task-state.py` writes atomic via tmp+rename
- emit observation events with evidence fingerprint
- update reconcile logic to compare evidence vs checkpoint
- pass recognized terminal evidence into finalize
- define and implement terminal resolution rule
- define and implement replay semantics explicitly

### Not required for M1
- generalized evidence ledger across all tasks
- separate checkpoint database
- heavy observability pipeline

---

## 17. Final Protocol Sentence

Checkpoint is not just a field.  
It is the protocol that lets the system distinguish:
- evidence that merely exists in the raw log
- evidence that has already been consumed into machine history

Without that distinction, Layer 2 collapses back into a state-change sidecar.
