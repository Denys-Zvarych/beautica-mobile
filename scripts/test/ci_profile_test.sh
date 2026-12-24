#!/usr/bin/env bash
# Self-test of tool/ci/ci_profile.sh (phase 692 D1/D2) on a throwaway git repo.
# CI_SRC (env) points at another copy of tool/ci, for falsification.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="${CI_SRC:-$here/../../tool/ci}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0
ok() { # <label> <expected> <actual>
  if [ "$2" = "$3" ]; then printf '  PASS  %s\n' "$1"; else printf '  FAIL  %s: want [%s] got [%s]\n' "$1" "$2" "$3"; rc=1; fi
}
echo "ci_profile_test"

mkdir -p "$tmp/ci" "$tmp/repo"
cp "$src/ci_profile.sh" "$tmp/ci/"
printf '# c\nsmoke_test.dart\n' >"$tmp/ci/device_smoke_flows.txt"
printf 'excl_test.dart\n' >"$tmp/ci/host_exclude_flows.txt"
cd "$tmp/repo" || exit 1
git init -q . && git config user.email t@example.invalid && git config user.name t && git config commit.gpgsign false
mkdir -p docs lib integration_test scripts/test scripts/perf/tests test
for f in docs/a.md lib/a.dart integration_test/gone_test.dart scripts/forbid_b.sh scripts/test/b_test.sh scripts/perf/tests/b.test.sh test/old_test.dart; do echo "$f $RANDOM body" >"$f"; done
git add -A && git commit -qm base
base="$(git rev-parse HEAD)"

change() { # <paths to add/modify...>: a commit on top of base; sets $head
  git checkout -q --detach "$base"
  local p
  for p in "$@"; do mkdir -p "$(dirname "$p")"; echo "x $p" >>"$p"; done
  git add -A -f && git commit -q --allow-empty -m c
  head="$(git rev-parse HEAD)"
}
run() { # [env assignments...]
  env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=pull_request LABELS= PR_BASE_REF=dev REF_NAME=x \
    BASE_SHA="$base" HEAD_SHA="$head" "$@" bash "$tmp/ci/ci_profile.sh" >"$tmp/out" 2>&1
  code=$?
}
get() { sed -n "s/^$1=//p" "$tmp/out"; }
both='[{"api-level":34,"target":"default"},{"api-level":36,"target":"google_apis"}]'
api34='[{"api-level":34,"target":"default"}]'
sum() { echo "$(get profile) $(get docs_only) $(get patrol_matrix) $(get profile_drive)"; }

change lib/a.dart
run; ok "PR to dev" "pr false [] false" "$(sum)"
run PR_BASE_REF=main; ok "PR to main" "full false $both false" "$(sum)"
run PR_BASE_REF=main PR_HEAD_REF=dev; ok "promotion and fork branch named dev to main" "full false $both false" "$(sum)"
run PR_BASE_REF=dev PR_HEAD_REF=dev PR_HEAD_REPO=fork/x; ok "fork branch named dev to dev" "pr false [] false" "$(sum)"
run PR_BASE_REF=release; ok "PR to another base" full "$(get profile)"
run LABELS=full-ci; ok "label full-ci" "full false $both false" "$(sum)"
run LABELS=bug,run-patrol; ok "label run-patrol" "pr false $both true" "$(sum)"
run LABELS=not-full-ci-really; ok "look-alike label" pr "$(get profile)"
env -u LABELS -u GITHUB_OUTPUT EVENT_NAME=pull_request PR_BASE_REF=dev BASE_SHA="$base" HEAD_SHA="$head" \
  bash "$tmp/ci/ci_profile.sh" >"$tmp/out" 2>&1
ok "labels unreadable" "full false $both true" "$(sum)"
run EVENT_NAME=push REF_NAME=dev; ok "push dev" "full false $both false" "$(sum)"
run EVENT_NAME=push REF_NAME=main; ok "push main: no patrol" "full false [] false" "$(sum)"
run EVENT_NAME=workflow_dispatch; ok "dispatch" "full false $both true" "$(sum)"
run EVENT_NAME=; ok "empty event" full "$(get profile)"
run EVENT_NAME=schedule; ok "unknown event" full "$(get profile)"

run HEAD_SHA="$base"; ok "empty diff" "full false" "$(get profile) $(get docs_only)"
run BASE_SHA=0123456789012345678901234567890123456789; ok "failed diff" "full false" "$(get profile) $(get docs_only)"
run BASE_SHA=; ok "no base sha" full "$(get profile)"
run BASE_SHA=HEAD; ok "base is not a sha" full "$(get profile)"

change docs/a.md README.md deep/dir/x.md docs/img.png
run; ok "docs only" "pr true" "$(get profile) $(get docs_only)"
run LABELS=full-ci; ok "docs only + full-ci" "full false" "$(get profile) $(get docs_only)"
run EVENT_NAME=push REF_NAME=dev; ok "docs only push is full" "full false" "$(get profile) $(get docs_only)"
change docs/a.md lib/a.dart
run; ok "docs + one code file" "pr false" "$(get profile) $(get docs_only)"
git checkout -q --detach "$base" && git mv docs/a.md lib/moved.dart && git commit -qm mv; head="$(git rev-parse HEAD)"
run; ok "rename out of docs/" "pr false" "$(get profile) $(get docs_only)"
git checkout -q --detach "$base" && git mv lib/a.dart docs/moved.md && git commit -qm mv; head="$(git rev-parse HEAD)"
run; ok "rename into docs/" false "$(get docs_only)"

for p in android/app/build.gradle x/AndroidManifest.xml AndroidManifest.xml integration_test/patrol/a_patrol_test.dart \
         lib/routing/r.dart lib/main.dart pubspec.yaml .github/workflows/pr-validate.yml; do
  change "$p"; run; ok "native path $p" "$api34" "$(get patrol_matrix)"
done
change .github/workflows/other.yml lib/routes.dart; run; ok "non-native look-alikes" "[]" "$(get patrol_matrix)"

change docs/a.md x.yaml; run; ok "docs + yaml is not docs only" false "$(get docs_only)"
for p in build build/x trusted .dart_tool .dart_tool/x trusted/tool/ci/x.sh; do
  change "$p"; run; ok "forbidden $p is red" 1 "$code"
done

flows() { # <n>: n changed flow files f01..; sets $head
  local i=1 list=()
  while [ "$i" -le "$1" ]; do list+=("integration_test/f$(printf '%02d' "$i")_test.dart"); i=$((i + 1)); done
  change lib/a.dart ${list[@]+"${list[@]}"}
}
names() { local i="$1" s=""; while [ "$i" -le "$2" ]; do s="$s${s:+,}f$(printf '%02d' "$i")_test.dart"; i=$((i + 1)); done; echo "$s"; }
flows 0; run; ok "0 changed flows" "/" "$(get extra_flows)/$(get deferred_flows)"
flows 1; run; ok "1 changed flow" "$(names 1 1)/" "$(get extra_flows)/$(get deferred_flows)"
flows 10; run; ok "10 changed flows" "$(names 1 10)/" "$(get extra_flows)/$(get deferred_flows)"
flows 11; run; ok "11 changed flows" "$(names 1 10)/$(names 11 11)" "$(get extra_flows)/$(get deferred_flows)"
run GITHUB_STEP_SUMMARY="$tmp/summary"
ok "summary lists the deferred flow" 1 "$(grep -c "after the merge: f11_test.dart" "$tmp/summary")"
run LABELS=full-ci; ok "full: no extras" "/" "$(get extra_flows)/$(get deferred_flows)"
change integration_test/smoke_test.dart integration_test/excl_test.dart integration_test/support/h_test.dart
run; ok "fixed and nested flows are not extras" "" "$(get extra_flows)"
git checkout -q --detach "$base" && git rm -q integration_test/gone_test.dart && git commit -qm rm; head="$(git rev-parse HEAD)"
run; ok "deleted flow is not an extra" "pr/" "$(get profile)/$(get extra_flows)"

for p in .github/x.yml tool/ci/x.sh scripts/ci/x.sh scripts/verify_guards.sh dart_test.yaml test/flutter_test_config.dart test/ci/x_test.dart; do
  change "$p"; run; ok "CI file $p" true "$(get ci_files)"
done
change lib/a.dart scripts/forbid_x.sh scripts/retired_checks.txt; run; ok "new guards are not CI files" false "$(get ci_files)"
for p in scripts/forbid_b.sh scripts/test/b_test.sh scripts/perf/tests/b.test.sh flutter_test_config.dart test/golden/flutter_test_config.dart; do
  change "$p"; run; ok "changed $p" true "$(get ci_files)"
done
for f in integration_test/gone_test.dart test/old_test.dart; do
  git checkout -q --detach "$base" && git rm -q "$f" && git commit -qm rm; head="$(git rev-parse HEAD)"
  run; ok "removed $f is warned" 1 "$(grep -c "::warning::this PR removes test files: $f" "$tmp/out")"
done
git checkout -q --detach "$base" && git mv test/old_test.dart test/new_test.dart && git commit -qm mv; head="$(git rev-parse HEAD)"
run; ok "a renamed test is not warned" 0 "$(grep -c "removes test files" "$tmp/out")"

run GITHUB_OUTPUT="$tmp/gh"; ok "writes GITHUB_OUTPUT" "profile=pr" "$(grep '^profile=' "$tmp/gh")"
rm "$tmp/ci/device_smoke_flows.txt"; run; ok "missing flow list is red" 1 "$code"

[ "$rc" -eq 0 ] || exit 1
echo "SELF-TEST OK: ci_profile_test.sh"
