#!/usr/bin/env bash
# Contract test for .github/workflows/scripts-macos.yml (phase 659 R36, R38, R39, R41(a), R50): literal macOS runner, fork-PR
# gate, no PR trigger, every input of a test the job runs is in push.paths, and the job's loop globs cover every
# tracked shell test and guard. Static text checks only (no YAML parser: PyYAML is not guaranteed on a dev machine).
# MACOS_WORKFLOW overrides the subject (used to falsify). Run from anywhere.
#
# USAGE: ./scripts/test/scripts_macos_workflow_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$(dirname "$HERE")")"
WF="${MACOS_WORKFLOW:-$ROOT/.github/workflows/scripts-macos.yml}"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $1"; }
has() { grep -Fqx -- "$1" "$WF"; }   # whole-line match
[ -f "$WF" ] || { echo "FAIL: $WF missing"; exit 1; }

# Non-comment lines only, so a commented-out contract line cannot satisfy a check.
CODE="$(grep -Ev '^[[:space:]]*#' "$WF")"
code_has() { grep -Fqx -- "$1" <<< "$CODE"; }

# R36: literal runner and the fork gate.
code_has '    runs-on: macos-15' && ok "runs-on is the literal macos-15" || bad "runs-on: macos-15 literal missing"
code_has "    if: github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository" \
  && ok "fork-PR if: gate present on the job" || bad "fork-PR if: gate missing or altered"
grep -Eq '^[[:space:]]*(pull_request|pull_request_target):' <<< "$CODE" && bad "pull_request / pull_request_target trigger present (never allowed)" || ok "no pull_request / pull_request_target trigger"
code_has '  workflow_dispatch:' && ok "workflow_dispatch present" || bad "workflow_dispatch missing"

# paths: block of the push trigger.
PUSH="$(printf '%s\n' "$CODE" | sed -n '/^  push:/,/^permissions:/p')"
grep -Fqx -- '    branches: [dev]' <<< "$PUSH" && ok "push is limited to branches: [dev]" || bad "push.branches: [dev] missing"
PATHS="$(printf '%s\n' "$PUSH" | sed -n "s/^[[:space:]]*- '\(.*\)'[[:space:]]*$/\1/p")"
in_paths() { grep -Fqx -- "$1" <<< "$PATHS"; }

# R38/R39/R51: filter entries that cover inputs of tests the job runs.
for p in '.shellcheckrc' '.github/workflows/scripts-macos.yml' '.github/workflows/promotion-source.yml' 'scripts/**' 'tool/ci/**' \
         '.github/workflows/pr-validate.yml' 'ios/**' 'pubspec.yaml' 'release-notes/whatsnew-uk' 'assets/certs/**'; do
  in_paths "$p" && ok "paths has $p" || bad "push.paths is missing $p (R38/R39)"
done

# R39: every .bash32_manifest entry is under a paths entry (scripts/** covers scripts/*).
MAN="$ROOT/scripts/.bash32_manifest"
while IFS= read -r e; do
  case "$e" in ''|'#'*) continue ;; esac
  [ -f "$ROOT/$e" ] || { bad "manifest entry $e does not exist"; continue; }
  covered=0
  while IFS= read -r p; do
    case "$p" in *'**') case "$e" in "${p%\*\*}"*) covered=1 ;; esac ;; "$e") covered=1 ;; esac
  done <<< "$PATHS"
  [ "$covered" = 1 ] && ok "manifest entry $e is covered by paths" || bad "manifest entry $e is not covered by push.paths"
done < "$MAN"
grep -Fqx 'scripts/ios/upload_sentry_symbols.sh' "$MAN" && ok "upload_sentry_symbols.sh is in the 3.2-safe manifest" || bad "upload_sentry_symbols.sh left the 3.2-safe manifest"

# The job's steps: the syntax step must read the manifest; the guard step must run the guard under /bin/bash.
code_has '          /bin/bash scripts/forbid_gnu_only.sh --self-test' && code_has '          /bin/bash scripts/forbid_gnu_only.sh' \
  && ok "guard + self-test run under /bin/bash" || bad "forbid_gnu_only.sh no longer runs under /bin/bash 3.2"
grep -Fq 'done < scripts/.bash32_manifest' <<< "$CODE" && ok "bash -n loop reads scripts/.bash32_manifest" || bad "bash -n loop no longer reads the manifest"

# R50/R41(a): every tracked shell test is reached by a loop glob (or is a named, reasoned skip) and every guard by forbid_*.sh.
LOOP="$(printf '%s\n' "$CODE" | grep -F 'for t in ' | head -n 1)"
missing=0
while IFS= read -r t; do
  case "$t" in scripts/test/fixtures/*) continue ;; esac
  d="$(dirname "$t")"; b="$(basename "$t")"
  case "$d" in
    scripts/test) g='scripts/test/*.sh' ;;
    scripts/tests) case "$b" in *.test.sh) g='scripts/tests/*.test.sh' ;; *) g='' ;; esac ;;
    scripts/ios/tests) g='scripts/ios/tests/*.sh' ;;
    scripts/perf/tests) g='scripts/perf/tests/*.test.sh'; case "$b" in *.test.sh) ;; *) g='' ;; esac ;;
    *) continue ;;
  esac
  if [ -z "$g" ] || ! grep -Fq -- "$g" <<< "$LOOP"; then bad "shell test $t is not reached by the job's loop globs"; missing=1; fi
done < <(cd "$ROOT" && git ls-files -co --exclude-standard -- 'scripts/test/*.sh' 'scripts/tests/*' 'scripts/ios/tests/*' 'scripts/perf/tests/*' | grep '\.sh$')
[ "$missing" = 0 ] && ok "every tracked shell test is reached by a loop glob"
grep -Fq 'for g in scripts/forbid_*.sh; do' <<< "$CODE" && ok "guard loop globs scripts/forbid_*.sh" || bad "guard self-test loop no longer globs scripts/forbid_*.sh"

# Every skip in the job is a named file that still exists (a stale skip hides a test).
for s in $(printf '%s\n' "$CODE" | sed -n 's/^[[:space:]]*\(scripts\/[A-Za-z0-9_./-]*\.sh\)) .*skip.*/\1/p'); do
  [ -f "$ROOT/$s" ] && ok "skip target $s exists" || bad "skip target $s does not exist (stale skip)"
done
# 692: the four proof scripts have a macOS run (their tests are never skipped).
for t in ci_profile ci_shards prove_tests_ran pr_gate; do
  f="scripts/test/${t}_test.sh"
  if [ -f "$ROOT/$f" ] && ! grep -Fq -- "$f)" <<< "$CODE"; then ok "$f runs on macOS"; else bad "$f is missing or skipped on macOS"; fi
done
[ -f "$ROOT/.github/workflows/promotion-source.yml" ] && ok "promotion-source.yml exists" || bad "promotion-source.yml missing"

echo "scripts_macos_workflow_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
echo "SELF-TEST OK: scripts_macos_workflow_test.sh"
