#!/usr/bin/env bash
# The proof that green means "every promised test file ran and none failed" (phase 692 D8).
# Runs no PR code: this script, ci_shards.sh, host_verdict.sh, the flow lists and no_pass_ok.txt
# all come from the directory of this script (base).
#
# env: EVENTS_DIR  actions/download-artifact output, one directory per artifact (NOT merged)
#      TREE_DIR    checkout of the tested tree
#      BASE_DIR    checkout of the merge commit's first parent (scripts/)
#      PROFILE, EXTRA_FLOWS   ci_profile.sh outputs
#      EVENT_NAME  only `push` / `workflow_dispatch` forgive a failed emulator attempt a later one passed
#      GITHUB_RUN_ATTEMPT, GITHUB_REPOSITORY  (Actions defaults)
#
# Artifacts (<a> = github.run_attempt; the newest per name is judged):
#   ev-unit-<K>-a<a>       unit.json
#   ev-goldens-a<a>        golden.json kyiv.json
#   ev-host-<K>-a<a>       events.json
#   ev-emu-<K>-a<a>        attempt-<1..3>/events.json
#   ev-tz-tokyo-a<a>, ev-tz-honolulu-a<a>    tz.json          (profile full only)
# Exit 0 green, 1 red (every reason is printed).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "prove RED: $*"; exit 1; }
fail=0
red() { echo "prove RED: $*"; fail=1; }
safe() { printf '%s' "$1" | tr -c 'A-Za-z0-9._/\n -' '?'; }

ev="${EVENTS_DIR:-}" tree="${TREE_DIR:-}" basedir="${BASE_DIR:-}" profile="${PROFILE:-}"
[ -n "$ev" ] && [ -d "$ev" ] || die "EVENTS_DIR is missing"
[ -n "$tree" ] && [ -d "$tree" ] || die "TREE_DIR is missing"
[ -n "$basedir" ] && [ -d "$basedir/scripts" ] || die "BASE_DIR is missing or has no scripts/"
case "$profile" in pr | full) ;; *) die "unknown PROFILE" ;; esac
ev="$(cd "$ev" && pwd)"; tree="$(cd "$tree" && pwd)"; basedir="$(cd "$basedir" && pwd)"
[ -f "$here/no_pass_ok.txt" ] || die "no_pass_ok.txt is missing"
[ -f "$here/dst_files.txt" ] || die "dst_files.txt is missing"
run_attempt="${GITHUB_RUN_ATTEMPT:-}" repo="${GITHUB_REPOSITORY:-}"
[[ "$run_attempt" =~ ^[0-9]+$ ]] || die "GITHUB_RUN_ATTEMPT is missing"
repo="${repo##*/}"; [ -n "$repo" ] || die "GITHUB_REPOSITORY is missing"
[ -n "${EVENT_NAME:-}" ] || die "EVENT_NAME is missing"
# The event, not the profile: a `full-ci` pull request is strict too.
strict=1; case "$EVENT_NAME" in push | workflow_dispatch) strict=0 ;; esac
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# Expected shards, recounted here (also refuses empty trees, odd names, listed flows that are gone).
if ! GITHUB_OUTPUT='' PROFILE="$profile" EXTRA_FLOWS="${EXTRA_FLOWS:-}" REPO_DIR="$tree" SHARD_OUT_DIR="$tmp/shards" \
     bash "$here/ci_shards.sh" >"$tmp/counts"; then
  cat "$tmp/counts"; die "cannot count the shards"
fi
n_of() { sed -n "s/^$1_count=//p" "$tmp/counts"; }
units="$(n_of unit)" hosts="$(n_of host)" emus="$(n_of emu)"
[[ "$units$hosts$emus" =~ ^[0-9]+$ ]] || die "bad shard counts"

# --- artifacts: known names only, newest attempt per name ---------------------------------------
: >"$tmp/arts"
while IFS= read -r d; do
  [ -n "$d" ] || continue
  name="${d##*/}"
  if [ -L "$d" ] || [ ! -d "$d" ] || ! [[ "$name" =~ ^ev-(unit|host|emu|goldens|tz-tokyo|tz-honolulu)(-([1-9][0-9]?))?-a([1-9][0-9]{0,3})$ ]]; then
    red "unexpected artifact '$(safe "$name")'"; continue
  fi
  kind="${BASH_REMATCH[1]}" k="${BASH_REMATCH[3]}" att="${BASH_REMATCH[4]}" max=0
  case "$kind" in unit) max="$units" ;; host) max="$hosts" ;; emu) max="$emus" ;; esac
  if [ "$max" -gt 0 ]; then
    if [ -z "$k" ] || [ "$k" -gt "$max" ]; then red "unexpected artifact '$name' (shards are 1..$max)"; continue; fi
  elif [ -n "$k" ] || { [ "$profile" != full ] && [ "$kind" != goldens ]; }; then
    red "unexpected artifact '$name'"; continue
  fi
  if [ "$att" -gt "$run_attempt" ]; then red "artifact $name is from a later attempt than this run ($run_attempt)"; continue; fi
  echo "$kind${k:+-$k} $att $name" >>"$tmp/arts"
done <<<"$(find "$ev" -mindepth 1 -maxdepth 1 | LC_ALL=C sort)"
LC_ALL=C sort -k1,1 -k2,2nr "$tmp/arts" | awk '!seen[$1]++ { print $1, $3 }' >"$tmp/newest"

# art <key> <allowed-file regex>: sets $dir to the artifact's directory, refusing any other content.
art() {
  local name f rel
  dir=""
  name="$(awk -v k="$1" '$1 == k { print $2 }' "$tmp/newest")"
  if [ -z "$name" ]; then red "stream missing: no artifact ev-$1"; return 1; fi
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    rel="${f#"$ev/$name/"}"
    if [ -L "$f" ] || { [ -f "$f" ] && ! [[ "$rel" =~ ^($2)$ ]]; } || { [ ! -f "$f" ] && [ ! -d "$f" ]; }; then
      red "artifact $name carries an unexpected entry '$(safe "$rel")'"; return 1
    fi
  done <<<"$(find "$ev/$name" -mindepth 1)"
  dir="$ev/$name"
}

json_ok() { jq -e -s 'all(.[]; type == "object")' "$1" >/dev/null 2>&1; }

# stream <label> <file>: a complete, failure-free run. Appends "P|S <suite path>" rows to $tmp/rows.
: >"$tmp/rows"
stream() {
  local label="$1" f="$2" rep
  if [ ! -s "$f" ]; then red "$label: stream missing or empty"; return 0; fi
  if ! json_ok "$f"; then red "$label: bad JSON"; return 0; fi
  rep="$(jq -s -r '
    def flat: tostring | gsub("[\n\r\t]"; " ") | gsub("::"; ": :");
    (map(select(.type == "suite") | {key: (.suite.id | tostring), value: .suite.path}) | from_entries) as $s
    | (map(select(.type == "testStart") | {key: (.test.id | tostring), value: .test}) | from_entries) as $t
    | map(select(.type == "testDone")) as $d
    | ($d | map({key: (.testID | tostring), value: true}) | from_entries) as $done
    | (map(select(.type == "done")) | last) as $fin
    | (if $fin == null then ["X no done event (truncated run)"] elif $fin.success != true then ["X run reported success=false"] else [] end)
      + ($d | map(select(.result != "success") | "X failed: \($t[.testID | tostring].name // .testID | flat)"))
      + (map(select(.type == "error") | "X error: \($t[.testID | tostring].name // .testID | flat)"))
      + ($t | keys | map(select($done[.] | not) | "X never finished: \($t[.].name // . | flat)"))
      + ($d | map(select(.hidden != true and .result == "success")
          | ($s[($t[.testID | tostring].suiteID // -1) | tostring] // "?") as $p
          | (if .skipped == true then "S " else "P " end) + $p))
    | .[]' "$f")" || { red "$label: unreadable event stream"; return 0; }
  if grep -q '^X ' <<<"$rep"; then
    red "$label: $(grep -c '^X ' <<<"$rep") problem(s)"
    sed -n 's/^X /  /p' <<<"$rep" | sed -n '1,20p'
  fi
  grep -q '^P ' <<<"$rep" || red "$label: no test passed"
  grep -E '^[PS] ' <<<"$rep" >>"$tmp/rows" || true
}

# --- unit, goldens, Kyiv ------------------------------------------------------------------------
i=1
while [ "$i" -le "$units" ]; do
  if art "unit-$i" 'unit\.json'; then stream "unit shard $i" "$dir/unit.json"; fi
  i=$((i + 1))
done
# Suite paths are absolute in the runner's workspace (<work>/<repo>/<repo>/): cut exactly that, so only
# the listed file itself matches, never another path that ends the same way.
passed_paths() { # <rows>
  awk -v m="/$repo/$repo/" '/^P / { s = substr($0, 3); i = index(s, m); if (i) s = substr(s, i + length(m)); print s }' "$1" | LC_ALL=C sort -u
}
# 1% of each tier's own total: <tier> <rows>
skip_limit() {
  local n s; n="$(grep -c . "$2" || true)"; s="$(grep -c '^S ' "$2" || true)"
  [ $((s * 100)) -le "$n" ] || red "$1: $s of $n tests skipped (limit 1%)"
}
if art goldens 'golden\.json|kyiv\.json'; then
  stream goldens "$dir/golden.json"
  cp "$tmp/rows" "$tmp/skiprows"
  before="$(grep -c . "$tmp/rows" || true)"
  stream "Kyiv DST" "$dir/kyiv.json"
  tail -n "+$((before + 1))" "$tmp/rows" >"$tmp/kyivrows"
  # A DST test skips only where the zone does not shift: any skip here means TZ was not applied.
  kyiv_skips="$(grep -c '^S ' "$tmp/kyivrows" || true)"
  [ "$kyiv_skips" -eq 0 ] || red "Kyiv DST: $kyiv_skips skipped test(s)"
  passed_paths "$tmp/kyivrows" >"$tmp/kyivpassed"
  while IFS= read -r f; do
    [ ! -f "$tree/$f" ] || grep -qxF -- "$f" "$tmp/kyivpassed" || red "Kyiv DST: $f did not run under the zone"
  done < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$here/dst_files.txt")
else
  cp "$tmp/rows" "$tmp/skiprows"
fi
total="$(grep -c . "$tmp/skiprows" || true)"
skipped="$(grep -c '^S ' "$tmp/skiprows" || true)"
[ "$total" -gt 0 ] || red "unit and golden streams hold no tests"
skip_limit "unit and golden" "$tmp/skiprows"
cp "$tmp/rows" "$tmp/filerows"

if [ "$profile" = full ]; then
  for z in tz-tokyo tz-honolulu; do
    if art "$z" 'tz\.json'; then stream "$z sweep" "$dir/tz.json"; fi
  done
fi

# Every test file has a real pass.
(cd "$tree" && find test -type f -name '*_test.dart') | LC_ALL=C sort >"$tmp/files"
[ -s "$tmp/files" ] || red "no test files in the tree"
sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$here/no_pass_ok.txt" >"$tmp/ok"
passed_paths "$tmp/filerows" >"$tmp/passed"
missing="$(awk '
  FILENAME == ARGV[1] { ok[$0] = 1; next }
  FILENAME == ARGV[2] { have[$0] = 1; next }
  !($0 in have) && !($0 in ok)' "$tmp/ok" "$tmp/passed" "$tmp/files")"
if [ -n "$missing" ]; then
  red "$(grep -c . <<<"$missing") test file(s) with no real pass in unit, golden or Kyiv:"
  safe "$(sed -n '1,30s/^/  /p' <<<"$missing")"; echo
fi

# --- flows: verdicts recomputed from the raw events ---------------------------------------------
verdict() { # <events> <tier> <shard>: writes $tmp/v.json
  json_ok "$1" || return 1
  rm -f "$tmp/v.json"
  bash "$here/host_verdict.sh" "$1" "$tmp/v.json" --tier "$2" --shard "$3" && [ -s "$tmp/v.json" ]
}
passes() { jq -r '.files[] | select(.verdict == "pass") | .file' "$tmp/v.json"; }
# A real failure in an attempt: an `error` event (also after completion) or a `failure` result of a test
# inside a group. A lost device leaves no `error` event, or one run_it_attempt.sh flagged `deviceLost`
# (DEVICE_LOSS_JQ, the one decision); a load error belongs to no group.
real_failure() {
  jq -e -s '(map(select(.type == "testStart") | .test | select((.groupIDs // []) | length > 0) | {key: (.id | tostring), value: true}) | from_entries) as $real
    | any(.[]; ((.type == "error" and .deviceLost != true) or (.type == "testDone" and .result == "failure")) and $real[.testID | tostring])' "$1" >/dev/null
}
# "P x" / "S x" per real test of an attempt, for the skip limit.
emu_rows() {
  jq -r -s '(map(select(.type == "testStart") | .test | select((.groupIDs // []) | length > 0) | {key: (.id | tostring), value: true}) | from_entries) as $real
    | .[] | select(.type == "testDone" and .result == "success" and .hidden != true and $real[.testID | tostring])
    | if .skipped == true then "S x" else "P x" end' "$1"
}
: >"$tmp/hostrows"; : >"$tmp/emurows"

: >"$tmp/host" ; : >"$tmp/emu"
i=1
while [ "$i" -le "$hosts" ]; do
  if art "host-$i" 'events\.json'; then
    before="$(grep -c . "$tmp/rows" || true)"
    stream "host shard $i" "$dir/events.json"
    tail -n "+$((before + 1))" "$tmp/rows" >>"$tmp/hostrows"
    if verdict "$dir/events.json" host "$i"; then
      bad="$(jq -r '.files[] | select(.verdict == "fail") | "  \(.file) (\(.detail))"' "$tmp/v.json")"
      [ -z "$bad" ] || { red "host shard $i: failed flows:"; safe "$bad"; echo; }
      passes >>"$tmp/host"
    else
      red "host shard $i: no verdict from its events"
    fi
  fi
  i=$((i + 1))
done

# Emulator: an attempt counts only if the whole shard passed in it.
i=1
while [ "$i" -le "$emus" ]; do
  if art "emu-$i" 'attempt-[1-3]/events\.json'; then
    counted=0
    for a in 1 2 3; do
      f="$dir/attempt-$a/events.json"
      [ -e "$f" ] || continue
      [ -s "$f" ] || { echo "::warning::prove: emulator shard $i attempt $a kept no events"; continue; }
      if ! verdict "$f" emulator "$i"; then red "emulator shard $i attempt $a: bad JSON"; continue; fi
      if real_failure "$f"; then
        [ "$strict" -eq 0 ] || red "emulator shard $i attempt $a: a test failed (on a pull_request a later attempt does not forgive it)"
        continue
      fi
      if jq -e '(.truncated | not) and (.load_error | not) and (.files | length) > 0 and all(.files[]; .verdict != "fail")' "$tmp/v.json" >/dev/null; then
        [ "$counted" -eq 1 ] || emu_rows "$f" >>"$tmp/emurows"
        counted=1; passes >>"$tmp/emu"
      fi
    done
    [ "$counted" -eq 1 ] || red "emulator shard $i: no attempt in which the whole shard passed"
  fi
  i=$((i + 1))
done

skip_limit host "$tmp/hostrows"
skip_limit emulator "$tmp/emurows"

(cd "$tree/integration_test" && find . -maxdepth 1 -type f -name '*_test.dart') | sed 's|^\./||' | LC_ALL=C sort >"$tmp/flows"
list() { sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$1"; }
list "$here/host_exclude_flows.txt" >"$tmp/base_excl"
list "$tree/tool/ci/host_exclude_flows.txt" >"$tmp/tree_excl"
# Excused from the host: excluded in base, or excluded in the tree AND passed on the emulator.
{ cat "$tmp/base_excl"; grep -xF -f "$tmp/emu" "$tmp/tree_excl" || true; cat "$tmp/host"; } >"$tmp/host_ok"
no_host="$(grep -vxF -f "$tmp/host_ok" "$tmp/flows" || true)"
if [ "$profile" = full ]; then
  cp "$tmp/flows" "$tmp/need" # a base-listed flow that is gone is judged by ci_shards.sh above
else
  LC_ALL=C sort -u "$tmp/shards/emu-flows.txt" >"$tmp/need"
fi
no_emu="$(grep -vxF -f "$tmp/emu" "$tmp/need" || true)"
if [ -n "$no_host" ]; then red "flows with no host pass (a newly host-excluded flow also needs an emulator pass in this run: add the label full-ci):"; safe "$(sed 's/^/  /' <<<"$no_host")"; echo; fi
if [ -n "$no_emu" ]; then red "flows with no emulator pass:"; safe "$(sed 's/^/  /' <<<"$no_emu")"; echo; fi

# --- D5: a guard or script test of base never disappears silently -------------------------------
(cd "$basedir" && for f in scripts/forbid_*.sh scripts/test/*.sh scripts/perf/tests/*.test.sh; do
  [ ! -f "$f" ] || echo "$f"
done) >"$tmp/checks"
[ -s "$tmp/checks" ] || red "BASE_DIR holds no guards or script tests"
retired="$tree/scripts/retired_checks.txt"
while IFS= read -r f; do
  [ -f "$tree/$f" ] && continue
  if [ -f "$retired" ] && sed -e 's/#.*//' -e 's/[[:space:]]//g' "$retired" | grep -qxF -- "$f"; then continue; fi
  red "guard or script test removed without a line in scripts/retired_checks.txt: $f"
done <"$tmp/checks"

[ "$fail" -eq 0 ] || exit 1
echo "prove green ($profile): $(grep -c . "$tmp/files") test files, $total tests ($skipped skipped), $(grep -c . "$tmp/flows") flows, $(grep -c . "$tmp/need") required on the emulator"
