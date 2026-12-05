#!/usr/bin/env bash
# Self-test of tool/ci/{host_verdict,parity_ledger,parity_report}.sh (phase 603 WP6), on fixtures.
#   V1 host verdict: pass / failed / hang-after-cancel / not run / group missing from the stream
#   V2 truncated stream (a started test never finished) -> fail (hang), truncated=true
#   L1 clean run            L2 host-only fail        L3 case-count drift
#   L4 hang-marked shard    L5 1 infra shard = clean L6 2 infra shards = void
#   L7 excluded file the host ran / host missing a non-excluded file
#   R1 5 clean runs on 2 dates pass   R2 surface commit after a run resets   R3 non-surface commit does not
#   R4 5 clean runs on 1 date fail   R7 4 clean runs on 2 dates fail   R5 a mismatch run fails    R6 void runs are not counted
# Prints `SELF-TEST OK: parity_report_test.sh` on success.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
tool="$repo/tool/ci"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; rc=1; }
check() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (got '$2', want '$3')"; fi; }

# mk_events <out> <name:cases:kind>...   kind: ok | fail | cancel | hang | skip | short
#   ok      every case passes            fail    last case fails (with an error event)
#   cancel  errored without an error event (the process died)      hang  last case never finishes
#   skip    every case skipped           short   only the first case ever starts
mk_events() {
  local out="$1"; shift; local gid=1 tid=0
  { jq -n -c '{type:"group", group:{id:1,parentID:null,name:"",testCount:0}}'
    local spec name n kind i
    for spec in "$@"; do
      IFS=: read -r name n kind <<<"$spec"; gid=$((gid + 1))
      jq -n -c --argjson g "$gid" --arg n "$name" --argjson c "$n" '{type:"group", group:{id:$g,parentID:1,name:$n,testCount:$c}}'
      for i in $(seq 1 "$n"); do
        [ "$kind" = short ] && [ "$i" -gt 1 ] && break
        tid=$((tid + 1))
        jq -n -c --argjson t "$tid" --argjson g "$gid" '{type:"testStart", test:{id:$t,groupIDs:[1,$g]}, time:100}'
        case "$kind:$i" in
          hang:"$n") ;;
          fail:"$n") jq -n -c --argjson t "$tid" '{type:"error", testID:$t, error:"boom", isFailure:true}'
                     jq -n -c --argjson t "$tid" '{type:"testDone", testID:$t, result:"failure", hidden:false, time:200}' ;;
          cancel:*) jq -n -c --argjson t "$tid" '{type:"testDone", testID:$t, result:"error", hidden:false, time:200}' ;;
          skip:*) jq -n -c --argjson t "$tid" '{type:"testDone", testID:$t, result:"success", skipped:true, hidden:false, time:200}' ;;
          *) jq -n -c --argjson t "$tid" '{type:"testDone", testID:$t, result:"success", hidden:false, time:200}' ;;
        esac
      done
    done
  } >"$out"
}
v() { jq -r --arg f "$2" '.files[] | select(.file == $f) | "\(.verdict) \(.cases) \(.detail)"' "$1"; }

# ---- V1/V2: host_verdict.sh
printf "%s\n" "void main() {" "  group('a_flow', a.main);" "  group('b_flow', b.main);" "  group('gone_flow', g.main);" "}" >"$tmp/entry.dart"
mk_events "$tmp/e1.json" a_flow:2:ok b_flow:3:fail
bash "$tool/host_verdict.sh" "$tmp/e1.json" "$tmp/v1.json" --entry "$tmp/entry.dart" --shard 1
check "V1 pass" "$(v "$tmp/v1.json" a_flow_test.dart)" "pass 2 "
check "V1 failed case (no cancelled test anywhere: plain failed)" "$(v "$tmp/v1.json" b_flow_test.dart)" "fail 2 failed"
check "V1 group missing from the stream = not run" "$(v "$tmp/v1.json" gone_flow_test.dart)" "fail 0 not run"
mk_events "$tmp/e1b.json" a_flow:2:ok b_flow:3:fail c_flow:2:cancel d_flow:1:cancel
bash "$tool/host_verdict.sh" "$tmp/e1b.json" "$tmp/v1b.json" --shard 1
check "V1 watchdog exit: the failing group is the hang" "$(v "$tmp/v1b.json" b_flow_test.dart)" "fail 2 hang"
check "V1 cancelled groups are not run" "$(v "$tmp/v1b.json" c_flow_test.dart)" "fail 0 not run"
mk_events "$tmp/e2.json" a_flow:2:ok b_flow:2:hang
bash "$tool/host_verdict.sh" "$tmp/e2.json" "$tmp/v2.json" --shard 1
check "V2 started-never-finished = fail (hang)" "$(v "$tmp/v2.json" b_flow_test.dart)" "fail 1 hang"
check "V2 truncated" "$(jq -r .truncated "$tmp/v2.json")" "true"
mk_events "$tmp/e2b.json" a_flow:2:skip b_flow:3:short
bash "$tool/host_verdict.sh" "$tmp/e2b.json" "$tmp/v2b.json" --shard 1
check "V2 all-skipped = skip" "$(v "$tmp/v2b.json" a_flow_test.dart)" "skip 0 "
check "V2 fewer started than testCount = not run" "$(v "$tmp/v2b.json" b_flow_test.dart)" "fail 1 not run"
: >"$tmp/empty.json"
bash "$tool/host_verdict.sh" "$tmp/empty.json" "$tmp/v3.json" --entry "$tmp/entry.dart" --shard 1
check "V2 empty stream: every listed file not run, truncated" "$(jq -r '[.truncated, ([.files[]|select(.detail=="not run")]|length)]|@tsv' "$tmp/v3.json")" "true	3"

# ---- ledger fixture repo: flows a, b, c (c excluded); 1 host shard, 2 emulator shards
mkrepo() {
  local r="$1"; mkdir -p "$r/integration_test" "$r/tool/ci"
  printf "import '%s_flow_test.dart' as %s;\n" a a b b c c >"$r/integration_test/all_tests.dart"
  printf '# why: fixture\nc_flow_test.dart\n' >"$r/tool/ci/host_exclude_flows.txt"
}
mkrepo "$tmp/fx"
# host_run <dir> <host-spec...>  (writes host-verdict-1.json)
ledger() { # <name> <host events spec file> ...; uses $tmp/h_$name and $tmp/m_$name
  :
}
run_ledger() { # <case> <emu1 events> <emu2 events|none> [host events] -> status in $tmp/$case/ledger.json
  local c="$1" d="$tmp/$1"; rm -rf "$d"; mkdir -p "$d/host" "$d/emu/it-diag-shard-1/attempt-1" "$d/emu/it-diag-shard-2/attempt-1"
  cp "$2" "$d/emu/it-diag-shard-1/attempt-1/events.json"
  if [ "$3" = none ]; then rm -rf "$d/emu/it-diag-shard-2"; else cp "$3" "$d/emu/it-diag-shard-2/attempt-1/events.json"; fi
  local he="${4:-}"
  [ -n "$he" ] && bash "$tool/host_verdict.sh" "$he" "$d/host/host-verdict-1.json" --shard 1
  bash "$tool/parity_ledger.sh" --host "$d/host" --emu "$d/emu" --repo "$tmp/fx" --out "$d/ledger.json" --emu-shards 2 --host-shards 1 >"$d/out.txt" 2>&1
  echo $? >"$d/rc"
}
st() { jq -r .status "$tmp/$1/ledger.json"; }
rowst() { jq -r --arg f "$2" '.rows[] | select(.file == $f) | .status' "$tmp/$1/ledger.json"; }

mk_events "$tmp/ok_a.json" a_flow:2:ok;  mk_events "$tmp/ok_b.json" b_flow:3:ok c_flow:1:ok
mk_events "$tmp/h_ok.json" a_flow:2:ok b_flow:3:ok
run_ledger L1 "$tmp/ok_a.json" "$tmp/ok_b.json" "$tmp/h_ok.json"
check "L1 clean run (excluded file is not compared)" "$(st L1) $(cat "$tmp/L1/rc") $(rowst L1 c_flow_test.dart)" "clean 0 excluded"

mk_events "$tmp/h_failb.json" a_flow:2:ok b_flow:3:fail
run_ledger L2 "$tmp/ok_a.json" "$tmp/ok_b.json" "$tmp/h_failb.json"
check "L2 warning annotation emitted" "$(grep -c '^::warning::parity ledger' "$tmp/L2/out.txt")" "1"
check "L2 host-only fail is a mismatch row, exit 0 (report only)" "$(st L2) $(cat "$tmp/L2/rc") $(rowst L2 b_flow_test.dart)" "mismatch 0 mismatch:verdict"

mk_events "$tmp/h_drift.json" a_flow:1:ok b_flow:3:ok
run_ledger L3 "$tmp/ok_a.json" "$tmp/ok_b.json" "$tmp/h_drift.json"
check "L3 case-count drift is a mismatch" "$(rowst L3 a_flow_test.dart)" "mismatch:cases"

mk_events "$tmp/h_hang.json" a_flow:2:ok b_flow:3:fail c_x:1:cancel
run_ledger L4 "$tmp/ok_a.json" "$tmp/ok_b.json" "$tmp/h_hang.json"
check "L4 hang-marked host file is a mismatch, never a skip" "$(rowst L4 b_flow_test.dart) / $(jq -r '[.rows[]|select(.file=="b_flow_test.dart")|.host_detail]|first' "$tmp/L4/ledger.json")" "mismatch:verdict / hang"

mk_events "$tmp/cut_b.json" b_flow:3:hang
run_ledger L5 "$tmp/ok_a.json" "$tmp/cut_b.json" "$tmp/h_ok.json"
check "L5 one truncated emulator shard = infra, the run stays clean" "$(st L5) $(rowst L5 b_flow_test.dart) $(jq -c .infra_shards "$tmp/L5/ledger.json")" "clean emulator-infra [2]"

run_ledger L6 "$tmp/ok_a.json" none "$tmp/h_ok.json"
mk_events "$tmp/cut_a.json" a_flow:2:hang
run_ledger L6 "$tmp/cut_a.json" none "$tmp/h_ok.json"
check "L6 two infra shards = void (exit 0)" "$(st L6) $(cat "$tmp/L6/rc")" "void 0"

mk_events "$tmp/h_ran.json" a_flow:2:ok b_flow:3:ok c_flow:1:ok
run_ledger L7 "$tmp/ok_a.json" "$tmp/ok_b.json" "$tmp/h_ran.json"
check "L7 an excluded file the host ran is a mismatch" "$(rowst L7 c_flow_test.dart)" "mismatch:excluded-ran"
mk_events "$tmp/h_nob.json" a_flow:2:ok
run_ledger L7b "$tmp/ok_a.json" "$tmp/ok_b.json" "$tmp/h_nob.json"
check "L7 a non-excluded file the host never reported is a mismatch" "$(rowst L7b b_flow_test.dart)" "mismatch:host-missing"

# ---- report: a throwaway git repo + runs dir
g="$tmp/gr"; mkdir -p "$g/lib" "$g/docs" "$g/scripts/test"
git -C "$g" init -q . && git -C "$g" config user.email t@t && git -C "$g" config user.name t
echo 1 >"$g/lib/a.dart"; git -C "$g" add -A && git -C "$g" commit -q -m base && base="$(git -C "$g" rev-parse HEAD)"
runs="$tmp/runs"; mkrun() { # <id> <date> <sha> <status> [infra json]
  mkdir -p "$runs/$1"; jq -n -c --arg s "$3" --arg d "$2" '{sha:$s,date:$d}' >"$runs/$1/run.json"
  jq -n -c --arg st "$4" --argjson inf "${5:-[]}" '{status:$st, infra_shards:$inf, host_seconds:[100,120,140,160], rows:[{file:"a_flow_test.dart",status:(if $st=="mismatch" then "mismatch:verdict" else "match" end),host:"fail",emu:"pass"}]}' >"$runs/$1/ledger.json"
}
report() { PARITY_RUNS_DIR="$runs" bash "$tool/parity_report.sh" --check "$@" --repo "$g" --report "$tmp/rep.md" >"$tmp/rep.out" 2>&1; echo $?; }
for i in 1 2 3 4 6; do mkrun $i 2026-12-04 "$base" clean; done
mkrun 5 2026-12-05 "$base" clean
check "R1 5 clean runs on 2 dates pass" "$(report 1 2 3 4 5)" 0
check "R1 report states the verdict and the percentiles" "$(grep -c -E 'Verdict: PASS|p50 120, p90 160' "$tmp/rep.md")" 2
check "R4 5 clean runs on 1 date fail" "$(report 1 2 3 4 6)" 1
check "R7 4 clean runs on 2 dates fail" "$(report 2 3 4 5)" 1
mkrun 11 2026-12-05 "$base" mismatch
check "R5 a mismatch run on the current surface fails" "$(report 1 2 3 4 5 11)" 1
mkrun 12 2026-12-05 "$base" clean '[1,2]'
check "R6 a run with 2 infra shards is void, not counted" "$(report 2 3 4 6 12)" 1
echo 2 >"$g/docs/x.md"; echo 2 >"$g/scripts/test/t.sh"; git -C "$g" add -A && git -C "$g" commit -q -m docs
check "R3 a docs / scripts/test commit does not reset" "$(report 1 2 3 4 5)" 0
echo 3 >"$g/lib/a.dart"; git -C "$g" commit -q -am surface
check "R2 a surface commit after the runs resets the count" "$(report 1 2 3 4 5)" 1
check "R2 the report says why" "$(grep -c 'surface changed since' "$tmp/rep.md")" 5

[ "$rc" -eq 0 ] && echo "SELF-TEST OK: parity_report_test.sh"
exit "$rc"
