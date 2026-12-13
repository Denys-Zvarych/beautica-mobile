#!/usr/bin/env bash
# Nightly iOS Simulator smoke runner with a VM-service-discovery watchdog (phase 645).
#
# Why: flutter_tools discovers the app's VM service on iOS Simulator by reading the
# "Dart VM service is listening" os_log line from `simctl log stream`. It intermittently misses the
# line and then waits forever (simulators.dart has no timeout; flutter/flutter#181771) while the app
# is healthy. Hang signature: "Waiting for VM Service port" logged, "VM Service URL on device" never.
# Policy (docs/mobile-phases/phase-645-ios-simulator-smoke-nightly.md § Rulings 2026-12-13):
#   - hang for >= WATCHDOG_SECONDS -> kill the process group, `simctl terminate`, retry ONCE
#     (attempt 2 reuses the build); a second hang fails the step;
#   - any real exit (test failure, build failure) is returned at once, never retried.
# Each attempt's verbose log is kept as $DIAG_DIR/flutter-verbose.<attempt>.log (uploaded as artifact).
#
# Env: SIM_UDID (required), DIAG_DIR (default $RUNNER_TEMP/ios-diag), WATCHDOG_SECONDS (180),
#      POLL_SECONDS (5), FLUTTER_BIN (flutter), SIMCTL_BIN (xcrun simctl), APP_BUNDLE_ID
#      (com.beautica.app.staging), GITHUB_OUTPUT (optional; gets watchdog_fired=true on a hang), WATCHDOG_DISABLED=1 (harness falsification only).
# Portable to macOS bash 3.2 and Linux bash; the process group comes from perl setpgrp (no setsid on macOS).
set -euo pipefail

: "${SIM_UDID:?SIM_UDID is required}"
DIAG_DIR="${DIAG_DIR:-${RUNNER_TEMP:-/tmp}/ios-diag}"
WATCHDOG_SECONDS="${WATCHDOG_SECONDS:-180}"
POLL_SECONDS="${POLL_SECONDS:-5}"
FLUTTER_BIN="${FLUTTER_BIN:-flutter}"
SIMCTL_BIN="${SIMCTL_BIN:-xcrun simctl}"
APP_BUNDLE_ID="${APP_BUNDLE_ID:-com.beautica.app.staging}"
WATCHDOG_DISABLED="${WATCHDOG_DISABLED:-0}"
MAX_ATTEMPTS=2
WAIT_MARKER='Waiting for VM Service port'
URL_MARKER='VM Service URL on device'

mkdir -p "$DIAG_DIR"

pid=""
tail_pid=""
cleanup() {
  [ -n "$tail_pid" ] && kill "$tail_pid" 2>/dev/null || true
  [ -n "$pid" ] && kill -KILL -- "-$pid" 2>/dev/null || true
}
trap cleanup EXIT

kill_group() {
  kill -TERM -- "-$pid" 2>/dev/null || true
  sleep 2
  kill -KILL -- "-$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

attempt=1
while [ "$attempt" -le "$MAX_ATTEMPTS" ]; do
  log="$DIAG_DIR/flutter-verbose.$attempt.log"
  : > "$log"
  echo "iOS smoke: attempt $attempt/$MAX_ATTEMPTS (log: $log)"
  # shellcheck disable=SC2086 # FLUTTER_BIN is a single path
  perl -e 'setpgrp(0, 0); exec @ARGV or die "exec failed: $!"' \
    "$FLUTTER_BIN" test integration_test/ios/ios_smoke_test.dart -d "$SIM_UDID" \
    --flavor staging --dart-define-from-file=config/env/staging.json --verbose \
    >"$log" 2>&1 &
  pid=$!
  tail -n +1 -f "$log" &
  tail_pid=$!

  wait_started=""
  hang=0
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$POLL_SECONDS"
    [ "$WATCHDOG_DISABLED" = "1" ] && continue
    if grep -qF "$WAIT_MARKER" "$log" && ! grep -qF "$URL_MARKER" "$log"; then
      [ -n "$wait_started" ] || wait_started=$SECONDS
      if [ $((SECONDS - wait_started)) -ge "$WATCHDOG_SECONDS" ]; then
        hang=1
        break
      fi
    else
      wait_started=""
    fi
  done

  if [ "$hang" -eq 0 ]; then
    rc=0
    wait "$pid" || rc=$?
    kill "$tail_pid" 2>/dev/null || true
    tail_pid=""
    pid=""
    echo "iOS smoke: flutter exited with $rc (attempt $attempt), no retry"
    exit "$rc"
  fi

  kill_group
  [ -z "${GITHUB_OUTPUT:-}" ] || echo "watchdog_fired=true" >> "$GITHUB_OUTPUT"
  kill "$tail_pid" 2>/dev/null || true
  tail_pid=""
  pid=""
  # shellcheck disable=SC2086 # SIMCTL_BIN may be "xcrun simctl"
  $SIMCTL_BIN terminate "$SIM_UDID" "$APP_BUNDLE_ID" || true

  if [ "$attempt" -lt "$MAX_ATTEMPTS" ]; then
    echo "::warning::VM-service discovery hang (flutter/flutter#181771), retrying (attempt 2)"
  else
    echo "::error::VM-service discovery hang twice"
    exit 1
  fi
  attempt=$((attempt + 1))
done
