#!/usr/bin/env bash
# Self-test of scripts/ci/report_dev_red.sh (phase 603 WP8) with a stubbed `gh`.
#   O1 red, no open issue -> create (label ci-dev-red), comment on the culprit PR
#   U1 red, issue open    -> edit + comment on THAT issue, no second issue
#   G1 green at the CURRENT head, issue open -> comment + close; G2 green, none open -> nothing written
#   G3 green at a STALE sha (not the branch head) / head unreadable -> nothing closed (audit 9)
#   A1 PR comment goes through the issues API, never `gh pr comment` (audit 12: pull-requests: read)
#   R1 new issue + RERUN_PROMOTION_GATE=1 + completed promotion run -> ONLY its ci-gate job is re-run (audit 10)
#   R2 fork decoys: a fork PR named dev / a fork run with the same SHA / another workflow is never re-run (cycle 2)
#   F1 culprit PR = merged into the branch only (audit 15)
#   N1 red, commit has no PR -> issue title without "PR #", no pr comment
#   P1 parity job failed -> never listed, no ci-parity label (report only); a real failing job still is
#   P2 the exclusion keys on the job-name prefix `Parity ledger`: the workflow's parity job name must still start with it
#   Q1 REPORT_KIND=parity: red -> ci-parity issue (own label, never ci-dev-red, no culprit PR, no gate re-run);
#      update in place; green -> close; main / bad kind -> exit 2
#   M1 main red           -> label ci-main-red   C1 cancelled -> no gh call at all
#   V1 bad SHA / branch   -> exit 2, no gh call
# Prints `SELF-TEST OK: report_dev_red_test.sh` on success.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$(cd "$here/../ci" && pwd)/report_dev_red.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; rc=1; }
has() { if grep -qF -- "$2" "$tmp/calls"; then pass "$1"; else fail "$1 (missing: $2)"; fi; }
hasnt() { if grep -qF -- "$2" "$tmp/calls"; then fail "$1 (unexpected: $2)"; else pass "$1"; fi; }

# Stub gh: logs every call; behaviour comes from env: STUB_OPEN (issue numbers), STUB_PR, STUB_JOBS,
# STUB_HEAD (current branch head sha), STUB_PROMO_SHA / STUB_PROMO_RUN / STUB_GATEJOB (promotion PR run).
cat > "$tmp/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
case "$1 $2" in
  "issue list") # STUB_ISSUES_JSON = fixture run through the script's own --jq filter; else STUB_OPEN verbatim
    if [ -n "${STUB_ISSUES_JSON:-}" ]; then jq -r "$(sed 's/.*--jq //' <<<"$*")" <<<"$STUB_ISSUES_JSON"; else printf '%s' "${STUB_OPEN:-}"; fi ;;
  "api repos/o/r/commits/dev" | "api repos/o/r/commits/main") printf '%s' "${STUB_HEAD:-}" ;;
  "api repos/o/r/actions/runs"*) # real jq over a fixture: the script's own filter is what is under test
    runs='[]'
    [ -n "${STUB_FORK_RUN:-}" ] && runs=$(jq -c --arg id "$STUB_FORK_RUN" '. + [{id:($id|tonumber),path:".github/workflows/pr-validate.yml",status:"completed",head_repository:{full_name:"evil/r"}}]' <<<"$runs")
    [ -n "${STUB_PROMO_RUN:-}" ] && runs=$(jq -c --arg id "$STUB_PROMO_RUN" '. + [{id:($id|tonumber),path:".github/workflows/pr-validate.yml",status:"completed",head_repository:{full_name:"o/r"}}]' <<<"$runs")
    [ -n "${STUB_OTHERWF_RUN:-}" ] && runs=$(jq -c --arg id "$STUB_OTHERWF_RUN" '. + [{id:($id|tonumber),path:".github/workflows/other.yml",status:"completed",head_repository:{full_name:"o/r"}}]' <<<"$runs")
    [ -n "${STUB_INPROG_RUN:-}" ] && runs=$(jq -c --arg id "$STUB_INPROG_RUN" '. + [{id:($id|tonumber),path:".github/workflows/pr-validate.yml",status:"in_progress",head_repository:{full_name:"o/r"}}]' <<<"$runs")
    jq -r "$(sed 's/.*--jq //' <<<"$*")" <<<"{\"workflow_runs\":$runs}" ;;
  "api repos/"*) printf '%s' "${STUB_PR:-}" ;;
  "pr list") # fixture: optional fork PR (STUB_FORK_PR_SHA, listed first) + same-repo PR (STUB_PROMO_SHA)
    prs='[]'
    [ -n "${STUB_FORK_PR_SHA:-}" ] && prs=$(jq -c --arg s "$STUB_FORK_PR_SHA" '. + [{headRefOid:$s,isCrossRepository:true}]' <<<"$prs")
    [ -n "${STUB_PROMO_SHA:-}" ] && prs=$(jq -c --arg s "$STUB_PROMO_SHA" '. + [{headRefOid:$s,isCrossRepository:false}]' <<<"$prs")
    jq -r "$(sed 's/.*--jq //' <<<"$*")" <<<"$prs" ;;
  "run rerun") ;;
  "run view") case "$*" in *ci-gate*) printf '%s' "${STUB_GATEJOB:-}" ;; *) if [ -n "${STUB_JOBS_JSON:-}" ]; then jq -r "$(sed 's/.*--jq //' <<<"$*")" <<<"$STUB_JOBS_JSON"; else printf '%s' "${STUB_JOBS:-- Integration tests (emulator)}"; fi ;; esac ;;
esac
exit 0
STUB
chmod +x "$tmp/gh"

SHA=0123456789abcdef0123456789abcdef01234567
run() { # run <env assignments...>; fresh log, always the stub
  : > "$tmp/calls"
  env STUB_LOG="$tmp/calls" GH_BIN="$tmp/gh" GH_REPO=o/r BRANCH=dev SHA=$SHA RESULT=failure RUN_ID=42 "$@" bash "$script" >"$tmp/out" 2>&1
  echo $?
}

r=$(run STUB_PR=226)
[ "$r" = 0 ] && pass "O1 exit 0" || fail "O1 exit $r"
has "O1 creates the issue" "issue create --repo o/r --title dev red @ 0123456 — PR #226"
has "O1 label ci-dev-red" "--label ci-dev-red"
has "O1 comments on the culprit PR via the issues API" "api repos/o/r/issues/226/comments"
hasnt "A1 never gh pr comment" "pr comment"
has "F1 culprit lookup keeps merged PRs into the branch only" 'merged_at != null and .base.ref == "dev"'
hasnt "O1 no parity label" "ci-parity"

r=$(run STUB_PR=226 STUB_OPEN="7")
has "U1 edits the open issue" "issue edit 7"
has "U1 comments on it" "issue comment 7"
hasnt "U1 opens no second issue" "issue create"

r=$(run RESULT=success STUB_OPEN="7 9" STUB_HEAD=$SHA)
has "G1 closes 7" "issue close 7"
has "G1 closes 9" "issue close 9"
has "G1 comments first" "issue comment 7"
hasnt "G1 creates nothing" "issue create"

r=$(run RESULT=success STUB_HEAD=$SHA)
hasnt "G2 closes nothing" "issue close"
hasnt "G2 comments nothing" "issue comment"

r=$(run RESULT=success STUB_OPEN="7" STUB_HEAD=ffffffffffffffffffffffffffffffffffffffff)
[ "$r" = 0 ] && pass "G3 stale green exit 0" || fail "G3 stale green exit $r"
hasnt "G3 stale green: no close" "issue close"
hasnt "G3 stale green: no comment" "issue comment"
has "G3 asked for the branch head" "api repos/o/r/commits/dev"
r=$(run RESULT=success STUB_OPEN="7" STUB_HEAD="")
hasnt "G3 head unreadable: no close" "issue close"
r=$(run RESULT=success STUB_OPEN="7" STUB_HEAD=$SHA)
has "G3 control: head green closes" "issue close 7"

r=$(run STUB_PR="")
has "N1 title has no PR" "--title dev red @ 0123456 --body"
hasnt "N1 no pr comment" "issues/"
hasnt "R1 no rerun by default" "run rerun"

# R1: opt-in re-run of the promotion PR's ci-gate, only for a NEWLY opened issue.
P=1111111111111111111111111111111111111111
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_PROMO_RUN=555 STUB_GATEJOB=777)
has "R1 re-runs ONLY the ci-gate job" "run rerun 555 --repo o/r --job 777"
hasnt "R1 never --failed / the whole run" "--failed"
r=$(run STUB_PR=226 STUB_PROMO_SHA=$P STUB_PROMO_RUN=555 STUB_GATEJOB=777)
hasnt "R1 off without RERUN_PROMOTION_GATE" "run rerun"
r=$(run STUB_PR=226 STUB_OPEN=7 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_PROMO_RUN=555 STUB_GATEJOB=777)
hasnt "R1 updating an existing issue: no re-run" "run rerun"
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA="" STUB_PROMO_RUN=555 STUB_GATEJOB=777)
hasnt "R1 no open promotion PR: no re-run" "run rerun"
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_PROMO_RUN="" STUB_GATEJOB=777)
hasnt "R1 promotion run not completed / none: no re-run" "run rerun"
r=$(run BRANCH=main STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_PROMO_RUN=555 STUB_GATEJOB=777)
hasnt "R1 main red never re-runs the promotion gate" "run rerun"

# R2 (audit cycle 2): fork decoys. `--head dev` matches a fork PR from a branch named dev, and a fork run can
# carry the same head SHA + branch name; only the same-repo PR / same-repo run of the PR workflow may be re-run.
F=2222222222222222222222222222222222222222
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_FORK_PR_SHA=$P STUB_PROMO_RUN=555 STUB_GATEJOB=777)
hasnt "R2 a fork PR named dev is ignored: no re-run" "run rerun"
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_FORK_PR_SHA=$F STUB_PROMO_SHA=$P STUB_PROMO_RUN=555 STUB_GATEJOB=777)
has "R2 fork PR listed first: the same-repo PR's run is re-run" "run rerun 555 --repo o/r --job 777"
has "R2 runs looked up by the same-repo PR's SHA" "head_sha=$P"
hasnt "R2 never the fork PR's SHA" "head_sha=$F"
has "R2 PR lookup is base main" "pr list --repo o/r --base main --head dev"
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_FORK_RUN=666 STUB_GATEJOB=777)
hasnt "R2 a fork run with the same SHA is ignored: no re-run" "run rerun"
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_FORK_RUN=666 STUB_PROMO_RUN=555 STUB_GATEJOB=777)
has "R2 fork run listed first: the same-repo run is re-run" "run rerun 555 --repo o/r --job 777"
hasnt "R2 never the fork run" "run rerun 666"
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_OTHERWF_RUN=444 STUB_GATEJOB=777)
hasnt "R2 another workflow's run is ignored" "run rerun"
r=$(run STUB_PR=226 RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_INPROG_RUN=333 STUB_GATEJOB=777)
hasnt "R2 an in-progress run is ignored" "run rerun"

PJ='{"jobs":[{"name":"Parity ledger (host vs emulator)","conclusion":"failure"},{"name":"Integration tests (host, fake clock, shard 1/2)","conclusion":"failure"}]}'
r=$(run STUB_PR=226 STUB_JOBS_JSON="$PJ")
hasnt "P1 parity job is never listed as failing" "- Parity ledger"
hasnt "P1 no parity label" "ci-parity"
has "P1 a real failing job is still listed" "Integration tests (host, fake clock, shard 1/2)"
r=$(run STUB_PR=226 STUB_OPEN=7 STUB_JOBS_JSON="$PJ")
hasnt "P1 update: no parity label" "ci-parity"

# P2: renaming the parity job without updating the reporter's `startswith("Parity ledger")` exclusion must break here.
wf="$(cd "$here/../.." && pwd)/.github/workflows/pr-validate.yml"
pname="$(awk '/^  parity-check:/{f=1;next} f&&/^    name:/{sub(/^    name: */,"");print;exit}' "$wf")"
case "$pname" in "Parity ledger"*) pass "P2 workflow parity job name starts with 'Parity ledger' ($pname)" ;; *) fail "P2 parity job name '$pname' no longer starts with 'Parity ledger'" ;; esac
grep -qF 'startswith("Parity ledger")' "$script" && pass "P2 reporter excludes by the 'Parity ledger' prefix" || fail "P2 reporter exclusion prefix changed"
PJ2='{"jobs":[{"name":"Parity ledger renamed","conclusion":"failure"}]}'
r=$(run STUB_PR=226 STUB_JOBS_JSON="$(jq -c --arg n "$pname" '.jobs[0].name=$n' <<<"$PJ2")")
hasnt "P2 a job named like the workflow's parity job is never listed" "- $pname"

# Q1: the parity report (dev only) has its OWN issue and never touches ci-dev-red / the promotion gate.
r=$(run REPORT_KIND=parity)
[ "$r" = 0 ] && pass "Q1 exit 0" || fail "Q1 exit $r"
has "Q1 opens a ci-parity issue" "issue create --repo o/r --title dev parity mismatch @ 0123456"
has "Q1 label ci-parity" "--label ci-parity"
hasnt "Q1 never the ci-dev-red label on create" "--label ci-dev-red"
has "Q1 lists open issues of the parity label only" "issue list --repo o/r --label ci-parity"
hasnt "Q1 never lists ci-dev-red issues" "--label ci-dev-red"
hasnt "Q1 no culprit PR lookup / comment" "commits/$SHA/pulls"
r=$(run REPORT_KIND=parity STUB_OPEN=7)
has "Q1 update: edits the open parity issue" "issue edit 7"
hasnt "Q1 update: no second issue" "issue create"
r=$(run REPORT_KIND=parity RERUN_PROMOTION_GATE=1 STUB_PROMO_SHA=$P STUB_PROMO_RUN=555 STUB_GATEJOB=777)
hasnt "Q1 never re-runs the promotion gate" "run rerun"
r=$(run REPORT_KIND=parity RESULT=success STUB_OPEN=7 STUB_HEAD=$SHA)
has "Q1 clean ledger closes the parity issue" "issue close 7"
# Q3 (audit 17): in parity mode an issue that also carries ci-dev-red is never closed / edited.
both='[{"number":7,"labels":[{"name":"ci-parity"},{"name":"ci-dev-red"}]},{"number":9,"labels":[{"name":"ci-parity"}]}]'
r=$(run REPORT_KIND=parity RESULT=success STUB_ISSUES_JSON="$both" STUB_HEAD=$SHA)
has "Q3 clean ledger closes the parity-only issue" "issue close 9"
hasnt "Q3 clean ledger never closes the ci-dev-red issue" "issue close 7"
hasnt "Q3 clean ledger never comments on the ci-dev-red issue" "issue comment 7"
r=$(run REPORT_KIND=parity STUB_ISSUES_JSON='[{"number":7,"labels":[{"name":"ci-parity"},{"name":"ci-dev-red"}]}]')
hasnt "Q3 mismatch never edits the ci-dev-red issue" "issue edit 7"
has "Q3 mismatch with only a ci-dev-red twin opens a fresh parity issue" "issue create --repo o/r --title dev parity mismatch @ 0123456"
r=$(run REPORT_KIND=parity PARITY_STATUS=unknown)
has "Q4 crashed ledger (unknown) opens a labelled parity issue" "issue create --repo o/r --title dev parity ledger crashed (unknown) @ 0123456"
has "Q4 crashed ledger uses the ci-parity label" "--label ci-parity"
hasnt "Q4 crashed ledger never uses ci-dev-red" "--label ci-dev-red"
r=$(run REPORT_KIND=parity BRANCH=main); { [ "$r" = 2 ] && [ ! -s "$tmp/calls" ]; } && pass "Q1 parity on main refused" || fail "Q1 parity on main ($r)"
r=$(run REPORT_KIND=bogus); { [ "$r" = 2 ] && [ ! -s "$tmp/calls" ]; } && pass "Q1 bad kind refused" || fail "Q1 bad kind ($r)"
# Q2: the workflow wires the reporter on dev pushes only, off the gate path.
grep -qE '^  parity-report:' "$wf" && pass "Q2 parity-report job present" || fail "Q2 parity-report job missing"
if awk '/^  ci-gate:/{f=1;next} /^  [a-z-]+:$/{f=0} f&&/needs:.*parity/{bad=1} END{exit !bad}' "$wf"; then fail "Q2 ci-gate needs a parity job"; else pass "Q2 ci-gate does not need a parity job"; fi

r=$(run BRANCH=main STUB_PR=5)
has "M1 main label" "--label ci-main-red"
hasnt "M1 never the dev label" "--label ci-dev-red"

r=$(run RESULT=cancelled)
[ "$r" = 0 ] && [ ! -s "$tmp/calls" ] && pass "C1 cancelled = no gh call" || fail "C1 (exit $r, calls: $(cat "$tmp/calls"))"

r=$(run SHA=zzz); { [ "$r" = 2 ] && [ ! -s "$tmp/calls" ]; } && pass "V1 bad sha" || fail "V1 bad sha ($r)"
r=$(run BRANCH=feat/x); { [ "$r" = 2 ] && [ ! -s "$tmp/calls" ]; } && pass "V1 bad branch" || fail "V1 bad branch ($r)"
r=$(run RUN_ID=4x2); { [ "$r" = 2 ] && [ ! -s "$tmp/calls" ]; } && pass "V1 bad run id" || fail "V1 bad run id ($r)"

[ "$rc" = 0 ] && echo "SELF-TEST OK: report_dev_red_test.sh"
exit "$rc"
