#!/usr/bin/env bash
# Self-test of scripts/ci/report_dev_red.sh (phase 603 WP8) with a stubbed `gh`.
#   O1 red, no open issue -> create (label ci-dev-red), comment on the culprit PR
#   U1 red, issue open    -> edit + comment on THAT issue, no second issue
#   G1 green, issue open  -> comment + close; G2 green, none open -> nothing written
#   N1 red, commit has no PR -> issue title without "PR #", no pr comment
#   P1 parity job failed  -> ci-parity label created and added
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

# Stub gh: logs every call; behaviour comes from env: STUB_OPEN (issue numbers), STUB_PR, STUB_JOBS.
cat > "$tmp/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
case "$1 $2" in
  "issue list") printf '%s' "${STUB_OPEN:-}" ;;
  "api repos/"*) printf '%s' "${STUB_PR:-}" ;;
  "run view") printf '%s' "${STUB_JOBS:-- Integration tests (emulator)}" ;;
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
has "O1 comments on the culprit PR" "pr comment 226"
hasnt "O1 no parity label" "ci-parity"

r=$(run STUB_PR=226 STUB_OPEN="7")
has "U1 edits the open issue" "issue edit 7"
has "U1 comments on it" "issue comment 7"
hasnt "U1 opens no second issue" "issue create"

r=$(run RESULT=success STUB_OPEN="7 9")
has "G1 closes 7" "issue close 7"
has "G1 closes 9" "issue close 9"
has "G1 comments first" "issue comment 7"
hasnt "G1 creates nothing" "issue create"

r=$(run RESULT=success)
hasnt "G2 closes nothing" "issue close"
hasnt "G2 comments nothing" "issue comment"

r=$(run STUB_PR="")
has "N1 title has no PR" "--title dev red @ 0123456 --body"
hasnt "N1 no pr comment" "pr comment"

r=$(run STUB_PR=226 STUB_JOBS="- Parity ledger (host vs emulator)")
has "P1 parity label created" "label create ci-parity"
has "P1 parity label on the issue" "--label ci-parity"
r=$(run STUB_PR=226 STUB_OPEN=7 STUB_JOBS="- Parity ledger (host vs emulator)")
has "P1 parity label added on update" "issue edit 7 --repo o/r --title dev red @ 0123456 — PR #226 --add-label ci-parity"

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
