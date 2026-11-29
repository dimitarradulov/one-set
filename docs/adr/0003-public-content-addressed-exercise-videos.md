# Exercise videos are public, content-addressed, and cached forever

Exercise videos are short, silent demonstrations, and Pro access gates starting workouts, not reading the catalog. They are therefore served publicly from an R2 bucket on `media.oneset.dev` instead of through a Worker route that checks the Clerk token and entitlement on every request. Each object is stored at `exercise-videos/<exercise-key>/<sha256>.mp4` with `Cache-Control: public, max-age=31536000, immutable`, so the edge and devices can cache it forever. A changed video gets a new hash and a new URL, which invalidates only that video, with no global `v1`/`v2` prefix to bump. The catalog's `video_key` holds the object path only, and the app joins it to a configured media base URL.

The app always plays a local file. It prefetches the current workout's videos on any network, downloads a missing video before playing it, saves only files whose SHA-256 matches the hash in the key, and keeps them in a 200 MB least-recently-used cache in `Caches/`. A missing or failed video shows the placeholder and never blocks logging.

## Consequences

- Anyone with a URL can fetch a video. That's accepted because R2 egress is free and the content isn't sensitive. Add a Cloudflare rate-limit rule if traffic looks abusive.
- Superseded objects are never deleted, because past sessions and older app catalogs may still reference them. Current catalogs never request them, so they drop out of device caches through LRU eviction.
- The earlier proposals in `docs/diagrams/video-delivery-overview.html` and `docs/diagrams/video-download-flow.html` (private bucket, authorized media route, 500 MB cache, Wi-Fi-only downloads) are superseded.
