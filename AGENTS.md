# OneSet

OneSet is a SwiftUI iOS app for following curated HIT workout programs and recording training sessions.

## Commands

Run from the repository root:

```sh
# Build for the iOS Simulator without code signing.
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project OneSet.xcodeproj -scheme OneSet \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# Full validation; choose the scope using docs/agents/validation.md.
./scripts/validate.sh

# Unit tests only (fast iOS feedback).
./scripts/validate.sh --ios-unit

# Focused validation for a small iOS change.
./scripts/validate.sh --focused OneSetUITests/OnboardingJourneyTests/testEmailSignInCompletesOnboardingAndSignsOut
```

## Sources of truth

| Subject | Source |
| --- | --- |
| Approved product behavior | [docs/requirements.md](docs/requirements.md) |
| Domain terms | [GLOSSARY.md](GLOSSARY.md) |
| Workout programs | [worker/catalog/](worker/catalog/) |
| Proposed UI | [DESIGN.md](DESIGN.md) |
| System design, sync and recovery | [docs/system-design.md](docs/system-design.md) |
| API contracts and account setup | [docs/api-contracts.md](docs/api-contracts.md) |
| Database schema and design | [docs/database/README.md](docs/database/README.md), [oneset.dbml](docs/database/oneset.dbml), [migrations](docs/database/migrations/) |
| On-device storage schema | GRDB migrations in [WorkoutRepository](OneSet/Persistence/WorkoutRepository.swift), versioned independently of Postgres migrations |

Requirements govern product behavior. Keep implementation proposals distinct from approved requirements, and label assumptions needing validation.

## Writing and documentation conventions

- Use em dashes sparingly. Prefer a plain hyphen (`-`) for separators, or rephrase with commas, colons, or periods.
- Use relative Markdown links, two-space indentation for nested lists, and lowercase hyphenated filenames.
- Do not create `*-plan.md` files unless the user explicitly asks for one.
- Document configuration variables with placeholders only; use `.env.example` for committed environment examples.
- Review links and code examples in changed documents.

## Domain docs and ADRs

Read [GLOSSARY.md](GLOSSARY.md) and relevant decisions in [docs/adr/](docs/adr/) before exploring domain concepts. Use canonical terms in issues, proposals, code, and tests (for example, a **workout template** prescribes work; a **session** records an attempt).

Add an ADR in `docs/adr/` (`0001-slug.md`) only when a decision is hard to reverse, surprising without context, and involves a real trade-off. If a proposal conflicts with an existing ADR, call it out before changing the decision.

## Architecture and validation

- When adding or refactoring SwiftUI features, domain models, persistence, or services, follow [iOS architecture](docs/agents/architecture.md).
- When an implementation requires visual changes, use the `impeccable` skill.
- When changing code, follow [validation](docs/agents/validation.md) before finishing. Documentation-only and other non-code tasks require reviewing the changed files, not build/test scripts. Simulator routes and screenshot inspection are required only for UI changes that need visual verification.

## Database changes

- Update [oneset.dbml](docs/database/oneset.dbml), [docs/database/README.md](docs/database/README.md), and a new numbered migration (`NNN_description.sql`) together. Never edit an already applied migration.
- Use two-space SQL indentation and `snake_case` table and column names.
- Verify schema changes against disposable PGlite suites: `npm --prefix worker test` and `npm --prefix admin test`. Rehearse on an isolated Neon branch before applying to a shared database.

## Cloudflare

Use the Wrangler binary in `worker/` for Workers, CDN, and R2 object storage. Do not use or add Cloudflare MCP servers, including documentation servers. For operations Wrangler does not support, call the Cloudflare REST API from the terminal. See [worker/README.md](worker/README.md) and [admin/README.md](admin/README.md).

## Task completion and Git workflow

- Always work on a new branch in a dedicated sibling Git worktree created from the intended base (usually `main`), so multiple features can be developed in parallel without stepping on each other (for example, `git worktree add -b <branch-name> ../one-set-<task-name> main`). Run all edits, builds, and validation from that worktree, leaving the primary checkout clean on `main`.
- Always clean up the task worktree and local branch when done: once commits are preserved in the delivery target or remote branch, run `git worktree remove <path>`, `git branch -d <branch>` (or `-D` only after verifying squash/rebase delivery), and `git worktree prune` from the primary checkout, then verify with `git worktree list` that it is gone. If changes are still uncommitted or only local, keep the worktree and report what remains.
- Finish all requested edits and required validation before handing back an action request. Report the outcome, checks performed, and any remaining blocker.
- Before committing, run `git diff --check`. Stage explicit paths or hunks so unrelated work stays separate.
- Editing alone does not require committing, pushing, or merging. In PRs, summarize affected requirements/decisions, validation performed, screenshots for UI changes, and migration/data impact.
- In final responses for code delivery, state the commit or uncommitted status, branch, validation result, merge target, and whether commits were pushed.
