# Simulator validation and recovery

Use a local macOS host with full Xcode and an installed iOS simulator runtime. Simulator selection is automatic; a particular model name is not required. For everyday validation commands and scope rules, see [docs/agents/validation.md](agents/validation.md).

## Environment variables

| Variable | Behavior |
| --- | --- |
| `DEVELOPER_DIR` | Explicit Xcode `Contents/Developer` directory. Invalid values fail rather than switching installations. |
| `ONESET_SIMULATOR_FAMILY` | `iphone` (default) or `ipad`. |
| `ONESET_SIMULATOR_UDID` | Exact simulator UUID. Must match the selected family and deployment target. |
| `ONESET_SIMULATOR_LOCK_TIMEOUT` | Wait timeout in seconds for a busy simulator (default 900). |
| `ONESET_SIMULATOR_BOOT_TIMEOUT` | Readiness timeout in seconds per device (default 180). |
| `ONESET_ARTIFACTS_DIR` | Build, log, test-result, and screenshot root (default `.codex`). Use an absolute writable directory if agent permissions protect `.codex`. |
| `ONESET_CONTENT_SIZE` | Optional `simctl ui content_size` value for `validate-ui.sh`, such as `accessibility-extra-extra-extra-large`. |

## Selection and locking

Selection uses available iOS runtimes meeting the deployment target (newest first), preferring booted and reusable `OneSet Validation` devices. Every simulator entry point holds a per-device kernel lock in `~/Library/Caches/OneSet/simulator-locks/` through build, test, screenshot capture, and Dynamic Type restoration. Locks release automatically when the owning file descriptor closes; do not delete lock files manually.

To run simultaneously, pass distinct `ONESET_SIMULATOR_UDID` values with separate worktrees or artifact roots.

## First-time host setup

1. Install full Xcode in `/Applications`, open it once, accept the license, and run `xcodebuild -runFirstLaunch` if requested.
2. Install an iOS simulator runtime via Xcode > Settings > Components, or run `./scripts/setup-simulator.sh --download-runtime`.
3. Run `./scripts/setup-simulator.sh`, then `./scripts/validate.sh`.

If Command Line Tools are selected instead of full Xcode, the scripts locate `/Applications/Xcode*.app` automatically without changing global `xcode-select`.

## Agent permissions and Swift macro failures

"Simulator not found" or "Operation not permitted" on a Swift macro plugin usually indicates a host sandbox restriction.

1. Run `./scripts/setup-simulator.sh` and inspect the error. If it reports a permission denial, retry with permitted host execution when available.
2. Run `./scripts/validate.sh` in macOS Terminal to confirm whether the restriction belongs to the agent session or the host.
3. If only artifact writes are denied, pass `ONESET_ARTIFACTS_DIR=/tmp/oneset-validation`.

Scripts do not disable Swift macro sandboxing or substitute parsing/typechecking for a build and test run.

## A simulator still will not boot

1. Check `xcrun simctl list runtimes` with the same `DEVELOPER_DIR`.
2. Clear any obsolete `ONESET_SIMULATOR_UDID` override and rerun `./scripts/setup-simulator.sh`.
3. Check disk space with `df -h /`.
4. If automatic recovery fails, open Device Hub/Simulator from Xcode or restart Xcode/the Mac.

## Regression tests

Simulator discovery/recovery regression tests run without Xcode:

```sh
python3 -m unittest discover -s scripts/tests -v
```
