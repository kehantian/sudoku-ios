#!/usr/bin/env bash
# Usage: scripts/run-ui-tests.sh "<device name>" "<fallback 1>|<fallback 2>" <slug> [<deadline minutes>] [<shard>]
# Runs the already built UI tests (build-for-testing must have produced build/DerivedData) on one
# simulator, exports the screenshots to shots/<slug>/ and writes logs/ui-<slug>.log and
# build/xcresults/<slug>.xcresult. Always exports and shuts the simulator down; exits with the test status.
#
# Robustness against simulator flakiness (e.g. "Failed to launch" on the first test):
# - the simulator is booted and waited for (`simctl bootstatus -b`) before testing;
# - a failed test is retried once inside the same run (-retry-tests-on-failure -test-iterations 2), and a hung
#   test is stopped by XCTest after its execution time allowance (the rest of the run continues);
# - if xcodebuild fails before any test case ran (a launch flake, or an xcodebuild that rejects the options
#   above), the simulator is rebooted and the run is attempted once more without those options;
# - with a deadline (4th argument, minutes; 0 or empty = none), a one-shot watchdog stops xcodebuild when the
#   deadline is reached, so the export and the shutdown below still run inside the CI step's own timeout.
#
# Shards (5th argument, CI fixes): 1 = the tests in SHARD1 below; 3 = the language screenshots in SHARD3 below (i18n
# S4; only the iPhone 17e has this shard, with the languages in LANGS); 2 = every other UI test (the whole
# SudokuUITests target minus SHARD1 and SHARD3, so a new test or test class always runs somewhere); omitted, empty or
# 0 = all UI tests; any other value fails (exit 2). Each device runs its shards in separate CI jobs; the collect job
# merges their screenshots into one folder per device.
set -uo pipefail
DEVICE="$1"
FALLBACKS="${2:-}"
SLUG="$3"
DEADLINE_MIN="${4:-0}"
SHARD="${5:-0}"
ROOT="$(pwd)"
RESULT="build/xcresults/$SLUG.xcresult"
LOG="logs/ui-$SLUG.log"
SHOTS="shots/$SLUG"
# Test options that make a single flaky launch or hang survivable. Allowances are rounded up to whole minutes.
EXTRA_OPTIONS=(-retry-tests-on-failure -test-iterations 2
  -test-timeouts-enabled YES -default-test-execution-time-allowance 360 -maximum-test-execution-time-allowance 360)

# Shard 1: about half of the UI time on every device (CI run 47307200644: iPad ~17 of ~32 min); shard 2 is the rest.
# test25_MinefieldHome is here to balance the shards (M8e); the other minefield tests run in shard 2. So is
# test32_LargeText (polish P10): it runs on the iPhone 17e only, whose shard 2 is the longest one.
SHARD1=(SudokuUITests/HomeScreenIconTests
  SudokuUITests/ScreenshotTests/test01_Home SudokuUITests/ScreenshotTests/test02_LevelGrid
  SudokuUITests/ScreenshotTests/test03_CustomSheet SudokuUITests/ScreenshotTests/test04_ClassicBoard
  SudokuUITests/ScreenshotTests/test05_Notes SudokuUITests/ScreenshotTests/test06_KillerBoard
  SudokuUITests/ScreenshotTests/test07_Completion SudokuUITests/ScreenshotTests/test08_GenerateClassic
  SudokuUITests/ScreenshotTests/test09_GenerateKiller SudokuUITests/ScreenshotTests/test10_HomeContinue
  SudokuUITests/ScreenshotTests/test11_Settings SudokuUITests/ScreenshotTests/test12_InfinitePicker
  SudokuUITests/ScreenshotTests/test13_ErrorsOff SudokuUITests/ScreenshotTests/test14_InfiniteCompletion
  SudokuUITests/ScreenshotTests/test15_History SudokuUITests/ScreenshotTests/test32_LargeText
  SudokuUITests/MinefieldScreenshotTests/test25_MinefieldHome)
# Shard 3 (i18n plan, "CI shards"): the languages added after English and Traditional Chinese, three launches each.
# Shard 2 of the iPhone 17e has no room for them before its deadline.
SHARD3=(SudokuUITests/LanguageScreenshotTests)
case "$SHARD" in
  1)
    SELECTION=()
    for t in "${SHARD1[@]}"; do SELECTION+=("-only-testing:$t"); done
    ;;
  2)
    # -skip-testing takes precedence over -only-testing (xcodebuild -help).
    SELECTION=(-only-testing:SudokuUITests)
    for t in "${SHARD1[@]}" "${SHARD3[@]}"; do SELECTION+=("-skip-testing:$t"); done
    ;;
  3)
    if [ -z "${LANGS:-}" ]; then
      # Every test of this shard would skip itself, and the run would pass without a screenshot.
      echo "run-ui-tests: shard 3 needs LANGS, e.g. LANGS=\"de,fr\"" >&2
      exit 2
    fi
    SELECTION=()
    for t in "${SHARD3[@]}"; do SELECTION+=("-only-testing:$t"); done
    ;;
  ''|0)
    SHARD=0
    SELECTION=(-only-testing:SudokuUITests)
    ;;
  *)
    # Review fixes: an unknown shard must not silently run the whole suite (that breaks the CI deadline).
    echo "run-ui-tests: invalid shard '$SHARD' (expected 1, 2, 3, or 0 / empty / omitted for all UI tests)" >&2
    exit 2
    ;;
esac

case "$DEADLINE_MIN" in
  ''|*[!0-9]*) DEADLINE_MIN=0 ;;
esac
DEADLINE_SEC=$((DEADLINE_MIN * 60))

mkdir -p logs build/xcresults "$SHOTS/direct"
rm -rf "$RESULT"

UDID=$(./scripts/pick-simulator.sh "$DEVICE" "$FALLBACKS")
if [ -z "$UDID" ]; then
  echo "run-ui-tests: no simulator for $DEVICE" | tee "$LOG"
  exit 1
fi
NAME=$(xcrun simctl list devices 2>/dev/null | grep "$UDID" | head -1 | sed -E 's/^ *//' || true)
echo "run-ui-tests: $SLUG -> $NAME (shard ${SHARD}; 0 = all)" | tee "$LOG"

boot_simulator() {
  xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true
}

WATCHDOG_FIRED=0
# run_tests <use extra options: 1|0>: one xcodebuild invocation, bounded by the remaining deadline.
# Sets XC_STATUS and ATTEMPT_START (first log line of this attempt).
run_tests() {
  local use_extra="$1"
  local args=(test-without-building -project Sudoku.xcodeproj -scheme Sudoku
    -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath build/DerivedData
    "${SELECTION[@]}" -parallel-testing-enabled NO
    -resultBundlePath "$RESULT")
  if [ "$use_extra" = "1" ]; then
    args+=("${EXTRA_OPTIONS[@]}")
  fi
  args+=(CODE_SIGNING_ALLOWED=NO)
  rm -rf "$RESULT"
  ATTEMPT_START=$(($(wc -l <"$LOG") + 1))
  local flag="logs/.ui-$SLUG.watchdog"
  rm -f "$flag"

  xcodebuild "${args[@]}" >>"$LOG" 2>&1 &
  local xc_pid=$!
  local dog_pid=""
  if [ "$DEADLINE_SEC" -gt 0 ]; then
    local remaining=$((DEADLINE_SEC - SECONDS))
    if [ "$remaining" -lt 60 ]; then
      remaining=60
    fi
    # One-shot timer (no polling): sleeps once, then stops xcodebuild (TERM, then KILL after 20 s).
    (
      sleep "$remaining"
      touch "$flag"
      echo "run-ui-tests: deadline of $DEADLINE_MIN min reached; stopping xcodebuild" >>"$LOG"
      kill -TERM "$xc_pid" 2>/dev/null
      sleep 20
      kill -KILL "$xc_pid" 2>/dev/null
    ) </dev/null >/dev/null 2>&1 &
    dog_pid=$!
  fi
  wait "$xc_pid"
  XC_STATUS=$?
  if [ -n "$dog_pid" ]; then
    # Stop the timer subshell first (so it cannot go on to its kill commands), then its pending sleep.
    local kids
    kids=$(pgrep -P "$dog_pid" 2>/dev/null || true)
    kill "$dog_pid" >/dev/null 2>&1 || true
    wait "$dog_pid" 2>/dev/null || true
    if [ -n "$kids" ]; then
      kill $kids >/dev/null 2>&1 || true
    fi
  fi
  if [ -f "$flag" ]; then
    WATCHDOG_FIRED=1
    rm -f "$flag"
  fi
}

# The current attempt's part of the log, as a file (grep -q on a pipe could report SIGPIPE under pipefail).
ATTEMPT_FILE="logs/.ui-$SLUG.attempt"
snapshot_attempt() {
  tail -n +"$ATTEMPT_START" "$LOG" >"$ATTEMPT_FILE" 2>/dev/null || : >"$ATTEMPT_FILE"
}

export TEST_RUNNER_SCREENSHOT_DIR="$ROOT/$SHOTS/direct"
# Extra language launches of this device (APP-7): the CI matrix `langs` ("en", "zh-Hant", in shard 3 "de,fr", or
# empty) as LANGS, separated by commas or spaces; the runner sees it as UITEST_LANGS (XCTest strips the TEST_RUNNER_
# prefix). A test whose language is not listed (test30, test31, LanguageScreenshotTests) skips itself.
export TEST_RUNNER_UITEST_LANGS="${LANGS:-}"
echo "run-ui-tests: extra languages: ${LANGS:-none}" | tee -a "$LOG"
# The launch at an accessibility text size (polish P10): the CI matrix `large_text` ("true" / "false") as LARGE_TEXT;
# the runner sees it as UITEST_LARGE_TEXT. Empty or "false": test32_LargeText skips itself.
export TEST_RUNNER_UITEST_LARGE_TEXT="${LARGE_TEXT:-}"
echo "run-ui-tests: large text: ${LARGE_TEXT:-false}" | tee -a "$LOG"
boot_simulator
run_tests 1
snapshot_attempt

if [ "$XC_STATUS" -ne 0 ] && [ "$WATCHDOG_FIRED" -eq 0 ] && ! grep -q "Test Case '" "$ATTEMPT_FILE"; then
  # Always without the retry/timeout options: the failure may be xcodebuild rejecting them, whatever its wording.
  echo "run-ui-tests: xcodebuild failed before any test ran (status $XC_STATUS); rebooting the simulator and retrying once without the retry/timeout options" | tee -a "$LOG"
  xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
  boot_simulator
  run_tests 0
  snapshot_attempt
fi

grep -E "Test Case .*(passed|failed)|error:|\*\* TEST|run-ui-tests: deadline" "$LOG" || true

STATUS=1
if [ "$XC_STATUS" -eq 0 ] && grep -q "\*\* TEST EXECUTE SUCCEEDED \*\*" "$ATTEMPT_FILE"; then
  STATUS=0
fi
rm -f "$ATTEMPT_FILE"

./scripts/export-screenshots.sh "$RESULT" "$SHOTS" >>"$LOG" 2>&1 || true
if [ "$SHARD" != "0" ] && [ -f "$SHOTS/raw/manifest.json" ]; then
  # The shards of a device are merged into one folder by the collect job: keep every raw manifest.
  mv "$SHOTS/raw/manifest.json" "$SHOTS/raw/manifest-shard$SHARD.json"
fi
COUNT=$(find "$SHOTS" -maxdepth 1 -name "*.png" | wc -l | tr -d ' ')
echo "run-ui-tests: $SLUG exported $COUNT named screenshot(s)"
# Informational here (fix-review M5): the collect job enforces the manifest for every device. A shard holds only
# part of its device's set, so the names of the other shards are listed as missing here.
python3 scripts/check-screenshots.py scripts/expected-screenshots.txt shots "$SLUG" || true

xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true

if [ "$STATUS" -ne 0 ]; then
  if [ "$WATCHDOG_FIRED" -eq 1 ]; then
    echo "run-ui-tests: $SLUG FAILED (stopped at the $DEADLINE_MIN-minute deadline)"
  else
    echo "run-ui-tests: $SLUG FAILED (xcodebuild status $XC_STATUS)"
  fi
  grep -n -E "error:|failed|XCTAssert" "$LOG" | head -80 || true
else
  echo "run-ui-tests: $SLUG passed"
fi
exit "$STATUS"
