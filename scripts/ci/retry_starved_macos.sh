#!/usr/bin/env bash
# Re-run the scripts-macos job when GitHub never assigned it a macOS runner (phase 659 R58).
# Called by .github/workflows/scripts-macos-retry.yml (workflow_run listener) after its 600 s pause.
#
# RETRY only on the starvation fingerprint, ALL of:
#   run conclusion cancelled; exactly 1 job named scripts-macos with runner_name null and no steps;
#   job completed >= 900 s after it was created; the run is the newest one of that workflow on its branch;
#   run_attempt < 3.
# A real failure or a timeout (runner assigned, steps ran) is never retried. Best effort: a gh error exits 0.
#
# Env: GH_TOKEN, REPO (owner/name), RUN_ID (digits), GH_BIN (optional, default gh; the self-test stubs it).
# Bash 3.2 portable; ISO timestamps are parsed by jq (fromdateiso8601), so no date(1) differences matter.
set -uo pipefail

GH_BIN="${GH_BIN:-gh}"
REPO="${REPO:-}"
RUN_ID="${RUN_ID:-}"
MIN_QUEUED_SECS=900
MAX_ATTEMPT=3

die() { echo "retry_starved_macos: $*" >&2; exit 2; }
[[ "$RUN_ID" =~ ^[0-9]+$ ]] || die "RUN_ID must be digits"
[[ "$REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "REPO must be owner/name"

# decide <run-json> <jobs-json> <newest-json>: prints RETRY or SKIP:<reason>. Pure (no gh, no network).
decide() {
  local run="$1" jobs="$2" newest="$3" v
  v="$(jq -nr --argjson run "$run" --argjson jobs "$jobs" --argjson newest "$newest" --argjson floor "$MIN_QUEUED_SECS" --argjson maxa "$MAX_ATTEMPT" '
    ($jobs.jobs // []) as $j
    | if $run.conclusion != "cancelled" then "SKIP:run conclusion is \($run.conclusion) not cancelled"
      elif ($j | length) != 1 then "SKIP:\($j | length) jobs, expected exactly 1"
      elif $j[0].name != "scripts-macos" then "SKIP:job is \($j[0].name) not scripts-macos"
      elif $j[0].runner_name != null then "SKIP:a runner was assigned"
      elif (($j[0].steps // []) | length) != 0 then "SKIP:the job ran steps"
      elif ((($j[0].completed_at // "") == "") or (($j[0].created_at // "") == "")) then "SKIP:job timestamps missing"
      elif (($j[0].completed_at | fromdateiso8601) - ($j[0].created_at | fromdateiso8601)) < $floor then "SKIP:queued under \($floor) s"
      elif (($newest.workflow_runs // [])[0].id // 0) != $run.id then "SKIP:a newer run exists on the branch"
      elif ($run.run_attempt // $maxa) >= $maxa then "SKIP:run_attempt \($run.run_attempt) is at the cap"
      else "RETRY" end' 2>/dev/null)" || v=""
  [ -n "$v" ] || v="SKIP:unreadable API data"
  printf '%s\n' "$v"
}


run="$("$GH_BIN" api "repos/$REPO/actions/runs/$RUN_ID" 2>/dev/null)" || { echo "retry_starved_macos: cannot read run $RUN_ID (continuing)."; exit 0; }
jobs="$("$GH_BIN" api "repos/$REPO/actions/runs/$RUN_ID/jobs" 2>/dev/null)" || { echo "retry_starved_macos: cannot read jobs of run $RUN_ID (continuing)."; exit 0; }
wf_id="$(printf '%s' "$run" | jq -r '.workflow_id // empty' 2>/dev/null)"
branch="$(printf '%s' "$run" | jq -r '.head_branch // empty' 2>/dev/null)"
[[ "$wf_id" =~ ^[0-9]+$ ]] && [ -n "$branch" ] || { echo "retry_starved_macos: run $RUN_ID has no workflow/branch (continuing)."; exit 0; }
newest="$("$GH_BIN" api -X GET "repos/$REPO/actions/workflows/$wf_id/runs" -f "branch=$branch" -f per_page=1 2>/dev/null)" || { echo "retry_starved_macos: cannot read newest run (continuing)."; exit 0; }

verdict="$(decide "$run" "$jobs" "$newest")"
echo "retry_starved_macos: run $RUN_ID -> $verdict"
[ "$verdict" = RETRY ] || exit 0

JOB_ID="$(printf '%s' "$jobs" | jq -r '.jobs[0].id // empty' 2>/dev/null)"
[[ "$JOB_ID" =~ ^[0-9]+$ ]] || { echo "retry_starved_macos: no job id (continuing)."; exit 0; }
"$GH_BIN" run rerun "$RUN_ID" --repo "$REPO" --job "$JOB_ID" >/dev/null 2>&1 \
  || echo "retry_starved_macos: re-run of job $JOB_ID not possible (continuing)."
exit 0
