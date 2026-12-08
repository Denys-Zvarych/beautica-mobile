#!/usr/bin/env bash
# CI-paths guard (phase 397; extracted from the `plan` job's
# `Guard - CI machinery changes force full` step by phase 402 D14).
#
# Independent of the planner/selector (which a PR could try to subvert): plain
# shell over the merge-base diff. Any change to CI machinery or test-execution
# config forces mode=full regardless of what the planner decided. Base-owned:
# the plan step runs the trusted/ (base commit) copy, and the PR copy only while
# the base lacks this file (bootstrap, with a ::warning::). cwd = the PR checkout.
#
# Inputs (env): BASE_SHA (first parent of the PR merge commit on pull_request, phase 593; plan base on push),
#   HEAD_SHA (the checked-out commit), RUNNER_TEMP,
#   GITHUB_OUTPUT. The working directory is the PR checkout. Phase 566: also
#   runs on push, BASE_SHA = the plan's push base (an unusable one forces full).
# Outputs: `mode=full` + `run_all=true` + `selector_needed=true` (566 L7) to
#   $GITHUB_OUTPUT when forced; nothing otherwise. Exit 1 (fail closed) on a
#   forbidden path in the diff.
#
# Sourcing this file only defines is_forced / is_forbidden (table-tested by
# scripts/test/plan_sh_test.sh; parity with rules.yaml in guard_parity_test.dart)
# and pubspec_version_only (sibling pubspec_version_only.sh).
#
# Version-only exemption: a pubspec.yaml change that touches ONLY the top-level
# `version:` line (a release bump) does not force full. is_forced still lists
# pubspec.yaml (parity); main() applies the exemption. Missing helper or any git
# failure -> pubspec.yaml forces full as before (fail closed).

# shellcheck source=tool/ci/pubspec_version_only.sh
if ! . "$(dirname "${BASH_SOURCE[0]}")/pubspec_version_only.sh" 2>/dev/null ||
   ! declare -F pubspec_version_only >/dev/null; then
  pubspec_version_only() { return 1; }
fi

force() { { echo "mode=full"; echo "run_all=true"; echo "selector_needed=true"; } >> "$GITHUB_OUTPUT"; echo "::notice::mode forced to full: $1"; }

# CI machinery AND test-execution config. Keep one `<globs>) return N ;;` arm
# per line: guard_parity_test.dart parses them. Arm order matters (first match
# wins, and `*` also matches `/`). Phase 573: top-level guard allow-list data
# files (`scripts/.<name>_allow`) do not force full; `scripts/*/*` comes first
# so nested paths (scripts/.x/y_allow, scripts/ci/.y_allow) stay forced. Never
# widen this to `scripts/.*` or a `*_allow` match elsewhere.
is_forced() {
  case "$1" in
    scripts/perf/*) return 1 ;;
    scripts/*/*) return 0 ;;
    scripts/.*_allow) return 1 ;;
    .github/* | tool/ci/* | scripts/*) return 0 ;;
    trusted | trusted/*) return 0 ;;
    analysis_options.yaml | pubspec.yaml | pubspec.lock | dart_test.yaml | build.yaml) return 0 ;;
    test/flutter_test_config.dart | test_driver/*) return 0 ;;
    test/helpers/* | test/ci/* | integration_test/support/*) return 0 ;;
    android/gradle/wrapper/* | android/gradle.properties) return 0 ;;
  esac
  return 1
}

# Paths that must never appear in a PR diff: build output / tool cache
# (gitignored; a committed one is a planted file or symlink aimed at
# CI output paths) and a top-level trusted/ (the integration job checks
# the base commit out at that name; a PR-made one would shadow it). Fail the plan rather than force-full: there is no
# legitimate case, so red is the right signal. Also table-tested.
is_forbidden() {
  case "$1" in
    build/* | .dart_tool/* | trusted | trusted/*) return 0 ;;
  esac
  return 1
}

main() {
  set -euo pipefail
  # NUL-delimited + unquoted (core.quotepath=false): a non-ASCII or
  # odd path must reach is_forced verbatim, not as an octal-quoted string.
  local raw="$RUNNER_TEMP/guard-files.bin" mb f forced=0
  if ! mb="$(git merge-base "$BASE_SHA" "$HEAD_SHA")" ||
     ! git -c core.quotepath=false diff -z --no-renames --name-only "$mb" "$HEAD_SHA" >"$raw"; then
    force "diff unavailable"; exit 0
  fi
  while IFS= read -r -d '' f; do
    if is_forbidden "$f"; then
      echo "::error::PR diff contains a build artefact path (path withheld: PR-controlled); build/, .dart_tool/ and trusted/ are never committed (fail closed)"
      exit 1
    fi
    if is_forced "$f"; then
      if [ "$f" = pubspec.yaml ] && pubspec_version_only "$mb" "$HEAD_SHA"; then
        echo "::notice::pubspec.yaml: version-only change, not forcing full"
      else
        forced=1
      fi
    fi
  done <"$raw"
  if [ "$forced" -eq 1 ]; then force "CI machinery / test config changed"; fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
