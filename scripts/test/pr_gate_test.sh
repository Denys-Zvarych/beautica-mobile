#!/usr/bin/env bash
# Self-test of tool/ci/pr_gate.sh (phase 692 D10) on a throwaway git repo.
# CI_SRC (env) points at another copy of tool/ci, for falsification.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="${CI_SRC:-$here/../../tool/ci}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0
echo "pr_gate_test"
ci="$tmp/ci"; mkdir -p "$ci" "$tmp/repo"
cp "$src/pr_gate.sh" "$src/ci_profile.sh" "$ci/"
echo smoke_test.dart >"$ci/device_smoke_flows.txt"
echo excl_test.dart >"$ci/host_exclude_flows.txt"
cd "$tmp/repo" || exit 1
git init -q . && git config user.email t@example.invalid && git config user.name t && git config commit.gpgsign false
echo a >a.txt && git add -A && git commit -qm base
base="$(git rev-parse HEAD)"
change() { git checkout -q --detach "$base"; mkdir -p "$(dirname "$1")"; echo x >"$1"; git add -A && git commit -qm c; head="$(git rev-parse HEAD)"; }

all="plan static analyze unit goldens integration-host integration-shard apk prove tz-sweeps patrol integration-profile coverage"
context() { # <event> <labels> <base ref> <ref name>
  ev="$1" lb="$2" br="$3" rn="$4"
}
# needs: every job success, plan outputs = what the script computes
needs() {
  local outputs
  outputs="$(env -u GITHUB_OUTPUT EVENT_NAME="$ev" LABELS="$lb" PR_BASE_REF="$br" REF_NAME="$rn" BASE_SHA="$base" HEAD_SHA="$head" \
    bash "$ci/ci_profile.sh" | jq -R -s -c 'split("\n") | map(select(contains("=")) | capture("^(?<key>[^=]+)=(?<value>.*)$")) | from_entries')"
  jq -n -c --arg all "$all" --argjson o "$outputs" \
    '($all | split(" ") | map({key: ., value: {result: "success"}}) | from_entries) | .plan.outputs = $o'
}
run() { # <needs json> [env...]
  local n="$1"; shift
  env NEEDS_JSON="$n" EVENT_NAME="$ev" LABELS="$lb" PR_BASE_REF="$br" REF_NAME="$rn" BASE_SHA="$base" HEAD_SHA="$head" "$@" \
    bash "$ci/pr_gate.sh" >"$tmp/log" 2>&1
  code=$?
}
expect() { # <label> <code>
  if [ "$code" -eq "$2" ]; then [ -n "${quiet:-}" ] || printf '  PASS  %s\n' "$1"
  else printf '  FAIL  %s: exit %s, want %s\n' "$1" "$code" "$2"; sed 's/^/        /' "$tmp/log"; rc=1; fi
}

# matrix <name> <required jobs>: every job x failure / cancelled / skipped / missing
matrix() {
  local name="$1" req=" $2 " j r n g want bad
  g="$(needs)"
  run "$g"; expect "$name: all success" 0
  quiet=1; bad="$rc"
  for j in $all; do
    for r in failure cancelled skipped missing; do
      if [ "$r" = missing ]; then n="$(jq -c --arg j "$j" 'del(.[$j])' <<<"$g")"
      else n="$(jq -c --arg j "$j" --arg r "$r" '.[$j].result = $r' <<<"$g")"; fi
      want=0
      if [[ "$req" == *" $j "* ]]; then want=1
      elif [ "$j" != coverage ] && { [ "$r" = failure ] || [ "$r" = cancelled ]; }; then want=1; fi
      run "$n"; expect "$name: $j=$r" "$want"
    done
  done
  quiet=""
  [ "$rc" -ne "$bad" ] || printf '  PASS  %s: every job x failure/cancelled/skipped/missing\n' "$name"
}
core="plan static analyze unit goldens integration-host integration-shard apk prove"

change lib/a.dart; context pull_request "" dev x
matrix "pr" "$core"
change lib/main.dart; matrix "pr native" "$core patrol"
change lib/a.dart; context pull_request run-patrol dev x
matrix "pr run-patrol" "$core patrol integration-profile"
change docs/a.md; context pull_request "" dev x
matrix "docs only" "plan static analyze"
change lib/a.dart; context pull_request full-ci dev x
matrix "full-ci" "$core tz-sweeps patrol"
context pull_request "" main dev
matrix "promotion" "$core tz-sweeps patrol"
context push "" "" dev
matrix "push dev" "$core tz-sweeps patrol integration-profile"
context push "" "" main
matrix "push main" "$core tz-sweeps"
context workflow_dispatch "" "" main
matrix "dispatch" "$core tz-sweeps patrol integration-profile"

context pull_request "" dev x
g="$(needs)"
# falsify: integration-host removed from needs
run "$(jq -c 'del(."integration-host")' <<<"$g")"; expect "integration-host not in needs" 1
for k in profile docs_only patrol_matrix profile_drive extra_flows; do
  run "$(jq -c --arg k "$k" '.plan.outputs[$k] = "other"' <<<"$g")"; expect "plan's $k differs" 1
done
run "$(jq -c 'del(.plan.outputs)' <<<"$g")"; expect "plan has no outputs" 1
change lib/a.dart; g="$(needs)"
lie="$(jq -c '.plan.outputs.docs_only = "true" | .unit.result = "skipped"' <<<"$g")"
run "$lie"; expect "plan claims docs only on a code PR" 1
run ""; expect "empty needs" 1
run "{}"; expect "no jobs" 1
run "not json"; expect "bad JSON" 1
run '["plan"]'; expect "wrong shape" 1
run "$g" EVENT_NAME=; expect "empty event" 1
run "$(jq -c '."new-job" = {result: "failure"}' <<<"$g")"; expect "unknown failed job" 1
run "$(jq -c '.unit.result = "weird"' <<<"$g")"; expect "unknown result" 1
run "$(jq -c '.coverage.result = "failure"' <<<"$g")"; expect "coverage failure only warns" 0
grep -q '::warning::coverage' "$tmp/log" || { echo "  FAIL  no coverage warning"; rc=1; }

change tool/ci/x.sh; g="$(needs)"
run "$g"; expect "CI file touched stays green" 0
if grep -q '::warning::this PR changes CI files' "$tmp/log"; then echo "  PASS  CI file warning printed"; else echo "  FAIL  no CI file warning"; rc=1; fi
change build/x; run "$g"; expect "forbidden path in the diff is red" 1

# D11: the base has none of the scripts (the workflow then runs the PR copy): same verdict; a copy
# without its sibling fails closed.
change tool/ci/ci_profile.sh
if git cat-file -e "$base:tool/ci" 2>/dev/null; then echo "  FAIL  fixture base has tool/ci"; rc=1; fi
g="$(needs)"; run "$g"; expect "a diff adding the CI scripts is judged by the copy that runs" 0
mv "$ci/ci_profile.sh" "$tmp/aside"; run "$g"; expect "gate without ci_profile.sh is red" 1
mv "$tmp/aside" "$ci/ci_profile.sh"

[ "$rc" -eq 0 ] || exit 1
echo "SELF-TEST OK: pr_gate_test.sh"
