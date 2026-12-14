#!/usr/bin/env bash
# Table-driven self-test of tool/ci/plan.sh and tool/ci/gate.sh (phase 397).
# Case = event x labels x changed paths (+ forced merge-base failure).
# Prints `SELF-TEST OK: plan_sh_test.sh` on success.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
plan="$repo/tool/ci/plan.sh"
gate="$repo/tool/ci/gate.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0

# case <name> <event> <labels> <expect_mode> <expect_native> <fail_mb 0|1> <paths...>
case_plan() {
  local name="$1" event="$2" labels="$3" emode="$4" enative="$5" failmb="$6"; shift 6
  local f="$tmp/changes.txt" out
  : >"$f"
  for p in "$@"; do printf 'M\t%s\n' "$p" >>"$f"; done
  out="$(env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME="$event" LABELS="$labels" \
    BASE_SHA=b HEAD_SHA=h PLAN_CHANGES_FILE="$f" PLAN_FORCE_MERGE_BASE_FAIL="$failmb" \
    PLAN_OUT_DIR="$tmp/out" bash "$plan")"
  local gmode gnative
  gmode="$(sed -n 's/^mode=//p' <<<"$out")"; gnative="$(sed -n 's/^native=//p' <<<"$out")"
  if [ "$gmode" = "$emode" ] && [ "$gnative" = "$enative" ]; then
    printf '  PASS  %s\n' "$name"
  else
    printf '  FAIL  %s (want mode=%s native=%s, got mode=%s native=%s)\n' "$name" "$emode" "$enative" "$gmode" "$gnative"
    rc=1
  fi
}

echo "plan_sh_test"
case_plan "push dev -> full"                      push              ""            full      false 0 lib/a.dart
case_plan "push main -> full"                     push              ""            full      false 0
case_plan "workflow_dispatch -> full"             workflow_dispatch ""            full      false 0
case_plan "unknown event -> full (fail-safe)"     schedule          ""            full      false 0
case_plan "PR + full-ci -> full"                  pull_request      "x,full-ci"   full      false 0 lib/a.dart
case_plan "PR plain -> selective"                 pull_request      "bug"         selective false 0 lib/a.dart
case_plan "PR label substring is not full-ci"     pull_request      "not-full-ci" selective false 0 lib/a.dart
case_plan "PR pubspec.yaml -> native"             pull_request      ""            selective true  0 pubspec.yaml
case_plan "PR android/ -> native"                 pull_request      ""            selective true  0 android/app/build.gradle
case_plan "PR nested AndroidManifest -> native"   pull_request      ""            selective true  0 foo/src/AndroidManifest.xml
case_plan "PR patrol test -> native"              pull_request      ""            selective true  0 integration_test/patrol/x_test.dart
case_plan "PR lib/routing -> native"              pull_request      ""            selective true  0 lib/routing/app_router.dart
case_plan "577 PR lib/routing/route_names.dart -> native (glob)" pull_request "" selective true 0 lib/routing/route_names.dart
case_plan "577 PR added lib/routing/new_file.dart -> native"   pull_request "" selective true 0 lib/routing/new_file.dart
case_plan "PR lib/main.dart -> native"            pull_request      ""            selective true  0 lib/main.dart
case_plan "PR workflow file -> native"            pull_request      ""            selective true  0 .github/workflows/pr-validate.yml
case_plan "PR other workflow -> not native"       pull_request      ""            selective false 0 .github/workflows/gitleaks.yml
case_plan "PR docs only -> not native"            pull_request      ""            selective false 0 docs/x.md lib/features/a.dart
case_plan "PR failed merge-base -> full"          pull_request      ""            full      true  1 lib/a.dart

# Phase 566 L1/L3/L7: push selective on EVENT_BEFORE, it_fanout, selector_needed.
# case566 <name> <want "mode it_fanout selector_needed native"> <env...>
# Fixture diff = C566_PATH (default assets/a.png: NOT a selector-test input, L7).
case566() {
  local name="$1" want="$2"; shift 2
  printf 'M\t%s\n' "${C566_PATH:-assets/a.png}" >"$tmp/c566.txt"
  local out got
  out="$(env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY PLAN_CHANGES_FILE="$tmp/c566.txt" \
    PLAN_OUT_DIR="$tmp/o566" HEAD_SHA=h "$@" bash "$plan")"
  got="$(for k in mode it_fanout selector_needed native; do sed -n "s/^$k=//p" <<<"$out"; done | tr '\n' ' ')"
  if [ "$got" = "$want " ]; then printf '  PASS  566: %s\n' "$name"
  else printf '  FAIL  566: %s (want [%s] got [%s])\n' "$name" "$want" "$got"; rc=1; fi
}
z40="0000000000000000000000000000000000000000"
case566 "push, valid before -> selective, no fan-out, selector needed" "selective false true false" EVENT_NAME=push EVENT_BEFORE=abc1234
case566 "push, all-zero before -> full (fail-safe), no fan-out"      "full false true false"      EVENT_NAME=push EVENT_BEFORE="$z40"
case566 "push, empty before -> full (fail-safe)"                     "full false true false"      EVENT_NAME=push EVENT_BEFORE=
case566 "push, non-sha before -> full (fail-safe)"                   "full false true false"      EVENT_NAME=push "EVENT_BEFORE=x;y"
case566 "push, merge-base failure -> full"                           "full false true false"      EVENT_NAME=push EVENT_BEFORE=abc1234 PLAN_FORCE_MERGE_BASE_FAIL=1
case566 "PR draft -> it_fanout=false, selector not needed"           "selective false false false" EVENT_NAME=pull_request PR_DRAFT=true
case566 "PR draft + full-ci -> full, it_fanout=true"                 "full true true false"       EVENT_NAME=pull_request PR_DRAFT=true LABELS=full-ci
case566 "PR non-draft -> it_fanout=true"                             "selective true false false" EVENT_NAME=pull_request PR_DRAFT=false
case566 "PR, PR_DRAFT unset (old event) -> it_fanout=true"           "selective true false false" EVENT_NAME=pull_request
case566 "PR failed merge-base -> full, selector needed (fail-safe)"  "full true true true"        EVENT_NAME=pull_request PLAN_FORCE_MERGE_BASE_FAIL=1
case566 "dispatch -> full, it_fanout=true, selector needed"          "full true true false"       EVENT_NAME=workflow_dispatch
case566 "unknown event -> full, it_fanout=true, selector needed"     "full true true false"       EVENT_NAME=schedule
# Push over a REAL git diff (no fixture hook): base = before, the diff = before..HEAD.
pg="$tmp/push-repo"; git init -q "$pg"
pgg() { git -C "$pg" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
echo a >"$pg/a.txt"; pgg add -A; pgg commit -qm base; pbefore="$(pgg rev-parse HEAD)"
mkdir -p "$pg/lib"; echo b >"$pg/lib/b.dart"; pgg add -A; pgg commit -qm head; pafter="$(pgg rev-parse HEAD)"
out="$(cd "$pg" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=push EVENT_BEFORE="$pbefore" HEAD_SHA="$pafter" \
  PLAN_OUT_DIR="$tmp/o566g" bash "$plan")"
if grep -qx 'mode=selective' <<<"$out" && grep -qx "base=$pbefore" <<<"$out" && grep -qx 'changed_count=1' <<<"$out" \
   && grep -qxF $'A\tlib/b.dart' "$tmp/o566g/changes.txt"; then
  echo "  PASS  566: push real diff before..HEAD -> selective, base=before, 1 change"
else echo "  FAIL  566: push real diff ($out)"; rc=1; fi
out="$(cd "$pg" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=push EVENT_BEFORE=deadbeefdeadbeef HEAD_SHA="$pafter" \
  PLAN_OUT_DIR="$tmp/o566g" bash "$plan")"
grep -qx 'mode=full' <<<"$out" && echo "  PASS  566: push unreachable before -> full" || { echo "  FAIL  566: push unreachable before"; rc=1; }

# QA 566 invariants (owner: no quality loss). (1) full-ci / dispatch fan out, label
# match is exact; a promotion PR dev->main is a plain non-draft PR => fans out.
case566 "draft + full-ci among labels -> full, fan-out"              "full true true false"        EVENT_NAME=pull_request PR_DRAFT=true LABELS=bug,full-ci
case566 "draft + not-full-ci (substring) -> no fan-out"              "selective false false false" EVENT_NAME=pull_request PR_DRAFT=true LABELS=not-full-ci
case566 "dispatch ignores a stray PR_DRAFT=true -> full, fan-out"    "full true true false"        EVENT_NAME=workflow_dispatch PR_DRAFT=true
case566 "PR (not promotion) dev->other base, release label -> selective" "selective true false false" EVENT_NAME=pull_request PR_DRAFT=false LABELS=release PR_BASE_REF=dev PR_HEAD_REF=feat
# L11/Q1: promotion PR (base main, head dev) = full + fan-out + selector, draft or not,
# any labels; near-miss refs stay ordinary PRs.
for d in true false; do
  for l in "" bug full-ci run-patrol,release; do
    case566 "promotion PR draft=$d labels=[$l] -> full, fan-out, selector, native (577)" "full true true true" \
      EVENT_NAME=pull_request PR_DRAFT="$d" LABELS="$l" PR_BASE_REF=main PR_HEAD_REF=dev PR_HEAD_REPO=o/r REPO=o/r
  done
done
# Phase 577: a promotion PR is native whatever its diff (one patrol run per release).
C566_PATH=lib/features/x.dart case566 "577 promotion PR, non-native diff lib/features/x.dart, ready -> native" "full true true true" \
  EVENT_NAME=pull_request PR_DRAFT=false PR_BASE_REF=main PR_HEAD_REF=dev PR_HEAD_REPO=o/r REPO=o/r
case566 "promotion PR + merge-base failure -> full, fan-out, selector" "full true true true" \
  EVENT_NAME=pull_request PR_DRAFT=true PR_BASE_REF=main PR_HEAD_REF=dev PR_HEAD_REPO=o/r REPO=o/r PLAN_FORCE_MERGE_BASE_FAIL=1
# Phase 577: promotion needs head repo == this repo; a fork's `dev` (or an empty
# head repo / REPO) is an ordinary PR (selective on its diff, no forced patrol).
case566 "577 same-repo dev->main -> promotion" "full true true true" \
  EVENT_NAME=pull_request PR_DRAFT=false PR_BASE_REF=main PR_HEAD_REF=dev PR_HEAD_REPO=o/r REPO=o/r
case566 "577 fork dev->main -> not promotion" "selective true false false" \
  EVENT_NAME=pull_request PR_DRAFT=false PR_BASE_REF=main PR_HEAD_REF=dev PR_HEAD_REPO=fork/r REPO=o/r
case566 "577 dev->main, head repo empty -> not promotion" "selective true false false" \
  EVENT_NAME=pull_request PR_DRAFT=false PR_BASE_REF=main PR_HEAD_REF=dev PR_HEAD_REPO= REPO=o/r
case566 "577 dev->main, REPO and head repo both empty -> not promotion" "selective true false false" \
  EVENT_NAME=pull_request PR_DRAFT=false PR_BASE_REF=main PR_HEAD_REF=dev
case566 "base main, head feat (not promotion) draft -> deferred as usual" "selective false false false" \
  EVENT_NAME=pull_request PR_DRAFT=true PR_BASE_REF=main PR_HEAD_REF=feat
case566 "base dev, head dev-x (not promotion) draft -> deferred as usual" "selective false false false" \
  EVENT_NAME=pull_request PR_DRAFT=true PR_BASE_REF=dev PR_HEAD_REF=dev
case566 "push to main ignores stray PR refs -> push rules" "selective false true false" \
  EVENT_NAME=push EVENT_BEFORE=abc1234 PR_BASE_REF=main PR_HEAD_REF=dev
# TC-9 (L7/Q2): an e2e-leg input (.github/**, tool/ci/**) forces selector_needed=true
# on a selective PR (draft or ready); every other path keeps it false (the fast leg
# runs regardless). The glob list is pinned against what the e2e legs read in
# workflow_wiring_566_test.dart (566 TC-9).
for ip in .github/workflows/pr-validate.yml .github/actions/flutter-setup/action.yml .github/x \
          tool/ci/x.sh tool/ci/affected_tests/pubspec.lock tool/ci/affected_tests/lib/a.dart; do
  for d in true false; do
    nat=false; [ "$ip" = .github/workflows/pr-validate.yml ] && nat=true
    C566_PATH="$ip" case566 "e2e input $ip draft=$d -> e2e legs needed" "selective $([ $d = true ] && echo false || echo true) true $nat" \
      EVENT_NAME=pull_request PR_DRAFT="$d"
  done
done
for np in lib/a.dart test/a_test.dart integration_test/a_test.dart pubspec.yaml pubspec.lock api/pubspec.yaml \
          scripts/a.sh assets/a.png docs/x.md android/app/src/main/res/x.xml release-notes/whatsnew-uk ios/x.plist \
          tool/cix.sh .githubx/a tool/x.sh; do
  nat=false; case "$np" in android/* | pubspec.yaml) nat=true ;; esac
  C566_PATH="$np" case566 "non-e2e input $np -> e2e legs not needed" "selective true false $nat" EVENT_NAME=pull_request PR_DRAFT=false
done

# (3)+(4) A PR's selection is IDENTICAL to the pre-566 planner (verbatim fixture)
# for every draft flag: draft/ready only ever moves it_fanout, never what is selected.
oldp="$tmp/oldplan"; mkdir -p "$oldp"
cp "$here/fixtures/plan_base_pre566.sh" "$oldp/plan.sh"; cp "$repo/tool/ci/pubspec_version_only.sh" "$oldp/"
plan_sel() { # plan_sel <plan.sh> <cwd> <env...> -> selection outputs + changes.txt (no it_fanout)
  local p="$1" cwd="$2" o="$tmp/psel" out k; shift 2
  out="$(cd "$cwd" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY PLAN_OUT_DIR="$o" SELECTIVE_ENABLED=true "$@" bash "$p" 2>"$tmp/psel.err")" ||
    { echo "PLAN-ERROR"; cat "$tmp/psel.err" >&2; return 0; }
  for k in mode native run_all base head changed_count selection_count; do printf '%s=%s\n' "$k" "$(sed -n "s/^$k=//p" <<<"$out")"; done
  cat "$o/changes.txt"
}
pr_parity() { # pr_parity <name> <cwd> <env...>
  local name="$1" cwd="$2" want got d bad=""; shift 2
  want="$(plan_sel "$oldp/plan.sh" "$cwd" EVENT_NAME=pull_request "$@")"
  for d in unset false true; do
    if [ "$d" = unset ]; then got="$(plan_sel "$plan" "$cwd" EVENT_NAME=pull_request "$@")"
    else got="$(plan_sel "$plan" "$cwd" EVENT_NAME=pull_request PR_DRAFT="$d" "$@")"; fi
    [ "$got" = "$want" ] || bad="$bad draft=$d"
  done
  if [ -z "$bad" ] && [ "$want" != PLAN-ERROR ]; then printf '  PASS  566 parity: %s\n' "$name"
  else printf '  FAIL  566 parity: %s (differs from pre-566 at:%s)\n' "$name" "${bad:- planner error}"; rc=1; fi
}
pfx() { : >"$tmp/pfx.txt"; for l in "$@"; do printf '%s\n' "$l" >>"$tmp/pfx.txt"; done; }
pfx $'M\tlib/a.dart';                        pr_parity "plain lib change"            "$repo" BASE_SHA=b HEAD_SHA=h PLAN_CHANGES_FILE="$tmp/pfx.txt"
pr_parity "plain lib change, bug label"       "$repo" BASE_SHA=b HEAD_SHA=h PLAN_CHANGES_FILE="$tmp/pfx.txt" LABELS=bug
pr_parity "full-ci label"                     "$repo" BASE_SHA=b HEAD_SHA=h PLAN_CHANGES_FILE="$tmp/pfx.txt" LABELS=x,full-ci
pr_parity "merge-base failure (fail-safe)"    "$repo" BASE_SHA=b HEAD_SHA=h PLAN_CHANGES_FILE="$tmp/pfx.txt" PLAN_FORCE_MERGE_BASE_FAIL=1
pfx $'M\tpubspec.yaml' $'A\tandroid/app/x.gradle' $'D\tdocs/x.md'; pr_parity "native + docs mix" "$repo" BASE_SHA=b HEAD_SHA=h PLAN_CHANGES_FILE="$tmp/pfx.txt"
pfx $'R100\tlib/old.dart\tlib/routing/new.dart' $'M\t.github/workflows/pr-validate.yml'; pr_parity "rename into routing + workflow" "$repo" BASE_SHA=b HEAD_SHA=h PLAN_CHANGES_FILE="$tmp/pfx.txt"
pfx; pr_parity "empty diff"                   "$repo" BASE_SHA=b HEAD_SHA=h PLAN_CHANGES_FILE="$tmp/pfx.txt"
# Real merge-base diff (no fixture hook), incl. the pubspec version-only helper.
qr="$tmp/qa-pr-repo"; git init -q "$qr"
qg() { git -C "$qr" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
printf 'name: x\nversion: 1.0.0+1\n' >"$qr/pubspec.yaml"; mkdir -p "$qr/lib"; echo a >"$qr/lib/a.dart"
qg add -A; qg commit -qm base; qbase="$(qg rev-parse HEAD)"
qg checkout -qb feat; echo b >"$qr/lib/a.dart"; mkdir -p "$qr/tool/ci"; echo x >"$qr/tool/ci/x.sh"
sed -i.bak -e 's/1.0.0+1/1.0.1+2/' "$qr/pubspec.yaml" && rm -f "$qr/pubspec.yaml.bak"; qg add -A; qg commit -qm feat; qhead="$(qg rev-parse HEAD)"
qg checkout -q "$qbase"; echo c >"$qr/other.txt"; qg add -A; qg commit -qm moved; qmoved="$(qg rev-parse HEAD)"
pr_parity "real git diff, version-only bump"  "$qr" BASE_SHA="$qbase" HEAD_SHA="$qhead"
pr_parity "real git diff, base moved on"      "$qr" BASE_SHA="$qmoved" HEAD_SHA="$qhead"
pr_parity "real git diff, unknown base"       "$qr" BASE_SHA=deadbeef HEAD_SHA="$qhead"

# (2) Push fail-safe through the guard as CI wires it (guard BASE_SHA = plan's base):
# a CI-machinery push is full + selector_needed; an unusable `before` is full too.
guard_on_push() { # guard_on_push <name> <before>
  local out base g
  out="$(cd "$qr" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=push EVENT_BEFORE="$2" HEAD_SHA="$qhead" \
    PLAN_OUT_DIR="$tmp/ogp" bash "$plan")"
  base="$(sed -n 's/^base=//p' <<<"$out")"
  : >"$tmp/gp-out.txt"
  (cd "$qr" && BASE_SHA="$base" HEAD_SHA="$qhead" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$tmp/gp-out.txt" \
    bash "$repo/tool/ci/ci_paths_guard.sh" >/dev/null 2>&1) || { printf '  FAIL  566 push guard: %s (guard rc!=0)\n' "$1"; rc=1; return 0; }
  g="$(tr '\n' ' ' <"$tmp/gp-out.txt")"
  if [ "$g" = "mode=full run_all=true selector_needed=true " ] && grep -qx 'selector_needed=true' <<<"$out"; then
    printf '  PASS  566 push guard: %s\n' "$1"
  else printf '  FAIL  566 push guard: %s (plan [%s] guard [%s])\n' "$1" "$(tr '\n' ' ' <<<"$out")" "$g"; rc=1; fi
}
guard_on_push "tool/ci change, valid before -> forced full, selector needed" "$qbase"
guard_on_push "all-zero before -> guard forces full too" "$z40"
guard_on_push "empty before -> guard forces full too" ""

# rename: both columns considered
printf 'R100\tlib/old.dart\tlib/routing/new.dart\n' >"$tmp/r.txt"
out="$(env -u GITHUB_OUTPUT EVENT_NAME=pull_request PLAN_CHANGES_FILE="$tmp/r.txt" PLAN_OUT_DIR="$tmp/o2" bash "$plan")"
if grep -q '^native=true$' <<<"$out"; then echo "  PASS  rename into lib/routing -> native"; else echo "  FAIL  rename native"; rc=1; fi

# run_all: selective stays run_all=true until SELECTIVE_ENABLED=true
out="$(env -u GITHUB_OUTPUT EVENT_NAME=pull_request PLAN_CHANGES_FILE="$tmp/r.txt" PLAN_OUT_DIR="$tmp/o3" bash "$plan")"
grep -q '^run_all=true$' <<<"$out" && echo "  PASS  selective + selection disabled -> run_all=true" || { echo "  FAIL  run_all default"; rc=1; }
out="$(env -u GITHUB_OUTPUT EVENT_NAME=pull_request SELECTIVE_ENABLED=true PLAN_CHANGES_FILE="$tmp/r.txt" PLAN_OUT_DIR="$tmp/o4" bash "$plan")"
grep -q '^run_all=false$' <<<"$out" && echo "  PASS  selective + selection enabled -> run_all=false" || { echo "  FAIL  run_all enabled"; rc=1; }

# gate: case_gate <name> <expect_rc> <mode> <selection_count> <needs json>
case_gate() {
  local name="$1" erc="$2" mode="$3" cnt="$4" json="$5" got=0
  EXPECT_TESTS="${EXPECT_TESTS:-}" NEEDS_JSON="$json" PLAN_MODE="$mode" PLAN_SELECTION_COUNT="$cnt" bash "$gate" >/dev/null 2>&1 || got=$?
  if [ "$got" -eq "$erc" ]; then printf '  PASS  gate: %s\n' "$name"; else printf '  FAIL  gate: %s (want rc=%s got %s)\n' "$name" "$erc" "$got"; rc=1; fi
}
ok='{"plan":{"result":"success"},"gates":{"result":"success"},"patrol":{"result":"success"}}'
case_gate "all success, full -> green"          0 full      unknown "$ok"
case_gate "selective -> green"                  0 selective unknown "$ok"
case_gate "unit job failed -> red"              1 full      unknown '{"plan":{"result":"success"},"gates":{"result":"success"},"unit":{"result":"failure"}}'
# EXPECT_TESTS unset (legacy callers): a skipped test job is a non-failure.
case_gate "unit skipped, EXPECT_TESTS unset -> green" 0 full unknown '{"plan":{"result":"success"},"gates":{"result":"success"},"unit":{"result":"skipped"}}'
# Phase 402: the old `test` job is split. FULL needs every part to be success;
# selective tolerates a part skipped for an empty list (never a failure).
j() { # j <name=result>...  -> needs JSON with plan=success
  local o='{"plan":{"result":"success"}' kv
  for kv in "$@"; do o+=",\"${kv%%=*}\":{\"result\":\"${kv#*=}\"}"; done
  printf '%s}' "$o"
}
f_ok="$(j gates-fast=success selector-tests=success gates=success unit=success tz-sweeps=success goldens=success apk=success coverage=success tests-ran=success)"
export EXPECT_TESTS=true
case_gate "EXPECT_TESTS full, all parts success -> green" 0 full unknown "$f_ok"
for part in gates-fast selector-tests gates unit tz-sweeps goldens apk tests-ran; do
  for res in skipped failure cancelled; do
    case_gate "EXPECT_TESTS full, $part $res -> red" 1 full unknown "$(j gates-fast=success selector-tests=success gates=success unit=success tz-sweeps=success goldens=success apk=success coverage=success tests-ran=success "$part=$res")"
  done
  case_gate "EXPECT_TESTS full, $part missing -> red" 1 full unknown "$(jq -c "del(.\"$part\")" <<<"$f_ok")"
done
# Audit cycle 2 N-L4: `selector-tests` (a 2-leg matrix: its single result is
# success only if EVERY leg succeeded) must be `success` whenever tests are
# expected, in full AND selective mode; "not failed" (skipped, missing) is RED.
for res in skipped failure cancelled; do
  case_gate "EXPECT_TESTS selective, selector-tests $res -> red" 1 selective unknown "$(j gates-fast=success selector-tests=$res gates=success unit=success tests-ran=success)"
done
case_gate "EXPECT_TESTS selective, selector-tests missing -> red" 1 selective unknown "$(j gates-fast=success gates=success unit=success tests-ran=success)"
case_gate "EXPECT_TESTS selective, selector-tests success -> green" 0 selective unknown "$(j gates-fast=success selector-tests=success gates=success unit=success tests-ran=success)"
st_out="$(EXPECT_TESTS=true NEEDS_JSON="$(jq -c '.["selector-tests"].result = "skipped"' <<<"$f_ok")" PLAN_MODE=full PLAN_SELECTION_COUNT=unknown bash "$gate" 2>&1)" || true
grep -qF 'ci-gate RED: selector-tests must be success (got skipped)' <<<"$st_out" && echo "  PASS  gate: skipped selector-tests names the job" || { echo "  FAIL  gate: selector-tests message"; rc=1; }
# Without EXPECT_TESTS the legacy "not failed" rule stays (a skipped job is no failure).
EXPECT_TESTS="" case_gate "EXPECT_TESTS unset, selector-tests skipped -> green" 0 full unknown '{"plan":{"result":"success"},"gates":{"result":"success"},"selector-tests":{"result":"skipped"}}'
# Audit F2: coverage is NON-BLOCKING in every state; a failure only warns.
for res in skipped failure cancelled; do
  case_gate "EXPECT_TESTS full, coverage $res -> still green (non-blocking)" 0 full unknown "$(jq -c ".coverage.result = \"$res\"" <<<"$f_ok")"
done
case_gate "EXPECT_TESTS full, coverage missing -> still green (non-blocking)" 0 full unknown "$(jq -c 'del(.coverage)' <<<"$f_ok")"
cov_out="$(EXPECT_TESTS=true NEEDS_JSON="$(jq -c '.coverage.result = "failure"' <<<"$f_ok")" PLAN_MODE=full PLAN_SELECTION_COUNT=unknown bash "$gate" 2>&1)" || true
grep -qF '::warning::coverage job failure (non-blocking' <<<"$cov_out" && echo "  PASS  gate: a failed coverage job is reported as a warning" || { echo "  FAIL  gate: coverage warning"; rc=1; }
# ...but the same failure in any OTHER job stays red (the exemption is coverage only).
case_gate "a failed apk job is still red even if coverage passed" 1 full unknown "$(jq -c '.apk.result = "failure"' <<<"$f_ok")"
case_gate "EXPECT_TESTS selective, gates-fast skipped -> red" 1 selective unknown "$(j gates-fast=skipped selector-tests=success gates=success unit=success tests-ran=success)"
case_gate "EXPECT_TESTS selective, gates skipped -> red" 1 selective unknown "$(j gates-fast=success selector-tests=success gates=skipped unit=success tests-ran=success)"
case_gate "EXPECT_TESTS selective, gates-fast failure -> red" 1 selective unknown "$(j gates-fast=failure selector-tests=success gates=success unit=success tests-ran=success)"
# Old-base compatibility (D7): an OLD gate.sh ignores unknown jobs, so the extra
# jobs added by this phase (gates-fast, the apk matrix) cannot confuse it; the
# new one never consults the `test` aggregator.
# D7 bootstrap compatibility: the OLD base gate.sh (verbatim fixture) must stay
# green on the needs of the NEW workflow, while the new jobs exist: gates-fast,
# the apk matrix (one `apk` result), the `test` aggregator (which no longer
# needs coverage).
old_gate="$here/fixtures/gate_base_pre402.sh"
case_old() { # case_old <name> <expect_rc> <needs json>
  local got=0
  EXPECT_TESTS=true NEEDS_JSON="$3" PLAN_MODE=full PLAN_SELECTION_COUNT=unknown bash "$old_gate" >/dev/null 2>&1 || got=$?
  if [ "$got" -eq "$2" ]; then printf '  PASS  old base gate: %s\n' "$1"; else printf '  FAIL  old base gate: %s (want rc=%s got %s)\n' "$1" "$2" "$got"; rc=1; fi
}
old_ok="$(jq -c '. + {"test":{"result":"success"}}' <<<"$f_ok")"
case_old "new workflow's needs (gates-fast, test aggregator) -> green" 0 "$old_ok"
case_old "gates-fast failure -> red (generic failure check)" 1 "$(jq -c '.["gates-fast"].result = "failure"' <<<"$old_ok")"
# N-L4: the OLD base gate (the one the introducing PR runs) never reads
# selector-tests beyond the generic failed/cancelled rule, so the NEW needs
# (selector-tests success OR skipped OR absent) cannot turn it red.
case_old "selector-tests success -> green (new base rule irrelevant to the old gate)" 0 "$old_ok"
case_old "selector-tests skipped -> green (old gate ignores it)" 0 "$(jq -c '.["selector-tests"].result = "skipped"' <<<"$old_ok")"
case_old "selector-tests failure -> red (generic failure check)" 1 "$(jq -c '.["selector-tests"].result = "failure"' <<<"$old_ok")"
case_old "apk failure -> red" 1 "$(jq -c '.apk.result = "failure"' <<<"$old_ok")"
# job-level continue-on-error reports a failed coverage as `success` to needs.*
case_old "coverage reported success by continue-on-error -> green" 0 "$(jq -c '.coverage.result = "success"' <<<"$old_ok")"
s_ok="$(j gates-fast=success selector-tests=success gates=success unit=success tz-sweeps=skipped goldens=skipped apk=skipped coverage=skipped tests-ran=success)"
case_gate "EXPECT_TESTS selective, empty lists skipped -> green" 0 selective unknown "$s_ok"
case_gate "EXPECT_TESTS selective, unit failure -> red" 1 selective unknown "$(j gates-fast=success selector-tests=success gates=success unit=failure tests-ran=success)"
case_gate "EXPECT_TESTS selective, tests-ran skipped -> red" 1 selective unknown "$(j gates-fast=success selector-tests=success gates=success unit=success tests-ran=skipped)"
case_gate "EXPECT_TESTS selective, tests-ran failure -> red" 1 selective unknown "$(j gates-fast=success selector-tests=success gates=success unit=success tests-ran=failure)"
case_gate "EXPECT_TESTS selective, tests-ran missing -> red" 1 selective unknown "$(j gates-fast=success selector-tests=success gates=success unit=success)"
# The compatibility `test` aggregator is not consulted for the verdict.
case_gate "EXPECT_TESTS full, aggregator absent -> still green" 0 full unknown "$f_ok"
export EXPECT_TESTS=false
case_gate "EXPECT_TESTS=false, parts skipped -> green" 0 full unknown "$(j gates=success unit=skipped tz-sweeps=skipped)"
unset EXPECT_TESTS
case_gate "patrol skipped -> green"             0 full      unknown '{"plan":{"result":"success"},"gates":{"result":"success"},"patrol":{"result":"skipped"}}'
case_gate "plan failed -> red"                  1 ""        ""      '{"plan":{"result":"failure"},"gates":{"result":"skipped"},"patrol":{"result":"skipped"}}'
case_gate "plan skipped -> red"                 1 full      unknown '{"plan":{"result":"skipped"},"gates":{"result":"skipped"}}'
case_gate "a job failed -> red"                 1 full      unknown '{"plan":{"result":"success"},"gates":{"result":"failure"}}'
case_gate "a job cancelled -> red"              1 full      unknown '{"plan":{"result":"success"},"gates":{"result":"cancelled"}}'
case_gate "empty mode -> red (fail closed)"     1 ""        unknown "$ok"
case_gate "garbage mode -> red"                 1 skip      0       "$ok"
case_gate "mode=none with count 0 -> green"     0 none      0       "$ok"
case_gate "mode=none, count unknown -> red"     1 none      unknown "$ok"
case_gate "mode=none, count 3 -> red"           1 none      3       "$ok"
case_gate "mode=none, count missing -> red"     1 none      ""      "$ok"

# Phase 566 L7: the fast leg always runs, so selector-tests is ALWAYS required;
# a stray SELECTOR_NEEDED=false (old ci-gate env) never relaxes it.
case_gate_sn() { # <name> <expect_rc> <selector_needed> <mode> <needs json>
  local got=0
  EXPECT_TESTS=true SELECTOR_NEEDED="$3" NEEDS_JSON="$5" PLAN_MODE="$4" PLAN_SELECTION_COUNT=unknown bash "$gate" >/dev/null 2>&1 || got=$?
  if [ "$got" -eq "$2" ]; then printf '  PASS  gate 566: %s\n' "$1"; else printf '  FAIL  gate 566: %s (want rc=%s got %s)\n' "$1" "$2" "$got"; rc=1; fi
}
s_skip="$(j gates-fast=success selector-tests=skipped gates=success unit=success tests-ran=success)"
s_ok="$(j gates-fast=success selector-tests=success gates=success unit=success tests-ran=success)"
for sn in false true ""; do
  case_gate_sn "selector-tests skipped + SELECTOR_NEEDED=[$sn] -> red" 1 "$sn" selective "$s_skip"
  case_gate_sn "selector-tests missing + SELECTOR_NEEDED=[$sn] -> red" 1 "$sn" selective "$(j gates-fast=success gates=success unit=success tests-ran=success)"
  case_gate_sn "selector-tests success + SELECTOR_NEEDED=[$sn] -> green" 0 "$sn" selective "$s_ok"
done
case_gate_sn "selector-tests FAILED + SELECTOR_NEEDED=false -> red" 1 false selective "$(j gates-fast=success selector-tests=failure gates=success unit=success tests-ran=success)"
case_gate_sn "SELECTOR_NEEDED=false never drops gates" 1 false selective "$(j gates-fast=success selector-tests=success gates=skipped unit=success tests-ran=success)"
case_gate_sn "full, selector skipped + false, all else success -> red" 1 false full "$(jq -c '.["selector-tests"].result = "skipped"' <<<"$f_ok")"
# L3: entry=deferred = the shard matrix and verify skipped/green; L5: one apk result.
# 566 Q3: a deferred fan-out is green ONLY on push; a PR is RED (live draft re-check).
d_json="$(jq -c '.["selector-tests"].result = "success" | .plan.outputs.it_fanout = "false" | .integration = {"result":"success","outputs":{"entry":"deferred"}} | .["integration-shard"].result = "skipped" | .["integration-verify"].result = "success"' <<<"$f_ok")"
ghstub="$tmp/ghstub"; mkdir -p "$ghstub"
cat >"$ghstub/gh" <<'GH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GH_LOG"
case "${GH_STUB:-}" in
  draft) echo true ;;
  ready) echo false ;;
  empty) : ;;
  *) echo "HTTP 500" >&2; exit 1 ;;
esac
GH
chmod +x "$ghstub/gh"
case_gate_d() { # <name> <want rc> <want msg regex|""> <gh stub> <json> <env...>
  local name="$1" want="$2" msg="$3" stub="$4" json="$5" out got=0; shift 5
  : >"$tmp/gh.log"
  out="$(env PATH="$ghstub:$PATH" GH_LOG="$tmp/gh.log" GH_STUB="$stub" EXPECT_TESTS=true SELECTOR_NEEDED=false \
    PLAN_MODE=full PLAN_SELECTION_COUNT=unknown NEEDS_JSON="$json" "$@" bash "$gate" 2>&1)" || got=$?
  if [ "$got" -eq "$want" ] && { [ -z "$msg" ] || grep -qE "$msg" <<<"$out"; }; then printf '  PASS  gate 566 Q3: %s\n' "$name"
  else printf '  FAIL  gate 566 Q3: %s (want rc=%s /%s/, got rc=%s: %s)\n' "$name" "$want" "$msg" "$got" "$out"; rc=1; fi
}
case_gate_d "push, deferred (shards skipped) -> green"            0 "deferred on push" none  "$d_json" EVENT_NAME=push
case_gate_d "push, deferred -> never calls gh"                    0 ""                 none  "$d_json" EVENT_NAME=push
[ ! -s "$tmp/gh.log" ] && echo "  PASS  gate 566 Q3: push never queries the PR" || { echo "  FAIL  gate 566 Q3: push queried gh"; rc=1; }
case_gate_d "PR draft (live draft=true) -> RED DEFERRED: draft"   1 "DEFERRED: draft"  draft "$d_json" EVENT_NAME=pull_request PR_NUMBER=7 GH_REPO=o/r
grep -qx 'api repos/o/r/pulls/7 --jq .draft' "$tmp/gh.log" && echo "  PASS  gate 566 Q3: live re-check hits repos/o/r/pulls/7 .draft" || { echo "  FAIL  gate 566 Q3: gh call ($(cat "$tmp/gh.log"))"; rc=1; }
case_gate_d "PR now ready (live draft=false) -> RED STALE"        1 "STALE DEFERRED: PR is ready, re-run" ready "$d_json" EVENT_NAME=pull_request PR_NUMBER=7 GH_REPO=o/r
case_gate_d "PR, gh API error -> RED STALE (fail closed)"         1 "STALE DEFERRED"   error "$d_json" EVENT_NAME=pull_request PR_NUMBER=7 GH_REPO=o/r
case_gate_d "PR, gh empty answer -> RED STALE (fail closed)"      1 "STALE DEFERRED"   empty "$d_json" EVENT_NAME=pull_request PR_NUMBER=7 GH_REPO=o/r
case_gate_d "PR, no PR_NUMBER -> RED STALE, gh not called"        1 "STALE DEFERRED"   draft "$d_json" EVENT_NAME=pull_request GH_REPO=o/r
[ ! -s "$tmp/gh.log" ] && echo "  PASS  gate 566 Q3: no PR number => no gh call" || { echo "  FAIL  gate 566 Q3: gh called without PR"; rc=1; }
case_gate_d "PR, hostile GH_REPO -> RED STALE, gh not called"     1 "STALE DEFERRED"   draft "$d_json" EVENT_NAME=pull_request PR_NUMBER=7 'GH_REPO=o/r;x'
case_gate_d "PR draft, it_fanout=false but entry=selected -> RED" 1 "DEFERRED: draft"  draft \
  "$(jq -c '.integration.outputs.entry = "selected"' <<<"$d_json")" EVENT_NAME=pull_request PR_NUMBER=7 GH_REPO=o/r
case_gate_d "PR, entry=deferred but it_fanout empty -> RED"       1 "DEFERRED"         ready \
  "$(jq -c 'del(.plan.outputs)' <<<"$d_json")" EVENT_NAME=pull_request PR_NUMBER=7 GH_REPO=o/r
case_gate_d "dispatch, deferred -> RED (only push may defer)"     1 "only push may defer" none "$d_json" EVENT_NAME=workflow_dispatch
case_gate_d "deferred, EVENT_NAME empty -> RED (fail closed)"     1 "only push may defer" none "$d_json"
case_gate_d "PR ready, it_fanout=true, shards success -> green"   0 ""                 none \
  "$(jq -c '.plan.outputs.it_fanout = "true" | .integration.outputs.entry = "parts" | .["integration-shard"].result = "success"' <<<"$d_json")" EVENT_NAME=pull_request PR_NUMBER=7 GH_REPO=o/r
case_gate_d "PR draft + full-ci (it_fanout=true) -> judged as full, green" 0 "" none \
  "$(jq -c '.plan.outputs.it_fanout = "true" | .integration.outputs.entry = "parts" | .["integration-shard"].result = "success"' <<<"$d_json")" EVENT_NAME=pull_request PR_NUMBER=7 GH_REPO=o/r
# L11/Q1: the promotion PR gate.
p_ok="$(jq -c '.plan.outputs.it_fanout = "true" | .integration = {"result":"success","outputs":{"entry":"parts"}} | .["integration-shard"].result = "success" | .["integration-verify"].result = "success"' <<<"$f_ok")"
case_gate_d "promotion PR, full + all shards -> green"            0 ""                 none "$p_ok" EVENT_NAME=pull_request PR_BASE_REF=main PR_HEAD_REF=dev
case_gate_d "promotion PR, mode=selective -> RED"                 1 "promotion PR must run mode=full" none "$p_ok" EVENT_NAME=pull_request PR_BASE_REF=main PR_HEAD_REF=dev PLAN_MODE=selective
for pj in integration-shard integration-verify selector-tests; do
  for pr_ in skipped missing; do
    if [ "$pr_" = missing ]; then pjson="$(jq -c --arg j "$pj" 'del(.[$j])' <<<"$p_ok")"; else pjson="$(jq -c --arg j "$pj" '.[$j].result = "skipped"' <<<"$p_ok")"; fi
    case_gate_d "promotion PR, $pj $pr_ -> RED" 1 "promotion PR: $pj must be success" none "$pjson" EVENT_NAME=pull_request PR_BASE_REF=main PR_HEAD_REF=dev
  done
done
# 577: a fork dev->main PR is planned selective (not promotion) but gate.sh judges
# promotion by branch names only => RED at ci-gate, by design (release PRs only from
# this repo; gate takes no head-repo input, PR_HEAD_REPO/REPO here are inert).
case_gate_d "577 fork dev->main, plan selective, shards skipped -> RED (blocked by design)" 1 "promotion PR must run mode=full" none \
  "$(jq -c '.["integration-shard"].result = "skipped"' <<<"$p_ok")" EVENT_NAME=pull_request PR_BASE_REF=main PR_HEAD_REF=dev PR_HEAD_REPO=fork/r REPO=o/r PLAN_MODE=selective
case_gate_d "non-promotion (main<-feat), shards skipped, selective -> not judged as promotion" 0 "" none \
  "$(jq -c '.["integration-shard"].result = "skipped"' <<<"$p_ok")" EVENT_NAME=pull_request PR_BASE_REF=main PR_HEAD_REF=feat PLAN_MODE=selective
case_gate_sn "full, apk (release leg only) success -> green" 0 true full "$f_ok"
# QA 566 (1)(4): neither SELECTOR_NEEDED=false nor a draft / no-fan-out context ever
# relaxes the full-mode jobs or tests-ran (the gate must not learn about drafts).
for jn in unit tz-sweeps goldens apk; do
  for r in skipped missing; do
    if [ "$r" = missing ]; then nj="$(jq -c --arg j "$jn" 'del(.[$j]) | .["selector-tests"].result = "success"' <<<"$f_ok")"
    else nj="$(jq -c --arg j "$jn" '.[$j].result = "skipped" | .["selector-tests"].result = "success"' <<<"$f_ok")"; fi
    got=0
    PR_DRAFT=true IT_FANOUT=false EXPECT_TESTS=true SELECTOR_NEEDED=false NEEDS_JSON="$nj" PLAN_MODE=full \
      PLAN_SELECTION_COUNT=unknown bash "$gate" >/dev/null 2>&1 || got=$?
    if [ "$got" -eq 1 ]; then printf '  PASS  gate 566 QA: full, %s %s on a draft (selector not needed) -> red\n' "$jn" "$r"
    else printf '  FAIL  gate 566 QA: full, %s %s on a draft must be red (rc=%s)\n' "$jn" "$r" "$got"; rc=1; fi
  done
done
got=0
PR_DRAFT=true IT_FANOUT=false EXPECT_TESTS=true SELECTOR_NEEDED=false PLAN_MODE=selective PLAN_SELECTION_COUNT=unknown \
  NEEDS_JSON="$(j gates-fast=success selector-tests=success gates=success unit=success tests-ran=skipped)" bash "$gate" >/dev/null 2>&1 || got=$?
if [ "$got" -eq 1 ]; then echo "  PASS  gate 566 QA: selective draft, tests-ran skipped -> red"
else echo "  FAIL  gate 566 QA: selective draft, tests-ran skipped must be red"; rc=1; fi

# CI-paths guard (`is_forced` / `is_forbidden`, phase 402 D14: moved out of the
# pr-validate.yml `plan` step into tool/ci/ci_paths_guard.sh). Sourced (main is
# guarded), so the table below tests the exact functions CI runs.
wf="$repo/.github/workflows/pr-validate.yml"
guard="$repo/tool/ci/ci_paths_guard.sh"
# load_guard: source the script ONCE and prove it is trustworthy. Fails loudly
# (returns 1, prints why) on a missing/unparsable script, a sourcing side effect
# (main must not run), a missing function, or a truncated is_forced.
guard_loaded=0
load_guard() {
  if [ "$guard_loaded" = 1 ]; then return 0; fi
  if [ ! -f "$guard" ]; then echo "  FAIL  load: $guard missing"; return 1; fi
  if ! bash -n "$guard" 2>/dev/null; then echo "  FAIL  load: ci_paths_guard.sh does not parse"; return 1; fi
  local side
  side="$(env -u GITHUB_OUTPUT -u BASE_SHA -u HEAD_SHA bash -c '. "$1"; echo sourced-ok' _ "$guard" 2>&1)"
  if [ "$side" != "sourced-ok" ]; then echo "  FAIL  load: sourcing ci_paths_guard.sh ran code: $side"; return 1; fi
  local arms
  arms="$(sed -n '/^is_forced() {$/,/^}$/p' "$guard" | grep -cE '\) return [01] ;;$' || true)"
  if [ "$arms" -lt 6 ]; then echo "  FAIL  load: is_forced has $arms case arms, expected >= 6 (truncated?)"; return 1; fi
  # shellcheck disable=SC1090
  . "$guard"
  guard_loaded=1
  echo "  PASS  load: ci_paths_guard.sh sourced without running main"
}
extract_fn() { # <name>: the function must be defined by the sourced guard script
  load_guard || return 1
  if ! declare -F "$1" >/dev/null; then echo "  FAIL  load: sourcing did not define $1"; return 1; fi
  echo "  PASS  load: $1() defined by ci_paths_guard.sh"
}
if extract_fn is_forced; then
  case_forced() { # <name> <want 0|1> <path>
    local got=0; is_forced "$3" || got=$?
    if [ "$got" -eq "$2" ]; then printf '  PASS  guard: %s\n' "$1"; else printf '  FAIL  guard: %s (%s want %s got %s)\n' "$1" "$3" "$2" "$got"; rc=1; fi
  }
  case_forced "workflow forces full"       0 .github/workflows/pr-validate.yml
  case_forced "guard script itself forces full (D14)" 0 tool/ci/ci_paths_guard.sh
  case_forced "local composite action forces full (D14)" 0 .github/actions/enable-kvm/action.yml
  case_forced "nested .github/actions file forces full" 0 .github/actions/flutter-setup/sub/x.sh
  case_forced "CODEOWNERS forces full"     0 .github/CODEOWNERS
  case_forced "tool/ci forces full"        0 tool/ci/plan.sh
  case_forced "scripts forces full"        0 scripts/forbid_x.sh
  case_forced "scripts/perf exempt"        1 scripts/perf/measure_startup.sh
  case_forced "analysis_options forces"    0 analysis_options.yaml
  case_forced "pubspec.yaml forces"        0 pubspec.yaml
  case_forced "pubspec.lock forces"        0 pubspec.lock
  case_forced "dart_test.yaml forces"      0 dart_test.yaml
  case_forced "build.yaml forces"          0 build.yaml
  case_forced "flutter_test_config forces" 0 test/flutter_test_config.dart
  case_forced "test/helpers forces"        0 test/helpers/fake_clock.dart
  case_forced "integration_test/support forces" 0 integration_test/support/app_harness.dart
  case_forced "test/ci forces"             0 test/ci/x_test.dart
  case_forced "gradle wrapper forces"      0 android/gradle/wrapper/gradle-wrapper.properties
  case_forced "gradle.properties forces"   0 android/gradle.properties
  case_forced "non-ASCII path (plain) does not" 1 lib/маршрут.dart
  case_forced "test_driver forces"         0 test_driver/integration_test.dart
  case_forced "trusted/ (base checkout name) forces" 0 trusted/tool/ci/plan.sh
  case_forced "bare trusted entry forces"  0 trusted
  case_forced "lib/trusted/ nested does not" 1 lib/trusted/a.dart
  case_forced "plain lib file does not"    1 lib/features/a.dart
  case_forced "plain test file does not"   1 test/features/a_test.dart
  case_forced "docs do not"                1 docs/x.md
  # Phase 573: top-level guard allow-lists (scripts/.<name>_allow) are data, not
  # machinery; every nested scripts/ path and every other scripts/ file stays forced.
  case_forced "573 top-level allow-list does not force" 1 scripts/.raw_push_allow
  case_forced "573 new top-level allow-list does not force" 1 scripts/.new_allow
  case_forced "573 nested dot-dir allow file forces (arm order)" 0 scripts/.d/e_allow
  case_forced "573 allow file under scripts/ci forces" 0 scripts/ci/.y_allow
  case_forced "573 scripts/ci file forces"  0 scripts/ci/x
  case_forced "573 _allow suffix only (allowx) forces" 0 scripts/.raw_push_allowx
  case_forced "573 non-dot _allow name forces" 0 scripts/raw_push_allow
  case_forced "573 verify_guards.sh forces" 0 scripts/verify_guards.sh
  case_forced "573 scripts/perf allow file stays exempt" 1 scripts/perf/.z_allow
  # Phase 573 end to end: the guard's main() over a real merge-base diff.
  guard_diff() { # guard_diff <name> <want full|selective> <changed paths...>
    local name="$1" want="$2" gr="$tmp/g573-$RANDOM" got f; shift 2
    git init -q "$gr"
    gd() { git -C "$gr" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
    echo a >"$gr/README.md"; gd add -A; gd commit -qm base; local b; b="$(gd rev-parse HEAD)"
    for f in "$@"; do mkdir -p "$gr/$(dirname "$f")"; echo x >"$gr/$f"; done
    gd add -A; gd commit -qm change; local h; h="$(gd rev-parse HEAD)"
    : >"$tmp/g573-out.txt"
    (cd "$gr" && BASE_SHA="$b" HEAD_SHA="$h" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$tmp/g573-out.txt" \
      bash "$guard" >/dev/null 2>&1) || { printf '  FAIL  573 guard diff: %s (guard rc!=0)\n' "$name"; rc=1; return 0; }
    got=selective; grep -qx 'mode=full' "$tmp/g573-out.txt" && got=full
    if [ "$got" = "$want" ]; then printf '  PASS  573 guard diff: %s\n' "$name"
    else printf '  FAIL  573 guard diff: %s (want %s got %s)\n' "$name" "$want" "$got"; rc=1; fi
  }
  guard_diff "allow file only -> selective"              selective scripts/.raw_push_allow
  guard_diff "allow file + lib/x.dart -> selective"      selective scripts/.raw_push_allow lib/x.dart
  guard_diff "allow file + its forbid_*.sh -> full"      full      scripts/.raw_push_allow scripts/forbid_raw_push.sh
  guard_diff "scripts/ci/.y_allow -> full"               full      scripts/ci/.y_allow
  guard_diff "scripts/.d/e_allow -> full"                full      scripts/.d/e_allow
  guard_diff "scripts/.raw_push_allowx -> full"          full      scripts/.raw_push_allowx
  guard_diff "scripts/forbid_x.sh -> full (regression)"  full      scripts/forbid_x.sh
  # is_forbidden: committed build output / tool cache fails the plan (fail closed).
  if extract_fn is_forbidden; then
    case_forbidden() { # <name> <want 0|1> <path>
      local got=0; is_forbidden "$3" || got=$?
      if [ "$got" -eq "$2" ]; then printf '  PASS  forbidden: %s\n' "$1"; else printf '  FAIL  forbidden: %s (%s want %s got %s)\n' "$1" "$3" "$2" "$got"; rc=1; fi
    }
    case_forbidden "build/ci/changes.txt forbidden" 0 build/ci/changes.txt
    case_forbidden "build/ itself forbidden"        0 build/x
    case_forbidden ".dart_tool forbidden"           0 .dart_tool/package_config.json
    case_forbidden "lib/build_x.dart ok"            1 lib/build_x.dart
    case_forbidden "trusted/ file forbidden (401 S2)" 0 trusted/tool/ci/gen.dart
    case_forbidden "bare trusted entry forbidden"   0 trusted
    case_forbidden "trustedx/ ok"                   1 trustedx/a
    case_forbidden "lib/trusted/ nested ok"         1 lib/trusted/a.dart
    case_forbidden "api/.dart_tool nested ok (tracked)" 1 api/.dart_tool/package_config.json
    case_forbidden "plain lib file ok"              1 lib/a.dart
  else
    rc=1
  fi
  # The guard must fail (exit 1) on a forbidden path, before any force-full.
  grep -qE 'is_forbidden "\$f"' "$guard" && echo "  PASS  guard calls is_forbidden" || { echo "  FAIL  guard does not call is_forbidden"; rc=1; }
  # The plan step runs the BASE copy (trusted/) only; when the base lacks it
  # (bootstrap) it forces full, warned, and never runs the PR copy. Run the real
  # step body against a fake workspace whose two copies only report which ran.
  step_body="$(awk '
    /^      - name: Guard - CI machinery changes force full$/ { in_step=1; next }
    in_step && /^        run: \|$/ { in_run=1; next }
    in_run && /^$/ { exit }
    in_run { sub(/^          /, ""); print }' "$wf")"
  if [ -z "$step_body" ]; then
    echo "  FAIL  guard step: run body not found in pr-validate.yml"; rc=1
  else
    gws="$tmp/guard-ws"
    for side in trusted pr; do
      mkdir -p "$gws/$side/tool/ci"
      printf 'echo "ran=%s"\n' "$side" >"$gws/$side/tool/ci/ci_paths_guard.sh"
    done
    # `|| true`: a broken step body must print FAIL, not abort this script (set -e).
    gout="$tmp/guard-step-out.txt"; : >"$gout"
    out="$(GITHUB_WORKSPACE="$gws" GITHUB_OUTPUT="$gout" bash -c "$step_body" 2>&1)" || true
    if [ "$out" = "ran=trusted" ]; then echo "  PASS  guard step: base copy present -> trusted/ runs, no warning"; else echo "  FAIL  guard step: base copy present, got: $out"; rc=1; fi
    rm "$gws/trusted/tool/ci/ci_paths_guard.sh"
    : >"$gout"
    out="$(GITHUB_WORKSPACE="$gws" GITHUB_OUTPUT="$gout" bash -c "$step_body" 2>&1)" || true
    if grep -qxF "::warning::ci_paths_guard bootstrap: base lacks the script, forcing full" <<<"$out"; then echo "  PASS  guard step: base copy absent -> bootstrap warning"; else echo "  FAIL  guard step: base copy absent, no warning, got: $out"; rc=1; fi
    if grep -q "ran=pr" <<<"$out"; then echo "  FAIL  guard step: base copy absent -> PR copy RAN"; rc=1; else echo "  PASS  guard step: base copy absent -> PR copy not run"; fi
    if [ "$(tr '\n' ' ' <"$gout")" = "mode=full run_all=true selector_needed=true " ]; then echo "  PASS  guard step: base copy absent -> GITHUB_OUTPUT mode=full run_all=true selector_needed=true (566)"; else echo "  FAIL  guard step: base copy absent, GITHUB_OUTPUT: $(cat "$gout")"; rc=1; fi
  fi
  # main(): run the real script end-to-end over a throwaway repo's merge-base
  # diff, so the fail-closed exit and the force-full outputs are pinned, not
  # just the case tables (phase 402 D14 QA).
  grepo="$tmp/guard-repo"
  git init -q "$grepo"
  gg() { git -C "$grepo" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
  echo base >"$grepo/base.txt"; gg add -A; gg commit -qm base; gbase="$(gg rev-parse HEAD)"
  case_main() { # <name> <want exit> <want outputs ("" = none)> <path>
    gg checkout -q "$gbase"
    mkdir -p "$grepo/$(dirname "$4")"; echo x >"$grepo/$4"; gg add -A; gg commit -qm head
    local head ofile got_rc got_out
    head="$(gg rev-parse HEAD)"; ofile="$tmp/guard-out.txt"; : >"$ofile"
    got_rc=0
    (cd "$grepo" && BASE_SHA="$gbase" HEAD_SHA="$head" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$ofile" \
      bash "$guard" >/dev/null 2>&1) || got_rc=$?
    got_out="$(tr '\n' ' ' <"$ofile")"
    if [ "$got_rc" = "$2" ] && [ "$got_out" = "$3" ]; then printf '  PASS  guard main: %s\n' "$1"
    else printf '  FAIL  guard main: %s (want rc=%s out=[%s], got rc=%s out=[%s])\n' "$1" "$2" "$3" "$got_rc" "$got_out"; rc=1; fi
  }
  case_main "plain lib change -> no output, exit 0" 0 "" lib/a.dart
  case_main "tool/ci change -> mode=full run_all=true selector_needed=true" 0 "mode=full run_all=true selector_needed=true " tool/ci/x.sh
  case_main "non-ASCII .github path still forces (NUL diff)" 0 "mode=full run_all=true selector_needed=true " ".github/ü x.yml"
  case_main "build/ artefact -> exit 1 (fail closed), no force" 1 "" build/planted.txt
  : >"$tmp/guard-out.txt"
  got_rc=0
  (cd "$grepo" && BASE_SHA=deadbeef HEAD_SHA="$gbase" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$tmp/guard-out.txt" \
    bash "$guard" >/dev/null 2>&1) || got_rc=$?
  if [ "$got_rc" = 0 ] && [ "$(tr '\n' ' ' <"$tmp/guard-out.txt")" = "mode=full run_all=true selector_needed=true " ]; then
    echo "  PASS  guard main: unresolvable base -> forces full (diff unavailable)"
  else echo "  FAIL  guard main: unresolvable base (rc=$got_rc)"; rc=1; fi
else
  rc=1
fi

# Version-only pubspec bump (release PRs): tool/ci/pubspec_version_only.sh,
# used by the guard (no force-full) and plan.sh (no native). Real git fixtures,
# real scripts end-to-end. Fail closed: anything else keeps today's behaviour.
vrepo="$tmp/vo-repo"
git init -q "$vrepo"
vg() { git -C "$vrepo" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
cat >"$vrepo/pubspec.yaml" <<'YAML'
name: beautica_mobile
version: 1.4.0+12
environment:
  sdk: ^3.11.0
dependencies:
  some_pkg:
    hosted: https://pub.example
    version: ^1.0.0
YAML
mkdir -p "$vrepo/lib"; echo a >"$vrepo/lib/a.dart"
vg add -A; vg commit -qm base; vbase="$(vg rev-parse HEAD)"
# vo_case <name> <want guard out ("" = none)> <want native> <bash mutation run in the repo>
vo_case() {
  vg checkout -q "$vbase"
  (cd "$vrepo" && bash -c "$4")
  vg add -A; vg commit -qm head --allow-empty
  local head ofile grc gout pout
  head="$(vg rev-parse HEAD)"; ofile="$tmp/vo-guard-out.txt"; : >"$ofile"
  grc=0
  (cd "$vrepo" && BASE_SHA="$vbase" HEAD_SHA="$head" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$ofile" \
    bash "$guard" >/dev/null 2>&1) || grc=$?
  gout="$(tr '\n' ' ' <"$ofile")"
  pout="$(cd "$vrepo" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=pull_request \
    BASE_SHA="$vbase" HEAD_SHA="$head" PLAN_OUT_DIR="$tmp/vo-plan" bash "$plan")"
  local pnative pmode
  pnative="$(sed -n 's/^native=//p' <<<"$pout")"; pmode="$(sed -n 's/^mode=//p' <<<"$pout")"
  # Non-vacuous: pubspec.yaml is in the diff unless the case is (d).
  local inlist=1; grep -qxF $'M\tpubspec.yaml' "$tmp/vo-plan/changes.txt" || inlist=0
  local wantlist=1; case "$1" in "(d)"*) wantlist=0 ;; esac
  if [ "$grc" = 0 ] && [ "$gout" = "$2" ] && [ "$pnative" = "$3" ] && [ "$pmode" = selective ] && [ "$inlist" = "$wantlist" ]; then
    printf '  PASS  version-only: %s\n' "$1"
  else
    printf '  FAIL  version-only: %s (want guard=[%s] native=%s, got rc=%s guard=[%s] native=%s mode=%s pubspec-in-diff=%s)\n' \
      "$1" "$2" "$3" "$grc" "$gout" "$pnative" "$pmode" "$inlist"; rc=1
  fi
}
FULL="mode=full run_all=true selector_needed=true "
vo_case "(a) version-only bump -> not forced, not native" "" false \
  "perl -pi -e 's/^version: 1.4.0\\+12\$/version: 1.4.1+13/' pubspec.yaml"
vo_case "(a2) version-only bump + release notes -> not forced, not native" "" false \
  "perl -pi -e 's/^version: .*/version: 1.5.0+14/' pubspec.yaml; mkdir -p release-notes; echo 'Нове' >release-notes/whatsnew-uk"
vo_case "(b) version + dependency change -> forced, native" "$FULL" true \
  "perl -pi -e 's/^version: .*/version: 1.4.1+13/; \$_ .= qq{  other_pkg: ^2.0.0\\n} if eof' pubspec.yaml"
vo_case "(c) dependency-only change -> forced, native" "$FULL" true \
  "printf '  other_pkg: ^2.0.0\n' >>pubspec.yaml"
vo_case "(d) pubspec unchanged -> not forced, not native" "" false \
  "echo b >lib/a.dart"
vo_case "(f) indented dependency 'version:' line -> forced, native" "$FULL" true \
  "perl -pi -e 's/^    version: \\^1.0.0$/    version: ^1.1.0/' pubspec.yaml"
vo_case "(f2) sdk constraint change -> forced, native" "$FULL" true \
  "perl -pi -e 's/^  sdk: .*/  sdk: ^3.12.0/' pubspec.yaml"
vo_case "(f3) second top-level version: line added -> forced, native" "$FULL" true \
  "printf 'version: 9.9.9+99\n' >>pubspec.yaml"
vo_case "(f4) version line removed -> forced, native" "$FULL" true \
  "perl -ni -e 'print unless /^version:/' pubspec.yaml"
vo_case "(f5) version bump + trailing newline dropped -> forced, native" "$FULL" true \
  "perl -pi -e 's/^version: .*/version: 1.4.1+13/' pubspec.yaml; printf '%s' \"\$(cat pubspec.yaml)\" >pubspec.yaml"
vo_case "(f6) version bump + mode change -> forced, native" "$FULL" true \
  "perl -pi -e 's/^version: .*/version: 1.4.1+13/' pubspec.yaml; chmod +x pubspec.yaml"
vo_case "(f7) version: moved into a comment-only edit (# version:) -> forced, native" "$FULL" true \
  "perl -pi -e 's/^name: beautica_mobile\$/# version: 2.0.0\\nname: beautica_mobile/' pubspec.yaml"
# The exemption is pubspec.yaml-only: another forced / native path in the same PR still counts.
vo_case "(g) version-only bump + tool/ci change -> forced (guard), not native" "$FULL" false \
  "perl -pi -e 's/^version: .*/version: 1.4.1+13/' pubspec.yaml; mkdir -p tool/ci; echo x >tool/ci/x.sh"
vo_case "(g2) version-only bump + lib/routing change -> not forced, native" "" true \
  "perl -pi -e 's/^version: .*/version: 1.4.1+13/' pubspec.yaml; mkdir -p lib/routing; echo x >lib/routing/r.dart"
# (e) fail closed: no merge-base / unresolvable base / missing helper.
vg checkout -q "$vbase"; sed -i.bak -e 's/^version: .*/version: 1.4.1+13/' "$vrepo/pubspec.yaml" && rm -f "$vrepo/pubspec.yaml.bak"
vg add -A; vg commit -qm vonly; vhead="$(vg rev-parse HEAD)"
: >"$tmp/vo-guard-out.txt"; grc=0
(cd "$vrepo" && BASE_SHA=deadbeef HEAD_SHA="$vhead" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$tmp/vo-guard-out.txt" \
  bash "$guard" >/dev/null 2>&1) || grc=$?
[ "$grc" = 0 ] && [ "$(tr '\n' ' ' <"$tmp/vo-guard-out.txt")" = "$FULL" ] \
  && echo "  PASS  version-only: (e) guard, unresolvable base -> full (fail closed)" \
  || { echo "  FAIL  version-only: (e) guard, unresolvable base"; rc=1; }
pout="$(cd "$vrepo" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=pull_request BASE_SHA="$vbase" \
  HEAD_SHA="$vhead" PLAN_FORCE_MERGE_BASE_FAIL=1 PLAN_OUT_DIR="$tmp/vo-plan" bash "$plan")"
grep -q '^mode=full$' <<<"$pout" && grep -q '^native=true$' <<<"$pout" \
  && echo "  PASS  version-only: (e) plan, merge-base failure -> full + native" \
  || { echo "  FAIL  version-only: (e) plan, merge-base failure"; rc=1; }
pout="$(cd "$vrepo" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=pull_request BASE_SHA=deadbeef \
  HEAD_SHA="$vhead" PLAN_OUT_DIR="$tmp/vo-plan" bash "$plan")"
grep -q '^mode=full$' <<<"$pout" && grep -q '^native=true$' <<<"$pout" \
  && echo "  PASS  version-only: (e) plan, unresolvable base -> full + native" \
  || { echo "  FAIL  version-only: (e) plan, unresolvable base"; rc=1; }
# Fixture-file mode has no real diff: a pubspec.yaml row stays native.
printf 'M\tpubspec.yaml\n' >"$tmp/vo-fx.txt"
pout="$(env -u GITHUB_OUTPUT EVENT_NAME=pull_request PLAN_CHANGES_FILE="$tmp/vo-fx.txt" PLAN_OUT_DIR="$tmp/vo-plan" bash "$plan")"
grep -q '^native=true$' <<<"$pout" && echo "  PASS  version-only: (e) no git diff (fixture mb) -> native" \
  || { echo "  FAIL  version-only: (e) fixture mb native"; rc=1; }
# Helper absent (copied scripts without it): both callers fall back to today's behaviour.
nohelp="$tmp/nohelper"; mkdir -p "$nohelp"; cp "$guard" "$plan" "$nohelp/"
: >"$tmp/vo-guard-out.txt"
(cd "$vrepo" && BASE_SHA="$vbase" HEAD_SHA="$vhead" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$tmp/vo-guard-out.txt" \
  bash "$nohelp/ci_paths_guard.sh" >/dev/null 2>&1) || true
[ "$(tr '\n' ' ' <"$tmp/vo-guard-out.txt")" = "$FULL" ] \
  && echo "  PASS  version-only: (e) guard without helper -> full" || { echo "  FAIL  version-only: (e) guard without helper"; rc=1; }
pout="$(cd "$vrepo" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=pull_request BASE_SHA="$vbase" \
  HEAD_SHA="$vhead" PLAN_OUT_DIR="$tmp/vo-plan" bash "$nohelp/plan.sh")"
grep -q '^native=true$' <<<"$pout" && echo "  PASS  version-only: (e) plan without helper -> native" \
  || { echo "  FAIL  version-only: (e) plan without helper"; rc=1; }
# The helper itself: unit rows (sourced; cwd = the fixture repo).
# shellcheck source=tool/ci/pubspec_version_only.sh
. "$repo/tool/ci/pubspec_version_only.sh"
h_case() { # <name> <want 0|1> <base> <head>
  local got=0; (cd "$vrepo" && pubspec_version_only "$3" "$4") || got=$?
  if [ "$got" -eq "$2" ]; then printf '  PASS  helper: %s\n' "$1"; else printf '  FAIL  helper: %s (want %s got %s)\n' "$1" "$2" "$got"; rc=1; fi
}
h_case "version-only -> 0"        0 "$vbase" "$vhead"
h_case "same commit (empty diff) -> 1" 1 "$vbase" "$vbase"
h_case "bad base sha -> 1"        1 deadbeef "$vhead"
h_case "empty args -> 1"          1 "" ""

# Every actions/checkout step must set `persist-credentials: false` (the token
# must not sit in .git/config readable by PR code). No allow-list: no job here
# needs authenticated git after checkout (plan uses merge-base/diff on fetched history).
for cf in "$repo/.github/workflows/pr-validate.yml" "$repo/.github/workflows/nightly.yml"; do
  [ -f "$cf" ] || continue
  total="$(grep -c 'uses: actions/checkout@' "$cf" || true)"
  # a step ends at the next `      - ` list item; count checkout steps whose block has the flag
  okc="$(awk '
    function flush() { if (inco && flag) good++; inco=0; flag=0 }
    /^      - / { flush() }
    /uses: actions\/checkout@/ { inco=1 }
    inco && /^ +persist-credentials: false[[:space:]]*$/ { flag=1 }
    END { flush(); print good+0 }' "$cf")"
  if [ "$total" -eq "$okc" ]; then echo "  PASS  persist-credentials: false on all $total checkouts: $(basename "$cf")"
  else echo "  FAIL  persist-credentials: only $okc of $total checkouts in $(basename "$cf")"; rc=1; fi
done

# Label gating: only full-ci / run-patrol labelled events may run anything.
# Extract the relevance condition from the workflow and require it everywhere
# a job could start heavy work.
rel="(github.event.action != 'labeled' || github.event.label.name == 'full-ci' || github.event.label.name == 'run-patrol')"
for job in plan gates-fast gates unit tz-sweeps goldens apk coverage test tests-ran integration integration-profile; do
  body="$(awk -v j="  $job:" '$0==j{f=1;next} f&&/^  [a-z-]+:$/{exit} f' "$wf")"
  if grep -qF "$rel" <<<"$body"; then
    echo "  PASS  label gate on job: $job"
  else echo "  FAIL  label gate missing on job: $job"; rc=1; fi
done
# ci-gate must NEVER be skipped (a skipped required check reads as passing and
# can mask a red real one): `if: always()` with no label condition.
cg_if="$(awk '/^  ci-gate:/{f=1;next} f&&/^    if:/{print;exit}' "$wf")"
[ "$cg_if" = "    if: always()" ] && echo "  PASS  ci-gate is never skipped" || { echo "  FAIL  ci-gate if: '$cg_if'"; rc=1; }
cg_body="$(awk '/^  ci-gate:/{f=1} f' "$wf")"
grep -qF "actions: read" <<<"$cg_body" && echo "  PASS  ci-gate has actions: read" || { echo "  FAIL  ci-gate actions: read"; rc=1; }
grep -qF "run-name:" "$wf" && grep -qF "label-noop PR" "$wf" && echo "  PASS  noop run-name title" || { echo "  FAIL  noop run-name"; rc=1; }
grep -qE 'EXPECT_TESTS: \$\{\{' <<<"$cg_body" && echo "  PASS  ci-gate passes EXPECT_TESTS" || { echo "  FAIL  EXPECT_TESTS env"; rc=1; }
grep -qF 'mirror.sh verdict' <<<"$cg_body" && echo "  PASS  ci-gate mirrors via mirror.sh" || { echo "  FAIL  mirror wiring"; rc=1; }
grep -qF 'mirror.sh select "$PR_NUMBER"' <<<"$cg_body" && grep -qF 'attempt" -eq 6' <<<"$cg_body" && grep -qF 'sleep 30' <<<"$cg_body" && echo "  PASS  mirror polls 6x30s, PR-scoped" || { echo "  FAIL  mirror poll loop / PR scoping"; rc=1; }
grep -qF -- '--interval 60' <<<"$cg_body" && grep -qF 'timeout --signal=KILL 12000' <<<"$cg_body" && grep -qF 'timeout-minutes: 205' <<<"$cg_body" && echo "  PASS  mirror watch 200 min / gate 205 min" || { echo "  FAIL  mirror/gate timeouts"; rc=1; }
for j in integration integration-profile; do
  body="$(awk -v j="  $j:" '$0==j{f=1;next} f&&/^  [a-z-]+:$/{exit} f' "$wf")"
  grep -qE '^    timeout-minutes: [0-9]+' <<<"$body" && echo "  PASS  timeout-minutes on job: $j" || { echo "  FAIL  timeout-minutes missing on job: $j"; rc=1; }
done
job_body() { awk -v j="  $1:" '$0==j{f=1;next} f&&/^  [a-z-]+:$/{exit} f' "$wf"; }
unit_body="$(job_body unit)"
grep -qF '"unit-$SHARD-events"' <<<"$unit_body" && grep -qF 'name: events-unit-' <<<"$unit_body" && grep -qF 'file-reporter=json:build/ci/unit-events.json' <<<"$unit_body" && echo "  PASS  unit job: per-shard json stream + upload (and the unsharded fallback stream)" || { echo "  FAIL  unit job stream wiring"; rc=1; }
for j in gates-fast gates unit tz-sweeps goldens apk coverage test tests-ran; do
  grep -qE '^    timeout-minutes: [0-9]+' <<<"$(job_body "$j")" && echo "  PASS  timeout-minutes on job: $j" || { echo "  FAIL  timeout-minutes missing on job: $j"; rc=1; }
done
# N2/N3: no trusted tooling inside the PR workspace; the verdict lives in a job that never checks out PR code.
if grep -qF '.ci-trusted' "$wf"; then echo "  FAIL  .ci-trusted in the workflow"; rc=1; else echo "  PASS  no .ci-trusted"; fi
for j in gates-fast gates unit tz-sweeps goldens apk coverage; do
  if grep -qE 'tests_ran\.sh|verify_shards\.sh' <<<"$(job_body "$j")"; then echo "  FAIL  tests_ran.sh / verify_shards.sh reachable from job: $j"; rc=1; else echo "  PASS  base-owned checkers not reachable from job: $j"; fi
done
tr_body="$(awk '$0=="  tests-ran:"{f=1;next} f&&/^  [a-z-]+:$/{exit} f' "$wf")"
if [ -n "$tr_body" ] && [ "$(grep -c 'uses: actions/checkout@' <<<"$tr_body")" -eq 1 ] && grep -qF 'ref: ${{ github.event.pull_request.base.sha || github.sha }}' <<<"$tr_body" && grep -qF 'tool/ci/tests_ran.sh' <<<"$tr_body" && grep -qF 'needs: [plan, unit, tz-sweeps, goldens]' <<<"$tr_body" && grep -qF 'tool/ci/verify_shards.sh' <<<"$tr_body" && grep -qF 'contents: read' <<<"$tr_body"; then echo "  PASS  tests-ran job: base-only checkout, read-only"; else echo "  FAIL  tests-ran job shape (single base checkout / needs / perms)"; rc=1; fi
# no expression interpolation inside any ci-gate run: block
if [ -n "$(awk '/^        run: \|/{r=1;next} /^      - name:/{r=0} /^  [a-z-]+:$/{r=0} r&&/\$\{\{/' <<<"$cg_body")" ]; then echo "  FAIL  \${{ }} inside ci-gate run:"; rc=1; else echo "  PASS  no \${{ }} in ci-gate run:"; fi
grep -qF "&& '-noop')" "$wf" && ! grep -qF "format('-noop-" "$wf" && echo "  PASS  noop label group is fixed per PR" || { echo "  FAIL  noop label group"; rc=1; }
grep -qF "format('-{0}', github.run_id)" "$wf" && echo "  PASS  dispatch group is unique" || { echo "  FAIL  dispatch group"; rc=1; }
# ci-gate must require every job (phase 402: the split jobs + the `test` bootstrap aggregator).
gate_body="$(awk '/^  ci-gate:/{f=1} f' "$wf")"
for j in plan gates-fast gates selector-tests unit tz-sweeps goldens apk test tests-ran integration integration-profile patrol; do
  grep -qE "^    needs: \[.*\b$j\b.*\]" <<<"$gate_body" && echo "  PASS  ci-gate needs $j" || { echo "  FAIL  ci-gate needs $j"; rc=1; }
done
# audit 3: `coverage` (continue-on-error, tail time) is NOT a ci-gate need.
grep -qE "^    needs: \[.*\bcoverage\b.*\]" <<<"$(awk '/^  ci-gate:/{f=1} f' "$wf" | head -6)" && { echo "  FAIL  ci-gate must not need coverage"; rc=1; } || echo "  PASS  ci-gate does not need coverage"

# mirror.sh (noop-label mirror mode): case_sel <name> <want id|""> <current> <json>
mirror="$repo/tool/ci/mirror.sh"
case_sel() { # <name> <want id|""> <current> <pr> <json>
  local got; got="$(printf '%s' "$5" | CURRENT_RUN_ID="$3" bash "$mirror" select "$4")"
  if [ "$got" = "$2" ]; then printf '  PASS  mirror select: %s\n' "$1"; else printf '  FAIL  mirror select: %s (want %s got %s)\n' "$1" "$2" "$got"; rc=1; fi
}
case_verdict() { # <name> <want rc> <status> <conclusion>
  local got=0; bash "$mirror" verdict "$3" "$4" >/dev/null 2>&1 || got=$?
  if [ "$got" -eq "$2" ]; then printf '  PASS  mirror verdict: %s\n' "$1"; else printf '  FAIL  mirror verdict: %s (want %s got %s)\n' "$1" "$2" "$got"; rc=1; fi
}
# run <id> <event> <title> <pr numbers, comma-sep or empty> [path]
run() {
  local prs="" sep="" n
  IFS=, read -ra arr <<<"$4"
  for n in "${arr[@]}"; do [ -n "$n" ] || continue; prs+="$sep{\"number\":$n}"; sep=","; done
  printf '{"id":%s,"event":"%s","display_title":"%s","path":"%s","status":"completed","conclusion":"success","pull_requests":[%s]}' \
    "$1" "$2" "$3" "${5:-.github/workflows/pr-validate.yml}" "$prs"
}
mk() { local out="" sep=""; for r in "$@"; do out+="$sep$r"; sep=","; done; printf '{"workflow_runs":[%s]}' "$out"; }
r1="$(run 10 pull_request "Fix x" 7)"
r2="$(run 20 pull_request "Fix x" 7)"
rn="$(run 30 pull_request "label-noop PR 7" 7)"
rc_="$(run 40 pull_request "Fix x" 7)"
rp="$(run 50 push "Fix x" "")"
ro="$(run 60 pull_request "Fix x" 8)"
rw="$(run 70 pull_request "Fix x" 7 .github/workflows/other.yml)"
rm_="$(run 80 pull_request "Fix x" "7,8")"
rf="$(run 90 pull_request "Fix x" "")"
case_sel "no runs -> none"                    ""   99 7 '{"workflow_runs":[]}'
case_sel "missing key -> none"                ""   99 7 '{}'
case_sel "picks latest real run"              20   99 7 "$(mk "$r1" "$r2")"
case_sel "excludes noop runs"                 20   99 7 "$(mk "$r1" "$r2" "$rn")"
case_sel "excludes current run"               20   40 7 "$(mk "$r1" "$r2" "$rc_")"
case_sel "only noop + current -> none"        ""   40 7 "$(mk "$rn" "$rc_")"
case_sel "excludes non-pull_request events"   20   99 7 "$(mk "$r1" "$r2" "$rp")"
case_sel "only a push run -> none"            ""   99 7 "$(mk "$rp")"
case_sel "PR scoping: other PR's run ignored" 20   99 7 "$(mk "$r1" "$r2" "$ro")"
case_sel "PR scoping: only other PR -> none"  ""   99 7 "$(mk "$ro")"
case_sel "PR scoping: run shared by two PRs"  80   99 7 "$(mk "$r2" "$rm_")"
case_sel "other workflow ignored"             ""   99 7 "$(mk "$rw")"
case_sel "empty pull_requests (fork) -> none" ""   99 7 "$(mk "$rf")"
bad=0; echo '{}' | CURRENT_RUN_ID=1 bash "$mirror" select 'x;1' >/dev/null 2>&1 || bad=$?
[ "$bad" -eq 2 ] && echo "  PASS  mirror select: non-numeric PR rejected" || { echo "  FAIL  mirror select: non-numeric PR (rc $bad)"; rc=1; }
case_verdict "completed success -> green"     0 completed success
case_verdict "completed failure -> red"       1 completed failure
case_verdict "cancelled -> red"               1 completed cancelled
case_verdict "in_progress -> red"             1 in_progress ""
case_verdict "skipped -> red"                 1 completed skipped
case_verdict "empty -> red"                   1 "" ""
# 566 Q3: the draft run's ci-gate is RED (DEFERRED: draft), so that run concludes
# failure; once ready the mirror selects the newer ready run, else copies the red.
rd="$(run 100 pull_request "Fix x" 7 | sed 's/"conclusion":"success"/"conclusion":"failure"/')"
rr="$(run 110 pull_request "Fix x" 7)"
case_sel "draft (deferred, red) run only -> selected"   100  99 7 "$(mk "$rd")"
case_sel "draft run + newer ready run -> ready run"     110  99 7 "$(mk "$rd" "$rr")"
case_verdict "deferred draft run concluded failure -> red" 1 completed failure

# L2: non-ASCII / hostile paths through the REAL git diff (no fixture hook).
g="$tmp/repo"; mkdir -p "$g/lib/routing"; git -C "$g" init -q
git -C "$g" config user.email t@t; git -C "$g" config user.name t
echo a >"$g/a.txt"; git -C "$g" add -A; git -C "$g" commit -qm base
git -C "$g" tag base
mkdir -p "$g/lib/routing"; echo x >"$g/lib/routing/маршрут.dart"; echo y >"$g/docs ü.md"
git -C "$g" add -A; git -C "$g" commit -qm head
out="$(cd "$g" && env -u GITHUB_OUTPUT EVENT_NAME=pull_request BASE_SHA="$(git rev-parse base)" HEAD_SHA="$(git rev-parse HEAD)" PLAN_OUT_DIR="$tmp/o6" bash "$plan")"
if grep -q '^native=true$' <<<"$out" && grep -q '^mode=selective$' <<<"$out" && grep -qF $'A\tlib/routing/маршрут.dart' "$tmp/o6/changes.txt"; then
  echo "  PASS  non-ASCII path under lib/routing -> native (unquoted)"; else echo "  FAIL  non-ASCII path"; cat "$tmp/o6/changes.txt"; rc=1; fi
git -C "$g" mv "docs ü.md" "lib/routing/ё.md"; git -C "$g" commit -qm ren
out="$(cd "$g" && env -u GITHUB_OUTPUT EVENT_NAME=pull_request BASE_SHA="$(git rev-parse HEAD~1)" HEAD_SHA="$(git rev-parse HEAD)" PLAN_OUT_DIR="$tmp/o7" bash "$plan")"
grep -qF $'R100\tdocs ü.md\tlib/routing/ё.md' "$tmp/o7/changes.txt" && grep -q '^native=true$' <<<"$out" && echo "  PASS  non-ASCII rename recorded with both paths" || { echo "  FAIL  non-ASCII rename"; cat "$tmp/o7/changes.txt"; rc=1; }
printf 'z' >"$g/tab"$'\t'"name"; git -C "$g" add -A; git -C "$g" commit -qm tab
out="$(cd "$g" && env -u GITHUB_OUTPUT EVENT_NAME=pull_request BASE_SHA="$(git rev-parse HEAD~1)" HEAD_SHA="$(git rev-parse HEAD)" PLAN_OUT_DIR="$tmp/o8" bash "$plan")"
grep -q '^mode=full$' <<<"$out" && echo "  PASS  TAB in path -> fail-safe full" || { echo "  FAIL  TAB path"; rc=1; }

# tests_ran.sh: all-skipped -> red, normal -> green, floor, selective.
tr_="$repo/tool/ci/tests_ran.sh"
td() { printf '{"type":"testDone","testID":%s,"result":"%s","skipped":%s,"hidden":%s,"time":1}\n' "$1" "$2" "$3" "$4"; }
{ td 1 success true false; td 2 success true false; td 3 success false true; echo 'noise'; } >"$tmp/skipped.json"
{ td 1 success false false; td 2 success false false; td 3 success true false; td 4 error false false; td 5 success false true; } >"$tmp/normal.json"
: >"$tmp/empty.json"
echo 2 >"$tmp/floor2"; echo 3 >"$tmp/floor3"; echo abc >"$tmp/floorbad"
case_tr() { # <name> <want rc> <args...>
  local n="$1" w="$2" got=0; shift 2
  bash "$tr_" "$@" >/dev/null 2>&1 || got=$?
  if [ "$got" -eq "$w" ]; then printf '  PASS  tests_ran: %s\n' "$n"; else printf '  FAIL  tests_ran: %s (want %s got %s)\n' "$n" "$w" "$got"; rc=1; fi
}
case_tr "all skipped (full) -> red"          1 "$tmp/skipped.json" full "$tmp/floor2"
case_tr "all skipped (selective) -> red"     1 "$tmp/skipped.json" selective
case_tr "empty stream -> red"                1 "$tmp/empty.json" selective
case_tr "missing file -> red"                1 "$tmp/nope.json" selective
case_tr "normal, floor met (2) -> green"     0 "$tmp/normal.json" full "$tmp/floor2"
case_tr "normal, below floor (3) -> red"     1 "$tmp/normal.json" full "$tmp/floor3"
case_tr "normal selective -> green"          0 "$tmp/normal.json" selective
case_tr "bad floor file -> red"              1 "$tmp/normal.json" full "$tmp/floorbad"
case_tr "missing floor file -> red"          1 "$tmp/normal.json" full "$tmp/nofloor"
case_tr "bad mode -> usage"                  2 "$tmp/normal.json" bogus
[ -s "$repo/tool/ci/min_tests.txt" ] && [ -z "$(tr -d '0-9\n' <"$repo/tool/ci/min_tests.txt")" ] && echo "  PASS  min_tests.txt is a number" || { echo "  FAIL  min_tests.txt"; rc=1; }

# Output-path hardening (security F1): plan.sh never writes inside the PR tree.
case_planrc() { # <name> <want rc 0|1> <cwd> <outdir env or UNSET>
  local n="$1" w="$2" cwd="$3" od="$4" got=0
  if [ "$od" = UNSET ]; then
    (cd "$cwd" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY -u PLAN_OUT_DIR EVENT_NAME=push bash "$plan") >/dev/null 2>&1 || got=$?
  else
    (cd "$cwd" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY EVENT_NAME=push PLAN_OUT_DIR="$od" bash "$plan") >/dev/null 2>&1 || got=$?
  fi
  if [ "$got" -eq "$w" ]; then printf '  PASS  out-dir: %s\n' "$n"; else printf '  FAIL  out-dir: %s (want rc=%s got %s)\n' "$n" "$w" "$got"; rc=1; fi
}
tree="$tmp/tree"; mkdir -p "$tree/build" "$tmp/trusted" "$tmp/okout"
echo 'KEEP' >"$tmp/trusted/plan.sh"
# (a) symlinked output path -> plan fails and the target is untouched
ln -s "$tmp/trusted/plan.sh" "$tree/build/changes.txt"
mkdir -p "$tmp/linkdir"; ln -s "$tmp/linkdir" "$tree/build/ci"
case_planrc "symlinked out dir -> fail"           1 "$tree" "$tree/build/ci"
case_planrc "out dir inside the tree -> fail"     1 "$tree" "$tree/build/real"
case_planrc "PLAN_OUT_DIR unset -> fail"          1 "$tree" UNSET
ln -s "$tmp/trusted/plan.sh" "$tmp/okout/changes.txt"
case_planrc "symlinked changes.txt -> link replaced, target intact" 0 "$tree" "$tmp/okout"
[ "$(cat "$tmp/trusted/plan.sh")" = KEEP ] && echo "  PASS  out-dir: symlink target not written through" || { echo "  FAIL  out-dir: wrote through symlink"; rc=1; }
[ ! -L "$tmp/okout/changes.txt" ] && echo "  PASS  out-dir: changes.txt is a plain file after run" || { echo "  FAIL  out-dir: changes.txt still a symlink"; rc=1; }
# (b) normal run writes only to the out dir, nothing under the tree
mkdir -p "$tmp/clean"; : >"$tmp/clean/.keep"
rm -rf "$tmp/okout2"
(cd "$tmp/clean" && env -u GITHUB_OUTPUT EVENT_NAME=push PLAN_OUT_DIR="$tmp/okout2" bash "$plan") >/dev/null
[ -f "$tmp/okout2/changes.txt" ] && [ "$(find "$tmp/clean" -mindepth 1 | wc -l)" -eq 1 ] && echo "  PASS  out-dir: normal run writes outside the tree only" || { echo "  FAIL  out-dir: normal run"; rc=1; }
# plan exposes the dir for phase 400
out="$(cd "$tmp/clean" && env -u GITHUB_OUTPUT EVENT_NAME=push PLAN_OUT_DIR="$tmp/okout2" bash "$plan")"
grep -q "^changes_dir=$(cd -P "$tmp/okout2" && pwd -P)$" <<<"$out" && echo "  PASS  out-dir: changes_dir emitted" || { echo "  FAIL  out-dir: changes_dir"; rc=1; }

# Phase 593: the PR diff base is the merge commit's FIRST parent (current base tip), never the stale
# pull_request.base.sha. Real throwaway repo: fork point F; dev gains tool/ci + docs/ci (D); the PR
# branch P touches only lib/ + test/; M = merge(D, P) (parents D, P) = refs/pull/N/merge.
# why: docs/ci/README.md#plan-diff-base
if [ -f "$guard" ] && [ -f "$wf" ]; then
  r593="$tmp/r593"; git init -q "$r593"
  g593() { git -C "$r593" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
  w593() { mkdir -p "$r593/$(dirname "$1")"; echo "$2" >"$r593/$1"; }
  w593 README.md f; g593 add -A; g593 commit -qm F; f593="$(g593 rev-parse HEAD)"; g593 branch -q -M dev
  g593 checkout -q -b pr1 "$f593"; w593 lib/a.dart a; w593 test/a_test.dart a; g593 add -A; g593 commit -qm P; p593="$(g593 rev-parse HEAD)"
  g593 checkout -q -b pr2 "$f593"; w593 lib/a.dart a; w593 tool/ci/z.sh z; g593 add -A; g593 commit -qm P2; p2593="$(g593 rev-parse HEAD)"
  g593 checkout -q dev; w593 tool/ci/x.sh x; w593 docs/ci/y.md y; g593 add -A; g593 commit -qm D; d593="$(g593 rev-parse HEAD)"
  g593 merge -q --no-ff -m M pr1 >/dev/null; m593="$(g593 rev-parse HEAD)"
  g593 reset -q --hard "$d593"; g593 merge -q --no-ff -m M2 pr2 >/dev/null; m2593="$(g593 rev-parse HEAD)"
  guard593() { # guard593 <base> <head> -> prints `full` or `selective` (guard rc != 0 -> GUARD-ERROR)
    local o="$tmp/g593.out"; : >"$o"
    (cd "$r593" && BASE_SHA="$1" HEAD_SHA="$2" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$o" bash "$guard" >/dev/null 2>&1) || { echo GUARD-ERROR; return 0; }
    if grep -qx 'mode=full' "$o"; then echo full; else echo selective; fi
  }
  ok593() { if [ "$2" = "$3" ]; then printf '  PASS  593 %s\n' "$1"; else printf '  FAIL  593 %s (want [%s] got [%s])\n' "$1" "$3" "$2"; rc=1; fi; }
  # (a) pins the bug: the stale fork point charges D's tool/ci to the PR -> guard full.
  ok593 "(a) stale base (fork point) leaks dev's tool/ci -> guard full (documents the bug)" "$(guard593 "$f593" "$m593")" full
  # (b) current base M^1: selective, exactly the PR's 2 paths, guard silent, plan base = M^1.
  ok593 "(b) M^1 base: guard writes nothing" "$(guard593 "$d593" "$m593")" selective
  pout="$(plan_sel "$plan" "$r593" EVENT_NAME=pull_request BASE_SHA="$(g593 rev-parse "$m593^1")" HEAD_SHA="$m593")"
  ok593 "(b) M^1 base: plan mode selective" "$(sed -n 's/^mode=//p' <<<"$pout")" selective
  ok593 "(b) M^1 base: plan base = M^1" "$(sed -n 's/^base=//p' <<<"$pout")" "$d593"
  ok593 "(b) M^1 base: changes.txt = exactly the PR's paths" "$(grep -E $'^[A-Z][0-9]*\t' <<<"$pout" | sort | tr '\n' ' ')" "$(printf 'A\tlib/a.dart\nA\ttest/a_test.dart\n' | tr '\n' ' ')"
  # (c) the PR itself touching tool/ci still forces full with the right base.
  ok593 "(c) PR touching tool/ci/z.sh, base M^1 -> guard full" "$(guard593 "$(g593 rev-parse "$m2593^1")" "$m2593")" full
  # (d) empty base on a PR -> fail closed.
  pout="$(plan_sel "$plan" "$r593" EVENT_NAME=pull_request BASE_SHA= HEAD_SHA="$m593")"
  ok593 "(d) empty base: plan mode full" "$(sed -n 's/^mode=//p' <<<"$pout")" full
  ok593 "(d) empty base: plan native true" "$(sed -n 's/^native=//p' <<<"$pout")" true
  ok593 "(d) empty base: guard full" "$(guard593 "" "$m593")" full
  # (e) the real `tree` step body against the fixture (cwd has a `pr` checkout).
  tree_body="$(awk '
    /^      - name: Resolve the checked-out commit$/ { in_step=1; next }
    in_step && /^        run: \|$/ { in_run=1; next }
    in_run && /^$/ { exit }
    in_run { sub(/^          /, ""); print }' "$wf")"
  if [ -z "$tree_body" ]; then echo "  FAIL  593 (e) tree step: run body not found"; rc=1
  else
    tws="$tmp/tree593"; rm -rf "$tws"; mkdir "$tws"; git clone -q "$r593" "$tws/pr"
    tree593() { # tree593 <checkout sha> <event> <PR_HEAD_SHA> -> "base=<..>|warn" line
      local o="$tws/out.txt" log; : >"$o"
      git -C "$tws/pr" checkout -q --detach "$1"
      log="$(cd "$tws" && EVENT_NAME="$2" PR_HEAD_SHA="$3" GITHUB_OUTPUT="$o" bash -c "$tree_body" 2>&1)" || { echo "TREE-ERROR"; return 0; }
      printf '%s|%s' "$(sed -n 's/^base=//p' "$o")" "$(grep -c '^::warning::plan: tree under test is not the PR merge commit; forcing full$' <<<"$log" || true)"
    }
    ok593 "(e) tree: M + correct head -> base = M^1, no warning" "$(tree593 "$m593" pull_request "$p593")" "$d593|0"
    ok593 "(e) tree: non-merge HEAD -> base empty + warning" "$(tree593 "$p593" pull_request "$p593")" "|1"
    ok593 "(e) tree: M but PR_HEAD_SHA != parent 2 -> base empty + warning" "$(tree593 "$m593" pull_request "$p2593")" "|1"
    ok593 "(e) tree: non-hex PR_HEAD_SHA -> base empty" "$(tree593 "$m593" pull_request 'zz;x')" "|1"
    ok593 "(e) tree: push event -> base empty, no warning" "$(tree593 "$m593" push "")" "|0"
    ok593 "(e) tree: sha output still the checked-out commit" "$(sed -n 's/^sha=//p' "$tws/out.txt")" "$m593"
  fi
fi

# Phase 603 WP4 / 598: push to dev = FULL + native; `device` flag; `host_tier` switch (CI_HOST_TIER).
# Real throwaway repo: base B (lib/plain.dart, lib/plat.dart with Platform.isAndroid);
# commits: C1 touches lib/plain.dart; C2 touches lib/plat.dart; C3 drops the platform call.
r603="$tmp/r603"; git init -q "$r603"
g603() { git -C "$r603" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
mkdir -p "$r603/lib"; echo 'void a() {}' >"$r603/lib/plain.dart"; echo 'final x = Platform.isAndroid;' >"$r603/lib/plat.dart"; echo r >"$r603/README.md"
g603 add -A; g603 commit -qm B; b603="$(g603 rev-parse HEAD)"
echo 'void a2() {}' >"$r603/lib/plain.dart"; g603 commit -qam C1; c1603="$(g603 rev-parse HEAD)"
echo 'final x = Platform.isIOS;' >"$r603/lib/plat.dart"; g603 commit -qam C2; c2603="$(g603 rev-parse HEAD)"
echo 'final x = 1;' >"$r603/lib/plat.dart"; g603 commit -qam C3; c3603="$(g603 rev-parse HEAD)"
echo doc >"$r603/README.md"; g603 commit -qam C4; c4603="$(g603 rev-parse HEAD)"
o603() { # o603 <key> <env...> -> value of one plan output
  local k="$1" out; shift
  out="$(cd "$r603" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY PLAN_OUT_DIR="$tmp/o603" SELECTIVE_ENABLED=true "$@" bash "$plan" 2>/dev/null)" || { echo PLAN-ERROR; return 0; }
  sed -n "s/^$k=//p" <<<"$out"
}
ok603() { if [ "$2" = "$3" ]; then printf '  PASS  603 %s\n' "$1"; else printf '  FAIL  603 %s (want [%s] got [%s])\n' "$1" "$3" "$2"; rc=1; fi; }
rm -rf "$tmp/o603"; mkdir -p "$tmp/o603"; chmod 700 "$tmp/o603"
printf 'M\tpubspec.yaml\n' >"$tmp/r603.native"
ok603 "(a) push to dev, lib-only diff -> mode full" "$(o603 mode EVENT_NAME=push REF_NAME=dev EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603")" full
ok603 "(a) push to dev, lib-only diff -> native true" "$(o603 native EVENT_NAME=push REF_NAME=dev EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603")" true
ok603 "(a) push to dev -> run_all true" "$(o603 run_all EVENT_NAME=push REF_NAME=dev EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603")" true
ok603 "(a) push to dev, bad before -> full + native" "$(o603 mode EVENT_NAME=push REF_NAME=dev EVENT_BEFORE=)/$(o603 native EVENT_NAME=push REF_NAME=dev EVENT_BEFORE=)" full/true
ok603 "(e) push to main, lib-only diff -> selective" "$(o603 mode EVENT_NAME=push REF_NAME=main EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603")" selective
ok603 "(e) push to main -> native false" "$(o603 native EVENT_NAME=push REF_NAME=main EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603")" false
ok603 "(e) push, REF_NAME unset -> selective (today)" "$(o603 mode EVENT_NAME=push EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603")" selective
ok603 "(e) PR to dev, REF_NAME=dev is ignored (not a push) -> selective" "$(o603 mode EVENT_NAME=pull_request REF_NAME=dev BASE_SHA="$b603" HEAD_SHA="$c1603")" selective
ok603 "(b) PR adding Platform.isIOS in lib -> device true" "$(o603 device EVENT_NAME=pull_request BASE_SHA="$c1603" HEAD_SHA="$c2603")" true
ok603 "(c) PR changing a platform-free lib file -> device false" "$(o603 device EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603")" false
ok603 "(c) PR changing a platform-free lib file -> native false" "$(o603 native EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603")" false
ok603 "(b2) PR REMOVING the platform call -> device true (base blob)" "$(o603 device EVENT_NAME=pull_request BASE_SHA="$c2603" HEAD_SHA="$c3603")" true
ok603 "(c2) PR touching only README -> device false" "$(o603 device EVENT_NAME=pull_request BASE_SHA="$c3603" HEAD_SHA="$c4603")" false
ok603 "(d) PR with an empty base -> device true (fail closed)" "$(o603 device EVENT_NAME=pull_request BASE_SHA= HEAD_SHA="$c1603")" true
ok603 "(d) PR merge-base failure -> device true" "$(o603 device EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_FORCE_MERGE_BASE_FAIL=1)" true
ok603 "(f) native PR (pubspec change) -> device true" "$(o603 device EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.native")" true
ok603 "(d2) push to main with an unusable before (native false, diff unknown) -> device true (fail closed)" "$(o603 device EVENT_NAME=push REF_NAME=main EVENT_BEFORE=)" true
ok603 "(g) workflow_dispatch -> device true (no diff)" "$(o603 device EVENT_NAME=workflow_dispatch)" true
ok603 "(h) promotion PR -> device true" "$(o603 device EVENT_NAME=pull_request PR_BASE_REF=main PR_HEAD_REF=dev REPO=o/r PR_HEAD_REPO=o/r BASE_SHA="$b603" HEAD_SHA="$c1603")" true
ok603 "(i) push to dev -> device true" "$(o603 device EVENT_NAME=push REF_NAME=dev EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603")" true
ok603 "(j) CI_HOST_TIER unset -> required (default ON)" "$(o603 host_tier EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603")" required
ok603 "(j) CI_HOST_TIER empty -> required" "$(o603 host_tier EVENT_NAME=pull_request CI_HOST_TIER= BASE_SHA="$b603" HEAD_SHA="$c1603")" required
ok603 "(j) CI_HOST_TIER=Required -> shadow (unknown)" "$(o603 host_tier EVENT_NAME=pull_request CI_HOST_TIER=Required BASE_SHA="$b603" HEAD_SHA="$c1603")" shadow
ok603 "(j) CI_HOST_TIER=required -> required" "$(o603 host_tier EVENT_NAME=pull_request CI_HOST_TIER=required BASE_SHA="$b603" HEAD_SHA="$c1603")" required
ok603 "(j) CI_HOST_TIER=shadow -> shadow (the one opt-out)" "$(o603 host_tier EVENT_NAME=pull_request CI_HOST_TIER=shadow BASE_SHA="$b603" HEAD_SHA="$c1603")" shadow
ok603 "(j) CI_HOST_TIER='required ' -> shadow" "$(o603 host_tier EVENT_NAME=pull_request "CI_HOST_TIER=required " BASE_SHA="$b603" HEAD_SHA="$c1603")" shadow
ok603 "(j) CI_HOST_TIER=true -> shadow" "$(o603 host_tier EVENT_NAME=pull_request CI_HOST_TIER=true BASE_SHA="$b603" HEAD_SHA="$c1603")" shadow
ok603 "(j) host_tier on push to dev follows the switch" "$(o603 host_tier EVENT_NAME=push REF_NAME=dev CI_HOST_TIER=required EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603")" required

# Phase 603 WP9 / 599: patrol_matrix per event row. Unset LABELS = unreadable label input.
both603='[{"api-level":34,"target":"default"},{"api-level":36,"target":"google_apis"}]'
only34603='[{"api-level":34,"target":"default"}]'
pm603() { o603 patrol_matrix "$@"; }
ok603 "(WP9) native PR, no label -> 34 only" "$(pm603 EVENT_NAME=pull_request LABELS= BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.native")" "$only34603"
ok603 "(WP9) native PR, other label -> 34 only" "$(pm603 EVENT_NAME=pull_request LABELS=bug BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.native")" "$only34603"
ok603 "(WP9) native PR + run-patrol -> 34+36" "$(pm603 EVENT_NAME=pull_request LABELS=x,run-patrol BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.native")" "$both603"
ok603 "(WP9) non-native PR + run-patrol -> 34+36" "$(pm603 EVENT_NAME=pull_request LABELS=run-patrol BASE_SHA="$b603" HEAD_SHA="$c4603")" "$both603"
ok603 "(WP9) label substring is not run-patrol" "$(pm603 EVENT_NAME=pull_request LABELS=not-run-patrol-x BASE_SHA="$b603" HEAD_SHA="$c4603")" "[]"
ok603 "(WP9) non-native PR, no label -> []" "$(pm603 EVENT_NAME=pull_request LABELS= BASE_SHA="$b603" HEAD_SHA="$c4603")" "[]"
ok603 "(WP9) promotion PR -> 34+36" "$(pm603 EVENT_NAME=pull_request LABELS= PR_BASE_REF=main PR_HEAD_REF=dev REPO=o/r PR_HEAD_REPO=o/r BASE_SHA="$b603" HEAD_SHA="$c4603")" "$both603"
ok603 "(WP9) fork dev->main PR, non-native -> []" "$(pm603 EVENT_NAME=pull_request LABELS= PR_BASE_REF=main PR_HEAD_REF=dev REPO=o/r PR_HEAD_REPO=fork/r BASE_SHA="$b603" HEAD_SHA="$c4603")" "[]"
ok603 "(WP9) unreadable (unset) label input -> 34+36" "$(pm603 EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c4603")" "$both603"
ok603 "(WP9) push to dev -> 34+36" "$(pm603 EVENT_NAME=push REF_NAME=dev EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c4603")" "$both603"
ok603 "(WP9) push to main -> []" "$(pm603 EVENT_NAME=push REF_NAME=main EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c4603")" "[]"
ok603 "(WP9) workflow_dispatch (nightly) -> 34+36" "$(pm603 EVENT_NAME=workflow_dispatch)" "$both603"
ok603 "(WP9) unrecognised event -> 34+36 (fail closed)" "$(pm603 EVENT_NAME=schedule)" "$both603"
ok603 "(k) switch does not change mode / native on a PR" "$(o603 mode EVENT_NAME=pull_request CI_HOST_TIER=required BASE_SHA="$b603" HEAD_SHA="$c1603")/$(o603 native EVENT_NAME=pull_request CI_HOST_TIER=required BASE_SHA="$b603" HEAD_SHA="$c1603")" selective/false

# Phase 603 WP10 / 598 stage B: `emu_scope` (full | narrow | skip). Only a required-tier PR to dev narrows.
printf '# why: fixture\na_flow_test.dart\n' >"$tmp/excl603.txt"; printf '# drained\n' >"$tmp/excl603.empty"
printf 'b_flow_test.dart\n' >"$tmp/smoke603.txt"; : >"$tmp/smoke603.empty"
es603() { # es603 <exclude-file> <env...>
  local ex="$1"; shift
  o603 emu_scope HOST_EXCLUDE_FILE="$ex" DEVICE_SMOKE_FILE="$tmp/smoke603.txt" LABELS= PR_BASE_REF=dev PR_HEAD_REF=feat/x "$@"
}
pr603="EVENT_NAME=pull_request BASE_SHA=$b603 HEAD_SHA=$c1603"
ok603 "(WP10) required, lib-only PR to dev, exclude non-empty -> narrow" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=required)" narrow
ok603 "(audit 16) required, Platform.isIOS lib PR (device=true) -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$c1603" HEAD_SHA="$c2603" CI_HOST_TIER=required)" full
ok603 "(audit 14) required, lib-only PR, exclude list EMPTY, device=false -> narrow (plan never emits skip)" "$(es603 "$tmp/excl603.empty" $pr603 CI_HOST_TIER=required)" narrow
ok603 "(audit 16) required, platform lib PR, exclude EMPTY (device=true) -> full" "$(es603 "$tmp/excl603.empty" EVENT_NAME=pull_request BASE_SHA="$c1603" HEAD_SHA="$c2603" CI_HOST_TIER=required)" full
ok603 "(WP10) required, empty diff base (device unknown) -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA= HEAD_SHA="$c1603" CI_HOST_TIER=required)" full
ok603 "(WP10) required, merge-base failure -> full" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=required PLAN_FORCE_MERGE_BASE_FAIL=1)" full
ok603 "(WP10) required, promotion PR -> full" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=required PR_BASE_REF=main PR_HEAD_REF=dev REPO=o/r PR_HEAD_REPO=o/r)" full
ok603 "(WP10) required, push to dev -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=push REF_NAME=dev EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603" CI_HOST_TIER=required)" full
ok603 "(WP10) required, push to main -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=push REF_NAME=main EVENT_BEFORE="$b603" BASE_SHA="$b603" HEAD_SHA="$c1603" CI_HOST_TIER=required)" full
ok603 "(WP10) required, workflow_dispatch (nightly) -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=workflow_dispatch CI_HOST_TIER=required)" full
ok603 "(WP10) required, PR to a non-dev base -> full" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=required PR_BASE_REF=release)" full
ok603 "(audit 16) required, native PR (pubspec) -> full (native always runs the full emulator scope)" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.native" CI_HOST_TIER=required)" full
ok603 "(WP10) required, unreadable label input (LABELS unset) -> full" "$(o603 emu_scope HOST_EXCLUDE_FILE="$tmp/excl603.txt" DEVICE_SMOKE_FILE="$tmp/smoke603.txt" PR_BASE_REF=dev $pr603 CI_HOST_TIER=required)" full
ok603 "(WP10) required, exclude list unreadable -> full" "$(es603 "$tmp/nope603.txt" $pr603 CI_HOST_TIER=required)" full
ok603 "(WP10) required, smoke list empty -> full" "$(o603 emu_scope HOST_EXCLUDE_FILE="$tmp/excl603.txt" DEVICE_SMOKE_FILE="$tmp/smoke603.empty" LABELS= PR_BASE_REF=dev $pr603 CI_HOST_TIER=required)" full
printf 'M\ttool/ci/host_exclude_flows.txt\n' >"$tmp/r603.toolci"
ok603 "(WP10) required, PR touching tool/ci -> full (a PR cannot shrink its own run)" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.toolci" CI_HOST_TIER=required)" full
# audit 8: a change to the emulator/host test harness forces full (a PR cannot narrow its own harness run).
for hp in integration_test/support/it_helpers.dart test/helpers/fake_clock.dart scripts/forbid_direct_it_binding.sh; do
  printf 'M\t%s\n' "$hp" >"$tmp/r603.emu"
  ok603 "(audit 8) required, PR touching $hp -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.emu" CI_HOST_TIER=required)" full
done
printf 'M\tintegration_test/other_flow_test.dart\n' >"$tmp/r603.emu"
ok603 "(audit 8) required, PR touching an ordinary flow -> narrow (control)" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.emu" CI_HOST_TIER=required)" narrow
# audit 17 (item 1): a changed non-_test.dart helper under test/** or integration_test/** (a flow may import it
# and no-op itself) forces full; a changed *_test.dart is still ordinary (control).
for hp in test/features/moderation/support/fake_report_repository.dart test/features/x/support/y.dart integration_test/helpers/z.dart; do
  printf 'M\t%s\n' "$hp" >"$tmp/r603.emu"
  ok603 "(audit 17) required, PR touching helper $hp -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.emu" CI_HOST_TIER=required)" full
done
printf 'M\ttest/features/x/some_widget_test.dart\n' >"$tmp/r603.emu"
ok603 "(audit 17) required, PR touching a plain unit test -> narrow (control)" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.emu" CI_HOST_TIER=required)" narrow
# audit 17 (item 1b): a lib/** read of the binding / platform switch sets device -> full. Each token gets its OWN
# commit and the base is the commit just before it (a shared base would let an earlier token's file in the
# diff set device=true on its own and make the later checks vacuous - falsified: dropping `environment` or `fromEnvironment|
# hasEnvironment|E2E_BINDING` from plan.sh's platform_touch regex stayed green).
i603=0
for tok in "String.fromEnvironment('X')" "bool.hasEnvironment('X')" "const k = 'E2E_BINDING'" "Platform.environment['X']"; do
  i603=$((i603 + 1)); prev603="$(g603 rev-parse HEAD)"
  printf 'final e%s = %s;\n' "$i603" "$tok" >"$r603/lib/env$i603.dart"; g603 add -A; g603 commit -qm "T$i603"; cur603="$(g603 rev-parse HEAD)"
  ok603 "(audit 17) PR adding a lib read '$tok' (own commit) -> device true" "$(o603 device EVENT_NAME=pull_request BASE_SHA="$prev603" HEAD_SHA="$cur603")" true
  ok603 "(audit 17) required, PR adding a lib read '$tok' (own commit) -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$prev603" HEAD_SHA="$cur603" CI_HOST_TIER=required)" full
done
# audit 16 (item 2): every path the trusted guard's is_forced lists keeps the emulator scope FULL.
for fp in pubspec.lock dart_test.yaml build.yaml analysis_options.yaml test/flutter_test_config.dart test/ci/dst_rail_ci_coverage_test.dart test_driver/integration_driver.dart android/gradle/wrapper/gradle-wrapper.properties android/gradle.properties scripts/forbid_fixed_wait.sh; do
  printf 'M\t%s\n' "$fp" >"$tmp/r603.forced"
  ok603 "(audit 16) required, PR touching $fp -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.forced" CI_HOST_TIER=required)" full
done
printf 'M\tscripts/.fixed_wait_allow\n' >"$tmp/r603.forced"
ok603 "(audit 16) required, PR touching a guard allow-list (not forced) -> narrow (control)" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.forced" CI_HOST_TIER=required)" narrow
# audit 16 (item 3): device / native changes never narrow (Platform.isIOS lib diff = device true; patrol test = native true).
printf 'M\tintegration_test/patrol/x_test.dart\n' >"$tmp/r603.forced"
ok603 "(audit 16) required, native-only PR (patrol dir) -> full" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.forced" CI_HOST_TIER=required)" full
# audit 16 (item 4a): narrow adds the PR's own added / changed flow files; never deletions, subdirs or odd names.
ef603() { o603 emu_extra_flows HOST_EXCLUDE_FILE="$tmp/excl603.txt" DEVICE_SMOKE_FILE="$tmp/smoke603.txt" LABELS= PR_BASE_REF=dev PR_HEAD_REF=feat/x EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" CI_HOST_TIER=required "$@"; }
printf 'M\tintegration_test/x_flow_test.dart\nA\tintegration_test/a_flow_test.dart\nM\tintegration_test/x_flow_test.dart\nD\tintegration_test/gone_flow_test.dart\nM\tintegration_test/other_flow_test.dart\nR100\tintegration_test/old_flow_test.dart\tintegration_test/new_flow_test.dart\n' >"$tmp/r603.flows"
ok603 "(audit 16) narrow: changed flows listed (sorted, unique; new name of a rename; no deletion)" "$(ef603 PLAN_CHANGES_FILE="$tmp/r603.flows")" "a_flow_test.dart,new_flow_test.dart,other_flow_test.dart,x_flow_test.dart"
printf 'M\tintegration_test/patrol/p_test.dart\nM\tintegration_test/support/s_test.dart\nM\tintegration_test/all_tests.dart\nM\tintegration_test/bad name_test.dart\n' >"$tmp/r603.noflows"
ok603 "(audit 16) narrow: patrol / support / aggregator / odd-name files are not extra flows" "$(ef603 PLAN_CHANGES_FILE="$tmp/r603.noflows")" ""
ok603 "(audit 16) narrow: no flow changed -> empty" "$(ef603)" ""
ok603 "(audit 16) full scope (shadow) -> no extra flows" "$(ef603 PLAN_CHANGES_FILE="$tmp/r603.flows" CI_HOST_TIER=shadow)" ""

# 603 follow-up (round 4): all_tests.dart import / registration-only edits do not force a full emulator scope;
# >15 distinct extra flows -> full. Real throwaway repo (the exemption reads the trusted base..head git diff).
printf 'M\tintegration_test/all_tests.dart\n' >"$tmp/r603.at"
ra603="$tmp/ra603"; git init -q "$ra603"
ga603() { git -C "$ra603" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
mkdir -p "$ra603/integration_test"
printf "import 'a_flow_test.dart' as a;\nimport 'b_flow_test.dart'\n    as b;\n\nvoid main() {\n  group('a_flow', a.main);\n  group('b_flow', b.main);\n}\n" >"$ra603/integration_test/all_tests.dart"
echo r >"$ra603/README.md"
printf 'void main() {}\n' >"$ra603/integration_test/b_flow_test.dart"
ga603 add -A; ga603 commit -qm B; ba603="$(ga603 rev-parse HEAD)"
# C1: add flow c (import + registration + comment + blank), no flow file in the diff.
printf "import 'a_flow_test.dart' as a;\nimport 'b_flow_test.dart'\n    as b;\nimport 'c_flow_test.dart' as c;\n\nvoid main() {\n  group('a_flow', a.main);\n  group('b_flow', b.main);\n  // phase 1\n  group('c_flow', c.main);\n}\n" >"$ra603/integration_test/all_tests.dart"
ga603 commit -qam C1; ca603="$(ga603 rev-parse HEAD)"
# C2 (from C1): remove flow b (wrapped import + registration) AND delete its file (a removed import is exempt only then).
ga603 rm -q -f integration_test/b_flow_test.dart
printf "import 'a_flow_test.dart' as a;\nimport 'c_flow_test.dart' as c;\n\nvoid main() {\n  group('a_flow', a.main);\n  // phase 1\n  group('c_flow', c.main);\n}\n" >"$ra603/integration_test/all_tests.dart"
ga603 commit -qam C2; cb603="$(ga603 rev-parse HEAD)"
# C3 (from C2): other edit (a real statement added next to a registration).
printf "import 'a_flow_test.dart' as a;\nimport 'c_flow_test.dart' as c;\n\nvoid main() {\n  group('a_flow', a.main);\n  // phase 1\n  group('c_flow', c.main);\n  setUpAll(() {});\n}\n" >"$ra603/integration_test/all_tests.dart"
ga603 commit -qam C3; cc603="$(ga603 rev-parse HEAD)"
# C4 (from C3): sneaky registration (group on a non-flow body) + an import of a non-flow file.
printf "import 'a_flow_test.dart' as a;\nimport 'c_flow_test.dart' as c;\nimport 'package:x/x.dart' as x;\n\nvoid main() {\n  group('a_flow', a.main);\n  // phase 1\n  group('c_flow', c.main);\n  setUpAll(() {});\n}\n" >"$ra603/integration_test/all_tests.dart"
ga603 commit -qam C4; cd603="$(ga603 rev-parse HEAD)"
oa603() { # oa603 <key> <base> <head> <env...>
  local k="$1" b="$2" h="$3"; shift 3
  local out; out="$(cd "$ra603" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY PLAN_OUT_DIR="$tmp/o603" SELECTIVE_ENABLED=true \
    HOST_EXCLUDE_FILE="$tmp/excl603.txt" DEVICE_SMOKE_FILE="$tmp/smoke603.txt" LABELS= PR_BASE_REF=dev PR_HEAD_REF=feat/x \
    EVENT_NAME=pull_request BASE_SHA="$b" HEAD_SHA="$h" CI_HOST_TIER=required "$@" bash "$plan" 2>/dev/null)" || { echo PLAN-ERROR; return 0; }
  sed -n "s/^$k=//p" <<<"$out"
}
ok603 "(round 4) all_tests.dart import+registration ADD only -> narrow" "$(oa603 emu_scope "$ba603" "$ca603")" narrow
ok603 "(round 4) all_tests.dart ADD: the added import's flow joins emu_extra_flows" "$(oa603 emu_extra_flows "$ba603" "$ca603")" "c_flow_test.dart"
ok603 "(round 4) all_tests.dart import+registration REMOVE with the flow file deleted -> narrow (no error, no extra flow)" "$(oa603 emu_scope "$ca603" "$cb603")/$(oa603 emu_extra_flows "$ca603" "$cb603")" "narrow/"
# Falsifiers: same removal but the flow file stays / a commented-out import / added `//` lines naming a flow.
ga603 checkout -q "$ca603"
printf "import 'a_flow_test.dart' as a;\nimport 'c_flow_test.dart' as c;\n\nvoid main() {\n  group('a_flow', a.main);\n  // phase 1\n  group('c_flow', c.main);\n}\n" >"$ra603/integration_test/all_tests.dart"
ga603 commit -qam E1; ce1603="$(ga603 rev-parse HEAD)"
ga603 checkout -q "$ca603"
printf "import 'a_flow_test.dart' as a;\nimport 'b_flow_test.dart'\n    as b;\nimport 'c_flow_test.dart' as c;\n// import 'x_flow_test.dart' as x;\n\nvoid main() {\n  group('a_flow', a.main);\n  group('b_flow', b.main);\n  // phase 1\n  group('c_flow', c.main);\n}\n" >"$ra603/integration_test/all_tests.dart"
ga603 commit -qam E2; ce2603="$(ga603 rev-parse HEAD)"
ga603 checkout -q "$ca603"
printf "import 'a_flow_test.dart' as a;\nimport 'b_flow_test.dart'\n    as b;\nimport 'c_flow_test.dart' as c;\n\nvoid main() {\n  group('a_flow', a.main);\n  group('b_flow', b.main);\n  // phase 1\n  // group('x_flow', x.main);\n  group('c_flow', c.main);\n}\n" >"$ra603/integration_test/all_tests.dart"
ga603 commit -qam E3; ce3603="$(ga603 rev-parse HEAD)"
ga603 checkout -q "$ca603"
printf "import 'a_flow_test.dart' as a;\nimport 'b_flow_test.dart'\n    as b;\nimport 'c_flow_test.dart' as c;\n\nvoid main() {\n  group('a_flow', a.main);\n  group('b_flow', b.main);\n  // phase 2: harmless note\n  group('c_flow', c.main);\n}\n" >"$ra603/integration_test/all_tests.dart"
ga603 commit -qam E4; ce4603="$(ga603 rev-parse HEAD)"
ok603 "(round 4) removed import, flow file STILL present -> full" "$(oa603 emu_scope "$ca603" "$ce1603")" full
ok603 "(round 4) added commented-out import (// import 'x_test.dart') -> full" "$(oa603 emu_scope "$ca603" "$ce2603")" full
ok603 "(round 4) added commented-out registration (// ... x.main) -> full" "$(oa603 emu_scope "$ca603" "$ce3603")" full
ok603 "(round 4) added harmless // comment (no _test.dart / .main) -> narrow" "$(oa603 emu_scope "$ca603" "$ce4603")" narrow
ok603 "(round 4) all_tests.dart other edit (setUpAll) -> full" "$(oa603 emu_scope "$cb603" "$cc603")" full
ok603 "(round 4) all_tests.dart non-flow import -> full" "$(oa603 emu_scope "$cc603" "$cd603")" full
ok603 "(round 4) all_tests.dart edit via fixture diff (no trusted git diff) -> full" "$(oa603 emu_scope "$ba603" "$ca603" PLAN_CHANGES_FILE="$tmp/r603.at")" full
# Round 4b: a realistic flow-add PR touches all three index files (all_tests + part1 + part2) + the new flow file.
rb603="$tmp/rb603"; git init -q "$rb603"
gb603() { git -C "$rb603" -c user.email=t@t -c user.name=t -c commit.gpgsign=false "$@"; }
mkdir -p "$rb603/integration_test"
idx603() { # idx603 <file> <extra import> <extra group> <extra stmt>
  printf "import 'a_flow_test.dart' as a;\n%svoid main() {\n  group(\n    'a_flow',\n    a.main,\n  );\n%s%s}\n" "$2" "$3" "$4" >"$rb603/integration_test/$1"
}
for f in all_tests.dart all_tests_part1.dart all_tests_part2.dart; do idx603 "$f" "" "" ""; done
echo r >"$rb603/README.md"; gb603 add -A; gb603 commit -qm B; bb603="$(gb603 rev-parse HEAD)"
for f in all_tests.dart all_tests_part1.dart all_tests_part2.dart; do
  idx603 "$f" "import 'd_flow_test.dart' as d;
" "  // phase 9
  group(
    'd_flow',
    d.main,
  );
" ""
done
echo 'void main() {}' >"$rb603/integration_test/d_flow_test.dart"
gb603 add -A; gb603 commit -qm C1; cb2603="$(gb603 rev-parse HEAD)"
idx603 all_tests_part1.dart "import 'd_flow_test.dart' as d;
" "  group(
    'd_flow',
    d.main,
  );
" "  setUpAll(() {});
"
gb603 commit -qam C2; cb3603="$(gb603 rev-parse HEAD)"
ob603() { local k="$1" b="$2" h="$3"; shift 3; ra603="$rb603" oa603 "$k" "$b" "$h" "$@"; }
ok603 "(round 4b) flow-add PR touching all_tests + part1 + part2 + new flow -> narrow, flow in extra flows" "$(ob603 emu_scope "$bb603" "$cb2603")/$(ob603 emu_extra_flows "$bb603" "$cb2603")" "narrow/d_flow_test.dart"
ok603 "(round 4b) part1 non-registration edit (setUpAll) -> full" "$(ob603 emu_scope "$cb2603" "$cb3603")" full
# >15 distinct extra flows -> full (15 -> narrow).
flows603() { local i; for i in $(seq 1 "$1"); do printf 'M\tintegration_test/f%s_flow_test.dart\n' "$i"; done; }
flows603 15 >"$tmp/r603.f15"; flows603 16 >"$tmp/r603.f16"
ok603 "(round 4) 15 extra flows -> narrow" "$(ef603 PLAN_CHANGES_FILE="$tmp/r603.f15" | tr ',' '\n' | grep -c .)/$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.f15" CI_HOST_TIER=required)" 15/narrow
ok603 "(round 4) 16 extra flows -> full, no extra flows" "$(es603 "$tmp/excl603.txt" EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" PLAN_CHANGES_FILE="$tmp/r603.f16" CI_HOST_TIER=required)/$(ef603 PLAN_CHANGES_FILE="$tmp/r603.f16")" "full/"
# audit 15: the flow lists default to the BASE copy under $GITHUB_WORKSPACE/trusted/tool/ci when it exists.
mkdir -p "$tmp/ws603/trusted/tool/ci"
: >"$tmp/ws603/trusted/tool/ci/host_exclude_flows.txt"; printf 'b_flow_test.dart\n' >"$tmp/ws603/trusted/tool/ci/device_smoke_flows.txt"
ok603 "(audit 15) trusted smoke list present -> narrow without the HOST_EXCLUDE/DEVICE_SMOKE hooks" "$(o603 emu_scope GITHUB_WORKSPACE="$tmp/ws603" LABELS= PR_BASE_REF=dev PR_HEAD_REF=feat/x $pr603 CI_HOST_TIER=required)" narrow
: >"$tmp/ws603/trusted/tool/ci/device_smoke_flows.txt"
ok603 "(audit 15) trusted smoke list EMPTY wins over the PR tree copy -> full" "$(o603 emu_scope GITHUB_WORKSPACE="$tmp/ws603" LABELS= PR_BASE_REF=dev PR_HEAD_REF=feat/x $pr603 CI_HOST_TIER=required)" full
ok603 "(WP10) CI_HOST_TIER=Required -> full" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=Required)" full
ok603 "(default) CI_HOST_TIER unset, lib-only PR to dev -> narrow" "$(es603 "$tmp/excl603.txt" $pr603)" narrow
ok603 "(default) CI_HOST_TIER empty, lib-only PR to dev -> narrow" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=)" narrow
ok603 "(default) CI_HOST_TIER=shadow -> full + host_tier shadow" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=shadow)/$(o603 host_tier EVENT_NAME=pull_request CI_HOST_TIER=shadow BASE_SHA="$b603" HEAD_SHA="$c1603")" full/shadow
ok603 "(default) CI_HOST_TIER=garbage -> full (never narrow), host shadow" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=garbage)/$(o603 host_tier EVENT_NAME=pull_request CI_HOST_TIER=garbage BASE_SHA="$b603" HEAD_SHA="$c1603")" full/shadow
warn603="$(cd "$r603" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY PLAN_OUT_DIR="$tmp/o603" SELECTIVE_ENABLED=true EVENT_NAME=pull_request CI_HOST_TIER=garbage BASE_SHA="$b603" HEAD_SHA="$c1603" bash "$plan" 2>&1 >/dev/null | grep -c "^::warning::unknown CI_HOST_TIER 'garbage'" || true)"
ok603 "(default) unknown CI_HOST_TIER emits a ::warning:: naming the value" "$warn603" 1
warn603="$(cd "$r603" && env -u GITHUB_OUTPUT -u GITHUB_STEP_SUMMARY PLAN_OUT_DIR="$tmp/o603" SELECTIVE_ENABLED=true EVENT_NAME=pull_request BASE_SHA="$b603" HEAD_SHA="$c1603" bash "$plan" 2>&1 >/dev/null | grep -c "^::warning::unknown CI_HOST_TIER" || true)"
ok603 "(default) unset CI_HOST_TIER emits no warning" "$warn603" 0
ok603 "(default) CI_HOST_TIER=true -> full" "$(es603 "$tmp/excl603.txt" $pr603 CI_HOST_TIER=true)" full
ok603 "(default) CI_HOST_TIER='required ' -> full" "$(es603 "$tmp/excl603.txt" $pr603 "CI_HOST_TIER=required ")" full

# md_escape: PR-controlled text must not reach the summary raw.
out="$(env -u GITHUB_OUTPUT GITHUB_STEP_SUMMARY="$tmp/sum.md" EVENT_NAME=pull_request BASE_SHA='a`$(x)|<b>' HEAD_SHA=h PLAN_FORCE_MERGE_BASE_FAIL=1 PLAN_CHANGES_FILE="$tmp/r.txt" PLAN_OUT_DIR="$tmp/o5" bash "$plan")"
val="$(grep 'base (merge-base)' "$tmp/sum.md" | sed 's/^[^`]*`//; s/`[^`]*$//')"
if [ -n "$val" ] && [[ "$val" != *'`'* && "$val" != *'$'* && "$val" != *'<'* && "$val" != *'|'* && "$val" != *'('* ]]; then echo "  PASS  summary escapes hostile base value"; else echo "  FAIL  summary escaping ($val)"; rc=1; fi

if [ "$rc" -eq 0 ]; then echo "SELF-TEST OK: plan_sh_test.sh"; fi
exit "$rc"
