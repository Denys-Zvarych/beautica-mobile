#!/usr/bin/env bash
# Parity gate of the host tier (phase 603 WP6/WP13, S1/S2): decides whether N clean side-by-side
# runs exist on the CURRENT parity surface, and writes the evidence report.
#
#   parity_report.sh --check <run-id>... [--min-runs 5] [--min-dates 2] [--report <file>] [--repo <root>]
#
# Per run it reads run.json {sha, date} and the `parity-ledger` artifact (ledger.json, written by
# tool/ci/parity_ledger.sh). `gh` supplies both; PARITY_RUNS_DIR=<dir> (holding <id>/run.json and
# <id>/ledger.json) replaces gh for the fixture tests (scripts/test/parity_report_test.sh).
#
# Rules (docs/mobile-phases/phase-603 § Parity surface / criterion):
#   * the SURFACE is integration_test/**, lib/**, pubspec.lock, tool/ci/**, scripts/ci/**,
#     .github/workflows/pr-validate.yml, .github/actions/**. A run whose head sha differs from HEAD in
#     any surface path is stale: not counted (a surface commit after a run resets the count to 0).
#     Commits touching only docs, docs/ci/evidence/** or scripts/test/** do not reset it. A sha git
#     does not know is stale (fail closed).
#   * a run counts when its ledger is `clean` (>= 2 infra shards make it `void`, never counted).
#   * a `mismatch` run on the current surface is an unexplained mismatch: the check fails.
#   * the check passes iff counted >= --min-runs AND the counted runs span >= --min-dates UTC dates
#     AND there is no unexplained mismatch. Exit 0 pass, 1 fail, 2 usage.
set -uo pipefail
# shellcheck source=scripts/_portable.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../scripts/_portable.sh"
pt_require_bash4   # declare -A / mapfile
min_runs=5; min_dates=2; report=""; repo="."; ids=()
while [ $# -gt 0 ]; do
  case "$1" in
    --check) shift ;;
    --min-runs) min_runs="${2:?}"; shift 2 ;;
    --min-dates) min_dates="${2:?}"; shift 2 ;;
    --report) report="${2:?}"; shift 2 ;;
    --repo) repo="${2:?}"; shift 2 ;;
    -*) echo "parity_report: unknown argument $1" >&2; exit 2 ;;
    *) [[ "$1" =~ ^[0-9]+$ ]] || { echo "parity_report: '$1' is not a run id" >&2; exit 2; }; ids+=("$1"); shift ;;
  esac
done
[ "${#ids[@]}" -gt 0 ] || { echo "usage: parity_report.sh --check <run-id>..." >&2; exit 2; }
[[ "$min_runs" =~ ^[0-9]+$ ]] && [[ "$min_dates" =~ ^[0-9]+$ ]] || { echo "parity_report: bad --min-*" >&2; exit 2; }
[ -n "$report" ] || report="$repo/docs/ci/evidence/2026-12/parity-603.md"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
surface=(integration_test lib pubspec.lock tool/ci scripts/ci .github/workflows/pr-validate.yml .github/actions)

fetch() { # <id> -> $work/<id>/{run.json,ledger.json}; non-zero when unavailable
  local id="$1" d="$work/$1"; mkdir -p "$d"
  if [ -n "${PARITY_RUNS_DIR:-}" ]; then
    cp "$PARITY_RUNS_DIR/$id/run.json" "$d/run.json" 2>/dev/null && cp "$PARITY_RUNS_DIR/$id/ledger.json" "$d/ledger.json" 2>/dev/null
    return
  fi
  gh api "repos/{owner}/{repo}/actions/runs/$id" --jq '{sha: .head_sha, date: .created_at[0:10]}' >"$d/run.json" 2>/dev/null || return 1
  gh run download "$id" -n parity-ledger -D "$d" >/dev/null 2>&1 || return 1
  [ -s "$d/ledger.json" ]
}

rows=""; counted=0; mism=()
declare -A dates=()
allsec=()
for id in "${ids[@]}"; do
  if ! fetch "$id"; then rows+="| $id | - | - | unavailable | no |"$'\n'; continue; fi
  sha="$(jq -r '.sha' "$work/$id/run.json")"; date="$(jq -r '.date' "$work/$id/run.json")"
  status="$(jq -r '.status' "$work/$id/ledger.json")"
  if [ "$status" = clean ] && [ "$(jq '.infra_shards | length' "$work/$id/ledger.json")" -ge 2 ]; then status=void; fi
  if git -C "$repo" cat-file -e "$sha^{commit}" 2>/dev/null; then
    changed="$(git -C "$repo" diff --name-only "$sha" HEAD -- "${surface[@]}" | head -3 | tr '\n' ' ')"
  else
    changed="(sha unknown to git)"
  fi
  if [ -n "$changed" ]; then
    rows+="| $id | $date | ${sha:0:7} | $status | no: surface changed since ($changed) |"$'\n'
  elif [ "$status" = clean ]; then
    counted=$((counted + 1)); dates["$date"]=1
    mapfile -t s < <(jq -r '.host_seconds[]' "$work/$id/ledger.json"); allsec+=("${s[@]}")
    rows+="| $id | $date | ${sha:0:7} | clean | yes |"$'\n'
  elif [ "$status" = mismatch ]; then
    mism+=("$id"); rows+="| $id | $date | ${sha:0:7} | mismatch | no: unexplained mismatch |"$'\n'
    jq -r '.rows[] | select(.status | startswith("mismatch")) | "  - run '"$id"': \(.file) \(.status) (host \(.host), emulator \(.emu))"' "$work/$id/ledger.json" >>"$work/mism.txt"
  else
    rows+="| $id | $date | ${sha:0:7} | $status | no |"$'\n'
  fi
done
ndates="${#dates[@]}"
pct() { # <p> over allsec
  [ "${#allsec[@]}" -gt 0 ] || { echo "n/a"; return; }
  printf '%s\n' "${allsec[@]}" | sort -n | awk -v p="$1" '{a[NR]=$1} END {i=int(NR*p); if (i < NR*p) i++; if (i < 1) i=1; print a[i]}'
}
ok=1; why=()
[ "$counted" -ge "$min_runs" ] || { ok=0; why+=("only $counted clean run(s) on the current surface, need $min_runs"); }
[ "$ndates" -ge "$min_dates" ] || { ok=0; why+=("clean runs span $ndates UTC date(s), need $min_dates"); }
[ "${#mism[@]}" -eq 0 ] || { ok=0; why+=("unexplained mismatch in run(s): ${mism[*]}"); }
mkdir -p "$(dirname "$report")"
{
  echo "# Host-tier parity (phase 603)"
  echo
  echo "Generated by \`tool/ci/parity_report.sh --check ${ids[*]}\` at HEAD \`$(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo unknown)\`."
  echo
  echo "**Verdict: $([ "$ok" -eq 1 ] && echo PASS || echo "FAIL ($(IFS='; '; echo "${why[*]}"))")**"
  echo
  echo "- clean runs on the current surface: $counted (need $min_runs); UTC dates: $ndates (need $min_dates); unexplained mismatches: ${#mism[@]}"
  echo "- host shard wall (s): p50 $(pct 0.5), p90 $(pct 0.9) over ${#allsec[@]} shard(s)"
  echo "- emulator-subset lane wall and unit wall: read from the run pages (WP13), not derivable from the ledger"
  echo
  echo "| run | date (UTC) | head | ledger | counted |"
  echo "|---|---|---|---|---|"
  printf '%s' "$rows"
  if [ -s "$work/mism.txt" ]; then echo; echo "Mismatches:"; cat "$work/mism.txt"; fi
} >"$report"
echo "parity_report: $([ "$ok" -eq 1 ] && echo PASS || echo "FAIL: ${why[*]}") (counted $counted/$min_runs, dates $ndates/$min_dates, report $report)"
[ "$ok" -eq 1 ]
