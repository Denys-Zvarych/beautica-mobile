#!/usr/bin/env bash
# Shard counts and unit shard lists, counted from the tree (phase 692 D4). No cache, no timings.
#
# A flow of the base lists stays required while its file is in the tree, listed or not (a line
# taken off counts from the next PR). Gone AND listed in neither tree list: not required. Gone but
# still listed: red.
#
# env: PROFILE pr|full (required), EXTRA_FLOWS (ci_profile.sh extra_flows),
#      REPO_DIR (tree under test, default .), SHARD_OUT_DIR (required), GITHUB_OUTPUT.
# Flow lists: the emulator set of `pr` comes from the lists NEXT TO THIS SCRIPT (base);
# the host set is the tree's flows minus the TREE's host_exclude_flows.txt (what the host runs).
# Both TREE lists are validated: each entry must be a flow of the tree.
# outputs: unit_count unit_shards host_count host_shards emu_count emu_shards (JSON arrays 1..N)
# files:   $SHARD_OUT_DIR/unit-shard-<i>.txt, unit-all.txt, and emu-flows.txt (pr only)
# Exit 1 on anything empty, odd or missing: a file is never silently left out.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "ci_shards RED: $*"; exit 1; }
profile="${PROFILE:-}"
case "$profile" in pr | full) ;; *) die "unknown PROFILE" ;; esac
out="${SHARD_OUT_DIR:-}"; [ -n "$out" ] || die "SHARD_OUT_DIR is required"
mkdir -p "$out"; rm -f "$out"/unit-shard-*.txt "$out/unit-all.txt" "$out/emu-flows.txt"
out="$(cd "$out" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
cd "${REPO_DIR:-.}" || die "REPO_DIR not found"

[ -d test ] && [ -d integration_test ] || die "test/ or integration_test/ is missing"
[ -z "$(find test integration_test -type l)" ] || die "symlink under test/ or integration_test/"

# Goldens live in test/golden/ only: elsewhere the unit shards exclude the tag and nothing would run them.
# Any quoted 'golden' counts: a tag can reach a test through a list, a constant or a second line.
gold="$(find test -type f -name '*_test.dart' ! -path 'test/golden/*' -exec grep -lE "goldenTest\(|['\"]golden['\"]" {} + || true)"
[ -z "$gold" ] || die "golden tests outside test/golden/: $(printf '%s' "$gold" | tr -c 'A-Za-z0-9_./\n' '?' | paste -sd' ' -)"
# A flow in an unknown subfolder would be run by nobody.
odd="$(find integration_test -mindepth 2 -name '*_test.dart' ! -path 'integration_test/patrol/*' ! -path 'integration_test/ios/*' ! -path 'integration_test/perf/*')"
[ -z "$odd" ] || die "test files in an integration_test subfolder that nothing runs: $(printf '%s' "$odd" | tr -c 'A-Za-z0-9_./\n' '?' | paste -sd' ' -)"

# Unit universe: every test file outside test/golden/ (the goldens job runs that directory).
find test -type f -name '*_test.dart' ! -path 'test/golden/*' | LC_ALL=C sort >"$out/unit-all.txt"
[ -s "$out/unit-all.txt" ] || die "no unit test files"
if grep -Evq '^test/[A-Za-z0-9_./-]+_test\.dart$' "$out/unit-all.txt" || grep -qE '/\.|\.\.' "$out/unit-all.txt"; then
  die "a test path has unexpected characters or a dot directory"
fi

find integration_test -maxdepth 1 -type f -name '*_test.dart' | sed 's|^integration_test/||' | LC_ALL=C sort >"$tmp/flows"
[ -s "$tmp/flows" ] || die "no flow files"
! grep -Evq '^[A-Za-z0-9_]+_test\.dart$' "$tmp/flows" || die "a flow file name has unexpected characters"

flow_list() { # <file> <out>: entries, comments stripped; each must be a flow of the tree
  [ -f "$1" ] || die "flow list ${1##*/} is missing"
  sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$1" | LC_ALL=C sort -u >"$2"
  [ -s "$2" ] || die "flow list ${1##*/} is empty"
  local bad; bad="$(grep -vxF -f "$tmp/flows" "$2" || true)"
  [ -z "$bad" ] || die "${1##*/} or EXTRA_FLOWS names no flow of the tree: $(printf '%s' "$bad" | tr -c 'A-Za-z0-9_.\n' '?' | paste -sd' ' -)"
}

flow_list tool/ci/host_exclude_flows.txt "$tmp/excl"
flow_list tool/ci/device_smoke_flows.txt "$tmp/tree_smoke"
# The base lists against the tree: $tmp/base = base-listed flows whose file is still there.
: >"$tmp/base.raw"
for l in device_smoke_flows.txt host_exclude_flows.txt; do
  [ -f "$here/$l" ] || die "base flow list $l is missing"
  sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$here/$l" >"$tmp/one"
  [ -s "$tmp/one" ] || die "base flow list $l is empty"
  cat "$tmp/one" >>"$tmp/base.raw"
done
# A tree line for a missing file is already red (flow_list above), so "not a flow" = gone and unlisted.
LC_ALL=C sort -u "$tmp/base.raw" | grep -xF -f "$tmp/flows" >"$tmp/base" || true
host_n="$(grep -cvxF -f "$tmp/excl" "$tmp/flows" || true)"
[ "$host_n" -gt 0 ] || die "no host flows left"

count() { # <files> <per shard> <cap>
  local n=$((($1 + $2 - 1) / $2)); [ "$n" -le "$3" ] || n="$3"; echo "$n"
}
unit_n="$(wc -l <"$out/unit-all.txt" | tr -d ' ')"
units="$(count "$unit_n" 260 6)"
hosts="$(count "$host_n" 100 3)"
if [ "$profile" = pr ]; then
  printf '%s\n' "${EXTRA_FLOWS:-}" | tr ',' '\n' | sed '/^$/d' >"$tmp/extra.raw"
  : >"$tmp/extra"
  if [ -s "$tmp/extra.raw" ]; then flow_list "$tmp/extra.raw" "$tmp/extra"; fi
  LC_ALL=C sort -u "$tmp/base" "$tmp/extra" >"$out/emu-flows.txt"
  [ -s "$out/emu-flows.txt" ] || die "the emulator set is empty"
  emus="$(count "$(wc -l <"$out/emu-flows.txt" | tr -d ' ')" 8 6)"
else
  emus="$(count "$(wc -l <"$tmp/flows" | tr -d ' ')" 20 12)"
fi

# Deal the unit files: biggest first, each to the lightest shard (ties: lowest number).
find test -type f -name '*_test.dart' ! -path 'test/golden/*' -exec wc -c {} + |
  awk '$2 != "total" { print $1, $2 }' | LC_ALL=C sort -k1,1nr -k2,2 |
  awk -v n="$units" -v out="$out" '
    { best = 1; for (s = 2; s <= n; s++) if (load[s] + 0 < load[best] + 0) best = s
      load[best] += $1 + 1; print $2 > (out "/unit-shard-" best ".txt") }'
i=1
while [ "$i" -le "$units" ]; do
  [ -s "$out/unit-shard-$i.txt" ] || die "unit shard $i is empty"
  LC_ALL=C sort -o "$out/unit-shard-$i.txt" "$out/unit-shard-$i.txt"
  i=$((i + 1))
done
cat "$out"/unit-shard-*.txt | LC_ALL=C sort | cmp -s - "$out/unit-all.txt" || die "unit shards do not add up to the unit list"

json() { local i=1 s="["; while [ "$i" -le "$1" ]; do s="$s$i"; [ "$i" -eq "$1" ] || s="$s,"; i=$((i + 1)); done; echo "$s]"; }
emit() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf '%s=%s\n' "$1" "$2" >>"$GITHUB_OUTPUT"; fi
  printf '%s=%s\n' "$1" "$2"
}
emit unit_count "$units"
emit unit_shards "$(json "$units")"
emit host_count "$hosts"
emit host_shards "$(json "$hosts")"
emit emu_count "$emus"
emit emu_shards "$(json "$emus")"
