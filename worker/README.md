# OneSet Worker and program catalog

This Worker implements the `GET` and `PUT /v1/me/setup` contracts in [account setup](../docs/account-setup.md), authenticated `GET /v1/me/progress`, authenticated catalog delivery, the founder's catalog publisher API, and the first-write contract for completed sessions. Program content lives in [catalog](catalog/), is previewed and validated before publication, and is applied atomically to Neon. Setup uses persistent authoring keys from migration 003 instead of a deployment-time per-program map.

Install dependencies with `npm ci` in this directory (Node 22 or later). Run `npm run typecheck` and `npm test`, or the repository's `./scripts/validate.sh` after installing dependencies. Tests verify real signed session tokens and owner-scoped SQL against the applied schema in disposable PGlite Postgres. They do not contact a live Clerk instance or Neon database.

## Development configuration

Copy `.env.example` to the ignored `.dev.vars` for local Wrangler secrets. Set `DATABASE_URL` to a pooled URL for an isolated development Neon branch, `CLERK_JWT_KEY` to the PEM public key for the same Clerk instance used by the iOS app, and `CATALOG_PUBLISH_TOKEN` to a random maintenance secret. The publisher token is separate from Clerk sessions and is never added to the iOS app. For a deployed Worker, set that binding with `npx wrangler secret put CATALOG_PUBLISH_TOKEN --env development`.

Account deletion (`DELETE /v1/me`) also needs `CLERK_SECRET_KEY`, plus `REVENUECAT_SECRET_KEY` (a RevenueCat API v2 secret key with `customer_information:customers:read_write` permission) and `REVENUECAT_PROJECT_ID` (the RevenueCat project ID, for example `projYOUR_ID`). Set each with `npx wrangler secret put NAME --env development`. Without the RevenueCat secrets, deletion responds `503 TEMPORARY_FAILURE` after erasing the account's rows and before deleting the Clerk identity.

The committed `development` environment in `wrangler.jsonc` is configured for the app's Clerk development instance. For a different environment, configure:

- `CLERK_ISSUER`: the exact `https://YOUR_INSTANCE.clerk.accounts.dev` issuer.
- `CLERK_AUTHORIZED_PARTIES`: comma-separated permitted browser origins. Native session tokens can omit `azp`; a present `azp` must match.

The catalog publisher requires explicit environment-scoped process variables. Point them at the intended API and use the same maintenance token configured as the Worker secret:

```sh
export ONESET_CATALOG_API_DEVELOPMENT=https://oneset-api-development.dimitarradulovv.workers.dev
export ONESET_CATALOG_PUBLISH_TOKEN_DEVELOPMENT=YOUR_RANDOM_PUBLISHER_TOKEN
npm run catalog -- preview --environment development --source catalog
# Review the printed changes and .oneset-catalog-preview.json before publishing.
npm run catalog -- publish --environment development --source catalog
```

Preview checks stable keys, references, complete exercise guidance, positive rep bounds and order. It rejects omitted previously published programs, workouts, slots or exercises. An exercise guidance edit lists every current program use as `Program name (program-key)`, so programs with the same display name remain distinct. Slot rep ranges are authored separately in each workout template; shared exercise defaults do not overwrite them.

Keep the authoring key unchanged when editing a program, workout, exercise, or slot. Renaming an item and changing compatible prescription fields preserves its identity. A slot key cannot be reassigned to a different exercise or workout; give a genuinely different slot a new key through the structural-change workflow.

The review file binds the exact source and backend fingerprint to the chosen environment; rerun preview after any source or backend change. Keep review output private to your local working tree. A stale preview is rejected without changing the catalog, and a failed database transaction leaves the previous snapshot in place. Retrying the same successful publication is safe.

From `worker/`, correct a publication by restoring the desired catalog files from Git, then preview and publish them as a new publication:

```sh
git restore --source <commit-with-correct-content> -- catalog
npm run catalog -- preview --environment development --source catalog
# Confirm the changes and every affected program, then:
npm run catalog -- publish --environment development --source catalog
```

This republishes catalog text only. It does not rewind cycles, preferences, completion marks, completed records, or prescriptions already captured by sessions. Existing app installs receive the corrected snapshot on their normal catalog refresh and retain their cached copy while offline.

Run `npm run dev` to use the development environment locally. Regenerate binding types with `npm run types`. For deployment, use `npx wrangler deploy --env development`; the deployed environment requires secrets named `DATABASE_URL` and `CLERK_JWT_KEY`. For production, see [production environment](#production-environment).

Debug builds set the Xcode user-defined build setting `ONESET_API_BASE_URL` to the deployed development API, and Release builds set it to the production API, `https://oneset-api.dimitarradulovv.workers.dev`. For another environment, set it to `https://YOUR_API_HOST` in the intended configuration, or pass it to `xcodebuild`. `Config/Info.plist` exposes that public base URL to the HTTP adapter. Missing configuration shows Retry rather than treating an account as new. The app requires HTTPS; local Wrangler testing uses the API tests or an HTTPS development endpoint.

The required build setting `ONESET_MEDIA_BASE_URL` is the public HTTPS host that serves [exercise videos](#exercise-videos). Debug and Release builds both set it to `https://media.oneset.dev`. For another host, set it to `https://YOUR_MEDIA_HOST` in the intended configuration, or pass it to `xcodebuild`. `Config/Info.plist` exposes it as `OneSetMediaBaseURL`, and the app downloads `<base URL>/<video_key>`. When the value is missing or not HTTPS, the app makes no video requests and shows the exercise video placeholder.

A returning-account fixture may be inserted on an isolated branch: create a `users` row with a development Clerk user ID and preferences, create an owned `user_programs` cycle referencing a mapped program, then set `users.active_user_program_id` to that cycle UUID. Do not seed or modify production training records. A user with no row or no cycles/active selection returns `setup: null`; broken existing cycle links return an error.

The JWT adapter follows [Clerk verification](https://clerk.com/docs/reference/backend/verify-token); the query uses [Neon's HTTP serverless driver](https://neon.com/docs/serverless/serverless-driver). Before deploying a migration-aware version, verify the development issuer/key and stable authoring keys with an actual app session. Automated tests establish the API contract, not the configuration of a live environment.

## Exercise videos

Exercise videos are public, content-addressed objects in the `oneset-videos` R2 bucket (see [ADR 0003](../docs/adr/0003-public-content-addressed-exercise-videos.md)).

### One video for one exercise

From `worker/`, `set-video` puts one clip on one exercise in a single command. The clip's file name does not matter:

```sh
npm run catalog -- set-video --exercise chest-supported-machine-row \
  --file ~/oneset-videos/masters/machine-neutral-row.mp4 --encode --publish development
```

It refuses an unknown exercise key and, with `--publish`, missing publisher settings before uploading anything. It then:

1. With `--encode`, encodes the clip as a master with ffmpeg: 720p H.264, CRF 26, no audio, index at the front. Leave out `--encode` for a clip that is already encoded.
2. Uploads it and writes the exercise's `video_key`, exactly as `upload-videos` below does.
3. Regenerates the bundled catalog.
4. With `--publish <environment>`, previews and publishes the catalog source to that environment. The preview's changes are printed, but publishing does not wait for review, so it also publishes any other unpublished edits in `catalog/`.

Commit `catalog/exercises.yaml` and `OneSet/Services/Catalog/BundledProgramCatalog.swift` afterwards.

To avoid exporting the publisher settings in every shell, put them in the git-ignored `worker/.env.catalog`. Variables already set in the shell take precedence:

```sh
ONESET_CATALOG_API_DEVELOPMENT=https://oneset-api-development.dimitarradulovv.workers.dev
ONESET_CATALOG_PUBLISH_TOKEN_DEVELOPMENT=YOUR_RANDOM_PUBLISHER_TOKEN
```

### Many videos at once

From `worker/`, upload a folder of `<exercise-key>.mp4` files and link them from the catalog source:

```sh
npx --no-install wrangler whoami
npm run catalog -- upload-videos --videos /path/to/encoded-videos --dry-run
# Review the planned uploads and video_key changes, then:
npm run catalog -- upload-videos --videos /path/to/encoded-videos
npm run catalog -- generate-bundled
npm run catalog -- preview --environment development --source catalog
npm run catalog -- publish --environment development --source catalog
```

The command first validates the catalog. Before any upload, it refuses the whole folder if any file is not named after a catalog exercise key. Hidden files such as `.DS_Store` are ignored. For each video it computes the SHA-256 and checks for `exercise-videos/<exercise-key>/<sha256>.mp4` with a remote `wrangler r2 object get`. It uploads only missing objects, using `wrangler r2 object put --remote` with `Content-Type: video/mp4` and `Cache-Control: public, max-age=31536000, immutable`. Existing objects are never overwritten or deleted.

Uploads finish before the command writes each exercise's `video_key` into `catalog/exercises.yaml`, and it edits only those lines. A dry run still checks which objects exist, but it uploads nothing and leaves the source unchanged. Rerunning after a failure or with the same folder is safe: a run with nothing new uploads nothing and changes nothing. A re-encoded video gets a new hash, so only that exercise's `video_key` changes.

After keys change, regenerate the bundled catalog with `generate-bundled`, because the catalog source tests compare it with the checked-in Swift fallback. Commit both files, then preview and publish as usual.

## Exercise thumbnails

Each exercise can have a square thumbnail, shown beside its name when a lifter replaces an exercise. Thumbnails are cropped from the MoveKit exercise library posters and stored like videos (see [ADR 0003](../docs/adr/0003-public-content-addressed-exercise-videos.md)): public, content-addressed objects at `exercise-thumbnails/<exercise-key>/<sha256>.jpg` in the `oneset-videos` bucket, with `Content-Type: image/jpeg` and the same immutable `Cache-Control`. The catalog links them with `thumbnail_key`, and the app downloads `<media base URL>/<thumbnail_key>`.

[`catalog/movekit.yaml`](catalog/movekit.yaml) records the MoveKit slug behind each exercise. The links were made by comparing the first frame of each exercise video with the MoveKit posters, so they name the clip the video actually uses. Add a line there when an exercise gets a MoveKit clip.

From `worker/` on macOS, crop the posters for every linked exercise, then upload them:

```sh
swift scripts/crop-exercise-thumbnails.swift --posters /path/to/movekit/posters --output /path/to/thumbnails
npm run catalog -- upload-thumbnails --thumbnails /path/to/thumbnails --dry-run
# Review the planned uploads and thumbnail_key changes, then:
npm run catalog -- upload-thumbnails --thumbnails /path/to/thumbnails
npm run catalog -- generate-bundled
```

`upload-thumbnails` behaves exactly like `upload-videos`, for `<exercise-key>.jpg` files and the `thumbnail_key` field. The crop tool writes 320-pixel JPEGs centred on the figure and keeps the poster's background. Commit `catalog/exercises.yaml` and the regenerated Swift fallback, then preview and publish.

## Production environment

The `production` environment in `wrangler.jsonc` deploys the Worker as `oneset-api` at `https://oneset-api.dimitarradulovv.workers.dev`, the URL the Release build calls. It is configured but not deployed. It needs a production Clerk instance and a production database, which do not exist yet. Set it up in this order:

1. **Clerk production instance.** Create the production instance in the Clerk dashboard. It requires a domain you own, and Apple and Google sign-in need their own production credentials there. Then:
  - In `wrangler.jsonc`, replace the production `CLERK_ISSUER` placeholder with the instance's Frontend API URL, for example `https://clerk.YOUR_DOMAIN`.
  - In Xcode, set the Release value of the `CLERK_PUBLISHABLE_KEY` build setting to the instance's `pk_live_` key.
2. **Production database.** Create a separate Neon production branch or project. Apply migrations `001` through the latest in [docs/database/migrations](../docs/database/migrations/) in order, following [database changes](../docs/agents/database.md). Publish the catalog to it with the catalog publisher once the Worker is deployed.
3. **Secrets.** Set each production secret with `npx --no-install wrangler secret put NAME --env production`:
  - `DATABASE_URL`: the pooled URL of the production database.
  - `CLERK_JWT_KEY`: the production instance's PEM public key.
  - `CLERK_SECRET_KEY`: the production instance's `sk_live_` secret key.
  - `REVENUECAT_SECRET_KEY` and `REVENUECAT_PROJECT_ID`: a RevenueCat API v2 secret key with `customer_information:customers:read_write` permission, and the project ID.
  - `CATALOG_PUBLISH_TOKEN`: a new random maintenance secret, separate from development.
4. **Dashboard access.** If the catalog dashboard will maintain production, replace `ACCESS_AUDIENCE` with the audience of its Cloudflare Access application. Otherwise leave the placeholder; maintenance reads then stay refused.
5. **Deploy** with `npx --no-install wrangler deploy --env production`, then confirm an unauthenticated `GET /v1/me/setup` returns `401`.

Release archives are guarded: the app target's **Check Release Configuration** build phase fails an archive unless `CLERK_PUBLISHABLE_KEY` is a `pk_live_` key, `ONESET_API_BASE_URL` is a non-development HTTPS URL, and `REVENUECAT_API_KEY` is an `appl_` key. Ordinary Release builds are not checked; while the Clerk key is the placeholder they build, but sign-in is unavailable.

## Deployed development environment

As of 2026-10-05, `oneset-api-development` is deployed at [the development setup endpoint](https://oneset-api-development.dimitarradulovv.workers.dev/v1/me/setup). It uses the schema-only `oneset-development` Neon branch (`br-autumn-term-b1pjy8wc`) in the existing OneSet project. This branch has no automatic deletion date. Production data was not changed.

The isolated branch contains the ten bundled program identities and a Clerk test account with a completed setup fixture. Workout templates and training history are not seeded. Account identity provisioning is deployed in Worker version `31bad2ca-8d69-4195-8c3c-b124b0bf0466` (2026-10-05) and occurs on authenticated setup lookup. Completed-setup enrollment writes remain a separate feature.

Live verification used a real native Clerk development session: a new account returned `200` with no setup; the same account after fixture insertion returned `200` with its saved preferences, program and cycle; missing or invalid tokens returned `401`. Supplying another owner in a query parameter did not change the authenticated account's response. These HTTP checks verify the deployed API; they do not establish a complete live iOS authentication journey.

Database credentials and the verification key are stored in Worker secret bindings. Public configuration is committed; credentials are not. Future deployments must preserve the database and Clerk secret bindings. Migration 003 persists authoring keys, so publishing a program does not require a deployment-time program map.

The identity-provisioning update passed signed-token API tests against disposable PGlite, including first lookup, concurrent lookup, preserved preferences and retry after lookup failure. The deployed version rejects missing/invalid tokens with `401`. Authenticated live provisioning still needs verification with an actual app session; no live Clerk token or direct Neon connection was available for this update.

## Completed onboarding saves

`PUT /v1/me/setup` saves completed onboarding using the authenticated contract in [account setup](../docs/account-setup.md). Apply [migration 002](../docs/database/migrations/002_completed_setup.sql) for onboarding writes and [migration 003](../docs/database/migrations/003_catalog_publication.sql) for stable authoring keys, publication and catalog reads. Setup resolves authoring keys directly against `workout_programs`; no deployment-time program map is required.

Migration 002 was applied to the deployed development database (`oneset` on `oneset-development`) on 2026-10-06 after rehearsal on a temporary child branch. First completion, safe retries and preservation of established records passed; the installed function and unchanged row counts were verified. The temporary branch was deleted. The updated Worker PUT handler has not been deployed by this migration task.

The completed-setup handler was deployed to `oneset-api-development` on 2026-10-06 as version `d0770628-d587-464d-a497-b5ad88578db2`, serving 100% of development traffic. Worker typechecking, all 14 API tests and the Wrangler deployment dry run passed. That historical version retained `DATABASE_URL` and `CLERK_JWT_KEY`, with the existing development issuer, authorized party, and compatibility settings; at that point it still used a `PROGRAM_CATALOG_MAP`. Migration 003 and the catalog-aware Worker replace that mapping with persistent authoring keys. Live GET/PUT requests without authentication and PUT with an invalid token returned `401 AUTH_REQUIRED`; POST returned `405 METHOD_NOT_ALLOWED`. Responses retained `Cache-Control: private, no-store`. A successful authenticated save still needs verification using an actual signed-in app session. Production was not deployed or modified.

## Compact progress restore

`GET /v1/me/progress` returns only the authenticated account's active-cycle key, monotonic week boundary, completion marks, retained workout membership periods, and required workout keys for the current week. It does not read session or set bodies. The route is covered by signed-token and PGlite tests for current boundaries, completion marks, account isolation, unauthenticated requests and the private no-store response header.

## Completed-session first writes

`POST /v1/sessions/completed` accepts only a finished session with at least one completed set. It derives the owner from the verified Clerk subject, resolves stable cycle/program/workout/slot/exercise keys, validates captured guidance and timestamps, and writes the session, all captured slots, completion mark and applicable week advancement in one call to `save_completed_session_with_day()` from [migration 007](../docs/database/migrations/007_completed_session_day_history.sql). `day_number` is optional for old clients and positive when supplied. Captured guidance and order are preserved without comparing them to the current catalog. Equal retries return acknowledgment without duplicate rows or progress changes; a conflicting body for the same session ID returns `409 SESSION_CONFLICT`.

`GET /v1/sessions` returns authenticated complete-session pages, ordered by start time and session ID descending. It uses an owner-bound opaque keyset cursor and bounded `limit` (default 25, max 50); each row includes all captured slots and nullable historical day context. Responses are private and uncached, and drafts are excluded.

The contract tests run authenticated Worker requests against disposable PGlite with migrations 001–007, including rollback, ownership, captured removed-slot snapshots, partial finishes, day compatibility, complete history pages, retries and progress boundaries. On 2026-11-01, migration 006 was rehearsed on disposable Neon child `oneset-issue-40-migration-rehearsal-20261101`: two synthetic week sessions produced two session rows, two captured slots, two completion marks and `current_training_week = 3`; the child was then deleted.

At that check, shared `oneset-development` was READY at schema version 005 and had no workout memberships/templates, session rows, sets or completion marks; migration 006 was not installed there. The production branch was archived. No shared development or production data changed, and no Worker was deployed. An authenticated Worker-to-Neon save request remains unverified because a Clerk development session/project configuration is unavailable.

On 2026-11-03, migration 007 was rehearsed on a disposable child of `oneset-development`, then applied to the development branch after approval. Inspection confirmed nullable integer `workout_sessions.day_number` and `save_completed_session_with_day(text,jsonb)`. Wrangler deployed development version `f648428f-90f9-4e3b-9020-92e25a6d04ef`; unauthenticated `GET /v1/sessions` returned `401 AUTH_REQUIRED` with `Cache-Control: private, no-store`. The authenticated live History/day round trip remains unverified because no signed-in Clerk session token was available in the environment. Contract tests against disposable PGlite verify the authenticated history and completed-session paths. Production was not queried or modified.

## Catalog API

`GET /v1/catalog` requires a valid Clerk session bearer token and returns one complete publication snapshot with stable authoring keys, program display fields, workout order, slot rep targets and shared exercise technique, stopping, warm-up and rest guidance. It returns an `ETag`; send it as `If-None-Match` to receive `304` when the publication is unchanged. The same snapshot is available at `/v1/catalog/programs`, `/v1/catalog/exercises`, and `/v1/catalog/programs/{key}`. Responses are private and do not mix rows across publications.

`GET /v1/maintenance/catalog/source` is a separate, read-only dashboard boundary. It returns the complete authoring document, including explicitly removed programs, workout templates, and exercise slots, together with its publication ID and source fingerprint. It verifies the Cloudflare Access JWT signature against the team cert endpoint, exact issuer and dashboard audience, expiration, and `ACCESS_APPROVED_EMAIL`; Clerk user tokens do not authorize it. Configure the same Access team domain, audience, and approved founder email in the Worker and the dedicated Astro dashboard. See [the dashboard deployment guide](../admin/README.md).

`POST /v1/maintenance/catalog/preview` and `/publish` require the separate `CATALOG_PUBLISH_TOKEN` bearer secret. Ordinary Clerk account tokens are not accepted. Preview reports additions, updates and affected programs without database mutation. Publish requires its preview ID and source/backend fingerprints, then invokes the database transaction. A changed source or backend requires a new preview; an identical retry is safe. Invalid input returns `422 INVALID_CATALOG`, a stale preview returns `409 STALE_PREVIEW`, an ordinary user token receives `403 FORBIDDEN`, and a database failure returns `503 TEMPORARY_FAILURE` while preserving the prior snapshot.

## Completed-session development verification (2026-11-01)

Migration 006 is applied to `oneset-development` (`br-autumn-term-b1pjy8wc`, database `oneset`). Its disposable-child rehearsal was completed before application. The integrated Worker was deployed as `0a1f5819-70a2-46ff-b02f-8c71c311e57e`; the subsequent catalog publisher secret update activated version `20dde50c-9b89-4bd1-a625-1dcd338c4ecf` and preserved the deployment's code and existing database/Clerk bindings. The ten-program catalog was published through the preview/publish workflow with publication ID `c6e7b8690b7ebb55f6a5cae05ae1e6532b06b5e3da551d63c02dbfa5bfd21323`.

Live requests used real Clerk development session tokens for isolated verification users. Setup saved successfully. A full six-set session and a partial one-set session each returned 201; identical retries returned 200, and conflicting content returned 409. Direct Neon inspection found two sessions, twelve captured slots, seven performed sets, five unperformed slots with null performance, two completion marks, and training week 2. Decimal weight 72.500, kg/lb units, timestamps and optional notes were preserved. A second account received 403 when attempting to save the first account’s session; the original owner still received 200 on replay, and an invalid token received 401. These are authenticated HTTP-to-database checks, separate from the app's deterministic account-transition and offline workflow tests.

Production was not changed. Synthetic verification records remain in development for inspection; they are not real training history.

### Native app wiring correction (2026-11-01)

A subsequent physical-device workout exposed a gap in the HTTP-level verification above: the live app opened its workout repository through a factory, while upload-coordinator initialization checked only the optional directly injected repository. Completed workouts were retained locally with zero upload attempts. The app now configures uploads from the opened repository, including after storage-opening recovery. Regression coverage exercises direct injection, factory creation, recovered factory creation and factory-backed restart recovery.

The corrected development app was installed over the existing app on the connected iPhone without deleting its data. Its restored native Apple session automatically uploaded the previously queued workout. Neon inspection confirmed all six captured slots and completed sets; the device database marked that session acknowledged, while another account's pending session remained private and pending. No manual server insertion or HTTP replay was used for this physical-device verification.
