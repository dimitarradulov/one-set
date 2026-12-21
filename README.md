# OneSet

OneSet is a SwiftUI iOS workout app for lifters following curated HIT programs: prepare with warmups, perform one hard working set per exercise, and record performance so the next workout starts with useful history.

## Experience and scope

1. Continue with Apple, Google, or email from Welcome.
2. Choose kg/lb and training frequency, then select a curated gym-only program (recommended eight training weeks; continuing afterward is allowed).
3. Review the subscription offer (monthly or yearly with a seven-day trial for eligible customers).
4. Train offline with previous performance beside simple weight/reps inputs. Saves commit locally first and sync automatically.
5. Finish, optionally add a note, and view the next workout. Exercise videos are public, content-addressed MP4s cached locally on device (see [ADR 0003](docs/adr/0003-public-content-addressed-exercise-videos.md)).

Deferred: nutrition, social feeds, custom programs/exercises, charts, Apple Watch, warmup logging, extra working sets/intensity techniques, CSV export, soft deletion/recovery UI, and session replay.

## Architecture

Swift / SwiftUI -> durable local storage (GRDB SQLite + atomic JSON) -> Cloudflare Worker API -> Neon Postgres Free. Clerk owns account profiles and access; RevenueCat billing is planned ([integration guide](docs/revenuecat-integration.md)); PostHog analytics is planned. The founder's Astro catalog dashboard is deployed in [admin/](admin/README.md).

## Documentation

- Product scope: [docs/requirements.md](docs/requirements.md) and [GLOSSARY.md](GLOSSARY.md)
- Program catalog: [worker/catalog/](worker/catalog/) and [worker/README.md](worker/README.md)
- Dashboard: [admin/README.md](admin/README.md)
- UI design system: [DESIGN.md](DESIGN.md)
- Architecture, sync, and recovery: [docs/system-design.md](docs/system-design.md), [docs/api-contracts.md](docs/api-contracts.md), and [docs/database/README.md](docs/database/README.md)
- Auth and validation: [docs/clerk-development.md](docs/clerk-development.md), [docs/agents/architecture.md](docs/agents/architecture.md), [docs/agents/validation.md](docs/agents/validation.md), and [docs/simulator-validation.md](docs/simulator-validation.md)
- Decisions: [docs/adr/](docs/adr/)

## Development

Requirements: Xcode 27.2 (iOS/iPadOS 26.0+ minimum, Swift 6), Node 22+, and SwiftLint 0.65.1.

Open [OneSet.xcodeproj](OneSet.xcodeproj) and run the `OneSet` scheme. Shared colors and typography live in [OneSetShared/DesignSystem](OneSetShared/DesignSystem) (`OneSetColors`, `OneSetTypography`).

```sh
# Install Worker and dashboard dependencies.
npm ci --prefix worker && npm ci --prefix admin

# Build for the iOS Simulator without code signing.
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project OneSet.xcodeproj -scheme OneSet \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# Full validation (SwiftLint, Worker, dashboard, unit tests, core E2E UI tests).
./scripts/validate.sh

# Unit tests only (fast iOS feedback).
./scripts/validate.sh --ios-unit

# Focused validation for a localized iOS change.
./scripts/validate.sh --focused OneSetUITests/Class/testMethod
```

See [docs/agents/validation.md](docs/agents/validation.md) for scope rules and [docs/simulator-validation.md](docs/simulator-validation.md) for simulator setup and recovery.
