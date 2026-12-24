#!/usr/bin/env bash
# CI health report (phase 692 D9). One job in the `dev` push run keeps ONE open issue
# (label `ci-health`) and closes it when there is nothing to report:
#   slow    3 or more of the last 20 PR runs into dev took over 30 min (first attempt), with each
#           run's slowest job (a name from the fixed list below, never the run's own text)
#   rerun   PR runs of those 20 that went green only after a manual re-run
#   flaky   flows with a `ci-flaky` warning in 3 or more non-PR or promotion runs of the last 14 days
#   macos   the newest dev run of scripts-macos.yml with a result is red, or 5 runs in a row had none
# "PR runs" are runs of THIS workflow only: their job list has `Prove tests ran`, which the old
# workflow did not have (its runs would report a CI that no longer exists). A run where that job is
# `skipped` (docs-only, unrelated label) ran no tests: passed over, so it cannot hide slow ones.
# Fewer than 20 counted runs = neither PR section. The list is read newest first and stops after
# 5 runs in a row without the job (skipped ones neither add to that nor reset it). The flaky count applies
# the same mark to the check runs it already reads, so old runs never count there either.
# Reads the Actions / Checks API only (no artifacts). Any API error is a ::warning:: and exit 0:
# this job never turns a run red, and it never closes the issue on partial data.
#
# Env: GH_TOKEN, GH_REPO (owner/name); GH_BIN (gh, the self-test stubs it); CI_HEALTH_NOW (epoch
# seconds, self-test only). Token permissions: actions: read, checks: read, issues: write.
set -uo pipefail

GH="${GH_BIN:-gh}"
REPO="${GH_REPO:-}"
NOW="${CI_HEALTH_NOW:-$(date +%s)}"
LABEL="ci-health"
SLOW_MIN=30
SLOW_RUNS=3
FLAKY_RUNS=3
FLAKY_DAYS=14
PR_RUNS=20
NEW_MARK="Prove tests ran" # job name in pr-validate.yml (pinned by ci_health_test.sh)
OLD_STREAK=5
MAX_PAGES=20

bail() { echo "::warning::ci_health: $* - skipped, nothing changed."; exit 0; }

[[ "$REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || bail "GH_REPO must be owner/name"
[[ "$NOW" =~ ^[0-9]+$ ]] || bail "CI_HEALTH_NOW must be epoch seconds"

api() { "$GH" api "repos/$REPO/$1"; }
# <path with a query> <array key>: every page as one {"<key>": [...]}. Fails on any short read
# (an API error, too many pages, fewer items than total_count): the caller must not judge a part.
api_all() {
  local page=1 body n pages=""
  while :; do
    body="$(api "$1&page=$page")" || return 1
    n="$(jq -r --arg k "$2" '.[$k] | length' <<<"$body")" || return 1
    pages+="$body"$'\n'
    [ "$n" -eq 100 ] || break
    page=$((page + 1))
    [ "$page" -le "$MAX_PAGES" ] || return 1
  done
  jq -s -c --arg k "$2" '(.[0].total_count) as $total | [.[] | .[$k][]] | unique_by(.id)
    | if ($total | type) == "number" and length >= $total then {($k): .} else error("short read") end' <<<"$pages"
}
run_link() { printf 'https://github.com/%s/actions/runs/%s' "$REPO" "$1"; }

# Slowest job in a run's job list (JSON), as a name from the fixed list.
slowest_job() {
  jq -r '
    def seconds: (.completed_at | fromdateiso8601) - (.started_at | fromdateiso8601);
    def known:
      [ ["^Integration.*[(]host", "Flows on the host"], ["^Integration", "Integration tests (emulator)"],
        ["host", "Flows on the host"], ["^Patrol", "Patrol native E2E"], ["^Unit", "Unit tests"],
        ["^Golden", "Goldens"], ["APK", "APK build"], ["^Analyze", "Analyze"], ["guards", "Static guards"],
        ["^TZ sweep", "TZ sweep"], ["^Coverage", "Coverage"], ["^Selector", "Selector tests"],
        ["^Tests (actually )?ran|^Prove", "Test proof"] ];
    def name_of($n): first((known[] | . as $k | select($n | test($k[0])) | $k[1]), "other job");
    [.jobs[] | select(.started_at != null and .completed_at != null)]
    | max_by(seconds)
    | if . == null then "unknown"
      else name_of(.name) + " (" + (seconds / 60 | floor | tostring) + " min)"
      end' <<<"$1"
}

# ---- PR runs ----
runs="$(api "actions/workflows/pr-validate.yml/runs?event=pull_request&status=completed&per_page=100")" \
  || bail "cannot list PR runs"
# id, attempt, conclusion, minutes (of the listed attempt). The dev -> main promotion is not a PR run here.
last="$(jq -r --arg repo "$REPO" '
  [.workflow_runs[]
   | select(.conclusion == "success" or .conclusion == "failure")
   | select((.head_branch == "dev" and .head_repository.full_name == $repo) | not)]
  | .[]
  | [.id, .run_attempt, .conclusion,
     (((.updated_at | fromdateiso8601) - (.run_started_at | fromdateiso8601)) / 60 | floor)]
  | @tsv' <<<"$runs")" || bail "cannot read the PR run list"

slow_ids=()
slow_mins=()
slow_jobs=()
rerun_lines=""
total=0
old=0
while IFS=$'\t' read -r id attempt conclusion mins; do
  [ -n "$id" ] || continue
  [[ "$id" =~ ^[0-9]+$ && "$attempt" =~ ^[0-9]+$ ]] || bail "unexpected run fields"
  [ "$total" -lt "$PR_RUNS" ] && [ "$old" -lt "$OLD_STREAK" ] || break
  jobs="$(api "actions/runs/$id/attempts/1/jobs?per_page=100")" || bail "cannot read the jobs of run $id"
  mark="$(jq -r --arg mark "$NEW_MARK" \
    '[.jobs[] | select(.name == $mark) | .conclusion]
     | if length == 0 then "old" elif all(. == "skipped") then "skipped" else "counted" end' <<<"$jobs")" \
    || bail "cannot read the jobs of run $id"
  [ "$mark" != skipped ] || continue
  if [ "$mark" = old ]; then
    old=$((old + 1))
    continue
  fi
  old=0
  total=$((total + 1))
  if [ "$attempt" -gt 1 ]; then
    [ "$conclusion" = success ] && rerun_lines+="- $(run_link "$id") (attempt $attempt)"$'\n'
    one="$(api "actions/runs/$id/attempts/1")" || bail "cannot read attempt 1 of run $id"
    mins="$(jq -r '((.updated_at | fromdateiso8601) - (.run_started_at | fromdateiso8601)) / 60 | floor' <<<"$one")" \
      || bail "cannot read attempt 1 of run $id"
  fi
  if [ "$mins" -gt "$SLOW_MIN" ]; then
    job="$(slowest_job "$jobs")" || bail "cannot read the jobs of run $id"
    slow_ids+=("$id")
    slow_mins+=("$mins")
    slow_jobs+=("$job")
  fi
done <<<"$last"

slow_lines=""
if [ "$total" -lt "$PR_RUNS" ]; then
  echo "ci_health: $total of $PR_RUNS PR runs of this workflow so far; PR sections stay silent."
  rerun_lines=""
elif [ "${#slow_ids[@]}" -ge "$SLOW_RUNS" ]; then
  i=0
  while [ "$i" -lt "${#slow_ids[@]}" ]; do
    slow_lines+="- ${slow_mins[$i]} min, slowest: ${slow_jobs[$i]} - $(run_link "${slow_ids[$i]}")"$'\n'
    i=$((i + 1))
  done
fi

# ---- flaky flows ----
since="$(jq -nr --argjson now "$NOW" --argjson days "$FLAKY_DAYS" '($now - $days * 86400) | todate')" \
  || bail "cannot compute the window"
full="$(api_all "actions/workflows/pr-validate.yml/runs?status=completed&created=%3E%3D$since&per_page=100" workflow_runs)" \
  || bail "cannot list recent runs"
full_rows="$(jq -r --arg repo "$REPO" --arg since "$since" '
  .workflow_runs[]
  | select(.created_at >= $since and .conclusion != "cancelled" and .conclusion != "skipped")
  | select(.event != "pull_request" or (.head_branch == "dev" and .head_repository.full_name == $repo))
  | [.id, .head_sha] | @tsv' <<<"$full")" || bail "cannot read the recent run list"

pairs="" # "<flow> <run id>" per warning
while IFS=$'\t' read -r id sha; do
  [ -n "$id" ] || continue
  [[ "$id" =~ ^[0-9]+$ && "$sha" =~ ^[0-9a-f]{40}$ ]] || bail "unexpected run fields"
  checks="$(api_all "commits/$sha/check-runs?filter=all&per_page=100" check_runs)" || bail "cannot list checks of run $id"
  new="$(jq -r --arg run "/actions/runs/$id/" --arg mark "$NEW_MARK" \
    'any(.check_runs[]; .name == $mark and ((.details_url // "") | contains($run)))' <<<"$checks")" \
    || bail "cannot read checks of run $id"
  [ "$new" = true ] || continue
  job_ids="$(jq -r --arg run "/actions/runs/$id/" '
    .check_runs[]
    | select((.name | startswith("Integration")) and .output.annotations_count > 0
             and ((.details_url // "") | contains($run)))
    | .id' <<<"$checks")" || bail "cannot read checks of run $id"
  for job in $job_ids; do
    [[ "$job" =~ ^[0-9]+$ ]] || bail "unexpected check id"
    notes="$(api "check-runs/$job/annotations?per_page=100")" || bail "cannot read warnings of run $id"
    flows="$(jq -r '.[] | .message // "" | select(test("^ci-flaky: [A-Za-z0-9_]+_test[.]dart$")) | ltrimstr("ci-flaky: ")' <<<"$notes")" \
      || bail "cannot read warnings of run $id"
    for flow in $flows; do pairs+="$flow $id"$'\n'; done
  done
done <<<"$full_rows"

flaky_lines="$(printf '%s' "$pairs" | sort -u | awk -v min="$FLAKY_RUNS" '
  $1 != "" { n[$1]++ } END { for (f in n) if (n[f] >= min) printf "- %s: %d runs\n", f, n[f] }' | sort)"

# ---- macOS script check on dev (R20): the newest run with a result decides ----
mac_lines=""
no_result=0
mac="$(api "actions/workflows/scripts-macos.yml/runs?event=push&branch=dev&status=completed&per_page=5")" \
  || bail "cannot list the macOS runs"
mac_ids="$(jq -r '.workflow_runs[].id' <<<"$mac")" || bail "cannot read the macOS run list"
for id in $mac_ids; do
  [[ "$id" =~ ^[0-9]+$ ]] || bail "unexpected run fields"
  jobs="$(api "actions/runs/$id/jobs?per_page=1")" || bail "cannot read the jobs of run $id"
  result="$(jq -r '.jobs[0].conclusion // "none"' <<<"$jobs")" || bail "cannot read the jobs of run $id"
  case "$result" in
    success) no_result=0; break ;;
    failure | timed_out) mac_lines="- red: $(run_link "$id")"$'\n'; no_result=0; break ;;
    *) no_result=$((no_result + 1)) ;; # cancelled: no machine, or a newer merge replaced it
  esac
done
[ "$no_result" -lt 5 ] || mac_lines="- no result in the last 5 runs: re-run the newest by hand"$'\n'

# ---- the issue ----
body=""
if [ -n "$slow_lines" ]; then
  body+="## PR runs over $SLOW_MIN min (${#slow_ids[@]} of the last $total)"$'\n'"$slow_lines"$'\n'
fi
if [ -n "$rerun_lines" ]; then
  body+="## Green only after a manual re-run (last $total PR runs)"$'\n'"$rerun_lines"$'\n'
fi
if [ -n "$flaky_lines" ]; then
  body+="## Flaky flows ($FLAKY_RUNS or more runs in $FLAKY_DAYS days: must be fixed)"$'\n'"$flaky_lines"$'\n'
fi
if [ -n "$mac_lines" ]; then
  body+="## macOS script check on dev"$'\n'"$mac_lines"$'\n'
fi

open="$("$GH" issue list --repo "$REPO" --label "$LABEL" --state open --json number --jq 'map(.number) | join(" ")')" \
  || bail "cannot list issues"
first="$(printf '%s' "$open" | awk '{print $1}')"

if [ -z "$body" ]; then
  for n in $open; do
    "$GH" issue close "$n" --repo "$REPO" --comment "Nothing to report any more. Closing." || bail "cannot close issue #$n"
  done
  echo "ci_health: nothing to report."
  exit 0
fi

body+="Updated by every push to \`dev\`; closes itself when there is nothing to report."
if [ -n "$first" ]; then
  "$GH" issue edit "$first" --repo "$REPO" --body "$body" || bail "cannot update issue #$first"
else
  "$GH" label create "$LABEL" --repo "$REPO" --force --color FBCA04 --description "CI is slow or flaky" >/dev/null \
    || bail "cannot create the label"
  "$GH" issue create --repo "$REPO" --title "$LABEL" --body "$body" --label "$LABEL" || bail "cannot create the issue"
fi
