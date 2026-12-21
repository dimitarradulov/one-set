# OneSet Worker and program catalog

This Worker implements account setup (`GET`/`PUT /v1/me/setup`, `PATCH /v1/me`), compact progress (`GET /v1/me/progress`), previous performance, cycle management, completed-session writes, paginated History, account deletion (`DELETE /v1/me`), authenticated catalog delivery, and the catalog publisher API. See [API contracts](../docs/api-contracts.md).

Install dependencies with `npm ci` in this directory (Node 22 or later). Run `npm run typecheck` and `npm test`. Tests verify signed session tokens and owner-scoped SQL against the checked-in migrations in disposable PGlite Postgres; they do not contact live Clerk or Neon.

## Development configuration

Copy `.env.example` to the ignored `.dev.vars` for local Wrangler secrets:

- `DATABASE_URL`: pooled URL for an isolated development Neon branch.
- `CLERK_JWT_KEY`: PEM public key for the matching Clerk instance.
- `CATALOG_PUBLISH_TOKEN`: random maintenance secret (never add to the iOS app).
- `CLERK_SECRET_KEY`, `REVENUECAT_SECRET_KEY`, and `REVENUECAT_PROJECT_ID`: required for `DELETE /v1/me`. Without the RevenueCat secrets, deletion returns `503 TEMPORARY_FAILURE` after erasing database rows and before deleting the Clerk identity.

The committed `development` environment in `wrangler.jsonc` targets the Clerk development instance. For another environment, also set `CLERK_ISSUER` and `CLERK_AUTHORIZED_PARTIES`.

Run `npm run dev` locally, `npm run types` to regenerate binding types, and `npx --no-install wrangler deploy --env development` to deploy.

Debug builds set `ONESET_API_BASE_URL` to the development API; Release builds point to `https://oneset-api.dimitarradulovv.workers.dev`. `ONESET_MEDIA_BASE_URL` defaults to `https://media.oneset.dev` in both configurations (missing or non-HTTPS disables video requests and shows the placeholder).

## Cloudflare CLI workflow

Use Wrangler from `worker/` (never add or use Cloudflare MCP servers). The catalog dashboard uses the same binary (`../worker/node_modules/.bin/wrangler`) from `admin/`; see [admin/README.md](../admin/README.md).

```sh
npx --no-install wrangler whoami
npx --no-install wrangler dev --env development
npx --no-install wrangler types --env development
npx --no-install wrangler deployments list --env development
npx --no-install wrangler secret list --env development
npx --no-install wrangler secret put SECRET_NAME --env development
npx --no-install wrangler tail --env development
npx --no-install wrangler deploy --env development
npx --no-install wrangler r2 bucket list
npx --no-install wrangler r2 object get YOUR_BUCKET/YOUR_OBJECT_KEY --remote --file ./downloaded-object
```

For CDN cache rules, purges, DNS, or other operations Wrangler does not support, call the Cloudflare REST API with `curl` using `CLOUDFLARE_API_TOKEN` (and `CLOUDFLARE_ZONE_ID` when required). Never enable shell tracing when credentials are present.

## Catalog authoring and publishing

Program content lives in [catalog/](catalog/) and is the single source of truth:

- `catalog/programs/*.yaml`: display info, workout order, exercise slots, rep ranges, and unilateral `scope` (`each_leg` or `each_side`).
- `catalog/exercises.yaml`: shared technique, stopping, warmup, rest, and `default_reps` guidance.
- `OneSet/Services/Catalog/BundledProgramCatalog.swift`: generated offline fallback. Do not edit by hand.

Authoring rules:

- Keep program, workout, exercise, and slot keys stable across edits. Give a genuinely different slot a new key.
- Rest bands: large compounds 150-240s, moderate compounds 120-180s, isolation 90-150s.
- Set `week_parity: odd` or `week_parity: even` on a workout for alternating training weeks (both variants must have the same number of active days, 1-5). Apply [migration 013](../docs/database/migrations/013_alternating_training_weeks.sql) before publishing the first alternating program.
- Pair two adjacent active slots as a superset with `supersets: [{ first_slot_id, second_slot_id }]`. Each slot belongs to at most one pair.
- To remove a program, set `removed: true` explicitly (omitting a published program fails validation). Remove `removed: true` to restore it with the same key and database identity.
- To delete a shared exercise, first replace it in every active slot, publish those slots as `removed: true`, then delete the exercise and those removed slots from the YAML. Publication deletes the database rows ([migration 014](../docs/database/migrations/014_catalog_exercise_deletion.sql)) and fails if any logged session set still references them. Workouts finished offline but not yet uploaded are not protected: their upload is rejected if it names a deleted exercise.

Export publisher credentials in your shell (or git-ignored `worker/.env.catalog`):

```sh
export ONESET_CATALOG_API_DEVELOPMENT=https://oneset-api-development.dimitarradulovv.workers.dev
export ONESET_CATALOG_PUBLISH_TOKEN_DEVELOPMENT=YOUR_RANDOM_PUBLISHER_TOKEN
```

Commands (run from `worker/`):

```sh
# Regenerate or verify the bundled Swift fallback.
npm run catalog -- generate-bundled
npm run catalog -- generate-bundled --check

# Preview and publish against development.
npm run catalog -- preview --environment development --source catalog
npm run catalog -- publish --environment development --source catalog
```

Preview writes the local git-ignored `.oneset-catalog-preview.json` binding the exact source and backend fingerprints; rerun preview after any change. To roll back catalog text, restore `catalog/` from Git (`git restore --source <commit> -- catalog`), preview, and publish as a new publication. This does not rewind cycles, preferences, completion marks, or captured session prescriptions.

## Exercise videos

Exercise videos are public, content-addressed objects in the `oneset-videos` R2 bucket (see [ADR 0003](../docs/adr/0003-public-content-addressed-exercise-videos.md)).

### One video for one exercise

```sh
npm run catalog -- set-video --exercise chest-supported-machine-row \
  --file ~/oneset-videos/masters/machine-neutral-row.mp4 --encode --publish development
```

With `--encode`, ffmpeg encodes 720p H.264, CRF 26, no audio, faststart. It uploads to `exercise-videos/<exercise-key>/<sha256>.mp4` with immutable caching, updates `video_key` in `catalog/exercises.yaml`, regenerates the bundled Swift fallback, and (with `--publish`) previews and publishes immediately. Commit both `catalog/exercises.yaml` and `BundledProgramCatalog.swift` afterwards.

### Many videos at once

```sh
npx --no-install wrangler whoami
npm run catalog -- upload-videos --videos /path/to/encoded-videos --dry-run
npm run catalog -- upload-videos --videos /path/to/encoded-videos
npm run catalog -- generate-bundled
npm run catalog -- preview --environment development --source catalog
npm run catalog -- publish --environment development --source catalog
```

Every file must be named `<exercise-key>.mp4`. Existing objects are never overwritten or deleted; rerunning is safe.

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

The `production` environment in `wrangler.jsonc` deploys `oneset-api` at `https://oneset-api.dimitarradulovv.workers.dev` (used by Release builds). It is configured but not yet deployed:

1. Create a Clerk production instance (own domain, production Apple/Google credentials). Set `CLERK_ISSUER` in `wrangler.jsonc` and the Release `CLERK_PUBLISHABLE_KEY` build setting to `pk_live_...`.
2. Create a Neon production branch or project. Apply migrations `001` through the latest in [docs/database/migrations](../docs/database/migrations/) in order, following [database changes](../AGENTS.md#database-changes).
3. Set secrets with `npx --no-install wrangler secret put NAME --env production`: `DATABASE_URL`, `CLERK_JWT_KEY`, `CLERK_SECRET_KEY`, `REVENUECAT_SECRET_KEY`, `REVENUECAT_PROJECT_ID`, and `CATALOG_PUBLISH_TOKEN`.
4. If the catalog dashboard will maintain production, set `ACCESS_AUDIENCE`; otherwise leave the placeholder so maintenance reads stay refused.
5. Deploy with `npx --no-install wrangler deploy --env production`, confirm unauthenticated `GET /v1/me/setup` returns `401`, and publish the catalog.

The app's **Check Release Configuration** build phase fails an archive unless `CLERK_PUBLISHABLE_KEY` is `pk_live_`, `ONESET_API_BASE_URL` is a non-development HTTPS URL, and `REVENUECAT_API_KEY` is `appl_`.
