# System design

Status: approved architecture, largely implemented. The API Worker and catalog dashboard are deployed to development ([worker/README.md](../worker/README.md), [admin/README.md](../admin/README.md)). Sections below note what remains unimplemented (RevenueCat billing, PostHog analytics, revisioned draft sync, history edits/deletes, subsequent cycles, and automated backups).

## Components

```mermaid
flowchart LR
  UI[SwiftUI app] --> Local[Durable local database + sync outbox]
  Local <-->|Authenticated HTTPS sync| API[Cloudflare Worker API]
  UI <-->|Sign in / refresh| Clerk[Clerk]
  API -->|Verify identity| Clerk
  API <--> PG[Neon Postgres Free]
  UI -.->|Purchase / restore: RevenueCat, planned| Billing[RevenueCat + App Store]
  UI -->|HTTPS public immutable video| Media[media.oneset.dev / R2]
  UI --> Disk[200 MB LRU video cache]
  UI -.-> PH[PostHog minimal events, planned]
  Runner[Conditional free backup runner, planned] --> PG
  Runner --> Backup[Separate private R2 backup bucket]
```

Postgres stores content references and training logs; it does not serve video bytes. Workout input flows through durable device storage. Exercise videos are served publicly from R2 on a separate CDN host so streaming never occupies a database or Worker connection.

## iOS application

SwiftUI owns presentation. Local storage is split across three account-scoped stores composed in [AppDependencies](../OneSet/App/AppDependencies.swift):

- A file-backed cache of the last downloaded catalog.
- A JSON [onboarding progress document](../OneSet/Persistence/FileOnboardingProgressStore.swift) holding unfinished onboarding, completed setup, cycle state, and pending uploads.
- A GRDB SQLite [workout repository](../OneSet/Persistence/WorkoutRepository.swift) holding sessions and drafts, rest deadlines, the completed-session upload queue, History pages and coverage, restored progress and previous-performance summaries, and remembered replacements.

GRDB migrations version the workout store independently from Postgres. Writes serialize through synchronous local transactions; UI confirms save/completion and schedules rest only after commit. A storage failure displays an actionable error and retains input. Draft text input is coalesced and saved after one second of inactivity; explicit actions and lifecycle changes flush it sooner.

On startup after identity restoration, the app opens safe account-scoped setup and compact progress locally, restores any active session, and refreshes catalog and account state in the background. When local progress is missing or unsafe, it waits for remote restoration with timed recovery. A remotely changed program stays staged until the user taps **Update** and blocks new starts without interrupting an active session.

## Worker API and Postgres

One Worker service handles catalog, training state, sync, and account deletion. Every private route verifies the Clerk JWT and derives user ownership from `sub`; no client-provided `user_id` authorizes access. Atomic writes run as single Postgres functions (for example `save_completed_session` in [migration 006](database/migrations/006_completed_session_write.sql)) over the Neon HTTP driver.

The database has 14 tables (see [oneset.dbml](database/oneset.dbml) and [database/README.md](database/README.md)). Only sessions carry a revision column, reserved for the proposed update protocol. Rest timers live solely on the device. Template entries with null `position` are omitted from future workouts while their IDs remain valid for history.

Start on Neon Free with serverless pooling and no idle keepalives. Catalog responses use `ETag` revalidation; user data is never cached publicly.

## Authentication and subscription

Clerk owns account profiles and access (Apple, Google OAuth, and email code). Postgres stores only the Clerk user ID link plus training preferences. Clerk session expiration never interrupts active training: failed refresh defers reauthentication until local finish.

RevenueCat (planned; see [revenuecat-integration.md](revenuecat-integration.md)) will verify subscription access in the app. The app will use the last server-verified expiry to allow offline workout starts. Expiry blocks new starts, never finishing or syncing an already started session. Previews, history, and subscription management remain available without payment.

## Exercise videos

Exercise videos are public, content-addressed objects in the `oneset-videos` R2 bucket served at `media.oneset.dev` (see [ADR 0003](adr/0003-public-content-addressed-exercise-videos.md)).

- Objects are stored at `exercise-videos/<exercise-key>/<sha256>.mp4` with `Cache-Control: public, max-age=31536000, immutable`. A changed clip gets a new hash and URL.
- The app always plays a local file, prefetches the current workout's videos on any network, verifies SHA-256 against the key, and stores clips in a 200 MB LRU cache in `Caches/`.
- Superseded objects are never deleted so past sessions and older catalogs can still resolve them.
- A missing or failed video shows the placeholder and never blocks logging.

## Sync and recovery

Completed-session upload, compact program-progress restore, compact previous-performance restore, and paginated History are implemented. Draft sync, revisioned session updates, History edits/deletes, server-draft discard, and subsequent cycles remain future work.

### Save states

| State | Meaning |
| --- | --- |
| Draft | Entered values committed locally; not a completed working set |
| Saved on device | Completed work durably committed locally with its pending operation |
| Syncing / pending | Device retains its copy; request is in flight or waiting |
| Synced | Server transaction committed and client recorded acknowledgment |
| Needs attention | Auth, conflict, validation, or storage issue requires resolution; data retained |

"Synced" does not mean an independent backup exists. Offline records cannot survive loss of their only device.

### Completed-session upload and retries

Finishing a full or partial workout commits the finished session and its stable `POST /v1/sessions/completed` payload in one local transaction. Drafts, discarded sessions, and empty attempts are never uploaded. Active sessions capture superset membership when training starts; finishing commits remembered exercise choices (local SQLite v10) with the completed session.

The queue is scoped by account and drains oldest-first on finish, restoration, foreground entry, reconnection, and scheduled wakeups. Routine upload state is not shown in the UI:

- Transient failures use exponential backoff (15 seconds to 6 hours) and honor a longer `Retry-After` header while later due records continue.
- `401` defers the record until authentication is restored.
- `403`, `409`, and `400`/`422` invalid-session responses stay retained as permanent failures without blocking later uploads.
- A response only acknowledges work if the account and request generation still match.

Pending completed sessions and queued program switches survive sign-out on the same device and resume under the original account (see [API contracts](api-contracts.md#client-onboarding-local-persistence-and-sign-out)).

### History, progress, and previous performance

- **History** (`GET /v1/sessions`): refreshes the newest page on tab return, foreground, and pull-to-refresh; stores each page and keyset cursor atomically (SQLite v9). Older pages load on demand. Page omissions never imply deletion.
- **Progress** (`GET /v1/me/progress`): caches monotonic training-week boundary, completion marks, workout periods, and required workouts per account/cycle (SQLite v7), merged with local finished sessions.
- **Previous performance** (`GET /v1/me/previous-performance`): caches latest completed working-set results per exercise/slot separately from session rows (SQLite v8), merged with local completions.

### Program runs and switching

Switching back to a program resumes its latest started run (`started_at DESC, id DESC`). First-time switching commits the selection and its creation/activation requests atomically in the onboarding file before navigating; creation follows setup, and sessions wait only for their own cycle's creation. Permanent rejections remain retained with their original cycle IDs. "Start new cycle" (FR-17) is approved but not yet implemented.

### Delete and discard (proposed)

Completed-history deletion is online-only and confirmed: resolve pending uploads before `DELETE`, hard-delete the session and its sets while retaining completion marks, and treat absent records as deleted. Confirmed discard of an unfinished session is local today; if draft sync is added later, hide locally and persist a pending discard until acknowledged.

### Operational recovery and backups

Baseline: Neon Free plus a separate private R2 backup bucket **only if total incremental cost is zero**. Proposed daily GitHub Actions job: transaction-consistent Postgres dump, encrypted before upload, immutable dated object with checksum, 30-day retention subject to free quotas, staleness alert, and periodic restore rehearsals.

| Failure | Intended recovery | Limit |
| --- | --- | --- |
| App crash / restart | Durable local store and outbox | Storage corruption or device loss excluded |
| Network / server outage | Local training; retry later | Fresh sign-in, downloads, and expired access need network |
| Lost device after sync | Restore owned history from server | Unsynced edits may be lost |
| Bad migration / corruption | Provider restore into separate target | Free restore window is short and quota-limited |
| Provider outage | Independent encrypted R2 dump | Daily backup can omit ~1 day of changes |
| User account deletion | Keep deleted data absent | No deletion record/tombstone; restoring an older backup would resurrect deleted rows (known gap, decide before enabling restore) |

No zero-loss guarantee or recovery-time SLA is established.

## Security and operational boundaries

TLS, verified account ownership, private backups, restricted DB/storage credentials, and environment-separated secrets are required. Never log weights, reps, free text, request bodies, or tokens.

Account deletion (`DELETE /v1/me`) is online-only, confirmed in-app, and relies on the verified Clerk session: erase all owned Postgres rows in one transaction, delete the RevenueCat customer, delete the Clerk identity, then run an erasure sweep. Every step is idempotent so repeating `DELETE /v1/me` resumes after failure. The server keeps no deletion record or tombstone. See [API contracts](api-contracts.md#account-deletion).

## Minimal analytics

Not yet implemented (no PostHog dependency). Allowed events: `onboarding_completed`, `program_selected`, `trial_converted`, `workout_started` / `workout_completed`, and `sync_failed`. Use pseudonymous IDs only; no weights, reps, free text, credentials, or session replay.

## Catalog publication

The catalog source lives in [worker/catalog/](../worker/catalog/). Editing, preview, and publication run either through the founder's deployed Astro dashboard in [admin/](../admin/README.md) (Cloudflare Access restricted to the founder's exact email) or the CLI in [worker/README.md](../worker/README.md). Dashboard publications commit the updated YAML and regenerated `BundledProgramCatalog.swift` back to the repository. See [ADR 0002](adr/0002-separate-catalog-dashboard.md).
