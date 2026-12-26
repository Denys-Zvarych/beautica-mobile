#!/usr/bin/env bash
# Self-test of scripts/ci/ci_health.sh (phase 692 D9) with a stubbed `gh` and generated fixtures.
#   S  2 slow runs = silent, 3 = listed; exactly 30 min is not slow; only the last 20
#   N  only runs with the `Prove tests ran` job count: old runs and fewer than 20 new ones = silent; a skipped job is passed over
#   R  a green re-run is listed, a red one is not; its time is attempt 1's; cancelled and promotion runs ignored
#   J  slowest job comes from the fixed list; an unknown job name is never printed
#   F  2 flaky runs = silent, 3 = listed; a run 13 days old counts, 15 days old does not
#   M  macOS check on dev: the newest run with a result decides; 5 without one = listed
#   I  create / edit the one issue; close it when there is nothing to report
#   E  an API or issue error = warning, exit 0, nothing written
# Prints `SELF-TEST OK: ci_health_test.sh` on success.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$(cd "$here/../ci" && pwd)/ci_health.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; rc=1; }
has() { if grep -qF -- "$2" "$tmp/calls"; then pass "$1"; else fail "$1 (missing: $2)"; fi; }
hasnt() { if grep -qF -- "$2" "$tmp/calls"; then fail "$1 (unexpected: $2)"; else pass "$1"; fi; }

# Stub gh: `api` serves $FX/<key>.json (a missing fixture = API error); issue/label calls are logged.
cat > "$tmp/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
if [ "$1" = api ]; then
  p="${2#repos/o/r/}"
  case "$p" in
    actions/workflows/scripts-macos.yml/runs\?event=push\&branch=dev\&*) key=mac ;;
    actions/runs/*/jobs\?per_page=1) s="${p#actions/runs/}"; key="macjob-${s%%/*}" ;;
    *"runs?event=pull_request"*) key=pr ;;
    *"runs?status=completed&created="*) key=full ;;
    actions/runs/*/attempts/1/jobs*)
      s="${p#actions/runs/}"; id="${s%%/*}"; key=jobs
      # STUB_OLD = ids of old-workflow runs: their job list has no `Prove tests ran`.
      [ -f "$FX/jobs.json" ] || { echo "gh: HTTP 500" >&2; exit 1; }
      case " ${STUB_OLD:-} " in
        *" $id "*) cat "$FX/jobs.json" ;;
        *)
          # STUB_SKIP = ids of runs whose `Prove tests ran` job was skipped (docs-only, other label).
          concl=success
          case " ${STUB_SKIP:-} " in *" $id "*) concl=skipped ;; esac
          jq --arg c "$concl" '.jobs += [{name: "Prove tests ran", conclusion: $c, started_at: null, completed_at: null}]' "$FX/jobs.json" ;;
      esac
      exit 0 ;;
    actions/runs/*/attempts/1) key=attempt1 ;;
    commits/*/check-runs*) s="${p#commits/}"; key="checks-${s%%/*}" ;;
    check-runs/*/annotations*) s="${p#check-runs/}"; key="notes-${s%%/*}" ;;
    *) key=unknown ;;
  esac
  case "$p" in *"&page="*) [ "${p##*&page=}" = 1 ] || key="$key-${p##*&page=}" ;; esac
  [ -f "$FX/$key.json" ] || { echo "gh: HTTP 500" >&2; exit 1; }
  cat "$FX/$key.json"
  exit 0
fi
[ -n "${STUB_ISSUE_FAIL:-}" ] && exit 1
[ "$1 $2" = "issue list" ] && printf '%s' "${STUB_OPEN:-}"
exit 0
STUB
chmod +x "$tmp/gh"

NOW=1800000000
FX="$tmp/fx"
reset() {
  rm -rf "$FX"; mkdir -p "$FX"
  echo '{"workflow_runs":[]}' > "$FX/pr.json"
  echo '{"total_count":0,"workflow_runs":[]}' > "$FX/full.json"
  echo '{"jobs":[]}' > "$FX/jobs.json"
  echo '{"workflow_runs":[]}' > "$FX/mac.json"
}
# mac <job conclusion>...: the dev runs of scripts-macos.yml, newest first, ids 900+.
mac() {
  printf '%s\n' "$@" | jq -R -s '{workflow_runs: ([split("\n")[] | select(. != "")] | to_entries | map({id: (900 + .key)}))}' > "$FX/mac.json"
  local i=0 c
  for c in "$@"; do
    printf '{"jobs":[{"conclusion":"%s"}]}' "$c" > "$FX/macjob-$((900 + i)).json"
    i=$((i + 1))
  done
}
# prs <spec>...: spec = <minutes>[:<attempt>[:<conclusion>[:<branch>]]], newest first.
prs() {
  printf '%s\n' "$@" | jq -R -s --argjson now "$NOW" '{workflow_runs: ([split("\n")[] | select(. != "") | split(":")]
    | to_entries | map(.key as $i | .value as $s | {
        id: (100 + $i), run_attempt: (($s[1] // "1") | tonumber), conclusion: ($s[2] // "success"),
        head_branch: ($s[3] // "feat/x"), head_repository: {full_name: "o/r"},
        run_started_at: ($now - 90000 | todate), updated_at: ($now - 90000 + ($s[0] | tonumber) * 60 | todate)}))}' \
    > "$FX/pr.json"
}
# many <count> <spec>: <count> copies of one prs spec.
many() { local n; for ((n = 0; n < $1; n++)); do printf '%s\n' "$2"; done; }
# old_ids <first> <last>: ids (100 + position) of old-workflow runs.
old_ids() { seq -s ' ' $((100 + $1)) $((100 + $2)); }
# jobs <name> <minutes>...
jobs_fx() {
  printf '%s\t%s\n' "$@" | jq -R -s --argjson now "$NOW" '{jobs: [split("\n")[] | select(. != "") | split("\t")
    | {name: .[0], started_at: ($now - 90000 | todate), completed_at: ($now - 90000 + (.[1] | tonumber) * 60 | todate)}]}' \
    > "$FX/jobs.json"
}
# STUB_OLD_FLAKY=1: the runs have no `Prove tests ran` check (old workflow).
# flaky <age in days>...: one dev push run per age, each with a ci-flaky warning for a_flow_test.dart.
flaky() {
  printf '%s\n' "$@" | jq -R -s --argjson now "$NOW" '{total_count: 0, workflow_runs: ([split("\n")[] | select(. != "") | tonumber]
    | to_entries | map({id: (500 + .key), event: "push", head_branch: "dev",
        head_repository: {full_name: "o/r"}, conclusion: "success",
        head_sha: ("\(.key)" * 40)[0:40], created_at: ($now - .value * 86400 | todate)}))}' > "$FX/full.json"
  local i=0 sha mark="Prove tests ran"
  [ -n "${STUB_OLD_FLAKY:-}" ] && mark="Tests actually ran"
  for _ in "$@"; do
    sha="$(jq -r ".workflow_runs[$i].head_sha" "$FX/full.json")"
    printf '{"total_count":3,"check_runs":[{"id":%d,"name":"Integration shard 1/11 (emulator)","details_url":"https://github.com/o/r/actions/runs/%d/job/1","output":{"annotations_count":2}},{"id":9,"name":"Unit tests","details_url":"x","output":{"annotations_count":1}},{"id":8,"name":"%s","details_url":"https://github.com/o/r/actions/runs/%d/job/2","output":{"annotations_count":0}}]}' \
      $((700 + i)) $((500 + i)) "${mark}" $((500 + i)) > "$FX/checks-$sha.json"
    printf '[{"message":"ci-flaky: a_flow_test.dart"},{"message":"ci-flaky: a_flow_test.dart"},{"message":"Node 20 is deprecated"}]' \
      > "$FX/notes-$((700 + i)).json"
    i=$((i + 1))
  done
}
run() { # run <env assignments...>; fresh log; prints the exit code
  : > "$tmp/calls"
  env STUB_LOG="$tmp/calls" FX="$FX" GH_BIN="$tmp/gh" GH_REPO=o/r CI_HEALTH_NOW=$NOW "$@" bash "$script" >"$tmp/out" 2>&1
  echo $?
}

fast=$(many 20 10)
reset; jobs_fx "Unit tests (shard 1)" 25 "Golden regression tests" 5
prs 31 45 $fast; r=$(run)
[ "$r" = 0 ] && pass "S 2 slow exit 0" || fail "S 2 slow exit $r"
hasnt "S 2 slow runs: no issue" "issue create"

prs 31 45 33 $(many 17 10); r=$(run)
has "S 3 slow of 20 new runs: issue created" "issue create --repo o/r --title ci-health"
has "S label" "--label ci-health"
has "S counts the 20" "PR runs over 30 min (3 of the last 20)"
has "J slowest job from the list" "slowest: Unit tests (25 min)"

prs $(many 20 30); r=$(run)
hasnt "S exactly 30 min is not slow" "issue create"

prs $fast 90 90 90; r=$(run)
hasnt "S only the last 20 runs count" "issue create"

prs $(many 20 90); r=$(run STUB_OLD="$(old_ids 0 19)")
hasnt "N 20 old slow runs: silent" "issue create"
has "N the oldest runs are not queried after 5 old in a row" "actions/runs/104/attempts/1/jobs"
hasnt "N stops at 5 old runs in a row" "actions/runs/105/attempts/1/jobs"
prs $(many 24 90:2); echo '{"run_started_at":"2027-01-01T00:00:00Z","updated_at":"2027-01-01T01:30:00Z"}' > "$FX/attempt1.json"
r=$(run STUB_OLD="$(old_ids 19 23)")
hasnt "N 19 new + 5 old: silent (slow and re-run)" "issue create"
prs $(many 3 45) $(many 17 10) $(many 5 90); r=$(run STUB_OLD="$(old_ids 20 24)")
has "N 20 new with 3 slow: reported" "PR runs over 30 min (3 of the last 20)"
hasnt "N the old runs are not listed" "actions/runs/120 "
prs 45 45 90 $(many 18 10); r=$(run STUB_OLD=102)
hasnt "N an old run between new ones is skipped, not counted" "issue create"
prs 45 45 $(many 6 90) $(many 17 10) 45; r=$(run STUB_SKIP="$(old_ids 2 7)")
has "N skipped runs do not take a place among the 20" "PR runs over 30 min (3 of the last 20)"
hasnt "N a skipped run is not listed" "actions/runs/102 "
prs $(many 6 10) 45 45 45 $(many 17 10); r=$(run STUB_SKIP="$(old_ids 0 5)")
has "N 6 skipped in a row: no early stop" "PR runs over 30 min (3 of the last 20)"

prs 40 40 40:1:cancelled 40:1:success:dev 40:1:skipped $fast; r=$(run)
hasnt "R cancelled, skipped and promotion runs do not count" "issue create"

prs 5:2:failure $fast; echo '{"run_started_at":"2027-01-01T00:00:00Z","updated_at":"2027-01-01T00:05:00Z"}' > "$FX/attempt1.json"; r=$(run)
hasnt "R a red re-run is not listed" "issue create"
prs 5:2 $fast; r=$(run)
has "R a green re-run is listed" "actions/runs/100 (attempt 2)"

prs 5:2 40 40 $fast; jobs_fx "Evil <script> @someone" 33
echo '{"run_started_at":"2027-01-01T00:00:00Z","updated_at":"2027-01-01T00:50:00Z"}' > "$FX/attempt1.json"; r=$(run)
has "R a re-run is timed by attempt 1" "- 50 min"
has "J unknown job name is replaced" "slowest: other job (33 min)"
hasnt "J unknown job name is never printed" "Evil"
jobs_fx "Integration tests (host, fake clock, shard 1/2)" 20 "Integration shard 2/11 (emulator)" 10; r=$(run)
has "J host flows are told apart from emulator flows" "slowest: Flows on the host (20 min)"

# The mark is a job name of the workflow: renaming that job would mute the PR sections.
grep -qx '    name: Prove tests ran' "$here/../../.github/workflows/pr-validate.yml" \
  && grep -qF 'NEW_MARK="Prove tests ran"' "$script" && pass "N mark matches the workflow job name" \
  || fail "N mark does not match the workflow job name"

reset; flaky 1 2; r=$(run)
hasnt "F 2 runs: no issue" "issue create"
flaky 1 2 13; r=$(run)
has "F 3 runs (one 13 days old): listed once per run" "a_flow_test.dart: 3 runs"
hasnt "F non-integration jobs are not queried" "check-runs/9/"
flaky 1 2 15; r=$(run)
hasnt "F a 15 day old run does not count" "issue create"

STUB_OLD_FLAKY=1 flaky 1 2 3; r=$(run)
hasnt "F runs of the old workflow do not count" "issue create"
hasnt "F their warnings are not queried" "annotations"

# filler <file> <key> <total>: 100 entries that the report ignores, as page 1; the old file is page 2.
filler() {
  mv "$FX/$1.json" "$FX/$1-2.json"
  jq -n --arg k "$2" --argjson total "$3" '{total_count: $total, ($k): [range(100)
    | {id: (9000 + .), name: "Lint", conclusion: "cancelled", created_at: "2030-01-01T00:00:00Z"}]}' > "$FX/$1.json"
}
reset; flaky 1 2 3; filler full workflow_runs 103; r=$(run)
has "F runs on the second page count" "a_flow_test.dart: 3 runs"
reset; flaky 1 2 3; sha="$(jq -r '.workflow_runs[0].head_sha' "$FX/full.json")"; filler "checks-$sha" check_runs 103; r=$(run)
has "F check runs on the second page count" "a_flow_test.dart: 3 runs"
reset; flaky 1 2 3
jq '.workflow_runs[2] |= (.event = "pull_request" | .head_branch = "feat/x")' "$FX/full.json" > "$tmp/j" && cp "$tmp/j" "$FX/full.json"
r=$(run)
hasnt "F a pull_request run does not count" "issue create"
jq '.workflow_runs[2].head_branch = "dev"' "$FX/full.json" > "$tmp/j" && cp "$tmp/j" "$FX/full.json"
r=$(run)
has "F the dev -> main promotion run counts" "a_flow_test.dart: 3 runs"

flaky 1 2 3; r=$(run STUB_OPEN=12)
has "I edits the open issue" "issue edit 12"
hasnt "I opens no second issue" "issue create"
reset; r=$(run STUB_OPEN=12)
has "I nothing to report closes it" "issue close 12"
r=$(run)
hasnt "I nothing to report, none open: no write" "issue close"

reset; mac success; r=$(run)
hasnt "M green: silent" "issue create"
mac failure; r=$(run)
has "M red: listed" "- red: https://github.com/o/r/actions/runs/900"
has "M section title" "## macOS script check on dev"
mac cancelled timed_out; r=$(run)
has "M newest without a machine, then red: listed" "- red: https://github.com/o/r/actions/runs/901"
mac success failure; r=$(run)
hasnt "M newest green, older red: silent" "issue create"
mac cancelled cancelled cancelled cancelled; r=$(run)
hasnt "M 4 without a machine: silent" "issue create"
mac cancelled cancelled cancelled cancelled cancelled; r=$(run)
has "M 5 without a machine: listed" "- no result in the last 5 runs"

warned() { # warned <label>
  { [ "$r" = 0 ] && grep -qF '::warning::ci_health:' "$tmp/out"; } && pass "$1: warning, exit 0" || fail "$1 (exit $r: $(cat "$tmp/out"))"
  hasnt "$1: no close" "issue close"; hasnt "$1: no edit" "issue edit"; hasnt "$1: no create" "issue create"
}
reset; rm "$FX/pr.json"; r=$(run STUB_OPEN=12); warned "E PR list fails"
reset; rm "$FX/full.json"; r=$(run STUB_OPEN=12); warned "E recent run list fails"
reset; filler full workflow_runs 100; rm "$FX/full-2.json"; r=$(run STUB_OPEN=12); warned "E second page of runs fails"
reset; echo '{"total_count":7,"workflow_runs":[]}' > "$FX/full.json"; r=$(run STUB_OPEN=12); warned "E fewer runs than total_count"
reset; flaky 1; rm "$FX"/notes-*.json; r=$(run STUB_OPEN=12); warned "E warnings unreadable"
reset; prs 40 40 40; rm "$FX/jobs.json"; r=$(run STUB_OPEN=12); warned "E jobs unreadable"
reset; echo 'not json' > "$FX/pr.json"; r=$(run STUB_OPEN=12); warned "E bad JSON"
reset; r=$(run STUB_ISSUE_FAIL=1); warned "E issue list fails"
reset; rm "$FX/mac.json"; r=$(run STUB_OPEN=12); warned "E macOS run list fails"
reset; mac failure; rm "$FX/macjob-900.json"; r=$(run STUB_OPEN=12); warned "E macOS jobs unreadable"

[ "$rc" = 0 ] && echo "SELF-TEST OK: ci_health_test.sh"
exit "$rc"
