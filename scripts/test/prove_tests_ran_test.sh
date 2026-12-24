#!/usr/bin/env bash
# Self-test of tool/ci/prove_tests_ran.sh (phase 692 D8) on canned artifacts.
# CI_SRC (env) points at another copy of tool/ci, for falsification.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="${CI_SRC:-$here/../../tool/ci}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0
echo "prove_tests_ran_test"
ci="$tmp/ci"; mkdir -p "$ci"
cp "$src/prove_tests_ran.sh" "$src/ci_shards.sh" "$src/host_verdict.sh" "$ci/"
printf '# c\nsmoke_test.dart\n' >"$ci/device_smoke_flows.txt"
printf 'excl_test.dart\n' >"$ci/host_exclude_flows.txt"
printf '# why\ntest/web_only_test.dart\n' >"$ci/no_pass_ok.txt"
printf '# why\ntest/dst_test.dart\n' >"$ci/dst_files.txt"
tree="$tmp/tree"; base="$tmp/base"; ev="$tmp/ev"

# unit <file> <n passes> <n skips> : events of one suite (ids from $id)
stream() { # <out> then "file:pass:skip[:fail]" specs
  local out="$1"; shift
  mkdir -p "$(dirname "$out")"
  printf '%s\n' "$@" | awk -F: '
    { f = $1; sid = NR * 100000; printf "{\"type\":\"suite\",\"suite\":{\"id\":%d,\"path\":\"/w/r/r/%s\"}}\n", sid, f
      t(sid, "loading " f, "success", "false", "true")
      for (i = 1; i <= $2; i++) t(sid, "p" i, "success", "false", "false")
      for (i = 1; i <= $3; i++) t(sid, "s" i, "success", "true", "false")
      for (i = 1; i <= $4; i++) t(sid, "f" i, "failure", "false", "false") }
    function t(sid, name, res, skip, hid,  id) { id = sid + (++n)
      printf "{\"type\":\"testStart\",\"test\":{\"id\":%d,\"name\":\"%s\",\"suiteID\":%d}}\n", id, name, sid
      printf "{\"type\":\"testDone\",\"testID\":%d,\"result\":\"%s\",\"skipped\":%s,\"hidden\":%s}\n", id, res, skip, hid }
    END { print "{\"type\":\"done\",\"success\":true}" }' >"$out"
}
# flows <out> then "name:result[:skipped]" specs: an aggregator stream, one group per flow
flows() {
  local out="$1"; shift
  mkdir -p "$(dirname "$out")"
  printf '%s\n' "$@" | awk -F: '
    BEGIN { print "{\"type\":\"group\",\"group\":{\"id\":1,\"name\":\"\",\"parentID\":null,\"testCount\":0}}" }
    { g = NR * 10; t = g + 1; skip = ($3 == "skip") ? "true" : "false"
      printf "{\"type\":\"group\",\"group\":{\"id\":%d,\"name\":\"%s\",\"parentID\":1,\"testCount\":1}}\n", g, $1
      printf "{\"type\":\"testStart\",\"test\":{\"id\":%d,\"name\":\"%s t\",\"suiteID\":0,\"groupIDs\":[1,%d]}}\n", t, $1, g
      printf "{\"type\":\"testDone\",\"testID\":%d,\"result\":\"%s\",\"skipped\":%s,\"hidden\":false}\n", t, $2, skip }
    END { print "{\"type\":\"done\",\"success\":true}" }' >"$out"
}

fixture() { # a green pr run
  rm -rf "$tree" "$base" "$ev"
  mkdir -p "$tree/test/golden" "$tree/integration_test" "$tree/tool/ci" "$tree/scripts/test" "$base/scripts/test" "$base/scripts/perf/tests"
  local f
  for f in test/a_test.dart test/dst_test.dart test/web_only_test.dart test/golden/g_test.dart; do : >"$tree/$f"; done
  for f in plain smoke excl; do : >"$tree/integration_test/${f}_test.dart"; done
  echo excl_test.dart >"$tree/tool/ci/host_exclude_flows.txt"
  echo smoke_test.dart >"$tree/tool/ci/device_smoke_flows.txt"
  for f in scripts/forbid_x.sh scripts/test/x_test.sh scripts/perf/tests/p.test.sh; do
    mkdir -p "$tree/$(dirname "$f")"; : >"$base/$f"; : >"$tree/$f"
  done
  stream "$ev/ev-unit-1-a1/unit.json" test/a_test.dart:200:0 test/dst_test.dart:0:1 test/web_only_test.dart:0:1
  stream "$ev/ev-goldens-a1/golden.json" test/golden/g_test.dart:1:0
  stream "$ev/ev-goldens-a1/kyiv.json" test/dst_test.dart:1:0
  flows "$ev/ev-host-1-a1/events.json" plain:success smoke:success
  flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:success
}
full_fixture() {
  fixture
  flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:success plain:success
  stream "$ev/ev-tz-tokyo-a1/tz.json" test/a_test.dart:1:0
  stream "$ev/ev-tz-honolulu-a1/tz.json" test/a_test.dart:1:0
}
run() { # [env...]
  env EVENTS_DIR="$ev" TREE_DIR="$tree" BASE_DIR="$base" PROFILE=pr EXTRA_FLOWS= \
    EVENT_NAME=pull_request GITHUB_RUN_ATTEMPT=10 GITHUB_REPOSITORY=o/r "$@" \
    bash "$ci/prove_tests_ran.sh" >"$tmp/log" 2>&1
  code=$?
}
green() { # <label> [env...]
  local l="$1"; shift; run "$@"
  if [ "$code" -eq 0 ]; then printf '  PASS  %s\n' "$l"; else printf '  FAIL  %s: red\n' "$l"; sed 's/^/        /' "$tmp/log"; rc=1; fi
}
red() { # <label> <expected message fragment> [env...]
  local l="$1" m="$2"; shift 2; run "$@"
  if [ "$code" -eq 1 ] && grep -qF -- "$m" "$tmp/log"; then printf '  PASS  %s\n' "$l"
  else printf '  FAIL  %s: exit %s, wanted "%s"\n' "$l" "$code" "$m"; sed 's/^/        /' "$tmp/log"; rc=1; fi
}

fixture; green "pr: everything ran"
full_fixture; green "full: everything ran" PROFILE=full

fixture; red "no events dir" "EVENTS_DIR is missing" EVENTS_DIR=
fixture; red "empty events dir" "no artifact ev-unit-1" EVENTS_DIR="$base"
fixture; red "unknown profile" "unknown PROFILE" PROFILE=x
fixture; red "no tree" "TREE_DIR is missing" TREE_DIR="$tmp/none"
fixture; red "no base" "BASE_DIR" BASE_DIR=

# falsify: one failed test while the job itself was forced green
fixture; stream "$ev/ev-unit-1-a1/unit.json" test/a_test.dart:200:0:1 test/dst_test.dart:1:0
red "one failed unit test" "failed: f1"
fixture; stream "$ev/ev-goldens-a1/golden.json" test/golden/g_test.dart:1:0:1; red "one failed golden" "goldens: 1 problem"
fixture; stream "$ev/ev-goldens-a1/kyiv.json" test/dst_test.dart:1:0:1; red "one failed Kyiv test" "Kyiv DST: 1 problem"
fixture; flows "$ev/ev-host-1-a1/events.json" plain:failure smoke:success; red "one failed host flow" "host shard 1"
fixture; flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:failure
red "one failed emulator flow" "no attempt in which the whole shard passed"
fixture; echo '{"type":"error","testID":100002,"error":"late"}' >>"$ev/ev-unit-1-a1/unit.json"; red "error after completion" "error: p1"

# falsify: one file dropped from a unit shard
fixture; stream "$ev/ev-unit-1-a1/unit.json" test/dst_test.dart:200:0; red "file missing from the streams" "test/a_test.dart"
fixture; stream "$ev/ev-unit-1-a1/unit.json" test/a_test.dart:0:1 test/dst_test.dart:200:0; red "file with only skips" "test/a_test.dart"
fixture; : >"$tree/test/new_test.dart"; red "new file that never ran" "test/new_test.dart"
fixture; stream "$ev/ev-unit-1-a1/unit.json" sub/test/a_test.dart:200:0 test/dst_test.dart:1:0; red "look-alike suite path" "test/a_test.dart"
fixture; stream "$ev/ev-goldens-a1/kyiv.json" test/a_test.dart:1:0; red "DST file absent from the Kyiv stream" "test/dst_test.dart did not run under the zone"
rm "$ci/dst_files.txt"; fixture; red "missing dst_files.txt" "dst_files.txt is missing"
printf 'test/dst_test.dart\n' >"$ci/dst_files.txt"
fixture; echo '{"type":"done","success":true}' >"$ev/ev-unit-1-a1/unit.json"; red "a stream holding only done" "no test passed"
fixture; sed -i.bak '$s/"success":true/"success":false/' "$ev/ev-unit-1-a1/unit.json"; rm "$ev/ev-unit-1-a1/unit.json.bak"
red "done success=false with no failed test" "success=false"
fixture; mv "$ev/ev-unit-1-a1" "$tmp/real-art"; ln -s "$tmp/real-art" "$ev/ev-unit-1-a1"; red "symlinked artifact directory" "unexpected artifact"
rm -rf "$tmp/real-art"
fixture; cp -R "$ev/ev-unit-1-a1" "$ev/ev-unit-1-a11"; red "artifact from a later attempt" "later attempt"
# 1% per tier: 1 pass and 60 skips in one flow
many() { local f="$1" i=1; : >"$f.t"; while [ "$i" -le 60 ]; do
  printf '{"type":"testStart","test":{"id":%d,"name":"k","suiteID":0,"groupIDs":[1,10]}}\n{"type":"testDone","testID":%d,"result":"success","skipped":true,"hidden":false}\n' $((900 + i)) $((900 + i)) >>"$f.t"; i=$((i + 1)); done
  sed -e '$d' "$f" >"$f.n"; cat "$f.t" >>"$f.n"; echo '{"type":"done","success":true}' >>"$f.n"; mv "$f.n" "$f"; rm "$f.t"; }
fixture; many "$ev/ev-host-1-a1/events.json"; red "host flow with 1 pass and 60 skips" "host: 60 of"
fixture; many "$ev/ev-emu-1-a1/attempt-1/events.json"; red "emulator flow with 1 pass and 60 skips" "emulator: 60 of"
fixture; : >"$ci/no_pass_ok.txt"; red "exception comes from the base list only" "test/web_only_test.dart"
rm "$ci/no_pass_ok.txt"; fixture; red "missing no_pass_ok.txt" "no_pass_ok.txt is missing"
printf 'test/web_only_test.dart\n' >"$ci/no_pass_ok.txt"

# 1% of unit + golden: 200 results, 2 skips pass, 3 do not
fixture; stream "$ev/ev-unit-1-a1/unit.json" test/a_test.dart:197:0 test/dst_test.dart:0:1 test/web_only_test.dart:0:1
green "exactly 1% skipped"
fixture; stream "$ev/ev-unit-1-a1/unit.json" test/a_test.dart:196:1 test/dst_test.dart:0:1 test/web_only_test.dart:0:1
red "one skip more than 1%" "skipped (limit 1%)"

fixture; echo '{"type":"suite","suite":{"id":9,"path":"/w/r/r/test/z_test.dart"}}
{"type":"testStart","test":{"id":901,"name":"loading test/z_test.dart","suiteID":9}}
{"type":"testDone","testID":901,"result":"error","skipped":false,"hidden":true}' >>"$ev/ev-unit-1-a1/unit.json"
red "load error" "failed: loading test/z_test.dart"
fixture; sed -i.bak '$d' "$ev/ev-unit-1-a1/unit.json"; rm "$ev/ev-unit-1-a1/unit.json.bak"; red "no done event" "no done event"
fixture; echo '{"type":"testStart","test":{"id":7,"name":"hung","suiteID":100000}}' >>"$ev/ev-unit-1-a1/unit.json"
red "unfinished test" "never finished: hung"
fixture; echo '{"type":"testDo' >>"$ev/ev-unit-1-a1/unit.json"; red "bad JSON" "bad JSON"
fixture; : >"$ev/ev-unit-1-a1/unit.json"; red "empty stream" "missing or empty"
fixture; rm -r "$ev/ev-goldens-a1"; red "goldens artifact missing" "no artifact ev-goldens"
fixture; rm "$ev/ev-goldens-a1/kyiv.json"; red "Kyiv stream missing" "Kyiv DST: stream missing"
fixture; rm -r "$ev/ev-host-1-a1"; red "host artifact missing" "no artifact ev-host-1"
fixture; rm -r "$ev/ev-emu-1-a1"; red "emulator artifact missing" "no artifact ev-emu-1"

fixture; flows "$ev/ev-host-1-a1/events.json" smoke:success; red "flow with no host pass" "no host pass"
fixture; : >"$tree/integration_test/lost_test.dart"; red "flow in no verdict" "lost_test.dart"
fixture; flows "$ev/ev-host-1-a1/events.json" plain:success:skip smoke:success; red "a fully skipped flow is not a pass" "no host pass"
fixture; flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success; red "excluded flow without emulator pass" "no emulator pass"
fixture; flows "$ev/ev-emu-1-a1/attempt-1/events.json" excl:success; red "smoke flow without emulator pass" "smoke_test.dart"
# the PR drops excl from ITS exclude list; base still lists it
fixture; : >"$tree/tool/ci/host_exclude_flows.txt"; echo plain_test.dart >"$tree/tool/ci/host_exclude_flows.txt"
flows "$ev/ev-host-1-a1/events.json" smoke:success excl:success
flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success plain:success
red "flow removed from the PR's list but in base" "excl_test.dart"
# a flow newly excluded by the PR is excused from the host only with an emulator pass
fixture; : >"$tree/integration_test/new_test.dart"; echo new_test.dart >>"$tree/tool/ci/host_exclude_flows.txt"
flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:success new:success
green "new host-excluded flow proven on the emulator" EXTRA_FLOWS=new_test.dart
flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:success
red "new host-excluded flow with no emulator pass" "new_test.dart"
fixture; red "extra flow without emulator pass" "plain_test.dart" EXTRA_FLOWS=plain_test.dart
fixture; rm "$tree/integration_test/smoke_test.dart"; red "smoke flow deleted, line left" "cannot count the shards"
# a listed flow deleted: file and lines gone -> green; line gone but file kept -> still required
printf 'smoke_test.dart\nold_test.dart\n' >"$ci/device_smoke_flows.txt"
fixture; green "listed flow deleted with its lines (pr)"
full_fixture; green "listed flow deleted with its lines (full)" PROFILE=full
printf '# c\nsmoke_test.dart\nplain_test.dart\n' >"$ci/device_smoke_flows.txt"
fixture; red "line gone, file kept: no emulator pass" "plain_test.dart"
fixture; flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:success plain:success
green "line gone, file kept: passed, green"
printf '# c\nsmoke_test.dart\n' >"$ci/device_smoke_flows.txt"
fixture; stream "$ev/ev-goldens-a1/kyiv.json" test/dst_test.dart:1:1; red "one skip in the Kyiv stream" "Kyiv DST: 1 skipped"
fixture; flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:success:skip
red "a fully skipped emulator flow is not a pass" "no emulator pass"
fixture; flows "$ev/ev-host-1-a1/events.json" smoke:success; red "the host line names the label" "add the label full-ci"

# attempts
fixture; flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:error
flows "$ev/ev-emu-1-a1/attempt-2/events.json" smoke:success excl:success
green "push: the second attempt forgives a failed test" EVENT_NAME=push
green "dispatch: the same" EVENT_NAME=workflow_dispatch
green "pr: a lost device (error result, no error event) is forgiven"
flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:failure
red "pr: a failed test is not forgiven by a later attempt" "a later attempt does not forgive"
red "no event name is red" "EVENT_NAME is missing" EVENT_NAME=
red "a full-ci pull_request is strict too" "a later attempt does not forgive" PROFILE=full
flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:error
echo '{"type":"error","testID":21,"isFailure":false}' >>"$ev/ev-emu-1-a1/attempt-1/events.json"
red "pr: an errored test with an error event is a real failure, not a lost device" "a later attempt does not forgive"
flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:success
echo '{"type":"error","testID":21}' >>"$ev/ev-emu-1-a1/attempt-1/events.json"
red "pr: an emulator error after completion is a failure" "attempt 1: a test failed"
rm "$ev/ev-emu-1-a1/attempt-2/events.json"
red "push: an error after completion does not count the attempt" "no attempt in which the whole shard passed" EVENT_NAME=push
# the flag run_it_attempt.sh puts on a device-loss error: no failure, the retry counts
flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:error
flows "$ev/ev-emu-1-a1/attempt-2/events.json" smoke:success excl:success
echo '{"type":"error","testID":21,"deviceLost":true}' >>"$ev/ev-emu-1-a1/attempt-1/events.json"
green "pr: a device-loss error does not stop the retry"
echo '{"type":"error","testID":11}' >>"$ev/ev-emu-1-a1/attempt-1/events.json"
red "pr: a real error beside a device-loss one stays red" "a later attempt does not forgive"
printf '%s\n' '{"type":"testStart","test":{"id":1,"groupIDs":[]}}' '{"type":"error","testID":1}' \
  '{"type":"testDone","testID":1,"result":"error","skipped":false,"hidden":true}' '{"type":"done","success":false}' \
  >"$ev/ev-emu-1-a1/attempt-1/events.json"
green "pr: a load error on an attempt, then a passing attempt"
: >"$ev/ev-emu-1-a1/attempt-1/events.json"; green "pr: an attempt without kept events, then a pass"
if grep -qF '::warning::prove: emulator shard 1 attempt 1 kept no events' "$tmp/log"; then echo "  PASS  no kept events is warned"
else echo "  FAIL  no kept events is not warned"; rc=1; fi

# 1% of each tier's OWN total: 200 host results must not hide skips of a 62-result emulator tier.
passes() { local f="$1" n="$2" skip="$3" i=1; sed '$d' "$f" >"$f.n"
  while [ "$i" -le "$n" ]; do
    printf '{"type":"testStart","test":{"id":%d,"name":"k","suiteID":0,"groupIDs":[1,10]}}\n{"type":"testDone","testID":%d,"result":"success","skipped":%s,"hidden":false}\n' \
      $((900 + i)) $((900 + i)) "$([ "$i" -le "$skip" ] && echo true || echo false)" >>"$f.n"; i=$((i + 1)); done
  echo '{"type":"done","success":true}' >>"$f.n"; mv "$f.n" "$f"; }
fixture; passes "$ev/ev-host-1-a1/events.json" 200 2; green "host tier: 2 skips of 202"
passes "$ev/ev-emu-1-a1/attempt-1/events.json" 60 1; red "emulator tier counts its own total" "emulator: 1 of 62"

fixture; flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:error
flows "$ev/ev-emu-1-a1/attempt-2/events.json" smoke:failure excl:success
red "passes spread over two failed attempts do not add up" "no attempt in which the whole shard passed"
fixture; : >"$ev/ev-emu-1-a1/attempt-1/events.json"; red "empty attempt is not a pass" "no attempt in which"

# artifacts
fixture; stream "$ev/ev-unit-1-a2/unit.json" test/a_test.dart:1:0:1; red "newest attempt wins (red)" "failed: f1"
fixture; cp -R "$ev/ev-unit-1-a1" "$ev/ev-unit-1-a10"; stream "$ev/ev-unit-1-a2/unit.json" test/a_test.dart:1:0:1
green "newest is by number: a10 over a2"
for n in extra ev-unit-2-a1 ev-unit-a1 ev-goldens-1-a1 ev-tz-tokyo-a1 ev-unit-1 'ev-unit-1-a1..' 'ev-..-a1'; do
  fixture; mkdir -p "$ev/$n"; red "unexpected artifact $n" "unexpected artifact"
done
fixture; : >"$ev/stray"; red "stray file beside the artifacts" "unexpected artifact"
fixture; : >"$ev/ev-unit-1-a1/golden.json"; red "unexpected file in an artifact" "unexpected entry"
fixture; mv "$ev/ev-unit-1-a1/unit.json" "$tmp/u.json"; ln -s "$tmp/u.json" "$ev/ev-unit-1-a1/unit.json"
red "symlinked stream" "unexpected entry"
full_fixture; rm -r "$ev/ev-tz-honolulu-a1"; red "full: Honolulu missing" "ev-tz-honolulu" PROFILE=full
full_fixture; stream "$ev/ev-tz-tokyo-a1/tz.json" test/a_test.dart:1:0:1; red "full: Tokyo failure" "tz-tokyo sweep" PROFILE=full
full_fixture; flows "$ev/ev-emu-1-a1/attempt-1/events.json" smoke:success excl:success
red "full: every flow needs the emulator" "plain_test.dart" PROFILE=full

# retired checks
for f in scripts/forbid_x.sh scripts/test/x_test.sh scripts/perf/tests/p.test.sh; do
  fixture; rm "$tree/$f"; red "removed $f" "removed without a line"
  echo "$f" >"$tree/scripts/retired_checks.txt"; green "removed $f with its line"
done
fixture; rm "$tree/scripts/forbid_x.sh"; echo "# scripts/forbid_x.sh" >"$tree/scripts/retired_checks.txt"
red "a commented line retires nothing" "removed without a line"
fixture; rm -r "$base/scripts"; mkdir "$base/scripts"; red "base with no checks" "holds no guards"

[ "$rc" -eq 0 ] || exit 1
echo "SELF-TEST OK: prove_tests_ran_test.sh"
