#!/bin/bash
set -euo pipefail

source "$(dirname "$0")/validation-common.sh"

lint() {
  if ! command -v swiftlint >/dev/null 2>&1; then
    echo "SwiftLint is required for full validation. Install SwiftLint 0.65.1; see README.md." >&2
    exit 1
  fi
  swiftlint lint --no-cache
}

dashboard() {
  npm --prefix admin run check
  npm --prefix admin run build
  npm --prefix admin test
}

worker() {
  npm --prefix worker run typecheck
  npm --prefix worker test
}

if [[ $# -eq 1 ]]; then
  case "$1" in
    --lint) lint; exit ;;
    --dashboard) dashboard; exit ;;
    --worker) worker; exit ;;
  esac
fi

VALIDATION_MODE=full
TEST_FILTERS=()
if [[ "${1:-}" == --focused ]]; then
  VALIDATION_MODE=focused
  shift
  if [[ "$#" -eq 0 ]]; then
    echo "Focused validation requires at least one OneSetTests/Suite[/test] or OneSetUITests/Class[/testMethod] selector." >&2
    exit 1
  fi
  for selector in "$@"; do
    if [[ ! "$selector" =~ ^OneSet(UITests|Tests)/[A-Za-z_][A-Za-z0-9_]*(/[A-Za-z_][A-Za-z0-9_]*)?$ ]]; then
      echo "Invalid test selector: $selector. Use OneSetTests/Suite[/test] or OneSetUITests/Class[/testMethod]." >&2
      exit 1
    fi
    TEST_FILTERS+=("-only-testing:$selector")
  done
elif [[ "$#" -eq 1 && "$1" == --ios-unit ]]; then
  VALIDATION_MODE=ios-unit
  TEST_FILTERS=("-only-testing:OneSetTests")
elif [[ "$#" -eq 1 && "$1" == --ios ]]; then
  VALIDATION_MODE=ios
elif [[ "$#" -ne 0 ]]; then
  echo "Usage: ./scripts/validate.sh [--lint | --dashboard | --worker | --ios-unit | --ios | --focused OneSetTests/Suite[/test] or OneSetUITests/Class[/testMethod] ...]" >&2
  exit 1
fi
export VALIDATION_MODE

oneset_toolchain
oneset_artifacts
if [[ "$VALIDATION_MODE" == full ]]; then
  lint
  dashboard
  worker
fi

if [[ "$VALIDATION_MODE" == full || "$VALIDATION_MODE" == ios ]]; then
  python3 -m unittest discover -s scripts/tests -v
fi

oneset_run() {
  DESTINATION="platform=iOS Simulator,id=$SIMULATOR_UDID"
  RUN_DIR="$ONESET_ARTIFACTS_DIR/validation/$(date +%Y%m%d-%H%M%S)-$$"
  BUILD_DIR="$ONESET_ARTIFACTS_DIR/build/validation"
  if [[ "$VALIDATION_MODE" == focused || "$VALIDATION_MODE" == ios-unit ]]; then
    BUILD_DIR="$ONESET_ARTIFACTS_DIR/build/focused"
  fi

  local xcode_args=(
    -project OneSet.xcodeproj
    -scheme OneSet
    -destination "$DESTINATION"
    -derivedDataPath "$BUILD_DIR"
    -clonedSourcePackagesDirPath "$ONESET_ARTIFACTS_DIR/spm"
  )
  if [[ "$VALIDATION_MODE" == ios ]]; then
    xcode_args+=(CODE_SIGNING_ALLOWED=NO)
  fi

  local parallel_args=(-parallel-testing-enabled NO)
  if [[ "$VALIDATION_MODE" == full || "$VALIDATION_MODE" == ios ]]; then
    parallel_args=(-parallel-testing-enabled YES -parallel-testing-worker-count "${ONESET_TEST_WORKERS:-2}")
  fi

  echo "==> Building and running tests"
  local test_status=0
  oneset_xcodebuild "$RUN_DIR/test.log" "${xcode_args[@]}" \
    "${parallel_args[@]}" \
    -resultBundlePath "$RUN_DIR/tests.xcresult" \
    "$@" test || test_status=$?

  if [[ "$test_status" -ne 0 ]]; then
    echo "==> Tests failed or were interrupted; results: $RUN_DIR/tests.xcresult" >&2
    echo "Repair and rerun failed selectors with ./scripts/validate.sh --focused <selector> before repeating the full suite." >&2
    return "$test_status"
  fi

  echo "==> $VALIDATION_MODE validation passed; logs and test results: $RUN_DIR"
}
if [[ "${#TEST_FILTERS[@]}" -gt 0 ]]; then
  oneset_with_simulator oneset_run "${TEST_FILTERS[@]}"
else
  oneset_with_simulator oneset_run
fi
