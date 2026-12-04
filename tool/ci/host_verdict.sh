#!/usr/bin/env bash
# Per-file verdicts from a package:test JSON event stream (phase 603 WP6, S9).
# Used for BOTH tiers: the host shard's `--file-reporter json:` file, and the
# emulator's kept events (it-diag-shard-K/attempt-N/events.json, filtered by
# run_it_attempt.sh IT_EVENTS_KEEP: no test names, hence no name-based logic here).
#
#   host_verdict.sh <events.json> <out.json> [--entry <aggregator.dart>] [--tier host|emulator] [--shard K]
#
# Writes {tier, shard, truncated, load_error, duration_ms, files:[{file, verdict, cases, detail}]}.
#   file     `<group>_test.dart` (the aggregator group name is the flow file minus `_test.dart`)
#   verdict  pass | fail | skip  (skip = every case skipped)
#   cases    executed (non-hidden, non-skipped) testDone count, the parity count
#   detail   "" | failed | hang | not run | load error
# A test that started but never finished is `fail (hang)` (the shard was killed: timeout). The
# fake-mode watchdog (603 S9) fails the hung test and ends the process: package:test then reports
# every later test as errored WITHOUT an `error` event (cancelled, the run_it_attempt.sh rule); the
# group of the last real failure is `fail (hang)`, the cancelled ones `fail (not run)`. A file with fewer started tests than its group's testCount, or no
# group at all (listed in --entry), is `fail (not run)`: never a skip, never silently green.
# truncated = some started test never finished, or the stream is missing/empty.
# Exit: 0 when the file was written (a failing verdict is DATA, not an error); 2 on usage.
set -uo pipefail
events="${1:?events.json}"; out="${2:?out.json}"; shift 2
entry=""; tier=host; shard=0
while [ $# -gt 0 ]; do
  case "$1" in
    --entry) entry="${2:?}"; shift 2 ;;
    --tier) tier="${2:?}"; shift 2 ;;
    --shard) shard="${2:?}"; shift 2 ;;
    *) echo "host_verdict: unknown argument $1" >&2; exit 2 ;;
  esac
done
case "$tier" in host | emulator) ;; *) echo "host_verdict: bad --tier $tier" >&2; exit 2 ;; esac
[[ "$shard" =~ ^[0-9]+$ ]] || { echo "host_verdict: bad --shard" >&2; exit 2; }
want='[]'
if [ -n "$entry" ] && [ -f "$entry" ]; then
  want="$(sed -n "s/^  group('\([A-Za-z0-9_]*\)'.*/\1/p" "$entry" | jq -R -s -c 'split("\n") | map(select(. != ""))')"
fi
src="$events"; [ -s "$events" ] || src=/dev/null
jq -R -s -c --arg tier "$tier" --argjson shard "$shard" --argjson want "$want" '
  split("\n") | map(fromjson? // empty) | map(select(type == "object")) as $ev
  | ($ev | map(select(.type == "group") | .group)) as $gs
  | ($gs | map(select(.parentID == null) | .id)) as $roots
  | ($gs | map(select(.parentID as $p | $roots | any(. == $p)))) as $tops
  | ($ev | map(select(.type == "testStart") | .test)) as $ts
  | ($ev | map(select(.type == "testDone"))) as $dn
  | ($ev | map(select(.type == "error") | .testID)) as $errids
  | ($dn | map({key: (.testID | tostring), value: .}) | from_entries) as $dmap
  | ($dn | map(select(.hidden != true and .result != "success" and (.testID as $i | $errids | any(. == $i) | not))) | length > 0) as $anycancelled
  | ($dn | map(select(.hidden != true and .result != "success" and (.testID as $i | $errids | any(. == $i)))) | map(.testID) | max) as $lastbad
  | ($dn | any(.hidden == true and .result != "success")) as $loaderr
  | ($tops | map(. as $g
      | ($ts | map(select(.groupIDs | any(. == $g.id)))) as $st
      | ($st | map(select($dmap[(.id | tostring)] == null))) as $unf
      | ($st | map($dmap[(.id | tostring)] | select(. != null and .hidden != true))) as $d
      | ($d | map(select(.result != "success" and (.testID as $i | $errids | any(. == $i))))) as $bad
      | ($d | map(select(.result != "success" and (.testID as $i | $errids | any(. == $i) | not)))) as $canc
      | ($d | map(select(.result == "success" and .skipped != true))) as $ok
      | ($d | map(select(.skipped == true))) as $sk
      | (($d | length) + ($unf | length)) as $seen
      | { file: ($g.name + "_test.dart"), cases: ($ok | length)
        } + (
          if ($bad | length) > 0 then {verdict: "fail", detail: (if $anycancelled and (($bad | map(.testID) | max) == $lastbad) then "hang" else "failed" end)}
          elif ($canc | length) > 0 then {verdict: "fail", detail: "not run"}
          elif ($unf | length) > 0 then {verdict: "fail", detail: "hang"}
          elif $seen < $g.testCount then {verdict: "fail", detail: "not run"}
          elif ($ok | length) == 0 and ($sk | length) > 0 then {verdict: "skip", detail: ""}
          elif ($ok | length) == 0 then {verdict: "fail", detail: "not run"}
          else {verdict: "pass", detail: ""} end))) as $seenfiles
  | ($seenfiles | map(.file)) as $names
  | ($want | map(. + "_test.dart") | map(select(. as $w | $names | any(. == $w) | not))
      | map({file: ., cases: 0, verdict: "fail", detail: (if $loaderr then "load error" else "not run" end)})) as $missing
  | { tier: $tier, shard: $shard,
      truncated: (($ev | length) == 0 or ($ts | any(.id as $i | $dmap[($i | tostring)] == null))),
      load_error: $loaderr,
      duration_ms: ($ev | map(.time // 0) | max // 0),
      files: (($seenfiles + $missing) | sort_by(.file)) }' "$src" >"$out.tmp" && mv -f "$out.tmp" "$out"
