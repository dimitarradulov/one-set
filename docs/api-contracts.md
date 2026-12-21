# API contracts

HTTPS/JSON interface, aligned with [oneset.dbml](database/oneset.dbml) and [system design](system-design.md). The catalog and catalog-maintenance, account setup lookup and save, completed-session write, previous-performance read, progress read, cycle discovery/creation/activation, and paginated session-history read routes below are implemented; rows not marked implemented remain proposals. API version prefix `/v1`. Authenticate private routes with Clerk bearer token; derive account ID server-side. Stable entity IDs govern creation retries, without a server operation ledger. The proposed sync envelope adds UUID operation IDs for correlation and session revisions to protect workout updates. Use opaque pagination cursors and structured errors. Avoid personal data in URLs/logs.

## Operations

| Method / path | Responsibility |
| --- | --- |
| GET /v1/catalog | Authenticated complete catalog snapshot with `ETag` conditional revalidation |
| GET /v1/catalog/programs | Same complete catalog snapshot |
| GET /v1/catalog/programs/{key} | One stable-key program and the shared exercise catalog |
| GET /v1/catalog/exercises | Shared exercise guidance from the same publication snapshot |
| POST /v1/maintenance/catalog/preview | Implemented: validate and compare source with the current snapshot; maintenance bearer secret |
| POST /v1/maintenance/catalog/publish | Implemented: atomically publish the exact reviewed source; maintenance bearer secret |
| GET /v1/maintenance/catalog/source | Implemented: complete current reviewed source for the dashboard; Cloudflare Access assertion |
| GET /v1/maintenance/catalog/publications | Implemented: publication history for the dashboard; Cloudflare Access assertion |
| GET /v1/maintenance/catalog/publications/{id} | Implemented: one retained publication's source for history and correction; Cloudflare Access assertion |
| POST /v1/maintenance/catalog/publications/{id}/repository-sync | Implemented: record repository-sync status (`in_progress`, `synchronized`, `failed`, `superseded`) and commit SHA for the current publication; maintenance bearer secret |
| GET /me/setup | Implemented owner-scoped completed setup lookup; [contract](#account-setup-and-preferences) |
| PUT /me/setup | Implemented first completed-setup save; [contract](#account-setup-and-preferences) |
| GET /me/previous-performance | Implemented compact owner-scoped latest-result summaries for recording |
| GET /me/progress | Implemented owner-scoped compact progress restore, independent of paginated session history |
| POST /sessions/completed | Implemented first-write contract for completed sessions and occurrence progress |
| GET /me/bootstrap | Deferred full-snapshot proposal; training readiness uses `/me/progress`, while full sessions use paginated `/sessions` |
| PATCH /me | Implemented unit/frequency changes; latest saved values take effect; [contract](#account-setup-and-preferences); account profile edits go through Clerk |
| GET /me/cycles | Implemented complete owner-scoped latest cycle discovery |
| POST /cycles | Implemented first-cycle creation and selection; equal retries do not reactivate |
| POST /cycles/{id}/activate | Implemented owner-scoped activation of the latest offered program cycle |
| PUT /cycles/{id}/exercises/{workout_exercise_id} | Deferred proposal for account-synced exercise, note and rest overrides |
| POST /sync/push | Proposed: apply a bounded batch of aggregate operations; outcome per operation |
| GET /sessions | Implemented keyset-paginated history; no public/shared cache |
| GET /sessions/{id} | Proposed: snapshot and results; ownership checked |
| DELETE /sessions/{id} | Proposed online confirmed hard deletion after outstanding session uploads resolve; absent record is already deleted |
| GET /exercises/{id}/history | Proposed: owned completed results; optional `workout_program_id` / `workout_id` context |
| POST /media/access | Proposed: accept `video_key`, verify access and return a short-lived grant or authorized stream location |
| GET /media/content?video_key=... | Proposed protected range-capable response; authorize before serving cached bytes |
| DELETE /me | Account erasure for the authenticated user; see [Account deletion](#account-deletion). No reauthentication and no deletion record |

Catalog reads and account setup require Clerk authentication. Catalog preview, publication, and repository-sync updates require the separate `CATALOG_PUBLISH_TOKEN`; a Clerk session cannot publish. The dashboard's source and history reads require a verified Cloudflare Access assertion for the approved email. Program preview is available after account creation without subscription. No export, public sharing, custom exercise creation, or soft-delete recovery endpoint.

`GET /v1/me/previous-performance` requires a verified Clerk session and returns `{ results: [...] }` with `Cache-Control: private, no-store`. The Worker derives ownership from the verified subject and does not require active subscription access. For each actual exercise and original workout slot, it returns the latest completed working-set result in each owned program workout. Each result includes `exercise_key`, `program_key`, `workout_key`, `slot_key`, `week_number`, captured `workout_name`, original decimal `weight`, original `unit`, `reps`, `completed_at`, and `session_id`. This compact read is independent of History pages; it does not return complete sessions, notes, drafts, warmups, or unperformed slots. The client stores these results separately from session rows and upload queues, merges them with locally completed sessions, prefers the exact original slot when available, then the same actual exercise in the same program workout, and otherwise labels the latest result elsewhere. A failed read preserves cached/local results and keeps an unavailable state distinct from confirmed absence.

## Account setup and preferences

Implemented by [the Worker](../worker/src/setup.ts) and [HTTPAccountSetupService](../OneSet/Services/Account/HTTPAccountSetupService.swift). All routes below require `Authorization: Bearer YOUR_CLERK_SESSION_TOKEN`, derive ownership solely from the verified `sub`, and respond with `Cache-Control: private, no-store`.

### `GET /v1/me/setup`

Returns completed setup:

```json
{
  "setup": {
    "preferred_unit": "lb",
    "training_days": 5,
    "program_id": "machine-full-body",
    "cycle_id": "11111111-1111-4111-8111-111111111111"
  }
}
```

A confirmed new/unfinished account returns `200 {"setup":null}`. Invalid authentication returns `401 AUTH_REQUIRED`; database/config errors return `503 TEMPORARY_FAILURE`; inconsistent active-cycle ownership or unresolved program key returns `503 SETUP_UNAVAILABLE`.

After authentication, lookup ensures a `users` row exists (`INSERT ... ON CONFLICT (clerk_user_id) DO NOTHING`) with default onboarding preferences (`kg`, 3 training days) and no active cycle, then performs one consistent owner-scoped read of `users` and its active `user_programs` cycle. Names and email remain in Clerk.

### `PUT /v1/me/setup`

Saves first completed setup atomically under an account-row lock (`complete_onboarding()`). Send only `preferred_unit` (`kg`/`lb`), `training_days` (integer 2-5), `program_id` (offered stable key), and device-generated UUID `cycle_id`. Body limit is 2 KiB; unknown/invalid fields return `400 INVALID_SETUP`, and an unavailable program returns `409 PROGRAM_UNAVAILABLE`. If the account already has an active or historical cycle, existing setup is preserved and returned.

If the response returns a different established cycle than the pending local setup, the app persists a setup-cycle conflict for that local cycle before acknowledging setup. Completed sessions tied to the local cycle stay queued with their original IDs and bodies; the Worker rejects them with `403 FORBIDDEN`.

### `PATCH /v1/me`

Updates `preferred_unit` (`kg`/`lb`) and `training_days` (integer 2-5) after setup. Body limit is 2 KiB; unknown/missing/invalid fields return `400 INVALID_SETTINGS`. Returns `200` with the saved values. An account without completed setup returns `409 SETUP_REQUIRED`. Latest saved values win with no revision.

### Client onboarding, local persistence, and sign-out

- Intermediate onboarding steps save locally in [FileOnboardingProgressStore](../OneSet/Persistence/FileOnboardingProgressStore.swift) (versioned atomic JSON in Application Support, excluded from backups, keyed by account ID). Unreadable or unsupported files surface an error and are never deleted automatically.
- Completed setup saves locally with a pending-upload flag before opening overview, then retries immediately, on restoration, on foreground, and every 15 seconds while signed in.
- Preference changes save locally first. While setup is pending upload, they update that pending payload; afterward they are stored as `pendingPreferenceUpdate` with a sequence number. Temporary failures (including `409 SETUP_REQUIRED`) retry; a `400` marks the update rejected and stops retrying until replaced. On restoration, server values win unless an unsent update exists on device.
- Account changes cancel active tasks and invalidate in-flight responses via request-generation checks.
- Sign-out is blocked while a workout is active. With queued program changes or completed workouts, sign-out explains that they stay on this device and retains the queue (plus any pending setup they depend on). With only pending setup or an unsent preference update, sign-out warns and offers Cancel or Sign out and discard. Failed sign-out restores discarded local progress.

Debug-only visual/test flags: `--ui-account-setup-error`, `--ui-auth-test --ui-auth-restored --ui-setup-completed`, `--ui-progress-keep`, `--ui-progress-reset`, `--ui-setup-offline`, `--ui-progress-save-error`, `--ui-setup-upload-pending`, `--ui-setup-upload-discard`, `--ui-session-signout-confirmation`, `--ui-session-signout-error`.

## Cycle discovery and first-cycle creation

`GET /v1/me/cycles` returns `{ "selected_cycle_id": UUID-or-null, "cycles": [...] }`, where each item contains `cycle_id`, `program_id`, UTC `started_at`, and a `preferences` array (described at the end of this document). The list contains the latest owned cycle for every program, including removed programs, ordered by program key. Latest is determined by `started_at DESC, id DESC`; a successful result includes the selected cycle. This complete account-scoped lookup is independent of History and a failed lookup is not evidence of absence. Responses are private and never cached.

`POST /v1/cycles` accepts `cycle_id`, `program_id`, a fixed UTC ISO 8601 `started_at`, an optional `preferences` array, and an optional `preference_source_cycle_id`. Each array item supplies `workout_exercise_id` and nullable `exercise_id`, `note`, and `rest_seconds`, using catalog authoring keys. Slots must be in the offered target template and replacements must exist. When `preference_source_cycle_id` is supplied, compatible preferences are copied from that owned cycle, even if another cycle is currently selected. The source and array are mutually exclusive; a foreign source is rejected. When both are omitted, compatible saved preferences from the current server cycle are copied; clients with local preference changes must send the complete initial array. The verified Clerk subject supplies the owner. Current clients persist the complete applicable preferences array at the local switch, so later changes to a source cycle cannot change a queued creation. A transaction locks the account, checks that setup exists and the program is offered, creates its first cycle at week 1, and selects it. Compatible initial preferences are inserted in the same transaction. The existing cycle initialization trigger records applicable workout periods. The result is `201 { "cycle_id": "…", "result": "created" }`; an equal retry returns `200` with `"acknowledged"` and never reselects the cycle. An existing different cycle for the program or conflicting payload returns `409 CYCLE_CONFLICT`; a removed or unknown program returns `409 PROGRAM_UNAVAILABLE`, a foreign cycle ID returns `403 FORBIDDEN`, and malformed input returns `400 INVALID_CYCLE`. Temporary failures return `503 TEMPORARY_FAILURE`. This endpoint does not start subsequent cycles or perform activation.

`POST /v1/cycles/{cycle_id}/activate` accepts no body. The verified Clerk subject supplies the owner. Under the same account lock used for creation, the transaction requires the owned cycle to be the latest for its offered program, ordered by `started_at DESC, id DESC`, and updates the existing active-cycle relationship. It returns `200 { "cycle_id": "…", "result": "activated" }`; repeats are safe when selection commands are serialized by the client. Invalid IDs return `400 INVALID_CYCLE`, unknown or foreign cycles return `403 FORBIDDEN`, older cycles return `409 CYCLE_CONFLICT`, removed programs return `409 PROGRAM_UNAVAILABLE`, and temporary failures return `503 TEMPORARY_FAILURE`. Activation never changes progress, history, or remembered preferences. The unfinished-session guard is enforced on the device.

## Payload rules

- **Catalog:** `GET /v1/catalog` returns `{ publication_id, catalog: { exercises, programs } }` from one publication snapshot. Before the first publication it returns `{ publication_id: null, catalog: null }` with `ETag: "empty"`. Programs use stable `key`, `name`, `recommended_weeks`, `training_days_per_week`, `format`, `emphasis`, and ordered current workouts. `training_days_per_week` counts current workouts scheduled per training week. A workout can carry `week_parity` (`odd` or `even`). Requests send `X-OneSet-Alternating-Weeks: 1` to receive programs that use this schedule. Removed workouts and slots are omitted from app delivery but remain in the reviewed source and database for identity and history preservation. Removed programs remain resolvable for existing followers and are excluded from new selection. Workouts and slots have stable authoring keys; slots contain an exercise key, order, rep bounds, optional `scope` (`reps`, `each_leg`, or `each_side`), and optional `stopping_guidance` for that slot. A workout can carry `supersets`, a list of `{ first_slot_id, second_slot_id }` pairs naming two adjacent active slots in workout order; a slot belongs to at most one pair. Shared exercises carry stable keys, complete technique, stopping and warm-up text, default reps, rest seconds and an optional video key. `ETag` identifies the complete snapshot and the response variant: when the alternating-week header changes which programs are delivered, the ETag differs and the response declares `Vary: X-OneSet-Alternating-Weeks`. `If-None-Match` receives `304` when unchanged. The Worker also serves `/v1/catalog/programs`, `/v1/catalog/programs/{key}`, and `/v1/catalog/exercises` from that same snapshot.
- **Catalog publication:** preview accepts `{ source, source_fingerprint }`, validates stable keys, all references, required guidance, rep bounds and order, then returns `preview_id`, source/backend fingerprints, changes, and affected programs without writing. Publish accepts that exact source plus all preview identifiers. A changed source or backend returns `409 STALE_PREVIEW`; invalid data returns `422 INVALID_CATALOG`. One database transaction applies the catalog and changes the singleton publication pointer. Repeating the identical publication ID and source returns the prior success; a failed transaction leaves the prior snapshot visible. The publisher CLI requires an explicit environment and reads its separate maintenance token from environment-scoped variables.
- **Settings:** `PATCH /v1/me` requires a verified Clerk session and takes ownership only from its subject. The body is at most 2 KiB and contains exactly `preferred_unit` (`kg`/`lb`) and `training_days` (integer 2–5); unknown fields, missing fields or invalid values return `400 INVALID_SETTINGS`. Success returns `200` with the saved `preferred_unit` and `training_days`. An account without completed setup returns `409 SETUP_REQUIRED` and is neither created nor changed. Database or configuration failures return `503 TEMPORARY_FAILURE`. Responses use `Cache-Control: private, no-store`. Latest saved values win with no settings revision, and `GET /v1/me/setup` returns them afterwards. Change the active program through cycle creation/activation. Clerk owns account profile/access.
- **Cycles:** POST accepts client-generated `cycle_id`, `program_id`, `started_at`, and either an initial `preferences` array or `preference_source_cycle_id`, as described in [cycle creation](#cycle-discovery-and-first-cycle-creation); unknown keys are rejected. Each preference contains `workout_exercise_id`, nullable replacement `exercise_id`, `note` and `rest_seconds`. Insert the owned run/preferences and select it atomically. Creation retries verify fixed run identity and return the existing run without repeating either copy or activation. Resume uses `started_at DESC, id DESC`; activation selects only the latest run for that program. No run revision or current flag.
- **Cycle progress:** `user_programs.current_training_week` is the monotonic week boundary. Catalog publication uses it when applying added or removed workout days, while `required_workouts_for_cycle_week(cycle_id, week)` resolves the current order for future occurrences. The completed-session first write advances the boundary in the same transaction once all required workouts for that week are complete. [Migration 013](database/migrations/013_alternating_training_weeks.sql) makes the required-workout selection parity-aware and rejects completed writes whose workout does not match the week's parity. Catalog refresh never recomputes the boundary from edited structure.
- **Proposed remembered preference writes:** The app currently remembers exercise replacements on the training device, keyed by account, program and slot. Completed sessions send the actual exercise choice through the existing session endpoint. In the deferred API, PUT supplies all three override values; null clears an override. All nulls may remove the sparse row. Null `exercise_id` means use the template exercise. Require positive rest seconds when supplied. Validate that the user owns the run and the slot belongs to its current program template. Changing a preference never edits existing session copies.
- **Media:** `video_key` is the stored private object key, not a media-table ID or an access grant. Authorization is required for current and historical referenced media alike.

Settings, preference and activation writes are serialized on the device and use latest-saved semantics. Their requests never carry a session `base_revision`.

## Compact progress restore

`GET /v1/me/progress` returns `{ progress }` for the authenticated user's active cycle, or `{ progress: null }` when no active cycle exists. The optional `cycle_id` query parameter selects an owned cycle for restoration independently of the active selection; unknown or foreign IDs return `{ progress: null }`, and malformed IDs return `400 INVALID_CYCLE`. Cycle discovery supplies the latest cycle IDs per program. A non-null response includes the stable cycle and program keys, monotonic `current_training_week`, all known completed occurrence marks (`week_number`, `workout_id`), retained workout membership periods (`starts_week`, nullable `ends_week`), and the ordered workout keys required in the current training week. It contains no session or set payloads. The Worker derives ownership from the verified Clerk subject and responds with `Cache-Control: private, no-store`; subscription access is not checked.

The app fetches discovered cycle summaries independently of History, validates each returned program and cycle identity, and persists each compact summary by account and cycle. Failed or incomplete reads leave the affected cycle unavailable for resumption until a later successful retry, unless a trusted local summary is already available. It merges occurrence marks by identity and never lowers the saved week boundary. These marks drive week checkmarks and next-workout eligibility without creating synthetic session rows or upload operations. Local completed sessions remain part of progress when they are newer than the server summary.

## Paginated session history

`GET /v1/sessions` requires a verified Clerk session and returns complete finished sessions ordered by `(started_at DESC, session_id DESC)`. The endpoint uses an opaque owner-bound keyset cursor, accepts `limit` from 1 through 50 (default 25), and returns `{ sessions, next_cursor, has_more }`. Each row includes the captured workout/session context, nullable historical `day_number`, current program display name, note, and every captured slot including unperformed slots. Responses use `Cache-Control: private, no-store`; drafts and unfinished sessions are excluded. History refresh requests the first page and atomically stores it with its continuation; older pages are fetched only when requested by the user. A refresh does not imply deletion when a previously cached row is absent from that page. Stable session IDs deduplicate local finishes and their uploaded copies.

## Completed-session first write

`POST /v1/sessions/completed` is an authenticated first-write command for a finished session. It does not accept drafts, edits, or deletes. The Clerk subject supplies ownership. The client sends stable cycle, program, workout, slot, and exercise authoring keys plus the full captured prescription; the server resolves those keys and verifies that the cycle belongs to the caller and that the workout and slots belong to that cycle's program. Captured guidance and order are retained as sent, even when current catalog content has since changed. Subscription expiry is not rechecked for work already performed.

The body is limited to 1 MiB and unknown fields are rejected. It contains `session_id`, `cycle_id`, `program_key`, `workout_key`, `week_number`, optional `day_number` from 1 to 100 (nullable for sessions uploaded by older clients), `workout_name`, `started_at`, `completed_at`, nullable `note`, and an ordered `sets` array of 1 to 100 rows. Every captured slot appears once with `position` equal to its one-based array index. A completed slot has `weight`, entered `unit`, `reps`, and `completed_at`; an unperformed slot sends null for weight, reps, and set completion time. Each row also contains `workout_exercise_key`, actual `exercise_key`, and a `prescription` with captured `name`, `instructions`, `stopping_guidance`, `warmup_guidance`, nullable `video_key`, `reps_min`, `reps_max`, `rep_scope`, and nullable `rest_seconds`. Nullable fields must be present with explicit JSON `null`; omission is invalid. `warmup_guidance` contains `steps` and `note`. Rest countdown state and uncompleted draft strings stay on the device.

A captured superset adds `superset_next_slot_key` to the first member’s `prescription`. The key must identify the immediately following captured slot. The second member omits the field, and each slot can participate in only one pair. Unpaired slots and older clients omit the field. History returns the captured marker even after the current catalog changes.

For example, a completed row with no video key or customized rest still includes those keys:

```json
{
  "session_id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
  "cycle_id": "11111111-1111-4111-8111-111111111111",
  "program_key": "machine-full-body",
  "workout_key": "day-a",
  "week_number": 1,
  "workout_name": "Workout A",
  "started_at": "2026-10-01T10:00:00.000Z",
  "completed_at": "2026-10-01T10:45:00.000Z",
  "note": null,
  "sets": [{
    "workout_exercise_key": "slot-a",
    "exercise_key": "leg-press",
    "position": 1,
    "prescription": {
      "name": "Leg Press",
      "instructions": "Use a controlled full range.",
      "stopping_guidance": "Stop when you cannot complete another rep with good form.",
      "warmup_guidance": { "steps": [], "note": "Warm up gradually." },
      "video_key": null,
      "reps_min": 8,
      "reps_max": 12,
      "rep_scope": "reps",
      "rest_seconds": null
    },
    "weight": 40,
    "unit": "kg",
    "reps": 10,
    "completed_at": "2026-10-01T10:12:00.000Z"
  }]
}
```

The Worker rejects malformed values and cross-account references before writing. The database function writes the session, every captured set, the occurrence completion mark, and any applicable monotonic week advancement in one transaction. It accepts partial finishes with at least one completed set, older valid occurrences, and weeks beyond the recommended program duration. A new write returns `201 {"session_id":"…","result":"created"}`; an equal retry returns `200` with `result: "acknowledged"`; differing content for the same session ID returns `409 SESSION_CONFLICT`. Invalid payloads return `400` or `422 INVALID_SESSION`, cross-account cycle references return `403 FORBIDDEN`, and temporary database failures return `503 TEMPORARY_FAILURE`.

On device, finishing commits the completed session and its exact sent body to the local store in one transaction before finish succeeds. The same session ID and body are reused after interruption or retry. A successful server response is acknowledged locally only for the same account and request generation; a failed request or failed local acknowledgment leaves the upload pending with durable retry metadata. App-lifetime drains run after finish, authenticated restoration, foreground entry and reconnection, in oldest-first order; while the process is active, a cancellable wakeup retries at the earliest persisted due time. Transient failures use exponential backoff from 15 seconds to six hours and honor a longer `Retry-After` header while later due records continue in the drain. A 401 defers the record until authentication is restored. 403, 409 and invalid-session responses are retained as permanent failures and do not block later uploads. Routine upload state is not shown in the UI.

If a pending setup PUT returns a different established cycle, the app persists a setup-cycle conflict for the submitted local cycle before acknowledging setup. Sessions retain their original cycle, ID and sent body and remain queued; the Worker rejects the unowned cycle with `403 FORBIDDEN`. Sessions for other cycles continue independently. The app explains that the completed workout remains on-device, with no routine status or manual retry control.

## Session sync envelope

This envelope is a proposal for drafts, edits and discards; no handler implements it. `/sync/push` accepts a bounded list of session operations. Cycles/settings/preferences use their routes above. Here is one operation for saving an unfinished session; the example assumes a one-slot workout:

```json
{
  "operation_id": "11111111-1111-4111-8111-111111111111",
  "aggregate_type": "session",
  "aggregate_id": "22222222-2222-4222-8222-222222222222",
  "base_revision": 3,
  "intent": "save",
  "payload": {
    "user_program_id": "33333333-3333-4333-8333-333333333333",
    "workout_id": 1,
    "week_number": 1,
    "workout_name": "Workout A",
    "started_at": "2026-09-29T12:00:00Z",
    "completed_at": null,
    "note": null,
    "sets": [
      {
        "workout_exercise_id": 1,
        "exercise_id": 1,
        "position": 1,
        "prescription": {
          "name": "Leg Press",
          "instructions": "Reviewed exercise instructions and stopping guidance.",
          "video_key": null,
          "reps_min": 8,
          "reps_max": 12,
          "rest_seconds": 180,
          "warmup_guidance": {"steps": [], "note": "Reviewed exercise-specific warmup guidance."}
        },
        "note": null,
        "weight": 40,
        "unit": "kg",
        "reps": 10,
        "completed_at": "2026-09-29T12:01:00Z"
      }
    ]
  }
}
```

The envelope's aggregate ID supplies `workout_sessions.id`; its set rows inherit `workout_session_id`. Each set is identified by that ID plus `workout_exercise_id`, not another UUID. Validate ownership through `user_programs.user_id`. Do not accept a session owner field, client-controlled revision increments or account/access fields. Rest timer state stays on the device.

- **Create:** use a stable session UUID and `base_revision: null`; initialize server revision to 1. Include one row for every captured slot. A retry of an existing ID acknowledges equal state; differing state returns a conflict, never an overwrite.
- **Save:** require the last acknowledged revision. Preserve fixed run/week/workout and captured slot IDs. Missing sessions return 404; save is not an upsert. Retain snapshots even when the current template changes or its positions become null. Deliberate replacement/history edits update the relevant snapshot and actual exercise together.
- **Finish:** require a completion timestamp at or after start and at least one completed set. Completed sets need nonnegative weight, positive reps and completion times within the session. Save session/sets and insert the run/week/workout completion mark atomically. Clients do not write completion marks separately.
- **Discard:** remove a never-uploaded draft locally. If it reached the server, send discard after resolving outstanding uploads; an absent session succeeds, an unfinished owned session is deleted, and a completed one requires the confirmed history-deletion flow. No server tombstone is written.

Only sessions use revisions. Equal normalized session/set state is acknowledged without rewriting; differing stale state conflicts and local input is retained. Acknowledgment returns operation ID, session ID and current revision (or deletion confirmation for discard). Correlation IDs are not permanent server receipts. Operations are individually atomic; a batch need not be all-or-nothing. Retry unresolved operations without changing their IDs or sent bodies.

Validate full prescription structure, finite decimal weight, positive reps when present, units, positions and timestamps. Draft weight/reps may be null. Proposed request limits: 25 operations, 100 slots per session and 1 MB body, subject to implementation measurement.

## Refresh and deletion

The former full bootstrap proposal is deferred. Completed-history deletion below is proposed and has no handler yet. Compact training progress is restored separately through `/me/progress`; full sessions are retrieved only through bounded history pages. Neither the visible History cache nor a partial page is a complete account snapshot. Preserve local pending work and ignore responses overtaken by newer local saves.

Completed-history DELETE requires online confirmation and resolved pending uploads. Delete the owned session and its sets, retain completion marks, then acknowledge so the device can clear its copy. Repeated deletion of an absent session succeeds. Discarded drafts remain hidden locally during refresh until server deletion is confirmed. See [system design](system-design.md#sync-and-recovery) for retry ordering.

## Account deletion

`DELETE /v1/me` relies on the verified Clerk session only. The in-app confirmation is the guard against accidental deletion. Steps run in this order:

1. Erase every row the user owns (`completed_workouts`, `workout_session_sets`, `workout_sessions`, `user_workout_exercises`, `user_program_workout_periods`, `user_programs`, `users`) in one batched `sql.transaction`. A user with no rows succeeds without doing anything.
2. Call `cleanupSubscription(clerkUserId)`, which deletes the RevenueCat customer whose App User ID is the Clerk user ID through RevenueCat API v2 (`DELETE /v2/projects/{project_id}/customers/{customer_id}`). A 404 counts as already deleted, so the step is idempotent. Any other failure, including missing RevenueCat configuration, responds `503` before the Clerk identity is touched. See [restore after account deletion](revenuecat-integration.md#restore-after-account-deletion).
3. Delete the Clerk user through the Clerk Backend API. A 404 counts as success. This comes after erasure because the client cannot authenticate to retry once the identity is gone.
4. Repeat the erasure as a sweep to remove any row a stale-token setup request inserted meanwhile. It normally deletes nothing.
5. Respond `200 { "status": "deleted" }` with `Cache-Control: private, no-store`.

A database or upstream failure responds `503 TEMPORARY_FAILURE`, and finished steps stay finished. Every step is idempotent, so the user's next `DELETE /v1/me` resumes. The Worker keeps no deletion record, tombstone or background retry. If the sweep fails after the identity is deleted, the response is still `200` and the error is logged with the Clerk user ID only, so an operator can remove the unreachable row by hand. The client erases local data only after `200`. The Worker needs the `CLERK_SECRET_KEY`, `REVENUECAT_SECRET_KEY` and `REVENUECAT_PROJECT_ID` secrets.

### Setup stale-token guard

Clerk session tokens verify without a network call and stay valid for up to about 60 seconds after the Clerk user is deleted. The provisioning insert in setup (`INSERT ... ON CONFLICT DO NOTHING`, run on GET and POST setup) is the only code that creates a `users` row, so it carries the guard:

- The insert uses `RETURNING id`. If the row already existed, setup continues with no Clerk call.
- If the insert created the row, the Worker calls Clerk `GET /users/{id}`. A 404 deletes everything owned by that subject and responds `401 AUTH_REQUIRED`. Any other Clerk failure also deletes the new row and responds `503 TEMPORARY_FAILURE`.
- POST setup runs the guarded insert before `complete_onboarding`, so the function never creates a row itself.

## Errors

| HTTP / code | Client behavior |
| --- | --- |
| 401 AUTH_REQUIRED | Silent refresh first; pending local work survives; deferred sign-in during active training |
| 403 FORBIDDEN | No automatic retry; retain local data; verify correct account |
| 409 REVISION_CONFLICT | Session payload differs at an old revision; retain local input and retrieve current state |
| 409 SESSION_CONFLICT | Completed-session ID already stores different content; keep the sent body and investigate before resolving |
| 409 ACTIVE_WORKOUT / COMPLETED_SESSION | Finish/discard before switching, or use confirmed history deletion for a completed session |
| 404 SESSION_NOT_FOUND | An update cannot recreate missing history; reconcile from server state |
| 400 / 422 INVALID_SESSION | Completed-session body is malformed or has invalid results; retain the local record for correction |
| 422 INVALID_WORKOUT | Show correction details; retain input |
| 429 RATE_LIMITED | Honor Retry-After, jitter retry |
| 5xx TEMPORARY_FAILURE | Backoff and keep device copy |

Clerk manages account profiles and access. Subscription access is checked in the app through RevenueCat, as designed in the [RevenueCat integration](revenuecat-integration.md); that integration is not yet implemented and adds no Worker endpoint or webhook. No subscription projection is stored in this schema. Media authorization failures show retry/unavailable UI and never block local set logging.

Cycle discovery returns a complete `preferences` array for every owned latest cycle, including an empty array when there are no overrides. Each entry uses the same fields as cycle creation. Missing or malformed preference knowledge is treated as an unavailable lookup and never as an empty set.
