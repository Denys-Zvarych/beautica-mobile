#!/usr/bin/env bash
# CI plan (phase 397): decides the run MODE and the native-surface flag, and owns
# the one diff every later job consumes.
#
# Inputs (env):
#   EVENT_NAME   github.event_name (push | pull_request | workflow_dispatch | ...)
#   LABELS       comma-joined PR label names (pull_request only)
#   BASE_SHA     first parent of the PR merge commit (pull_request; phase 593); the plan base (push)
#   HEAD_SHA     the checked-out commit (pull_request and push)
#   EVENT_BEFORE github.event.before (push only; phase 566 L1 push diff base)
#   PR_DRAFT     github.event.pull_request.draft (phase 566 L3 it_fanout)
#   PR_BASE_REF / PR_HEAD_REF  pull_request base.ref / head.ref (566 L11:
#                main <- dev = promotion PR, always full)
#   PR_HEAD_REPO / REPO  pull_request head.repo.full_name / github.repository:
#                a promotion PR also needs head repo == this repo (577); a fork's
#                `dev`, or either value empty, is an ordinary PR.
#   REF_NAME     github.ref_name (push only is read): a push to `dev` is always FULL +
#                native (phase 603 WP4 / 598). Push to `main` and every other ref: unchanged.
#   CI_HOST_TIER  repo variable `vars.CI_HOST_TIER` (603 WP4; default flipped 2026-12-05): unset /
#                empty / `required` = host_tier=required (ON by default). The ONE emergency
#                opt-out is the exact value `shadow` (host non-blocking, emulator full). Any other
#                value is unknown: shadow behaviour (host non-blocking, emu_scope FULL, never narrow)
#                plus a `::warning::` naming the bad value.
#   SELECTIVE_ENABLED  'true' once phase 400 wires selection; until then a
#                selective PR still runs EVERYTHING (run_all=true). Default false.
#   PLAN_CHANGES_FILE  test hook: use this name-status list instead of git.
#   PLAN_FORCE_MERGE_BASE_FAIL=1  test hook: simulate a failed merge-base.
#   PLAN_OUT_DIR  REQUIRED. Where changes.txt is written. Must be OUTSIDE the
#                checked-out PR tree (the workflow passes $RUNNER_TEMP/ci): a PR
#                controls everything under its tree, incl. symlinks. Refused (exit 1)
#                if unset, a symlink, not owned by the runner user, or inside $PWD.
#   GITHUB_OUTPUT / GITHUB_STEP_SUMMARY  used when set, else stdout.
#
# Outputs: mode (full|selective), native (true|false), run_all (true|false),
#          base, head, changed_count, changes_dir, it_fanout, selector_needed,
#          device (true|false; 598: native, OR a changed lib/** file mentions
#          Platform.is / MethodChannel / EventChannel, OR the diff is unknown / not computed),
#          host_tier (required|shadow; from CI_HOST_TIER, default required).
#          patrol_matrix (JSON include list for the patrol job; 603 WP9).
#          emu_scope (full|narrow; 603 WP10): which flows the 8-shard emulator run executes.
#                narrow = ONLY tool/ci/device_smoke_flows.txt + host_exclude_flows.txt. `skip` is
#                never emitted any more (audit 14; the yaml / gate.sh still tolerate it). Only a
#                pull_request to `dev` (not a promotion) with host_tier=required, readable labels, a
#                computed diff and no .github/** / tool/ci/** / integration_test/support/** /
#                test/helpers/** / scripts/forbid_direct_it_binding.sh change, no path the trusted ci_paths_guard `is_forced` lists (audit 16), and no native / device change is ever narrow; EVERYTHING else is full (shadow,
#                promotion, push, dispatch/nightly, other bases, unreadable/unknown input).
#          emu_extra_flows: comma-joined basenames of the PR's added / changed integration_test/*_test.dart
#                (narrow only; empty otherwise) that join the narrow emulator run (audit 16).
#          Changed list: $PLAN_OUT_DIR/changes.txt
#          ("STATUS<TAB>path[<TAB>newpath]", `git diff -z --name-status -M`, unquoted).
#
# Mode: full for workflow_dispatch (manual + nightly), PRs labelled `full-ci`,
# anything unrecognised, or a failed merge-base. Otherwise selective: a PR on
# its merge-base diff, a push (phase 566 L1) on EVENT_BEFORE..HEAD_SHA; an
# empty / all-zero / unreachable `before` is the same fail-safe full.
# native mirrors the retired dorny/paths-filter `changes` job globs exactly,
# except that a promotion PR is always native (phase 577); it is only meaningful
# for PRs (other events never gate patrol on a diff).
# it_fanout (L3): false on push and on a draft PR without `full-ci`; never
# changes mode. selector_needed (L7): gates ONLY the single e2e selector-test leg
# (the fast leg always runs); false ONLY on a selective PR whose diff touches no
# e2e-leg input (is_e2e_leg_input: .github/** + tool/ci/**, pinned by TC-9 in
# workflow_wiring_566_test.dart); true otherwise (full, push, dispatch, fail-safe).
# Promotion PR (L11): mode=full, it_fanout=true, selector_needed=true, native=true, always.

set -euo pipefail

EVENT_NAME="${EVENT_NAME:-}"
# 603 WP9: an UNSET LABELS (unreadable label input) is not an empty label list.
labels_readable="false"; if [ "${LABELS+set}" = set ]; then labels_readable="true"; fi
LABELS="${LABELS:-}"
BASE_SHA="${BASE_SHA:-}"
HEAD_SHA="${HEAD_SHA:-}"
EVENT_BEFORE="${EVENT_BEFORE:-}"
PR_DRAFT="${PR_DRAFT:-false}"
PR_BASE_REF="${PR_BASE_REF:-}"
PR_HEAD_REF="${PR_HEAD_REF:-}"
PR_HEAD_REPO="${PR_HEAD_REPO:-}"
REPO="${REPO:-}"
REF_NAME="${REF_NAME:-}"
CI_HOST_TIER="${CI_HOST_TIER:-}"
# 603 WP10 test hooks: the two flow lists. Default = the BASE-commit copy under
# $GITHUB_WORKSPACE/trusted/tool/ci when it exists (a PR must not edit the list that
# narrows its own run); else the repo-relative PR tree copy.
trusted_flow() { # <file name> -> path
  if [ -n "${GITHUB_WORKSPACE:-}" ] && [ -f "$GITHUB_WORKSPACE/trusted/tool/ci/$1" ]; then
    printf '%s' "$GITHUB_WORKSPACE/trusted/tool/ci/$1"
  else
    printf '%s' "tool/ci/$1"
  fi
}
HOST_EXCLUDE_FILE="${HOST_EXCLUDE_FILE:-$(trusted_flow host_exclude_flows.txt)}"
DEVICE_SMOKE_FILE="${DEVICE_SMOKE_FILE:-$(trusted_flow device_smoke_flows.txt)}"
SELECTIVE_ENABLED="${SELECTIVE_ENABLED:-false}"
OUT_DIR="${PLAN_OUT_DIR:-}"

die() { echo "plan.sh: $*" >&2; exit 1; }

# Output location hardening (fail closed -> plan job red -> ci-gate red).
[ -n "$OUT_DIR" ] || die "PLAN_OUT_DIR is required (must be outside the PR tree)"
[ ! -L "$OUT_DIR" ] || die "PLAN_OUT_DIR is a symlink: $OUT_DIR"
mkdir -p "$OUT_DIR"
[ -d "$OUT_DIR" ] && [ ! -L "$OUT_DIR" ] || die "PLAN_OUT_DIR is not a plain directory: $OUT_DIR"
[ -O "$OUT_DIR" ] || die "PLAN_OUT_DIR is not owned by the current user: $OUT_DIR"
out_real="$(cd -P "$OUT_DIR" && pwd -P)"
cwd_real="$(pwd -P)"
case "$out_real/" in
  "$cwd_real"/*) die "PLAN_OUT_DIR resolves inside the working tree: $out_real" ;;
esac
OUT_DIR="$out_real"
changes_file="$OUT_DIR/changes.txt"
# rm -f on a symlink removes the link, never its target; noclobber (O_EXCL)
# then refuses to follow anything planted between the rm and the create.
rm -f "$changes_file"
( set -o noclobber; : >"$changes_file" ) || die "cannot create $changes_file exclusively"
[ -f "$changes_file" ] && [ ! -L "$changes_file" ] && [ -O "$changes_file" ] || die "unsafe changes file: $changes_file"

mode="full"
reason=""
fail_safe=0
promotion=0
e2e_input=0
emu_input=0
native="false"
changed_count="n/a"
base="$BASE_SHA"
head="$HEAD_SHA"

# diff_to_file <mb> <head> <out>: NUL-delimited, unquoted-path `git diff
# --name-status -M`, rewritten to "STATUS<TAB>path[<TAB>newpath]" lines. Non-ASCII
# paths survive verbatim (no octal quoting). A path containing TAB or newline
# cannot be represented in that format -> return 1 (caller fails safe to full).
diff_to_file() {
  local raw st a b
  raw="$(mktemp)"
  git -c core.quotepath=false diff -z --name-status -M "$1" "$2" >"$raw" 2>/dev/null || { rm -f "$raw"; return 1; }
  : >"$3"
  while IFS= read -r -d '' st; do
    IFS= read -r -d '' a || { rm -f "$raw"; return 1; }
    b=""
    case "$st" in R* | C*) IFS= read -r -d '' b || { rm -f "$raw"; return 1; } ;; esac
    case "$a$b" in *$'\t'* | *$'\n'*) rm -f "$raw"; return 1 ;; esac
    if [ -n "$b" ]; then printf '%s\t%s\t%s\n' "$st" "$a" "$b" >>"$3"; else printf '%s\t%s\n' "$st" "$a" >>"$3"; fi
  done <"$raw"
  rm -f "$raw"
}

# pubspec_version_only <base> <head> (sibling script): a pubspec.yaml change that
# touches ONLY the top-level `version:` line (release bump) is not native. Missing
# helper or any git failure -> pubspec.yaml stays native (fail closed).
# shellcheck source=tool/ci/pubspec_version_only.sh
if ! . "$(dirname "${BASH_SOURCE[0]}")/pubspec_version_only.sh" 2>/dev/null ||
   ! declare -F pubspec_version_only >/dev/null; then
  pubspec_version_only() { return 1; }
fi

# Audit 16: the trusted (base-owned, sibling) guard's is_forced is the ONE list of paths that force
# mode=full. The emulator scope must never narrow on any of them (pubspec.lock, dart_test.yaml,
# build.yaml, analysis_options.yaml, test/ci/*, top-level scripts/*, ...). Sourcing only defines
# functions (main is gated). Missing / broken guard -> everything counts as forced (fail closed).
# shellcheck source=tool/ci/ci_paths_guard.sh
if ! . "$(dirname "${BASH_SOURCE[0]}")/ci_paths_guard.sh" 2>/dev/null ||
   ! declare -F is_forced >/dev/null; then
  is_forced() { return 0; }
fi

# is_e2e_leg_input <path> (566 L7/Q2): every repo path the single e2e
# selector-test leg (`e2e`: tags e2e-a then e2e-b) reads or imports: CI
# machinery only (its Dart deps are pinned by
# tool/ci/affected_tests/pubspec.lock, the SDK by .github). TC-9 parses this list
# and fails if an e2e-leg read appears outside it.
is_e2e_leg_input() {
  case "$1" in
    .github/* | tool/ci/*) return 0 ;;
  esac
  return 1
}

# is_emu_input <path> (audit 8): the emulator/host test harness. A PR that edits it must
# not narrow its own emulator run (it could neuter the flows the smoke list keeps).
is_emu_input() {
  case "$1" in
    integration_test/support/* | test/helpers/* | scripts/forbid_direct_it_binding.sh) return 0 ;;
    # Audit 17: any non-`_test.dart` Dart file under test/** or integration_test/** is a helper a
    # flow may import (fakes, support): editing one can no-op a flow without touching the flow file.
    test/*_test.dart | integration_test/*_test.dart) return 1 ;;
    test/*.dart | integration_test/*.dart) return 0 ;;
  esac
  return 1
}

# all_tests_registration_only <merge-base> <head> <path>: 0 only when the trusted base..head diff of the
# flow index file <path> (integration_test/all_tests.dart, all_tests_part1.dart, all_tests_part2.dart) consists solely of added / removed blank lines, `//` comment lines,
# flow `import '<name>_test.dart' as <id>;` lines (incl. the wrapped `import '..'` + `as <id>;` form) and
# `group('<name>', <id>.main);` registration lines (incl. the dart-format wrapped `group(` / `'<name>',` / `<id>.main,` / `);` form). Anything else, an empty diff, a `\ No newline` marker
# or any git failure -> 1 (the file then stays a harness input = forced full). On success the flow names of
# ADDED import lines are appended to emu_extra. A REMOVED flow import is exempt only when that flow file is
# deleted (status D in $changes_file) in the same PR; otherwise 1 (forced full: dropping an import of a still-present
# flow silently removes it from every CI tier, the shards are cut from the `^import` lines). An ADDED `//` line that
# mentions `_test.dart` or `.main` (a commented-out import / group) is rejected too (-> 1).
all_tests_registration_only() {
  local out line body hunk=0 changed=0 names=() removed=() n
  local re_cmtflow='_test\.dart|\.main' re_blank='^[[:space:]]*$' re_cmt='^[[:space:]]*//'
  local re_imp="^import '([A-Za-z0-9_]+_test\\.dart)' as [A-Za-z0-9_]+;\$"
  local re_open="^import '([A-Za-z0-9_]+_test\\.dart)'\$"
  local re_cont='^[[:space:]]+as [A-Za-z0-9_]+;$'
  local re_wgrp='^[[:space:]]*(group\($|'"'"'[A-Za-z0-9_]+'"'"',$|[A-Za-z0-9_]+\.main,$|\);$)'
  local re_grp="^[[:space:]]*group\\('[A-Za-z0-9_]+', [A-Za-z0-9_]+\\.main\\);\$"
  out="$(git diff -U0 --no-color --no-ext-diff "$1" "$2" -- "$3" 2>/dev/null)" || return 1
  while IFS= read -r line; do
    if [ "$hunk" -eq 0 ]; then
      case "$line" in
        "diff --git "* | "index "* | "--- "* | "+++ "*) ;;
        "@@ "*) hunk=1 ;;
        *) return 1 ;;
      esac
      continue
    fi
    case "$line" in
      "@@ "*) continue ;;
      +* | -*) ;;
      *) return 1 ;;
    esac
    body="${line:1}"; changed=1
    # Added comment that hides a flow import / registration: fail closed.
    if [ "${line:0:1}" = "+" ] && [[ "$body" =~ $re_cmt ]] && [[ "$body" =~ $re_cmtflow ]]; then return 1; fi
    if [[ "$body" =~ $re_blank ]] || [[ "$body" =~ $re_cmt ]] || [[ "$body" =~ $re_cont ]] || [[ "$body" =~ $re_grp ]] || [[ "$body" =~ $re_wgrp ]]; then
      :
    elif [[ "$body" =~ $re_imp ]] || [[ "$body" =~ $re_open ]]; then
      if [ "${line:0:1}" = "+" ]; then names+=("${BASH_REMATCH[1]}"); else removed+=("${BASH_REMATCH[1]}"); fi
    else
      return 1
    fi
  done <<<"$out"
  [ "$hunk" -eq 1 ] && [ "$changed" -eq 1 ] || return 1
  # Every removed flow import must belong to a flow file deleted in this PR.
  for n in ${removed[@]+"${removed[@]}"}; do
    grep -qxF "$(printf 'D\tintegration_test/%s' "$n")" "$changes_file" 2>/dev/null || return 1
  done
  if [ "${#names[@]}" -gt 0 ]; then emu_extra+=("${names[@]}"); fi
  return 0
}

# is_native_path <path>: identical globs to the retired `changes` job.
is_native_path() {
  case "$1" in
    android/* | */AndroidManifest.xml | AndroidManifest.xml) return 0 ;;
    integration_test/patrol/*) return 0 ;;
    # Deliberately kept broad (user decision 2026-12-05): every lib/routing/** change is native (safer).
    lib/routing/*) return 0 ;;
    lib/main.dart | pubspec.yaml) return 0 ;;
    .github/workflows/pr-validate.yml) return 0 ;;
  esac
  return 1
}

# 598 device flag helpers. platform_touch <path> <merge-base>: a lib/** file that
# mentions a platform API in the checked-out tree OR at the diff base (so removing
# a call still counts). Unreadable content is simply "no hit"; unknown diffs are
# handled by device_unknown (fail closed).
device_unknown=0
device_hit=0
emu_extra=()
platform_touch() {
  case "$1" in lib/*) ;; *) return 1 ;; esac
  local re='Platform\.(is|environment)|MethodChannel|EventChannel|fromEnvironment|hasEnvironment|E2E_BINDING'
  if [ -f "$1" ] && grep -qE "$re" -- "$1" 2>/dev/null; then return 0; fi
  if [ -n "${2:-}" ] && [ "$2" != fixture ] &&
     git show "$2:$1" 2>/dev/null | grep -qE "$re"; then return 0; fi
  return 1
}

case "$EVENT_NAME" in
  push)
    mode="selective"
    reason="push (selective on the push diff)"
    base="$EVENT_BEFORE"
    # 603 WP4 / 598: push to dev is always FULL + native (Patrol both APIs).
    if [ "$REF_NAME" = dev ]; then
      mode="full"; native="true"
      reason="push to dev (603 WP4: always full)"
    fi
    ;;
  workflow_dispatch) reason="workflow_dispatch (manual or nightly)" ;;
  pull_request)
    if [ "$PR_BASE_REF" = main ] && [ "$PR_HEAD_REF" = dev ] \
      && [ -n "$REPO" ] && [ "$PR_HEAD_REPO" = "$REPO" ]; then
      promotion=1
      reason="promotion PR dev->main (566 L11: always full)"
    elif [[ ",$LABELS," == *",full-ci,"* ]]; then
      reason="PR labelled full-ci"
    else
      mode="selective"
      reason="pull request"
    fi
    ;;
  *) reason="unrecognised event '$EVENT_NAME' (fail-safe)" ;;
esac

# The push diff base must be a real commit id: empty or all-zero (new branch,
# force-push) => no diff => fail-safe full below.
push_before_ok() { [[ "$EVENT_BEFORE" =~ ^[0-9a-f]{7,64}$ ]] && [[ ! "$EVENT_BEFORE" =~ ^0+$ ]]; }

if [ "$EVENT_NAME" = "pull_request" ] || [ "$EVENT_NAME" = "push" ]; then
  mb=""
  if [ "$EVENT_NAME" = "push" ]; then BASE_SHA="$EVENT_BEFORE"; fi
  if [ "$EVENT_NAME" = "push" ] && ! push_before_ok; then
    :
  elif [ -n "${PLAN_CHANGES_FILE:-}" ]; then
    if [ "${PLAN_FORCE_MERGE_BASE_FAIL:-0}" != "1" ]; then
      cp "$PLAN_CHANGES_FILE" "$changes_file"
      mb="fixture"
    fi
  elif [ -n "$BASE_SHA" ] && [ -n "$HEAD_SHA" ] && [ "${PLAN_FORCE_MERGE_BASE_FAIL:-0}" != "1" ]; then
    if mb="$(git merge-base "$BASE_SHA" "$HEAD_SHA" 2>/dev/null)" &&
       diff_to_file "$mb" "$HEAD_SHA" "$changes_file"; then
      :
    else
      mb=""
    fi
  fi

  if [ -z "$mb" ]; then
    device_unknown=1
    mode="full"
    # unknown PR diff -> do not risk skipping the native tier (push: as before)
    if [ "$EVENT_NAME" = "pull_request" ]; then native="true"; fi
    reason="merge-base/diff failed (fail-safe full)"
    fail_safe=1
    : >"$changes_file"
  else
    changed_count="$(grep -c . "$changes_file" || true)"
    while IFS=$'\t' read -r _status p1 p2; do
      # Audit 16 (4a): the flow files this PR added / changed (the NEW path of a rename; never a deletion)
      # must still run on the emulator under a narrow scope. Strict name check: the value reaches a job output.
      case "$_status" in
        D*) ;;
        R* | C*) if [[ "${p2:-}" =~ ^integration_test/([A-Za-z0-9_]+_test\.dart)$ ]]; then emu_extra+=("${BASH_REMATCH[1]}"); fi ;;
        *) if [[ "$p1" =~ ^integration_test/([A-Za-z0-9_]+_test\.dart)$ ]]; then emu_extra+=("${BASH_REMATCH[1]}"); fi ;;
      esac
      for p in "$p1" "${p2:-}"; do
        [ -n "$p" ] || continue
        if is_e2e_leg_input "$p"; then e2e_input=1; fi
        if is_emu_input "$p"; then
          # Flow add / remove only edits import + registration lines of the three flow index files: not a harness change.
          # Fail closed: status M, real trusted diff, every changed line import/registration/comment/blank.
          if { [ "$p" = integration_test/all_tests.dart ] || [ "$p" = integration_test/all_tests_part1.dart ] ||
               [ "$p" = integration_test/all_tests_part2.dart ]; } && [ "$_status" = M ] && [ -z "${p2:-}" ] &&
             all_tests_registration_only "$mb" "$HEAD_SHA" "$p"; then
            :
          else
            emu_input=1
          fi
        fi
        # Audit 16: any guard-forced path (mode=full material) also forbids a narrow emulator scope;
        # a version-only pubspec bump is the guard's own exemption.
        if is_forced "$p" && ! { [ "$p" = pubspec.yaml ] && pubspec_version_only "$mb" "$HEAD_SHA"; }; then emu_input=1; fi
        if [ "$device_hit" -eq 0 ] && platform_touch "$p" "$mb"; then device_hit=1; fi
        if is_native_path "$p"; then
          # Version-only bump of pubspec.yaml (real merge-base diff) is not native.
          if [ "$p" = pubspec.yaml ] && pubspec_version_only "$mb" "$HEAD_SHA"; then
            :
          else
            native="true"
          fi
        fi
      done
    done <"$changes_file"
  fi
  [ -n "$mb" ] && base="$mb"
fi

# L3 / L7: computed once mode is final; neither ever changes mode.
it_fanout="true"
case "$EVENT_NAME" in
  push) it_fanout="false" ;;
  pull_request)
    if [ "$PR_DRAFT" = "true" ] && [[ ",$LABELS," != *",full-ci,"* ]]; then it_fanout="false"; fi ;;
esac
selector_needed="true"
if [ "$EVENT_NAME" = "pull_request" ] && [ "$mode" = selective ] && [ "$fail_safe" -eq 0 ] &&
   [ "$e2e_input" -eq 0 ]; then
  selector_needed="false"
fi
# L11 last word: nothing above may defer or skip work on a promotion PR; it also forces native (phase 577: one patrol run per release).
if [ "$promotion" -eq 1 ]; then mode="full"; it_fanout="true"; selector_needed="true"; native="true"; fi

# 598: device flag. Events with no computed diff (dispatch, unrecognised) fail closed.
device="false"
if [ "$native" = "true" ] || [ "$device_unknown" -eq 1 ] || [ "$device_hit" -eq 1 ] ||
   { [ "$EVENT_NAME" != pull_request ] && [ "$EVENT_NAME" != push ]; }; then
  device="true"
fi
# 603 WP4 (default flipped 2026-12-05): required unless the exact value `shadow` opts out.
# An unknown value behaves as shadow (host non-blocking, emulator FULL) and warns.
host_tier="required"
case "$CI_HOST_TIER" in
  "" | required) ;;
  shadow) host_tier="shadow" ;;
  *)
    host_tier="shadow"
    echo "::warning::unknown CI_HOST_TIER '$(printf '%s' "$CI_HOST_TIER" | tr -c 'A-Za-z0-9_.-' '?' | cut -c1-20)': treated as shadow (host tier non-blocking, emulator FULL); valid values: unset, required, shadow" >&2 ;;
esac

# 603 WP10 / 598 stage B: the emulator scope. Fail closed: `full` unless EVERY narrowing
# condition holds. why: docs/ci/README.md#emulator-scope
flow_count() { # <file>: entries (comments / blanks stripped); unreadable -> non-zero exit
  [ -f "$1" ] && [ -r "$1" ] || return 1
  sed -e 's/#.*//; s/[[:space:]]//g' -- "$1" | grep -c . || true
}
emu_scope="full"
if [ "$EVENT_NAME" = pull_request ] && [ "$promotion" -eq 0 ] && [ "$PR_BASE_REF" = dev ] &&
   [ "$host_tier" = required ] && [ "$labels_readable" = true ] && [ "$fail_safe" -eq 0 ] &&
   [ "$device" = false ] && [ "$native" = false ] &&
   [ "$device_unknown" -eq 0 ] && [ "$e2e_input" -eq 0 ] && [ "$emu_input" -eq 0 ]; then
  if excl_n="$(flow_count "$HOST_EXCLUDE_FILE")" && smoke_n="$(flow_count "$DEVICE_SMOKE_FILE")" &&
     [ "$smoke_n" -gt 0 ]; then
    # Audit 14: never `skip`. The smoke list always runs (a PR cannot prove "no emulator flow is
    # owed"); the yaml / gate.sh `skip` handling stays as dead-but-safe code.
    emu_scope="narrow"
  fi
fi

# Audit 16 (4a): in a narrow scope, the PR's own added / changed flow files join the emulator run (a flow
# edited to no-op under the fake binding must still meet the real one). Comma-joined basenames, validated above.
emu_extra_flows=""
if [ "$emu_scope" = narrow ] && [ "${#emu_extra[@]}" -gt 0 ]; then
  emu_extra_flows="$(printf '%s\n' "${emu_extra[@]}" | sort -u | paste -sd, -)"
  # More than 15 distinct extra flows: a narrow run no longer saves anything -> full (docs/ci/README.md#emulator-scope).
  if [ "$(printf '%s\n' "${emu_extra[@]}" | sort -u | grep -c .)" -gt 15 ]; then
    emu_scope="full"; emu_extra_flows=""
  fi
fi

# 603 WP9 / 599 Patrol tiering: API 34 on PRs, 34 + 36 on promotion / run-patrol /
# push to dev / dispatch; `[]` = no patrol leg. Unreadable label input or an
# unrecognised event fails closed to both. why: docs/ci/README.md#patrol-tiering
patrol_both='[{"api-level":34,"target":"default"},{"api-level":36,"target":"google_apis"}]'
patrol_34='[{"api-level":34,"target":"default"}]'
case "$EVENT_NAME" in
  workflow_dispatch) patrol_matrix="$patrol_both" ;;
  push) if [ "$REF_NAME" = dev ]; then patrol_matrix="$patrol_both"; else patrol_matrix="[]"; fi ;;
  pull_request)
    if [ "$promotion" -eq 1 ] || [ "$labels_readable" != "true" ] || [[ ",$LABELS," == *",run-patrol,"* ]]; then
      patrol_matrix="$patrol_both"
    elif [ "$native" = "true" ]; then patrol_matrix="$patrol_34"
    else patrol_matrix="[]"; fi ;;
  *) patrol_matrix="$patrol_both" ;;
esac

run_all="true"
if [ "$mode" = "selective" ] && [ "$SELECTIVE_ENABLED" = "true" ]; then
  run_all="false"
fi

# md_escape: values written to the step summary may derive from PR-controlled
# strings (SHAs from the event today; file names / selector reasons in phase
# 400). Strip anything that is not plainly safe, never trust the input.
md_escape() { printf '%s' "$1" | tr -c 'A-Za-z0-9._/:@ +,=-' '?' | cut -c1-200; }

emit() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf '%s=%s\n' "$1" "$2" >>"$GITHUB_OUTPUT"; fi
  printf '%s=%s\n' "$1" "$2"
}
emit mode "$mode"
emit native "$native"
emit run_all "$run_all"
emit base "$base"
emit head "$head"
emit changed_count "$changed_count"
emit changes_dir "$OUT_DIR"
# Phase 400 sets the real selection size; "unknown" can never satisfy the
# ci-gate rule that mode=none needs an empty selection.
emit selection_count "${SELECTION_COUNT:-unknown}"
emit it_fanout "$it_fanout"
emit selector_needed "$selector_needed"
emit device "$device"
emit host_tier "$host_tier"
emit emu_scope "$emu_scope"
emit emu_extra_flows "$emu_extra_flows"
emit patrol_matrix "$patrol_matrix"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### CI plan"
    echo
    echo "| Field | Value |"
    echo "|---|---|"
    echo "| mode | \`$(md_escape "$mode")\` |"
    echo "| run_all | \`$(md_escape "$run_all")\` |"
    echo "| native | \`$(md_escape "$native")\` |"
    echo "| it_fanout | \`$(md_escape "$it_fanout")\` |"
    echo "| device | \`$(md_escape "$device")\` |"
    echo "| host_tier | \`$(md_escape "$host_tier")\` |"
    echo "| emu_scope | \`$(md_escape "$emu_scope")\` |"
    echo "| patrol_matrix | \`$(md_escape "$patrol_matrix")\` |"
    echo "| selector_needed | \`$(md_escape "$selector_needed")\` |"
    echo "| reason | $(md_escape "$reason") |"
    echo "| base (merge-base) | \`$(md_escape "${base:-n/a}")\` |"
    echo "| head | \`$(md_escape "${head:-n/a}")\` |"
    echo "| changed files | $(md_escape "$changed_count") |"
  } >>"$GITHUB_STEP_SUMMARY"
fi
