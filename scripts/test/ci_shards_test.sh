#!/usr/bin/env bash
# Self-test of tool/ci/ci_shards.sh (phase 692 D4) on a generated tree.
# CI_SRC (env) points at another copy of tool/ci, for falsification.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="${CI_SRC:-$here/../../tool/ci}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0
ok() { if [ "$2" = "$3" ]; then printf '  PASS  %s\n' "$1"; else printf '  FAIL  %s: want [%s] got [%s]\n' "$1" "$2" "$3"; rc=1; fi; }
echo "ci_shards_test"
mkdir -p "$tmp/ci"; cp "$src/ci_shards.sh" "$tmp/ci/"
repo="$tmp/repo"; out="$tmp/out"

tree() { # <unit files> <flows> <excluded flows>
  rm -rf "$repo"; mkdir -p "$repo/test/unit" "$repo/test/golden" "$repo/integration_test/support" "$repo/tool/ci"
  local i=1
  while [ "$i" -le "$1" ]; do : >"$repo/test/unit/u${i}_test.dart"; i=$((i + 1)); done
  : >"$repo/test/golden/g_test.dart"; : >"$repo/test/unit/helper.dart"
  i=1
  while [ "$i" -le "$2" ]; do : >"$repo/integration_test/f${i}_test.dart"; i=$((i + 1)); done
  : >"$repo/integration_test/support/s.dart"
  i=1; : >"$repo/tool/ci/host_exclude_flows.txt"
  while [ "$i" -le "$3" ]; do echo "f${i}_test.dart" >>"$repo/tool/ci/host_exclude_flows.txt"; i=$((i + 1)); done
  cp "$repo/tool/ci/host_exclude_flows.txt" "$tmp/ci/host_exclude_flows.txt"
  echo "f1_test.dart" >"$tmp/ci/device_smoke_flows.txt"
  cp "$tmp/ci/device_smoke_flows.txt" "$repo/tool/ci/"
}
run() { # [env...]
  env -u GITHUB_OUTPUT PROFILE=pr EXTRA_FLOWS= REPO_DIR="$repo" SHARD_OUT_DIR="$out" "$@" bash "$tmp/ci/ci_shards.sh" >"$tmp/log" 2>&1
  code=$?
}
get() { sed -n "s/^$1=//p" "$tmp/log"; }

tree 0 5 1; run; ok "0 test files is red" 1 "$code"
tree 1 5 1; run; ok "1 file: 1 shard" "0 1 [1]" "$code $(get unit_count) $(get unit_shards)"
for c in "260 1" "261 2" "520 2" "521 3" "1037 4" "1300 5" "1301 6" "1560 6" "1561 6"; do
  set -- $c; tree "$1" 5 1; run; ok "$1 unit files" "$2" "$(get unit_count)"
done

# every unit file exactly once, golden and helper files never; same tree -> same result
tree 521 5 1
i=1; while [ "$i" -le 521 ]; do head -c $((i % 37 * 10)) /dev/zero >"$repo/test/unit/u${i}_test.dart"; i=$((i + 1)); done
run
(cd "$repo" && find test/unit -name '*_test.dart' | LC_ALL=C sort) >"$tmp/want"
ok "every file exactly once" same "$(cat "$out"/unit-shard-*.txt | LC_ALL=C sort | cmp -s - "$tmp/want" && echo same || echo differs)"
ok "no empty shard" 3 "$(find "$out" -name 'unit-shard-*.txt' -size +0 | wc -l | tr -d ' ')"
cat "$out"/unit-shard-*.txt >"$tmp/first"; run
ok "same tree, same result" same "$(cat "$out"/unit-shard-*.txt | cmp -s - "$tmp/first" && echo same || echo differs)"
tree 261 5 1; head -c 5000 /dev/zero >"$repo/test/unit/u7_test.dart"; run
ok "the biggest file is dealt first" test/unit/u7_test.dart "$(grep -x test/unit/u7_test.dart "$out/unit-shard-1.txt")"

# host = (flows - tree excludes) / 100, cap 3
for c in "101 1 1" "102 1 2" "201 1 2" "202 1 3" "301 1 3" "400 1 3"; do
  set -- $c; tree 1 "$1" "$2"; run; ok "$1 flows, $2 excluded: host" "$3" "$(get host_count)"
done
# emulator pr = union(base smoke, base exclude, extras) / 8, cap 6
for c in "8 1" "9 2" "40 5" "41 6" "48 6" "49 6"; do
  set -- $c; tree 1 100 "$1"; run; ok "$1 fixed flows: emu pr" "$2" "$(get emu_count)"
done
tree 1 100 8; run EXTRA_FLOWS=f50_test.dart,f51_test.dart
ok "extras join the emulator set" "2 10" "$(get emu_count) $(wc -l <"$out/emu-flows.txt" | tr -d ' ')"
# emulator full = all flows / 20, cap 12
for c in "20 1" "21 2" "214 11" "220 11" "221 12" "240 12" "241 12"; do
  set -- $c; tree 1 "$1" 1; run PROFILE=full; ok "$1 flows: emu full" "$2" "$(get emu_count)"
done
ok "json matrix" "[1,2,3,4,5,6,7,8,9,10,11,12]" "$(get emu_shards)"

for d in ios perf patrol; do tree 1 5 1; mkdir "$repo/integration_test/$d"; : >"$repo/integration_test/$d/x_test.dart"; run; ok "flow folder $d is allowed" 0 "$code"; done
tree 1 5 1; : >"$repo/integration_test/support/x_test.dart"; run; ok "a test in another subfolder is red" 1 "$code"
for g in "goldenTest(" "@Tags(['golden'])" "test('x', f, tags: 'golden');" \
  'const t = "golden";' "test('x', f, tags: <String>[g(), 'golden']);"; do
  tree 1 5 1; echo "$g" >"$repo/test/unit/u1_test.dart"; run; ok "golden outside test/golden/: $g" 1 "$code"
done
tree 1 5 1; echo "goldenTest(" >"$repo/test/golden/g_test.dart"; run; ok "golden inside test/golden/" 0 "$code"
tree 1 5 1; run PROFILE=; ok "empty profile is red" 1 "$code"
run PROFILE=nightly; ok "unknown profile is red" 1 "$code"
run EXTRA_FLOWS=nope_test.dart; ok "extra that is no flow is red" 1 "$code"
rm "$repo/integration_test/f1_test.dart"; run; ok "a smoke flow deleted from the tree is red" 1 "$code"
tree 1 5 1; : >"$tmp/ci/device_smoke_flows.txt"; run; ok "empty base smoke list is red" 1 "$code"
tree 1 5 1; : >"$repo/tool/ci/device_smoke_flows.txt"; run; ok "empty tree smoke list is red" 1 "$code"
tree 1 5 1; rm "$repo/tool/ci/host_exclude_flows.txt"; run; ok "missing exclude list is red" 1 "$code"
tree 1 0 0; run; ok "no flows is red" 1 "$code"
tree 1 5 5; run; ok "no host flow left is red" 1 "$code"
tree 1 5 1; : >"$repo/test/unit/a b_test.dart"; run; ok "odd file name is red" 1 "$code"
tree 1 5 1; ln -s u1_test.dart "$repo/test/unit/l_test.dart"; run; ok "symlink is red" 1 "$code"
tree 1 5 1; mkdir "$repo/test/.x"; : >"$repo/test/.x/a_test.dart"; run; ok "dot directory is red" 1 "$code"

# A flow of a base list: gone/kept x lines gone/left, for the smoke list and the host-exclude list.
# smoke = f1, host-excluded = f2 (both base and tree start so).
listed() { tree 1 30 0; echo f1_test.dart >"$tmp/ci/device_smoke_flows.txt"; cp "$tmp/ci/device_smoke_flows.txt" "$repo/tool/ci/"
  printf 'f2_test.dart\nf3_test.dart\n' >"$tmp/ci/host_exclude_flows.txt"; cp "$tmp/ci/host_exclude_flows.txt" "$repo/tool/ci/"
  printf 'f1_test.dart\nf4_test.dart\n' >"$tmp/ci/device_smoke_flows.txt"; cp "$tmp/ci/device_smoke_flows.txt" "$repo/tool/ci/"; }
unlist() { local l; for l in device_smoke_flows.txt host_exclude_flows.txt; do sed -i.bak "/^$1\$/d" "$repo/tool/ci/$l"; rm -f "$repo/tool/ci/$l.bak"; done; }
for spec in "smoke f1_test.dart" "host-exclude f2_test.dart"; do
  set -- $spec; l="$1" f="$2"
  for profile in pr full; do
    listed; rm "$repo/integration_test/$f"; unlist "$f"; run PROFILE="$profile"
    ok "$l $profile: file and lines gone: green" 0 "$code"
    [ "$profile" = full ] || ok "$l: and not required" 0 "$(grep -cx "$f" "$out/emu-flows.txt")"
    listed; rm "$repo/integration_test/$f"; run PROFILE="$profile"; ok "$l $profile: file gone, line left: red" 1 "$code"
    listed; unlist "$f"; run PROFILE="$profile"; ok "$l $profile: line gone, file left: green" 0 "$code"
    [ "$profile" = full ] || ok "$l: and still required" 1 "$(grep -cx "$f" "$out/emu-flows.txt")"
    listed; run PROFILE="$profile"; ok "$l $profile: nothing changed" 0 "$code"
  done
done
listed; rm "$repo/integration_test/f1_test.dart"; unlist f1_test.dart
echo f1_test.dart >>"$repo/tool/ci/host_exclude_flows.txt"; run; ok "gone, moved to the other list: red" 1 "$code"

[ "$rc" -eq 0 ] || exit 1
echo "SELF-TEST OK: ci_shards_test.sh"
