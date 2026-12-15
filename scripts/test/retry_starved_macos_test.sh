#!/usr/bin/env bash
# Self-test of scripts/ci/retry_starved_macos.sh (phase 659 R58) with a stubbed `gh` and inline JSON fixtures.
#   F1 starved (null runner, 0 steps, cancelled 17 min after creation) -> RETRY, `run rerun ... --job <id>`
#   F2 timeout (runner + steps)        -> SKIP      F3 failure                   -> SKIP
#   F4 cancelled while queued 3 min    -> SKIP      F5 a newer run on the branch -> SKIP
#   F6 run_attempt == 3                -> SKIP      F7 rerun errors              -> exit 0
# Prints `SELF-TEST OK: retry_starved_macos_test.sh` on success. SCRIPT overrides the subject (used to falsify).
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="${SCRIPT:-$(cd "$here/../ci" && pwd)/retry_starved_macos.sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/retry_starved.XXXXXX")"; trap 'rm -rf "$tmp"' EXIT
rc=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; rc=1; }
has() { if grep -qF -- "$2" "$tmp/calls"; then pass "$1"; else fail "$1 (missing: $2)"; fi; }
hasnt() { if grep -qF -- "$2" "$tmp/calls"; then fail "$1 (unexpected: $2)"; else pass "$1"; fi; }

# Stub gh: logs every call; the three read endpoints answer from STUB_RUN / STUB_JOBS / STUB_NEWEST; `run rerun` exits STUB_RERUN_RC.
cat > "$tmp/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
case "$*" in
  "run rerun"*) [ "${STUB_RERUN_RC:-0}" = 0 ] || { echo "HTTP 403" >&2; exit 1; } ;;
  *"/actions/workflows/"*) printf '%s' "$STUB_NEWEST" ;;
  *"/jobs"*) printf '%s' "$STUB_JOBS" ;;
  *"/actions/runs/"*) printf '%s' "$STUB_RUN" ;;
esac
exit 0
STUB
chmod +x "$tmp/gh"

# Fixture builders: run <conclusion> <attempt>; jobs <runner> <steps> <created> <completed>; newest <id>.
mk_run() { printf '{"id":42,"workflow_id":7,"head_branch":"feat/x","conclusion":"%s","run_attempt":%s}' "$1" "$2"; }
mk_jobs() { printf '{"jobs":[{"id":99,"name":"scripts-macos","runner_name":%s,"steps":%s,"created_at":"%s","completed_at":"%s"}]}' "$1" "$2" "$3" "$4"; }
mk_newest() { printf '{"workflow_runs":[{"id":%s}]}' "$1"; }
STEP='[{"name":"Checkout","number":1}]'
C=2026-12-14T10:00:00Z
LATE=2026-12-14T10:17:00Z    # 1020 s after creation
EARLY=2026-12-14T10:03:00Z   # 180 s after creation

go() { # go <run> <jobs> <newest> [extra env...]; fresh log, always the stub; prints the exit status
  local r="$1" j="$2" n="$3"; shift 3
  : > "$tmp/calls"
  env STUB_LOG="$tmp/calls" GH_BIN="$tmp/gh" REPO=o/r RUN_ID=42 STUB_RUN="$r" STUB_JOBS="$j" STUB_NEWEST="$n" "$@" bash "$script" >"$tmp/out" 2>&1
  echo $?
}

r=$(go "$(mk_run cancelled 1)" "$(mk_jobs null '[]' $C $LATE)" "$(mk_newest 42)")
[ "$r" = 0 ] && pass "F1 exit 0" || fail "F1 exit $r"
has "F1 starved -> RETRY re-runs ONLY the job" "run rerun 42 --repo o/r --job 99"
hasnt "F1 never --failed / whole run" "--failed"

r=$(go "$(mk_run cancelled 1)" "$(mk_jobs '"GitHub Actions 5"' "$STEP" $C 2026-12-14T10:30:00Z)" "$(mk_newest 42)")
[ "$r" = 0 ] && pass "F2 exit 0" || fail "F2 exit $r"
hasnt "F2 timeout (runner + steps) -> SKIP" "run rerun"

r=$(go "$(mk_run failure 1)" "$(mk_jobs null '[]' $C $LATE)" "$(mk_newest 42)")
[ "$r" = 0 ] && pass "F3 exit 0" || fail "F3 exit $r"
hasnt "F3 failure -> SKIP" "run rerun"

r=$(go "$(mk_run cancelled 1)" "$(mk_jobs null '[]' $C $EARLY)" "$(mk_newest 42)")
[ "$r" = 0 ] && pass "F4 exit 0" || fail "F4 exit $r"
hasnt "F4 cancelled after 3 min queued -> SKIP" "run rerun"

r=$(go "$(mk_run cancelled 1)" "$(mk_jobs null '[]' $C $LATE)" "$(mk_newest 43)")
[ "$r" = 0 ] && pass "F5 exit 0" || fail "F5 exit $r"
hasnt "F5 newer run on the branch -> SKIP" "run rerun"

r=$(go "$(mk_run cancelled 3)" "$(mk_jobs null '[]' $C $LATE)" "$(mk_newest 42)")
[ "$r" = 0 ] && pass "F6 exit 0" || fail "F6 exit $r"
hasnt "F6 run_attempt 3 -> SKIP" "run rerun"

r=$(go "$(mk_run cancelled 1)" "$(mk_jobs null '[]' $C $LATE)" "$(mk_newest 42)" STUB_RERUN_RC=1)
[ "$r" = 0 ] && pass "F7 rerun error -> exit 0 (best effort)" || fail "F7 exit $r"
has "F7 rerun was attempted" "run rerun 42"

r=$(go "$(mk_run cancelled 1)" "$(mk_jobs null '[]' $C $LATE)" "$(mk_newest 42)" RUN_ID=abc)
[ "$r" = 2 ] && pass "V1 bad RUN_ID -> exit 2" || fail "V1 exit $r"
hasnt "V1 no gh call" "gh "

if [ "$rc" = 0 ]; then echo "SELF-TEST OK: retry_starved_macos_test.sh"; else echo "SELF-TEST FAILED: retry_starved_macos_test.sh"; fi
exit "$rc"
