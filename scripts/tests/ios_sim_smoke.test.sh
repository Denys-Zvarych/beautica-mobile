#!/usr/bin/env bash
# Harness for scripts/ios_sim_smoke.sh (phase 645 ruling Q3): fake flutter, short watchdog.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="${SCRIPT_UNDER_TEST:-$ROOT/scripts/ios_sim_smoke.sh}"
TMP="$(mktemp -d)"
# reap: kill what a case left behind in its own process group (fake flutter + child sleep, recorded in pids).
reap() { local p; for p in $(cat "$TMP/pids" 2>/dev/null); do kill -KILL "$p" 2>/dev/null; done; }
trap 'reap; rm -rf "$TMP"' EXIT

pass=0
fail=0
check() { # name, condition-exit-code
  if [ "$2" -eq 0 ]; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi
}

# Fake flutter: behaviour per attempt from $FAKE_PLAN (space list of hang|late|ok|fail|fail7), counts calls.
cat > "$TMP/flutter" <<'FAKE'
#!/usr/bin/env bash
n=$(( $(cat "$FAKE_COUNT" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE_COUNT"
mode=$(echo "$FAKE_PLAN" | cut -d' ' -f"$n")
echo "[ +100 ms] Waiting for VM Service port to be available..."
case "$mode" in
  late) sleep "${LATE_DELAY:-3}"; echo "[ +3000 ms] VM Service URL on device: http://127.0.0.1:1/x/"; echo "All tests passed!"; exit 0 ;;
  hang) sleep 20 & echo "$! $$" >> "$FAKE_PIDS"; wait ;;
  ok) echo "[ +900 ms] VM Service URL on device: http://127.0.0.1:1/x/"; echo "All tests passed!"; exit 0 ;;
  fail7) echo "[ +900 ms] VM Service URL on device: http://127.0.0.1:1/x/"; echo "Some tests failed."; exit 7 ;;
  fail) echo "[ +900 ms] VM Service URL on device: http://127.0.0.1:1/x/"; echo "Some tests failed."; exit 1 ;;
esac
FAKE
chmod +x "$TMP/flutter"
printf '#!/usr/bin/env bash\necho "$@" >> "$FAKE_SIMCTL"\n' > "$TMP/simctl"
chmod +x "$TMP/simctl"

# run <plan> [extra env assignments...] -> sets rc, out, attempts, simctl_calls
run() {
  local plan="$1"; shift
  reap
  rm -rf "$TMP/diag"; : > "$TMP/pids"; : > "$TMP/count"; : > "$TMP/gh_output"; : > "$TMP/simctl.log"
  # Own process group, output to a file, group killed after: a KILLed script's orphans (its `tail -f`)
  # must not hold a pipe open. Never rely on `timeout` for that: uutils timeout (ubuntu-26.04 runners)
  # signals only the direct child under --signal=KILL.
  env SIM_UDID=FAKE-UDID DIAG_DIR="$TMP/diag" WATCHDOG_SECONDS=2 POLL_SECONDS=1 \
    FLUTTER_BIN="$TMP/flutter" SIMCTL_BIN="$TMP/simctl" FAKE_PLAN="$plan" \
    GITHUB_OUTPUT="$TMP/gh_output" FAKE_COUNT="$TMP/count" FAKE_SIMCTL="$TMP/simctl.log" FAKE_PIDS="$TMP/pids" LATE_DELAY="${LATE_DELAY:-3}" "$@" \
    perl -e 'setpgrp(0, 0); exec @ARGV or die "exec failed: $!"' \
    bash -c 'source "$1"; shift; pt_timeout --kill "$@"' _ "$ROOT/scripts/_portable.sh" "${OUTER_TIMEOUT:-60}" bash "$SCRIPT" >"$TMP/out" 2>&1 &
  local leader=$!
  wait "$leader"; rc=$?
  kill -KILL -- "-$leader" 2>/dev/null
  out="$(cat "$TMP/out")"
  attempts="$(cat "$TMP/count" 2>/dev/null)"; attempts="${attempts:-0}"
  simctl_calls="$(grep -c terminate "$TMP/simctl.log" 2>/dev/null)"
}

run "hang ok"
check "a: hang then pass -> exit 0" "$([ "$rc" -eq 0 ]; echo $?)"
check "a: 2 attempts" "$([ "$attempts" -eq 2 ]; echo $?)"
check "a: warning emitted" "$(echo "$out" | grep -qF '::warning::VM-service discovery hang (flutter/flutter#181771), retrying (attempt 2)'; echo $?)"
check "a: simctl terminate called once" "$([ "$simctl_calls" -eq 1 ]; echo $?)"
check "a: watchdog_fired=true written to GITHUB_OUTPUT" "$(grep -qx 'watchdog_fired=true' "$TMP/gh_output"; echo $?)"
check "a: per-attempt logs kept" "$([ -f "$TMP/diag/flutter-verbose.1.log" ] && [ -f "$TMP/diag/flutter-verbose.2.log" ]; echo $?)"

run "fail ok"
check "b: test failure -> non-zero" "$([ "$rc" -ne 0 ]; echo $?)"
check "b: exactly 1 attempt" "$([ "$attempts" -eq 1 ]; echo $?)"
check "b: exit code propagated" "$([ "$rc" -eq 1 ]; echo $?)"

run "hang hang"
check "c: two hangs -> non-zero" "$([ "$rc" -ne 0 ]; echo $?)"
check "c: error line" "$(echo "$out" | grep -qF '::error::VM-service discovery hang twice'; echo $?)"
check "c: 2 attempts" "$([ "$attempts" -eq 2 ]; echo $?)"

run "ok ok"
check "d: clean pass -> exit 0" "$([ "$rc" -eq 0 ]; echo $?)"
check "d: 1 attempt" "$([ "$attempts" -eq 1 ]; echo $?)"
check "d: watchdog_fired not written" "$([ ! -s "$TMP/gh_output" ]; echo $?)"
check "d: no warning" "$(echo "$out" | grep -qF '::warning::'; [ $? -ne 0 ]; echo $?)"

# Log content: attempt 1 keeps the hang evidence, attempt 2 carries the URL line.
run "hang ok"
l1="$TMP/diag/flutter-verbose.1.log"; l2="$TMP/diag/flutter-verbose.2.log"
check "a: attempt-1 log has wait marker and no URL line" "$(grep -qF 'Waiting for VM Service port' "$l1" && ! grep -qF 'VM Service URL on device' "$l1"; echo $?)"
check "a: attempt-2 log has the URL line" "$(grep -qF 'VM Service URL on device' "$l2"; echo $?)"

# Late URL (arrives after most of the watchdog window) must NOT be killed or retried.
run "late ok" WATCHDOG_SECONDS=5 LATE_DELAY=3
check "g: late URL -> rc 0, 1 attempt" "$([ "$rc" -eq 0 ] && [ "$attempts" -eq 1 ]; echo $?)"
check "g: late URL -> no simctl, no GITHUB_OUTPUT, no warning" "$([ "$simctl_calls" -eq 0 ] && [ ! -s "$TMP/gh_output" ] && ! echo "$out" | grep -qF '::warning::'; echo $?)"
run "late ok" WATCHDOG_SECONDS=5 LATE_DELAY=1
check "g: quick late URL -> rc 0, 1 attempt, no simctl" "$([ "$rc" -eq 0 ] && [ "$attempts" -eq 1 ] && [ "$simctl_calls" -eq 0 ]; echo $?)"
# Falsification: window shorter than the URL delay => killed and retried (case g can go red).
run "late ok" WATCHDOG_SECONDS=1 LATE_DELAY=6
check "falsify: window < URL delay => killed, retried, flagged" "$([ "$attempts" -eq 2 ] && [ "$simctl_calls" -eq 1 ] && grep -qx 'watchdog_fired=true' "$TMP/gh_output"; echo $?)"

# alive <pid>: running and not a zombie.
alive() { local st; st="$(ps -o stat= -p "$1" 2>/dev/null | tr -d ' ')"; [ -n "$st" ] && [ "${st#Z}" = "$st" ]; }
# none_alive: no pid recorded by the fake flutter (flutter + its child sleep) is still running.
none_alive() { local p; for p in $(cat "$TMP/pids" 2>/dev/null); do alive "$p" && return 1; done; return 0; }

# Re-run (a) to inspect side effects: simctl args, killed process group, exit-code passthrough.
run "hang ok"
check "a: simctl called with terminate <udid> <bundle id>" "$([ "$(cat "$TMP/simctl.log")" = "terminate FAKE-UDID com.beautica.app.staging" ]; echo $?)"
check "a: hung attempt's flutter + child processes killed (group)" "$([ -s "$TMP/pids" ] && none_alive; echo $?)"
check "a: GITHUB_OUTPUT exactly one line" "$([ "$(wc -l < "$TMP/gh_output")" -eq 1 ]; echo $?)"

run "fail7 ok"
check "e: exit code 7 passed through unchanged" "$([ "$rc" -eq 7 ]; echo $?)"
check "e: 1 attempt, no simctl, no GITHUB_OUTPUT" "$([ "$attempts" -eq 1 ] && [ "$simctl_calls" -eq 0 ] && [ ! -s "$TMP/gh_output" ]; echo $?)"

run "hang fail7"
check "f: hang then real failure -> rc 7, 2 attempts, no third" "$([ "$rc" -eq 7 ] && [ "$attempts" -eq 2 ]; echo $?)"
check "f: only the hang triggered simctl terminate" "$([ "$simctl_calls" -eq 1 ]; echo $?)"

run "hang hang"
check "c: simctl terminate called for both hangs" "$([ "$simctl_calls" -eq 2 ]; echo $?)"
check "c: both hung attempts' processes killed" "$([ -s "$TMP/pids" ] && none_alive; echo $?)"

# Falsification 2: group kill neutered (kill only the leader) => child sleep must survive.
sed 's/-- "-\$pid"/"$pid"/' "$SCRIPT" > "$TMP/mutant.sh"
grep -q -- '-- "-' "$TMP/mutant.sh" && echo "WARN mutant still has group kills"
SCRIPT_UNDER_TEST="$TMP/mutant.sh"
SCRIPT="$TMP/mutant.sh"
run "hang ok"
leak=0; none_alive || leak=1
for p in $(cat "$TMP/pids" 2>/dev/null); do kill -KILL "$p" 2>/dev/null; done
SCRIPT="$ROOT/scripts/ios_sim_smoke.sh"
check "falsify: leader-only kill => leftover child process detected" "$([ "$leak" -eq 1 ]; echo $?)"

# Falsification: watchdog disabled => case (a) must NOT pass (fake hangs; outer timeout kills it).
OUTER_TIMEOUT=8
run "hang ok" WATCHDOG_DISABLED=1
OUTER_TIMEOUT=60
# shellcheck disable=SC2154
check "falsify: watchdog disabled => case a fails" "$([ "$rc" -ne 0 ] && [ "$attempts" -eq 1 ]; echo $?)"

# Regression (ubuntu-26.04 CI hang): a `timeout` that kills only the direct child (--foreground == uutils
# --signal=KILL behaviour) orphans the script's `tail -f`; run() must still return and leave nothing alive.
mkdir -p "$TMP/shim"
REAL_TIMEOUT="$(command -v timeout || command -v gtimeout)"   # resolved BEFORE the shim is first on PATH
printf '#!/usr/bin/env bash\nexec "%s" --foreground "$@"\n' "$REAL_TIMEOUT" > "$TMP/shim/timeout"
chmod +x "$TMP/shim/timeout"
start=$SECONDS
OUTER_TIMEOUT=3
run "hang ok" PATH="$TMP/shim:$PATH" WATCHDOG_DISABLED=1
OUTER_TIMEOUT=60
elapsed=$((SECONDS - start))
check "h: child-only-kill timeout => run() returns within 15 s" "$([ "$elapsed" -lt 15 ]; echo $?)"
# pt_timeout --kill returns 137 (--preserve-status, phase 659 R29); a bare `timeout --signal=KILL` returned 124.
check "h: child-only-kill timeout => outer timeout fired (rc 137)" "$([ "$rc" -eq 137 ]; echo $?)"
tail_left=0; pgrep -f "tail -n +1 -f $TMP/" >/dev/null 2>&1 && tail_left=1
# The killed script cannot reap its own setsid'd flutter+sleep (run()/EXIT reap does); the pipe-holding tail must be gone.
check "h: no orphan tail -f left (pipe holder)" "$([ "$tail_left" -eq 0 ]; echo $?)"
reap
check "h: reap() clears every recorded pid" "$([ -s "$TMP/pids" ] && none_alive; echo $?)"

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
