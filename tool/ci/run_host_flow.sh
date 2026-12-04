#!/usr/bin/env bash
# Host tier runner (phase 603 WP6, S6/S7/S9): the LOCAL REPRO of one flow, and the CI shard runner.
#
#   bash tool/ci/run_host_flow.sh <flow_file_test.dart>           # one flow, fake clock, plain `flutter test`
#   bash tool/ci/run_host_flow.sh --entry <test_host/host_shard_K_test.dart> --out <dir> [--shard K]
#
# One flow: generates test_host/host_flow_test.dart (gen_integration_entry.dart --binding fake
# --only), runs it under `timeout` and prints the verdict. Exit 0 = pass, 1 = fail / hang / not run.
# --entry (CI): runs an already generated shard entry; writes <out>/{events.json,shard.log,verdict.json}.
#
# `flutter test integration_test/...` force-inits the LIVE binding (spike 600), so the host tier runs
# a generated entry under test_host/ with plain `flutter test` (no `-d`) and
# `--dart-define=E2E_BINDING=fake`. A hang ends the process (fake-mode watchdog, 603 S9), which this
# script turns into `fail (hang)` / `fail (not run)` verdicts, never a skip.
#
# env: FLUTTER (default `flutter`), HOST_SHARD_TIMEOUT (seconds; one flow default 300, a shard
#      default 900 = 15 min), DART (default `dart`).
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
flutter_bin="${FLUTTER:-flutter}"; dart_bin="${DART:-dart}"
entry=""; outdir=""; shard=0; flow=""
while [ $# -gt 0 ]; do
  case "$1" in
    --entry) entry="${2:?--entry needs a file}"; shift 2 ;;
    --out) outdir="${2:?--out needs a dir}"; shift 2 ;;
    --shard) shard="${2:?}"; shift 2 ;;
    -*) echo "run_host_flow: unknown argument $1" >&2; exit 2 ;;
    *) [ -z "$flow" ] || { echo "run_host_flow: one flow at a time" >&2; exit 2; }; flow="$1"; shift ;;
  esac
done
cd "$root" || exit 2
if [ -n "$entry" ]; then
  [ -z "$flow" ] || { echo "run_host_flow: --entry and a flow are exclusive" >&2; exit 2; }
  [ -n "$outdir" ] || { echo "run_host_flow: --entry needs --out" >&2; exit 2; }
  bound="${HOST_SHARD_TIMEOUT:-900}"; tier_label="shard $shard"
else
  [ -n "$flow" ] || { echo "usage: run_host_flow.sh <flow_file_test.dart> | --entry <entry> --out <dir>" >&2; exit 2; }
  flow="${flow##*/}"
  [[ "$flow" =~ ^[A-Za-z0-9_]+_test\.dart$ ]] || { echo "run_host_flow: '$flow' is not a flow file name" >&2; exit 2; }
  [ -f "integration_test/$flow" ] || { echo "run_host_flow: integration_test/$flow does not exist" >&2; exit 2; }
  entry="test_host/host_flow_test.dart"; outdir="${outdir:-$(mktemp -d)}"
  bound="${HOST_SHARD_TIMEOUT:-300}"; tier_label="flow $flow"
  pk="$(mktemp)"; echo '{"configVersion":2,"packages":[]}' >"$pk"
  "$dart_bin" --packages="$pk" tool/ci/affected_tests/bin/gen_integration_entry.dart \
    --only "$flow" --binding fake --repo "$root" --out "$root/$entry" >/dev/null || { echo "run_host_flow: generator refused" >&2; rm -f "$pk"; exit 2; }
  rm -f "$pk"
fi
mkdir -p "$outdir"
events="$outdir/events.json"; log="$outdir/shard.log"; verdict="$outdir/verdict.json"
rm -f "$events" "$verdict"
started=$SECONDS
timeout --signal=TERM --kill-after=30 "$bound" "$flutter_bin" test "$entry" --dart-define=E2E_BINDING=fake \
  --reporter=expanded --file-reporter="json:$events" >"$log" 2>&1
rc=$?
elapsed=$((SECONDS - started))
if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
  echo "HOST $tier_label: TIMED OUT after ${elapsed}s (bound ${bound}s, rc=$rc)"
fi
bash "$here/host_verdict.sh" "$events" "$verdict" --entry "$entry" --tier host --shard "$shard" || { echo "run_host_flow: verdict failed" >&2; exit 2; }
jq -r '.files[] | "  \(.verdict)\t\(.cases)\t\(.file)\t\(.detail)"' "$verdict"
fails="$(jq '[.files[] | select(.verdict != "pass")] | length' "$verdict")"
total="$(jq '.files | length' "$verdict")"
echo "HOST $tier_label: $((total - fails))/$total files passed in ${elapsed}s (rc=$rc); verdict $verdict"
[ "$fails" -eq 0 ] && [ "$total" -gt 0 ]
