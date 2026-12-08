#!/usr/bin/env bash
# Red-branch reporter (phase 603 WP8; design: phase 598 "Culprit report").
# A red FULL run on `dev` (push, or the nightly) or on `main` (nightly) opens or updates ONE
# GitHub issue; the next green run on the same branch comments on it and closes it.
#
#   dev  -> label ci-dev-red  (an open one blocks the promotion PR's ci-gate; docs/ci/README.md#dev-red-report)
#   main -> label ci-main-red (informational; never blocks anything)
#   The host-vs-emulator `parity-check` job is never listed as a failing job (it is excluded by its
#   `Parity ledger` name prefix; pinned in report_dev_red_test.sh P2). Its verdict has its OWN issue:
#   REPORT_KIND=parity (dev only) -> label ci-parity, same open/update/close logic, but no culprit PR,
#   no promotion-gate re-run, and ci-dev-red / the promotion gate never see it.
#
# Env (all required unless noted):
#   GH_TOKEN, GH_REPO  gh authentication and target repo
#   BRANCH             dev | main
#   SHA                the commit that was tested (40 hex)
#   RESULT             success | failure   (anything else = no-op: a cancelled run proves nothing)
#   RUN_ID             the full run that decided it (digits)
#   REPORT_KIND        (optional) `parity` = report the host-vs-emulator ledger (RESULT failure = mismatch,
#                      success = clean) under the `ci-parity` label; BRANCH must be dev. Unset = the red-branch report.
#   GH_BIN             (optional) the gh executable, default `gh`; the self-test stubs it
#   RERUN_PROMOTION_GATE  (optional) `1` = after OPENING a new ci-dev-red issue, re-run the ci-gate job of the
#                      open dev -> main PR's pr-validate run, so its green gate does not go stale. Needs
#                      actions: write; only the pr-validate dev-red-report job sets it (nightly does not).
# Never prints tokens. Titles/bodies are built from validated values only.
set -euo pipefail

GH="${GH_BIN:-gh}"
BRANCH="${BRANCH:-}"
SHA="${SHA:-}"
RESULT="${RESULT:-}"
RUN_ID="${RUN_ID:-}"
REPO="${GH_REPO:-}"

die() { echo "report_dev_red: $*" >&2; exit 2; }

REPORT_KIND="${REPORT_KIND:-}"
case "$BRANCH" in
  dev) label="ci-dev-red" ;;
  main) label="ci-main-red" ;;
  *) die "BRANCH must be dev or main (got '$BRANCH')" ;;
esac
case "$REPORT_KIND" in
  "") ;;
  parity) [ "$BRANCH" = dev ] || die "REPORT_KIND=parity is dev only"; label="ci-parity" ;;
  *) die "REPORT_KIND must be empty or parity (got '$REPORT_KIND')" ;;
esac
[[ "$SHA" =~ ^[0-9a-f]{40}$ ]] || die "SHA must be 40 hex chars"
[[ "$RUN_ID" =~ ^[0-9]+$ ]] || die "RUN_ID must be digits"
[[ "$REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "GH_REPO must be owner/name"
case "$RESULT" in
  success | failure) ;;
  *) echo "report_dev_red: result '$RESULT' proves nothing (cancelled/skipped); no-op."; exit 0 ;;
esac

short="${SHA:0:7}"
run_url="https://github.com/$REPO/actions/runs/$RUN_ID"

# Open issues carrying the branch label, space-separated numbers (may be empty).
# Parity mode (audit 17): an issue that ALSO carries `ci-dev-red` is the promotion-blocking one - never touch it.
if [ "$REPORT_KIND" = parity ]; then
  open_issues="$("$GH" issue list --repo "$REPO" --label "$label" --state open --json number,labels --jq 'map(select(([.labels[].name] | index("ci-dev-red")) | not) | .number) | join(" ")')"
else
  open_issues="$("$GH" issue list --repo "$REPO" --label "$label" --state open --json number --jq 'map(.number) | join(" ")')"
fi

if [ "$RESULT" = success ]; then
  # A green result only proves the branch is green if it is for the branch's CURRENT head: a stale
  # (older) green run finishing late must not close the issue a newer red run opened. API failure
  # or any other head = do nothing (fail closed).
  head_sha="$("$GH" api "repos/$REPO/commits/$BRANCH" --jq .sha 2>/dev/null || true)"
  if [ "$head_sha" != "$SHA" ]; then
    echo "report_dev_red: green at $short is not the current $BRANCH head; leaving the issue(s) alone."
    exit 0
  fi
  for n in $open_issues; do
    "$GH" issue comment "$n" --repo "$REPO" --body "Green again at \`$short\` on \`$BRANCH\`: $run_url. Closing."
    "$GH" issue close "$n" --repo "$REPO"
  done
  exit 0
fi

# ---- red ----
if [ "$REPORT_KIND" = parity ]; then
  # Host-vs-emulator mismatch: one non-blocking issue, updated in place. No culprit PR, no gate re-run.
  title="dev parity mismatch @ $short"
  what="found a mismatch"
  if [ "${PARITY_STATUS:-}" = unknown ]; then
    title="dev parity ledger crashed (unknown) @ $short"; what="crashed (status unknown)"
  fi
  body="$(printf 'The host-vs-emulator parity ledger '"$what"' at `%s` on `%s`.\n\nRun: %s\n\nOpen the `Parity ledger` job summary and the `parity-ledger` artifact. Report only: this never blocks the promotion gate. It closes itself on the next clean ledger on `%s`.' \
    "$short" "$BRANCH" "$run_url" "$BRANCH")"
  "$GH" label create "$label" --repo "$REPO" --force --color FBCA04 --description "Host vs emulator parity mismatch on $BRANCH (report only)" >/dev/null
  first="$(printf '%s' "$open_issues" | awk '{print $1}')"
  if [ -n "$first" ]; then
    "$GH" issue edit "$first" --repo "$REPO" --title "$title"
    "$GH" issue comment "$first" --repo "$REPO" --body "$body"
  else
    "$GH" issue create --repo "$REPO" --title "$title" --body "$body" --label "$label"
  fi
  exit 0
fi

# Culprit PR = the PR that merged this commit (none for a direct/no-PR commit).
# Only a PR that was MERGED into this branch counts (an open PR on the same commit is not a culprit).
pr="$("$GH" api "repos/$REPO/commits/$SHA/pulls" \
  --jq "[.[] | select(.merged_at != null and .base.ref == \"$BRANCH\")][0].number // empty" 2>/dev/null || true)"
[[ -z "$pr" || "$pr" =~ ^[0-9]+$ ]] || pr=""

failed="$("$GH" run view "$RUN_ID" --repo "$REPO" --json jobs \
  --jq '[.jobs[] | select(.conclusion == "failure" and (.name | startswith("Parity ledger") | not)) | .name] | map("- " + .) | join("\n")' 2>/dev/null || true)"
[ -n "$failed" ] || failed="- (failing jobs not resolvable; open the run)"

title="$BRANCH red @ $short"
culprit="none (no PR resolved)"
if [ -n "$pr" ]; then title="$title — PR #$pr"; culprit="#$pr"; fi
body="$(printf 'Full run on `%s` is red at `%s`.\n\nRun: %s\n\nFailing jobs:\n%s\n\nCulprit PR: %s\n\nFix forward or revert the same day. This issue closes itself on the next green full run on `%s`.' \
  "$BRANCH" "$short" "$run_url" "$failed" "$culprit" "$BRANCH")"

"$GH" label create "$label" --repo "$REPO" --force --color B60205 --description "Full run on $BRANCH is red" >/dev/null

first="$(printf '%s' "$open_issues" | awk '{print $1}')"
if [ -n "$first" ]; then
  # One issue per branch: update it in place, the newest failure wins.
  edit=("$GH" issue edit "$first" --repo "$REPO" --title "$title")
  "${edit[@]}"
  "$GH" issue comment "$first" --repo "$REPO" --body "$body"
  issue_ref="#$first"
else
  create=("$GH" issue create --repo "$REPO" --title "$title" --body "$body" --label "$label")
  "${create[@]}"
  issue_ref="the new issue"
  new_issue=1
fi

if [ -n "$pr" ]; then
  # Issues API (issues: write), not `gh pr comment` (GraphQL, needs pull-requests: write).
  "$GH" api "repos/$REPO/issues/$pr/comments" -f body="\`$BRANCH\` went red at \`$short\` after this PR merged ($run_url). Tracked in $issue_ref." >/dev/null
fi

# A NEW ci-dev-red issue blocks the open promotion PR's ci-gate, but a gate that already ran green is
# stale: re-run just that job (never the whole run). Best effort; opt-in (needs actions: write).
if [ "${new_issue:-0}" = 1 ] && [ "$BRANCH" = dev ] && [ "${RERUN_PROMOTION_GATE:-}" = 1 ]; then
  # Same-repo PR only: `--head dev` matches by branch NAME, so a fork PR from a branch called `dev` would match too.
  psha="$("$GH" pr list --repo "$REPO" --base main --head dev --state open --json headRefOid,isCrossRepository \
    --jq '[.[] | select(.isCrossRepository == false)] | .[0].headRefOid // empty' 2>/dev/null || true)"
  if [[ "$psha" =~ ^[0-9a-f]{40}$ ]]; then
    # The PR workflow's newest completed run for that SHA from THIS repo (a fork run can carry the same SHA + branch name).
    # REPO is validated above, so interpolating it into the jq program is safe.
    prun="$("$GH" api "repos/$REPO/actions/runs?head_sha=$psha&event=pull_request&per_page=100" \
      --jq '[.workflow_runs[] | select(.path == ".github/workflows/pr-validate.yml" and .head_repository.full_name == "'"$REPO"'" and .status == "completed")] | .[0].id // empty' 2>/dev/null || true)"
    if [[ "$prun" =~ ^[0-9]+$ ]]; then
      pjob="$("$GH" run view "$prun" --repo "$REPO" --json jobs --jq '.jobs[] | select(.name == "ci-gate") | .databaseId' 2>/dev/null || true)"
      if [[ "$pjob" =~ ^[0-9]+$ ]]; then
        "$GH" run rerun "$prun" --repo "$REPO" --job "$pjob" >/dev/null 2>&1 || echo "report_dev_red: ci-gate re-run of run $prun not possible (continuing)."
      fi
    fi
  fi
fi
