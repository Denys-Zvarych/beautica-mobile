#!/usr/bin/env bash
# Parity ledger of ONE run (phase 603 WP6, S2): joins the host-tier per-file verdicts with the
# emulator's, per flow file, and judges the run. Reads files only (no network), so it runs the
# same in the `parity-check` job and on a fixture.
#
#   parity_ledger.sh --host <dir> --emu <dir> [--repo <root>] [--out <ledger.json>]
#                    [--emu-shards 11] [--host-shards 2] [--exclude <list>]
#
#   --host   holds `host-verdict-<K>.json` files (find, any depth): tool/ci/host_verdict.sh output.
#   --emu    holds `it-diag-shard-<K>/attempt-<N>/events.json` (the `integration-shard` artifacts);
#            the LATEST attempt with a non-empty events.json is the shard's verdict (a retry reruns
#            the whole shard). A missing / truncated stream marks the shard `emulator-infra`.
#
# Universe = the flows all_tests.dart imports. Per file, one row:
#   match | excluded | emulator-infra | mismatch:<reason>
#   mismatch reasons: verdict (host != emulator), cases (executed testWidgets differ), both-fail
#   (a real regression on the branch), host-missing (a non-excluded file the host never reported),
#   emulator-missing, excluded-ran (an excluded file the host ran anyway).
# Run status: `mismatch` (any mismatch row), `void` (>= 2 emulator-infra shards: not countable),
# else `clean`. A report only (2026-12-05): a mismatch prints a `::warning::` + the summary and
# still exits 0; only a usage error exits non-zero. The ledger JSON keeps status `mismatch`.
# Output JSON: {status, host_shards, emu_shards, infra_shards:[K], host_seconds:[..], rows:[...]};
# the mismatches also go to $GITHUB_STEP_SUMMARY when set.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
host=""; emu=""; repo="."; out=""; emu_shards=8; host_shards=4; exclude=""
while [ $# -gt 0 ]; do
  case "$1" in
    --host) host="${2:?}"; shift 2 ;;
    --emu) emu="${2:?}"; shift 2 ;;
    --repo) repo="${2:?}"; shift 2 ;;
    --out) out="${2:?}"; shift 2 ;;
    --emu-shards) emu_shards="${2:?}"; shift 2 ;;
    --host-shards) host_shards="${2:?}"; shift 2 ;;
    --exclude) exclude="${2:?}"; shift 2 ;;
    *) echo "parity_ledger: unknown argument $1" >&2; exit 2 ;;
  esac
done
[ -d "$host" ] && [ -d "$emu" ] || { echo "parity_ledger: --host and --emu must be directories" >&2; exit 2; }
[[ "$emu_shards" =~ ^[0-9]+$ ]] && [[ "$host_shards" =~ ^[0-9]+$ ]] || { echo "parity_ledger: bad shard count" >&2; exit 2; }
[ -n "$exclude" ] || exclude="$repo/tool/ci/host_exclude_flows.txt"
[ -n "$out" ] || out="$(mktemp)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT

universe="$(sed -n "s/^import ['\"]\([A-Za-z0-9_]*_test\.dart\)['\"].*/\1/p" "$repo/integration_test/all_tests.dart" | sort -u)"
[ -n "$universe" ] || { echo "parity_ledger: no flows in $repo/integration_test/all_tests.dart" >&2; exit 2; }
excluded="$(sed 's/#.*//; s#^[[:space:]]*\(integration_test/\)\{0,1\}##; s/[[:space:]]*$//' "$exclude" 2>/dev/null | grep -v '^$' | sort -u || true)"

# Emulator: one verdict per shard from its latest attempt.
infra=()
for k in $(seq 1 "$emu_shards"); do
  ev=""
  for d in $(find "$emu" -type d -path "*it-diag-shard-$k/attempt-*" 2>/dev/null | sort -V -r); do
    if [ -s "$d/events.json" ]; then ev="$d/events.json"; break; fi
  done
  if [ -z "$ev" ]; then infra+=("$k"); echo '{"files":[],"truncated":true}' >"$work/emu-$k.json"; continue; fi
  bash "$here/host_verdict.sh" "$ev" "$work/emu-$k.json" --tier emulator --shard "$k" || { infra+=("$k"); echo '{"files":[],"truncated":true}' >"$work/emu-$k.json"; continue; }
  if [ "$(jq -r '.truncated' "$work/emu-$k.json")" = true ]; then infra+=("$k"); fi
done
jq -s '[.[] | .shard as $s | .files[] | . + {shard: $s}]' "$work"/emu-*.json 2>/dev/null >"$work/emu_all.json" || echo '[]' >"$work/emu_all.json"
# shard numbers of the empty placeholder entries do not exist; rows only come from real verdicts.

hostfiles="$(find "$host" -name 'host-verdict-*.json' 2>/dev/null | sort)"
if [ -n "$hostfiles" ]; then
  # shellcheck disable=SC2086
  jq -s '[.[].files[]]' $hostfiles >"$work/host_all.json"
  # shellcheck disable=SC2086
  jq -s '[.[].duration_ms | . / 1000 | floor]' $hostfiles >"$work/host_sec.json"
  nhost="$(printf '%s\n' "$hostfiles" | wc -l)"
else
  echo '[]' >"$work/host_all.json"; echo '[]' >"$work/host_sec.json"; nhost=0
fi
infra_json="$(printf '%s\n' "${infra[@]:-}" | jq -R -s -c 'split("\n") | map(select(. != "") | tonumber)')"

jq -n -c \
  --argjson universe "$(printf '%s\n' "$universe" | jq -R -s -c 'split("\n") | map(select(. != ""))')" \
  --argjson excluded "$(printf '%s\n' "$excluded" | jq -R -s -c 'split("\n") | map(select(. != ""))')" \
  --slurpfile host "$work/host_all.json" --slurpfile emu "$work/emu_all.json" --slurpfile hsec "$work/host_sec.json" \
  --argjson infra "$infra_json" --argjson nhost "$nhost" --argjson hexp "$host_shards" --argjson eexp "$emu_shards" '
  ($host[0] | map({key: .file, value: .}) | from_entries) as $h
  | ($emu[0] | map({key: .file, value: .}) | from_entries) as $e
  | ($universe | map(. as $f
      | ($h[$f]) as $hv | ($e[$f]) as $ev
      | (if $ev == null then null else $infra | any(. == $ev.shard) end) as $einfra
      | { file: $f,
          host: ($hv.verdict // "missing"), host_cases: ($hv.cases // 0), host_detail: ($hv.detail // ""),
          emu: ($ev.verdict // "missing"), emu_cases: ($ev.cases // 0)
        } + (
          if ($excluded | any(. == $f)) then
            (if $hv != null then {status: "mismatch:excluded-ran"} else {status: "excluded"} end)
          elif $hv == null then {status: "mismatch:host-missing"}
          elif $ev == null then (if ($infra | length) > 0 then {status: "emulator-infra"} else {status: "mismatch:emulator-missing"} end)
          elif $ev.verdict == "fail" and $einfra then {status: "emulator-infra"}
          elif $hv.verdict == "fail" and $ev.verdict == "fail" then {status: "mismatch:both-fail"}
          elif $hv.verdict != $ev.verdict then {status: "mismatch:verdict"}
          elif $hv.cases != $ev.cases then {status: "mismatch:cases"}
          else {status: "match"} end))) as $rows
  | { status: (if ($rows | any(.status | startswith("mismatch"))) then "mismatch"
               elif ($infra | length) >= 2 then "void" else "clean" end),
      host_shards: $nhost, host_shards_expected: $hexp, emu_shards: $eexp, infra_shards: $infra,
      host_seconds: $hsec[0], rows: $rows }' >"$out"

status="$(jq -r '.status' "$out")"
echo "parity ledger: $status ($(jq '[.rows[] | select(.status == "match")] | length' "$out") match, $(jq '[.rows[] | select(.status == "excluded")] | length' "$out") excluded, $(jq '[.rows[] | select(.status | startswith("mismatch"))] | length' "$out") mismatch, infra shards: $infra_json)"
bad="$(jq -r '.rows[] | select(.status | startswith("mismatch")) | "| `\(.file)` | \(.status) | \(.host) \(.host_cases) \(.host_detail) | \(.emu) \(.emu_cases) |"' "$out")"
if [ -n "$bad" ]; then
  tbl="$(printf '### Parity mismatches\n\n| file | reason | host | emulator |\n|---|---|---|---|\n%s\n' "$bad")"
  printf '%s\n' "$tbl"
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '%s\n' "$tbl" >>"$GITHUB_STEP_SUMMARY"
fi
[ "$status" != mismatch ] || echo "::warning::parity ledger: host vs emulator mismatch (report only, never blocks); see the job summary"
exit 0
