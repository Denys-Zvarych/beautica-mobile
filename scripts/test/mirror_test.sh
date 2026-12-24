#!/usr/bin/env bash
# Table-driven self-test of tool/ci/mirror.sh and of the ci-gate step that uses it (noop-label runs).
# Prints `SELF-TEST OK: mirror_test.sh` on success.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
wf="$repo/.github/workflows/pr-validate.yml"
rc=0

cg_body="$(awk 'f && /^  [A-Za-z0-9_-]+:/{exit} /^  ci-gate:/{f=1} f' "$wf")"
has() { # <name> <fixed string>...
  local name="$1" s; shift
  for s in "$@"; do
    grep -qF -- "$s" <<<"$cg_body" || { printf '  FAIL  %s (missing: %s)\n' "$name" "$s"; rc=1; return 0; }
  done
  printf '  PASS  %s\n' "$name"
}
has "ci-gate is never skipped" "    if: always()"
has "ci-gate has actions: read" "actions: read"
has "ci-gate mirrors via mirror.sh" 'mirror.sh verdict'
has "mirror polls 6x30s, PR-scoped" 'mirror.sh select "$PR_NUMBER"' 'attempt" -eq 6' 'sleep 30'
has "mirror watch 200 min / gate 205 min" '--interval 60' 'timeout --signal=KILL 12000' 'timeout-minutes: 205'
grep -qF "run-name:" "$wf" && grep -qF "label-noop PR" "$wf" && echo "  PASS  noop run-name title" || { echo "  FAIL  noop run-name"; rc=1; }

# mirror.sh (noop-label mirror mode): case_sel <name> <want id|""> <current> <json>
mirror="$repo/tool/ci/mirror.sh"
case_sel() { # <name> <want id|""> <current> <pr> <json>
  local got; got="$(printf '%s' "$5" | CURRENT_RUN_ID="$3" bash "$mirror" select "$4")"
  if [ "$got" = "$2" ]; then printf '  PASS  mirror select: %s\n' "$1"; else printf '  FAIL  mirror select: %s (want %s got %s)\n' "$1" "$2" "$got"; rc=1; fi
}
case_verdict() { # <name> <want rc> <status> <conclusion>
  local got=0; bash "$mirror" verdict "$3" "$4" >/dev/null 2>&1 || got=$?
  if [ "$got" -eq "$2" ]; then printf '  PASS  mirror verdict: %s\n' "$1"; else printf '  FAIL  mirror verdict: %s (want %s got %s)\n' "$1" "$2" "$got"; rc=1; fi
}
# run <id> <event> <title> <pr numbers, comma-sep or empty> [path]
run() {
  local prs="" sep="" n
  IFS=, read -ra arr <<<"$4"
  for n in "${arr[@]}"; do [ -n "$n" ] || continue; prs+="$sep{\"number\":$n}"; sep=","; done
  printf '{"id":%s,"event":"%s","display_title":"%s","path":"%s","status":"completed","conclusion":"success","pull_requests":[%s]}' \
    "$1" "$2" "$3" "${5:-.github/workflows/pr-validate.yml}" "$prs"
}
mk() { local out="" sep=""; for r in "$@"; do out+="$sep$r"; sep=","; done; printf '{"workflow_runs":[%s]}' "$out"; }
r1="$(run 10 pull_request "Fix x" 7)"
r2="$(run 20 pull_request "Fix x" 7)"
rn="$(run 30 pull_request "label-noop PR 7" 7)"
rc_="$(run 40 pull_request "Fix x" 7)"
rp="$(run 50 push "Fix x" "")"
ro="$(run 60 pull_request "Fix x" 8)"
rw="$(run 70 pull_request "Fix x" 7 .github/workflows/other.yml)"
rm_="$(run 80 pull_request "Fix x" "7,8")"
rf="$(run 90 pull_request "Fix x" "")"
case_sel "no runs -> none"                    ""   99 7 '{"workflow_runs":[]}'
case_sel "missing key -> none"                ""   99 7 '{}'
case_sel "picks latest real run"              20   99 7 "$(mk "$r1" "$r2")"
case_sel "excludes noop runs"                 20   99 7 "$(mk "$r1" "$r2" "$rn")"
case_sel "excludes current run"               20   40 7 "$(mk "$r1" "$r2" "$rc_")"
case_sel "only noop + current -> none"        ""   40 7 "$(mk "$rn" "$rc_")"
case_sel "excludes non-pull_request events"   20   99 7 "$(mk "$r1" "$r2" "$rp")"
case_sel "only a push run -> none"            ""   99 7 "$(mk "$rp")"
case_sel "PR scoping: other PR's run ignored" 20   99 7 "$(mk "$r1" "$r2" "$ro")"
case_sel "PR scoping: only other PR -> none"  ""   99 7 "$(mk "$ro")"
case_sel "PR scoping: run shared by two PRs"  80   99 7 "$(mk "$r2" "$rm_")"
case_sel "other workflow ignored"             ""   99 7 "$(mk "$rw")"
case_sel "empty pull_requests (fork) -> none" ""   99 7 "$(mk "$rf")"
bad=0; echo '{}' | CURRENT_RUN_ID=1 bash "$mirror" select 'x;1' >/dev/null 2>&1 || bad=$?
[ "$bad" -eq 2 ] && echo "  PASS  mirror select: non-numeric PR rejected" || { echo "  FAIL  mirror select: non-numeric PR (rc $bad)"; rc=1; }
case_verdict "completed success -> green"     0 completed success
case_verdict "completed failure -> red"       1 completed failure
case_verdict "cancelled -> red"               1 completed cancelled
case_verdict "in_progress -> red"             1 in_progress ""
case_verdict "skipped -> red"                 1 completed skipped
case_verdict "empty -> red"                   1 "" ""
# 566 Q3: the draft run's ci-gate is RED (DEFERRED: draft), so that run concludes
# failure; once ready the mirror selects the newer ready run, else copies the red.
rd="$(run 100 pull_request "Fix x" 7 | sed 's/"conclusion":"success"/"conclusion":"failure"/')"
rr="$(run 110 pull_request "Fix x" 7)"
case_sel "draft (deferred, red) run only -> selected"   100  99 7 "$(mk "$rd")"
case_sel "draft run + newer ready run -> ready run"     110  99 7 "$(mk "$rd" "$rr")"

[ "$rc" -eq 0 ] || exit 1
echo "SELF-TEST OK: mirror_test.sh"
