# Database design

The [DBML](oneset.dbml) documents the baseline training schema plus completed-workout progress and catalog publication state. [Migration 001](migrations/001_documented_schema.sql) created the original schema and was applied to the `oneset` production branch on 2026-09-29. Migrations 002–005 add setup completion, stable catalog publication, offered-program onboarding and cycle-scoped workout boundaries without replacing existing program, cycle or history IDs. [Migration 006](migrations/006_completed_session_write.sql) adds the owner-scoped completed-session write function without adding tables or columns. Migrations 007–010 add historical day numbers and the cycle creation and activation functions. Migration 011 adds repository synchronization state to published catalog operations, migration 012 guards cycle workout integrity, and migration 013 adds alternating-week parity, parity-aware publication and required-workout functions, and parity checks on completed-session writes. Scope: gym workouts, weight and reps, one working set per exercise, one training device at a time. Clerk owns account profiles and access.

## Tables and their purpose

| Table | Purpose and fields worth keeping |
| --- | --- |
| `workout_programs` | Program name, recommended weeks, stable authoring key and whether new users may select it. |
| `workouts` | Reusable workout ID, stable authoring key and name. |
| `program_workouts` | Links a program to its ordered workouts and optional odd/even training-week eligibility. Frequency counts the active workouts scheduled for one training week. |
| `exercises` | Stable key, name, instructions, private video key, default rep range, rest and warmup guidance. Defaults support user-selected replacements. Instructions include total-load/per-side conventions. Stopping guidance and slot-level overrides live in the published catalog source document and are copied into each session set's `prescription`. |
| `workout_exercises` | Stable slot key, exercise, order, workout-specific rep bounds and rep scope (`reps`, `each_leg` or `each_side`). An exercise can have different targets in different workouts. |
| `users` | Clerk identity link, kg/lb preference, training-day preference and active program run. No name/email copies, access timestamps or settings revision. |
| `user_programs` | One run through a program, with owner, program, start time and monotonic current training week. A new cycle is another row. |
| `user_program_workout_periods` | Per-cycle workout membership intervals. Added and removed workout days take effect at that cycle's current-week boundary while prior completion marks remain intact. |
| `user_workout_exercises` | Remembered replacement, note and rest preference for a run's original exercise slot. Missing row means use defaults. |
| `workout_sessions` | One completed attempt at a run/week/day/workout, copied workout name, start/finish times, optional note and a revision column reserved for the proposed update protocol. `day_number` is nullable for legacy sessions. Ownership comes through `user_programs`; no duplicate user ID. |
| `workout_session_sets` | One row per original slot, including unperformed slots. Stores actual exercise, copied order/guidance, weight, entered unit, reps and completion time. The `note` column is not written by the current completed-session upload. |
| `completed_workouts` | Three-column run/week/workout completion mark. Kept separately only because deleting history must not rewind program progress. |
| `catalog_publications` | Immutable reviewed source plus the status, commit, and last error of its repository synchronization operation. |
| `catalog_state` | Singleton pointer to the current complete catalog snapshot and publication fingerprint. |

```mermaid
flowchart LR
  P[workout_programs] --> PW[program_workouts]
  PW --> W[workouts]
  W --> WE[workout_exercises]
  WE --> E[exercises]
  U[users] --> R[user_programs]
  R --> P
  R --> PERIODS[user_program_workout_periods]
  R --> PREF[user_workout_exercises]
  R --> S[workout_sessions]
  S --> SET[workout_session_sets]
  R --> C[completed_workouts]
```

## Runs and remembered choices

Switching back to a program resumes its latest run, ordered by `started_at DESC, id DESC`. Choosing a program for the first time creates its run and selects it through `users.active_user_program_id`; returning to a program reactivates its latest run. A command to start a subsequent cycle for the same program is not yet implemented. Start times and run identities are fixed after creation. Migration 012 enforces that a cycle keeps the program it was created for. There is no `is_current` flag to keep synchronized. The app blocks switching/new cycles during an active workout.

Copy remembered preferences once when creating a new run, matching `workout_exercise_id` still present in the current program template. On the device, copy from its current source run, including locally saved preferences; upload that initial preference copy with the new run. The server validates ownership/slot membership and inserts both and selects the new run atomically on first creation. A retried creation returns the existing run and never recopies preferences or replays activation. Later preference changes use the latest saved values; no run revision or preference conflict workflow is needed.

An occurrence is `(user_program_id, week_number, workout_id)`. Finish inserts its completion mark with `ON CONFLICT DO NOTHING`. The next workout is the first missing mark in week/day order among the workouts required for that cycle and week. Deleting/editing history does not remove marks; a new run starts with none. Weeks may continue beyond the recommended eight.

`user_programs.current_training_week` is the explicit, monotonic boundary for the cycle. Migration 005 initializes it to the first incomplete week using the template that existed before structural edits and the existing completion marks. New cycles start at week 1. `user_program_workout_periods` records each workout's required week interval for that cycle; `required_workouts_for_cycle_week()` returns the currently required, currently ordered workouts for a week at or after its boundary. Publication snapshots each cycle's week before changing membership, closes removed workouts at the preceding week and opens added workouts at the stored current week. The completed-session write (migration 006, made parity-aware by migration 013) advances `current_training_week` in the same transaction once all workouts required in that week are complete. Catalog refreshes and republication of old content never lower or recalculate this boundary. Completed marks, session snapshots and remembered replacements are untouched by publication.

Migration [013](migrations/013_alternating_training_weeks.sql) stores optional parity on each program workout. Catalog publication updates parity atomically with membership. Migration 013 replaces the publication function and `required_workouts_for_cycle_week()` so required workouts honor parity before calculating completion, and the session upload command rejects a workout assigned to the opposite week. The Worker serves alternating programs only to clients that send `X-OneSet-Alternating-Weeks: 1`; other clients receive the catalog without them. Parity stays fixed for a published template key so late offline uploads can still be validated. The disposable PGlite catalog integration test publishes the rotation, rejects an out-of-week session, and verifies weeks 1 through 3 advance using the intended two-day pairs.

Migration [014](migrations/014_catalog_exercise_deletion.sql) lets publication hard-delete catalog content. When the published source no longer lists an exercise or exercise slot, the publication function deletes its `exercises` or `workout_exercises` row in the same transaction. Remembered choices in `user_workout_exercises` that name the deleted slot or replacement exercise are deleted too, so those slots revert to their prescription. If any `workout_session_sets` row references a deleted slot or exercise, publication fails with `CATALOG_DELETION_HAS_HISTORY` and changes nothing; logged history is never removed. The Worker only accepts such a source when no current slot uses the exercise, and only drops slots that an earlier publication already marked removed. The guard cannot see workouts a device has finished but not yet uploaded: such an upload naming a deleted exercise or slot is rejected permanently and the workout stays only on that device. This is an accepted trade-off of hard deletion, so delete only exercises that are not in recent use.

The authenticated `GET /v1/me/progress` read returns this boundary, the cycle's completion marks, retained membership periods, and the ordered current-week workout keys without fetching session details. The iOS repository stores the response separately from sessions and merges marks by account/cycle, so replacement-device training readiness does not depend on History pagination.

[Migration 012](migrations/012_cycle_workout_integrity.sql) checks every insert or update that leaves a workout period open. The workout must have a non-null position in the cycle's program. The trigger holds a shared row lock on that membership through the transaction, so catalog publication cannot retire it while the period write is in progress. Publication can close a period after retiring its membership, retaining the earlier interval for history.

## Current templates and historical sessions

Edit templates in place. Future sessions use the latest downloaded content, including within an existing run. Offline starts use the cached template. Copy workout name, exercise order and effective guidance at session start; subsequent template changes do not rewrite that session.

A catalog entry already referenced by history cannot be deleted or reassigned to an unrelated workout/movement. To remove a workout or exercise slot from a current template, set its join-row `position` to null. Current template queries use `position IS NOT NULL`; history still references the original IDs. Positive positions remain unique within their parent. This permits normal content removal without breaking foreign keys or adding archive tables/flags. Repurposed slots get new IDs and do not inherit old replacements. Per-cycle workout periods preserve the current-week boundary: added days apply from that cycle's stored current week, and removed days are no longer required from that week onward.

The exercise library supplies shared instructions, media, rest and warmup guidance. Workout slots store only their own rep targets. For a replacement, use the selected exercise's defaults. Retain the original slot ID alongside the actual exercise ID so previous performance never mixes different movements.

## Working sets and snapshots

The device creates the session and one draft row per current slot when training starts; drafts stay on the device. The Worker's completed-session first write creates the server session and every captured set row together at Finish. `(workout_session_id, workout_exercise_id)` enforces one working set per slot; no separate set UUID is needed.

- Set completion time present: completed set.
- No set completion time: unperformed. Draft values are not uploaded.

Finish requires at least one completed set. Duration is finish time minus start time. No separate session status, saved duration or performed-count fields are needed. Keep the rest countdown deadline in the **device's local session state**, where it survives interruption; it is not a Postgres column.

Only session sets retain a historical `prescription` document:

```json
{
  "name": "Leg Press",
  "instructions": "Reviewed instructions including load and per-side guidance.",
  "stopping_guidance": "Reviewed stopping guidance for this prescription.",
  "video_key": "leg-press/content-hash.mp4",
  "reps_min": 8,
  "reps_max": 12,
  "rep_scope": "reps",
  "rest_seconds": 180,
  "warmup_guidance": {
    "steps": [{"load_percent_min": 40, "load_percent_max": 50, "reps_min": 6, "reps_max": 8}],
    "note": "Illustrative shape; import the reviewed guidance."
  }
}
```

Assemble this from the exercise, the slot's stopping-guidance override when present, effective rep targets and scope, and the remembered rest preference. `rep_scope` is `reps`, `each_leg` or `each_side`. The first slot of a captured superset adds `superset_next_slot_key`, naming the immediately following slot. The upload carries one optional session-level note and no per-set note. `video_key` may be null; warmup steps may be empty for text-only guidance. Validate keys, types, ranges and bounded sizes in the importer/write path. PostgreSQL checks that each JSON value is an object; it does not validate the full document schema. Results and relationships remain typed columns. This bounded historical document is the only prescription copy; there is no template prescription JSON. [PostgreSQL JSON guidance](https://www.postgresql.org/docs/current/datatype-json.html#JSON-DOC-DESIGN)

## Writes, ownership and retries

The implemented server writes are setup, cycle creation and activation, and the completed-session first write. Revisioned session updates, whole-account snapshot restore and history deletion below are proposals with no current handler; current reads are compact progress, previous performance and paginated History. See [API contracts](../api-contracts.md).

Derive the user from Clerk and check ownership through the run on every private read/write. Foreign keys and checks enforce IDs, positive ranges, unique positions, nonnegative decimal load and complete weight/reps values on completed sets. Keep units on each result so changing the user's display preference never rewrites history.

The write path also validates:

- The active run belongs to the user; a newly started session's workout belongs to that run's program and its original slots belong to the workout.
- Session run/week/workout and captured slot IDs remain fixed. Existing/offline session uploads retain their captured slots even if those template entries are now removed; membership rows still exist. Never require old snapshots to equal today's catalog.
- Finish has at least one completed set and set completion times fit within the session. Session, sets and completion mark save in one transaction. Finished-session edits must leave a valid finished session.
- Ordinary saves retain snapshot guidance; deliberate replacement/history edits may change it. Never silently relabel an existing result as a different movement.

A short user-row lock serializes server mutations and keeps activation/finish/delete transactions straightforward. It does not replace ownership checks. Do not hold database locks during external calls. Cross-table ownership rules belong in the transactional write path, not unsupported cross-table `CHECK` expressions. [PostgreSQL constraints](https://www.postgresql.org/docs/current/ddl-constraints.html)

**Only sessions have a revision.** In the proposed update protocol it rejects an old upload retry arriving after a newer saved workout, which can happen after a timeout on one device. This is training-data protection, not multi-device settings management. Save locally first, send one session update at a time, preserve a sent body/revision on retry, and retain newer local input while awaiting acknowledgment. Equal stored state is acknowledged without writing again; differing stale state is rejected and local input retained. Reuse run/session UUIDs on creation retries.

A proposed full restore would refresh a complete owner-scoped snapshot from one consistent database view, preserving pending local changes and rejecting responses overtaken by local saves. No change feed, server operation ledger or deletion table is needed. See [system design](../system-design.md#sync-and-recovery).

Proposed completed-history deletion is online-only and confirmed. Resolve this device's outstanding uploads before DELETE, suppress further writes while deletion is pending, and cascade-delete the session's sets. Retain completion marks. An absent session makes a repeated DELETE succeed; UPDATE must never recreate it. Clear local history/pending writes after confirmation.

## Queries and indexes

Runs use `(user_id, workout_program_id, started_at, id)` for resume lookup. Sessions use `(user_program_id, started_at, id)`; user history joins through owned runs and orders session time/ID descending. The set primary key supports session loading, and `exercise_id` supports movement history. Primary/unique constraints already supply their indexes; add more only for measured query plans.

Previous performance uses completed sets in completed sessions, preferring the same program + workout + actual exercise, then the same original slot if it occurs twice. Fall back to the latest completed result elsewhere with a label. Edits and deletion affect this query directly; no summary tables are needed.

## YAML catalog publication

[Migration 003](migrations/003_catalog_publication.sql) adds nullable stable authoring keys to the four editable catalog entities and backfills the ten existing program IDs in place. Existing foreign keys, active cycles, and account settings continue to point at their original integer IDs. `workout_programs.is_offered` hides explicitly withdrawn programs from new enrollment while retaining their content for existing followers. `workout_exercises.rep_scope` stores whether the target means ordinary reps, each leg, or each side.

The `catalog_publications` row and `catalog_state` pointer store a complete authored source document. Preview compares against that source and its fingerprint; publishing passes both fingerprints into one Postgres function. That function locks the singleton state, checks for stale preview, applies program/workout/slot/exercise changes, and changes the snapshot pointer in the same transaction. Stable key uniqueness prevents duplicate identities. Null `position` keeps removed workouts and slots referenced by history while excluding them from current order.

The founder's readable source lives in [`worker/catalog`](../../worker/catalog/). `npm run catalog -- preview --environment development --source catalog` validates and writes a local review file; `npm run catalog -- publish --environment development --source catalog` publishes only that reviewed source. See [Worker configuration and commands](../../worker/README.md) for the separate maintenance credential. Migration 003 must be rehearsed on an isolated Neon branch before it is applied to a shared development database.

Migration 004 replaces `complete_onboarding()` with an atomic offered-program check. It locks the account, preserves any existing setup unchanged, and only creates a first cycle when the selected program is currently offered. It returns a rejected result for a removed or concurrently withdrawn program, closing the stale-client race between catalog publication and onboarding.

Apply migration 004 before deploying the Worker handler that reads its boolean result. This additive migration was loaded into disposable PGlite and rehearsed on an isolated Neon branch before any shared application.

The Worker tests load the checked-in migrations into disposable PGlite (the [catalog end-to-end suite](../../worker/tests/catalog-e2e.test.ts) replays 001–014, including the alternating-week rotation and exercise deletion), publish and read a catalog through HTTP handlers, reject ordinary account tokens and stale/invalid inputs, preserve the previous snapshot on transaction failure, reject new selection of a removed program, restore the same program identity, and verify that the original active cycle and completion mark remain intact. Migration 005 fixtures also exercise add, reorder, replacement and removal while preserving earlier completion marks, remembered replacements, and captured session prescriptions. Migration 006 fixtures check completed and partial first writes, captured removed-slot snapshots, null unperformed results, account ownership, idempotent/concurrent retries, conflicts, progress boundaries and rollback. These checks do not replace a Neon branch rehearsal.

## Verification and migrations

All schema changes are captured in numbered SQL files under [migrations/](migrations/) (`001` through `014`). Never edit an already applied migration.

Current schema behavior is exercised by disposable PGlite suites that replay the checked-in migrations:

- `npm --prefix worker test` (catalog publication, structural boundaries, alternating weeks, setup, cycles, and completed-session writes)
- `npm --prefix admin test` (dashboard integration and repository sync)

Rehearse new migrations on an isolated Neon branch before applying them to a shared development or production database. Application ownership, local GRDB persistence, retry ordering, and provider integrations are verified by their own test suites.
