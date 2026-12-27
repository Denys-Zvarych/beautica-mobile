#!/usr/bin/env bash
# Contract test for .github/workflows/ios-build.yml (phase 628 M10): literal macOS runner, triggers (+ pull_request paths),
# flavor matrix, the key steps, and "the simulator smoke job never runs on pull_request". Static text checks on
# non-comment lines only (no YAML parser: PyYAML is not guaranteed on a dev machine), so a commented-out line cannot satisfy
# a pin. IOS_BUILD_WORKFLOW overrides the subject (used to falsify). Run from anywhere.
#
# USAGE: ./scripts/test/ios_build_workflow_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$(dirname "$HERE")")"
WF="${IOS_BUILD_WORKFLOW:-$ROOT/.github/workflows/ios-build.yml}"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $1"; }
[ -f "$WF" ] || { echo "FAIL: $WF missing"; exit 1; }

CODE="$(grep -Ev '^[[:space:]]*#' "$WF")"
code_has() { grep -Fqx -- "$1" <<< "$CODE"; }
# Lines of one job: from "  <job>:" up to the next top-level job (or EOF).
job_block() { printf '%s\n' "$CODE" | awk -v j="  $1:" '
  $0 == j { on = 1; next }
  on && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { exit }
  on { print }'; }

BUILD="$(job_block ios-build)"
SMOKE="$(job_block ios-sim-smoke)"
build_has() { grep -Fqx -- "$1" <<< "$BUILD"; }
smoke_has() { grep -Fqx -- "$1" <<< "$SMOKE"; }
[ -n "$BUILD" ] && ok "ios-build job found" || bad "ios-build job missing"
[ -n "$SMOKE" ] && ok "ios-sim-smoke job found" || bad "ios-sim-smoke job missing"

# Runner (D3): literal macos-15 on BOTH macOS jobs.
build_has '    runs-on: macos-15' && ok "ios-build runs-on is the literal macos-15" || bad "ios-build: runs-on: macos-15 literal missing"
smoke_has '    runs-on: macos-15' && ok "ios-sim-smoke runs-on is the literal macos-15" || bad "ios-sim-smoke: runs-on: macos-15 literal missing"

# Triggers (D2).
code_has '  workflow_dispatch:' && ok "workflow_dispatch trigger" || bad "workflow_dispatch trigger missing"
code_has '  schedule:' && ok "schedule trigger" || bad "schedule trigger missing"
code_has "    - cron: '40 2 * * *'" && ok "nightly cron 02:40 UTC" || bad "nightly cron '40 2 * * *' missing or altered"
code_has '  pull_request:' && ok "pull_request trigger" || bad "pull_request trigger missing"
code_has '    branches: [dev, main]' && ok "pull_request branches [dev, main]" || bad "pull_request branches [dev, main] missing"
grep -Eq '^[[:space:]]*(push|pull_request_target):' <<< "$CODE" && bad "push / pull_request_target trigger present (never allowed)" || ok "no push / pull_request_target trigger"
PATHS="$(printf '%s\n' "$CODE" | sed -n '/^  pull_request:/,/^permissions:/p' | sed -n "s/^[[:space:]]*- '\(.*\)'[[:space:]]*$/\1/p")"
for p in 'ios/**' 'pubspec.yaml' 'pubspec.lock' 'lib/core/push/**' 'lib/core/app_version/**' 'config/env/**' 'scripts/ios/**' \
         '.github/workflows/ios-build.yml'; do
  grep -Fqx -- "$p" <<< "$PATHS" && ok "pull_request.paths has $p" || bad "pull_request.paths is missing $p"
done

# Flavor matrix (phase 630 D8). Both legs stay on PRs until the 628 M4 follow-up changes this deliberately.
build_has '        flavor: [staging, prod]' && ok "flavor matrix is [staging, prod]" || bad "flavor matrix [staging, prod] missing or altered"
build_has '      fail-fast: false' && ok "matrix fail-fast: false" || bad "matrix fail-fast: false missing"

# Key steps of the build job.
for s in '      - name: Test copy_google_service_info.sh (phase 633)' \
         '        run: bash scripts/ios/tests/test_copy_google_service_info.sh' \
         '      - name: Check usage strings (Info.plist vs uk/en InfoPlist.strings)' \
         '        run: bash scripts/ios/check_usage_strings.sh' \
         '      - name: Assert FirebaseMessagingAutoInitEnabled is false in the built app' \
         '          if [ "$actual" != "false" ]; then' \
         '        run: flutter build ios --no-codesign --release --flavor "$FLAVOR" --dart-define-from-file="config/env/${FLAVOR}.json" --dart-define=BEAUTICA_IOS_FIREBASE=true'; do
  build_has "$s" && ok "ios-build has: ${s#* }" || bad "ios-build step missing or altered: $s"
done
build_has "          actual=\"\$(/usr/libexec/PlistBuddy -c 'Print :FirebaseMessagingAutoInitEnabled' \"\$info\" 2>/dev/null || echo missing)\"" \
  && ok "AutoInit assert reads FirebaseMessagingAutoInitEnabled from the built Info.plist" || bad "AutoInit assert no longer reads the built Info.plist key"

# The smoke job never runs on pull_request (D3): its if: excludes it, and it is the only gate on the job.
smoke_has "    if: needs.changes.outputs.run == 'true' && github.event_name != 'pull_request'" \
  && ok "ios-sim-smoke if: excludes pull_request" || bad "ios-sim-smoke if: no longer excludes pull_request"
[ "$(printf '%s\n' "$SMOKE" | grep -c '^    if:')" = 1 ] && ok "ios-sim-smoke has exactly one job-level if:" || bad "ios-sim-smoke job-level if: count is not 1"
smoke_has '    needs: changes' && ok "ios-sim-smoke needs: changes (cost guard)" || bad "ios-sim-smoke lost needs: changes"

# Phase 680 D1: macOS never saves the SDK / pub cache; CocoaPods is restore-only on PRs.
grep -Eq 'uses:[[:space:]]*actions/cache@' <<< "$CODE" && bad "actions/cache@ present (saves on every PR)" || ok "no combined actions/cache@"
# One line per cache/save step: "gated" when its own if: excludes pull_request, else "open".
SAVES="$(printf '%s\n' "$CODE" | awk -v g="github.event_name != 'pull_request'" '
  function flush() { if (save) print (gated ? "gated" : "open"); save = 0; gated = 0 }
  /^      - / || /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { flush() }
  /actions\/cache\/save@/ { save = 1 }
  /^        if:/ && index($0, g) { gated = 1 }
  END { flush() }')"
[ "$(grep -c . <<< "$SAVES")" = 2 ] && ok "two cache/save steps (one per macOS job)" || bad "expected 2 actions/cache/save@ steps"
grep -qx open <<< "$SAVES" && bad "a cache/save step is not gated on github.event_name != 'pull_request'" || ok "every cache/save step excludes pull_request"

# Phase 680 D5: the fork-PR gate on `changes`, same expression as scripts-macos.yml.
FORK_IF="$(grep -E '^    if:' "$ROOT/.github/workflows/scripts-macos.yml" | head -n 1)"
[ -n "$FORK_IF" ] && grep -Fqx -- "$FORK_IF" <<< "$(job_block changes)" \
  && ok "changes job has the fork-PR gate" || bad "changes job: fork-PR if: gate missing or differs from scripts-macos.yml"

SETUP="${IOS_FLUTTER_SETUP_ACTION:-$ROOT/.github/actions/flutter-setup/action.yml}"
grep -Fqx -- "        cache: \${{ runner.os != 'macOS' && inputs.cache == 'true' }}" "$SETUP" \
  && ok "flutter-setup cache is off on macOS" || bad "flutter-setup: cache: must be \${{ runner.os != 'macOS' && inputs.cache == 'true' }}"

# Regression (SIGPIPE): a `grep -q` existence check must not false-fail under pipefail when the match is on
# line 1 of a large variable (the producer would get SIGPIPE; old `printf | grep -q` form). Loop: the race is timing-dependent.
BIG="needle"; _chunk=$(printf 'x%.0s' $(seq 1 1000)); _i=0
while [ "$_i" -lt 200 ]; do BIG="$BIG"$'\n'"$_chunk"; _i=$((_i + 1)); done
_miss=0; _i=0
while [ "$_i" -lt 50 ]; do grep -Fqx -- "needle" <<< "$BIG" || _miss=$((_miss + 1)); _i=$((_i + 1)); done
[ "$_miss" = 0 ] && ok "grep -q here-string survives 200 KB input with line-1 match (50 runs)" || bad "grep -q here-string false-failed $_miss/50 times on large input"

echo "ios_build_workflow_test: $PASS ok, $FAIL failed"
[ "$FAIL" = 0 ] || exit 1
echo "SELF-TEST OK: ios_build_workflow_test.sh"
