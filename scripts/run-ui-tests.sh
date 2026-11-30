#!/usr/bin/env bash
# Usage: scripts/run-ui-tests.sh "<device name>" "<fallback 1>|<fallback 2>" <slug>
# Runs the already built UI tests (build-for-testing must have produced build/DerivedData) on one
# simulator, exports the screenshots to shots/<slug>/ and writes logs/ui-<slug>.log and
# build/xcresults/<slug>.xcresult. Always exports and shuts the simulator down; exits with the test status.
set -uo pipefail
DEVICE="$1"
FALLBACKS="${2:-}"
SLUG="$3"
ROOT="$(pwd)"
RESULT="build/xcresults/$SLUG.xcresult"
LOG="logs/ui-$SLUG.log"
SHOTS="shots/$SLUG"

mkdir -p logs build/xcresults "$SHOTS/direct"
rm -rf "$RESULT"

UDID=$(./scripts/pick-simulator.sh "$DEVICE" "$FALLBACKS")
if [ -z "$UDID" ]; then
  echo "run-ui-tests: no simulator for $DEVICE" | tee "$LOG"
  exit 1
fi
NAME=$(xcrun simctl list devices 2>/dev/null | grep "$UDID" | head -1 | sed -E 's/^ *//' || true)
echo "run-ui-tests: $SLUG -> $NAME" | tee "$LOG"

xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true

export TEST_RUNNER_SCREENSHOT_DIR="$ROOT/$SHOTS/direct"
xcodebuild test-without-building -project Sudoku.xcodeproj -scheme Sudoku \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath build/DerivedData \
  -only-testing:SudokuUITests -parallel-testing-enabled NO \
  -resultBundlePath "$RESULT" CODE_SIGNING_ALLOWED=NO >>"$LOG" 2>&1
XC_STATUS=$?

grep -E "Test Case .*(passed|failed)|error:|\*\* TEST" "$LOG" || true

STATUS=1
if [ "$XC_STATUS" -eq 0 ] && grep -q "\*\* TEST EXECUTE SUCCEEDED \*\*" "$LOG"; then
  STATUS=0
fi

./scripts/export-screenshots.sh "$RESULT" "$SHOTS" >>"$LOG" 2>&1 || true
COUNT=$(find "$SHOTS" -maxdepth 1 -name "*.png" | wc -l | tr -d ' ')
echo "run-ui-tests: $SLUG exported $COUNT named screenshot(s)"

xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true

if [ "$STATUS" -ne 0 ]; then
  echo "run-ui-tests: $SLUG FAILED (xcodebuild status $XC_STATUS)"
  grep -n -E "error:|failed|XCTAssert" "$LOG" | head -80 || true
else
  echo "run-ui-tests: $SLUG passed"
fi
exit "$STATUS"
