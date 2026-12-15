#!/usr/bin/env bash
# Contract test for .github/workflows/scripts-macos.yml (phase 659 R36, R38, R39, R41(a), R50): literal macOS runner, fork-PR
# gate, no push trigger, every input of a test the job runs is in pull_request.paths, and the job's loop globs cover every
# tracked shell test and guard. Static text checks only (no YAML parser: PyYAML is not guaranteed on a dev machine).
# MACOS_WORKFLOW overrides the subject, RETRY_WORKFLOW the R58 retry listener (used to falsify). Run from anywhere.
#
# USAGE: ./scripts/test/scripts_macos_workflow_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$(dirname "$HERE")")"
WF="${MACOS_WORKFLOW:-$ROOT/.github/workflows/scripts-macos.yml}"
RWF="${RETRY_WORKFLOW:-$ROOT/.github/workflows/scripts-macos-retry.yml}"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $1"; }
has() { grep -Fqx -- "$1" "$WF"; }   # whole-line match
[ -f "$WF" ] || { echo "FAIL: $WF missing"; exit 1; }

# Non-comment lines only, so a commented-out contract line cannot satisfy a check.
CODE="$(grep -Ev '^[[:space:]]*#' "$WF")"
code_has() { printf '%s\n' "$CODE" | grep -Fqx -- "$1"; }

# R36: literal runner and the fork gate.
code_has '    runs-on: macos-15' && ok "runs-on is the literal macos-15" || bad "runs-on: macos-15 literal missing"
code_has "    if: github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository" \
  && ok "fork-PR if: gate present on the job" || bad "fork-PR if: gate missing or altered"
printf '%s\n' "$CODE" | grep -Eq '^[[:space:]]*(push|pull_request_target):' && bad "push / pull_request_target trigger present (never allowed)" || ok "no push / pull_request_target trigger"
code_has '  workflow_dispatch:' && ok "workflow_dispatch present" || bad "workflow_dispatch missing"

# paths: block of the pull_request trigger.
PATHS="$(printf '%s\n' "$CODE" | sed -n '/^  pull_request:/,/^permissions:/p' | sed -n "s/^[[:space:]]*- '\(.*\)'[[:space:]]*$/\1/p")"
in_paths() { printf '%s\n' "$PATHS" | grep -Fqx -- "$1"; }

# R38/R39/R51: filter entries that cover inputs of tests the job runs.
for p in '.shellcheckrc' '.github/workflows/scripts-macos.yml' '.github/workflows/promotion-source.yml' 'scripts/**' 'tool/ci/**' \
         '.github/workflows/pr-validate.yml' 'ios/**' 'pubspec.yaml' 'release-notes/whatsnew-uk'; do
  in_paths "$p" && ok "paths has $p" || bad "pull_request.paths is missing $p (R38/R39)"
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
  [ "$covered" = 1 ] && ok "manifest entry $e is covered by paths" || bad "manifest entry $e is not covered by pull_request.paths"
done < "$MAN"
grep -Fqx 'scripts/ios/upload_sentry_symbols.sh' "$MAN" && ok "upload_sentry_symbols.sh is in the 3.2-safe manifest" || bad "upload_sentry_symbols.sh left the 3.2-safe manifest"

# The job's steps: the syntax step must read the manifest; the guard step must run the guard under /bin/bash.
code_has '          /bin/bash scripts/forbid_gnu_only.sh --self-test' && code_has '          /bin/bash scripts/forbid_gnu_only.sh' \
  && ok "guard + self-test run under /bin/bash" || bad "forbid_gnu_only.sh no longer runs under /bin/bash 3.2"
printf '%s\n' "$CODE" | grep -Fq 'done < scripts/.bash32_manifest' && ok "bash -n loop reads scripts/.bash32_manifest" || bad "bash -n loop no longer reads the manifest"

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
  if [ -z "$g" ] || ! printf '%s\n' "$LOOP" | grep -Fq -- "$g"; then bad "shell test $t is not reached by the job's loop globs"; missing=1; fi
done < <(cd "$ROOT" && git ls-files -co --exclude-standard -- 'scripts/test/*.sh' 'scripts/tests/*' 'scripts/ios/tests/*' 'scripts/perf/tests/*' | grep '\.sh$')
[ "$missing" = 0 ] && ok "every tracked shell test is reached by a loop glob"
printf '%s\n' "$CODE" | grep -Fq 'for g in scripts/forbid_*.sh; do' && ok "guard loop globs scripts/forbid_*.sh" || bad "guard self-test loop no longer globs scripts/forbid_*.sh"

# Every skip in the job is a named file that still exists (a stale skip hides a test).
for s in $(printf '%s\n' "$CODE" | sed -n 's/^[[:space:]]*\(scripts\/[A-Za-z0-9_./-]*\.sh\)) .*skip.*/\1/p'); do
  [ -f "$ROOT/$s" ] && ok "skip target $s exists" || bad "skip target $s does not exist (stale skip)"
done
[ -f "$ROOT/.github/workflows/promotion-source.yml" ] && ok "promotion-source.yml exists" || bad "promotion-source.yml missing"

# R58: the runner-starvation retry listener (scripts-macos-retry.yml). Same non-comment-line discipline as above.
if [ ! -f "$RWF" ]; then bad "retry listener $RWF missing"; else
  RCODE="$(grep -Ev '^[[:space:]]*#' "$RWF")"
  rcode_has() { printf '%s\n' "$RCODE" | grep -Fqx -- "$1"; }
  NAME="$(sed -n 's/^name:[[:space:]]*//p' "$WF" | head -n 1)"
  rcode_has "    workflows: [$NAME]" && [ -n "$NAME" ] && ok "listener workflows: equals the scripts-macos.yml name ($NAME)" || bad "listener workflows: does not equal name: of scripts-macos.yml"
  rcode_has '    types: [completed]' && ok "listener types: [completed]" || bad "listener types: [completed] missing"
  rcode_has 'permissions: {}' && ok "listener top-level permissions: {}" || bad "listener top-level permissions: {} missing"
  [ "$(printf '%s\n' "$RCODE" | grep -c 'actions: write')" = 1 ] && printf '%s\n' "$RCODE" | sed -n '/^jobs:/,$p' | grep -Fq 'actions: write' \
    && ok "actions: write appears once, in the job" || bad "actions: write is not confined to the listener job"
  printf '%s\n' "$CODE" | grep -Eq '^[[:space:]]*actions:' && bad "scripts-macos.yml has an actions: permission" || ok "scripts-macos.yml has no actions: line"
  printf '%s\n' "$RCODE" | grep -Eq '^[[:space:]]*ref:' && bad "listener checkout sets ref:" || ok "listener checkout has no ref:"
  printf '%s\n' "$RCODE" | grep -Fq 'head_sha' && bad "listener uses head_sha" || ok "listener never uses head_sha"
  printf '%s\n' "$RCODE" | grep -Fq 'pull_request_target' && bad "listener uses pull_request_target" || ok "listener never uses pull_request_target"
  printf '%s\n' "$RCODE" | grep -F 'if: ' | grep -Fq "conclusion == 'cancelled'" && printf '%s\n' "$RCODE" | grep -F 'if: ' | grep -Fq 'run_attempt < 3' \
    && ok "job if: gates on cancelled and run_attempt < 3" || bad "job if: lacks conclusion == 'cancelled' or run_attempt < 3"
  printf '%s\n' "$RCODE" | grep -F 'if: ' | grep -Fq 'github.event.workflow_run.head_repository.full_name == github.repository' \
    && ok "job if: guards on head_repository == this repo (no fork re-runs)" || bad "job if: lacks the head_repository fork guard"
  printf '%s\n' "$RCODE" | grep -F 'runs-on: ' | grep -Fq 'github.event.workflow_run.head_repository.full_name == github.repository) && vars.CI_RUNNER_LINUX' \
    && ok "runs-on carries the fork guard (never self-hosted for a fork run)" || bad "runs-on lacks the head_repository fork guard"
  printf '%s\n' "$RCODE" | grep -F 'group: ' | grep -Fq 'workflow_run.head_repository.full_name' \
    && ok "concurrency group includes head_repository.full_name" || bad "concurrency group lacks head_repository.full_name"
  printf '%s\n' "$RCODE" | sed -n '/uses: actions\/checkout/,/^$/p' | grep -Fq 'persist-credentials: false' \
    && ok "checkout has persist-credentials: false" || bad "checkout lacks persist-credentials: false"
  [ "$(printf '%s\n' "$RCODE" | grep -c 'GH_TOKEN:')" = 1 ] && printf '%s\n' "$RCODE" | grep -B3 'GH_TOKEN:' | grep -Fq 'env:' \
    && ok "GH_TOKEN is set once, in a step env:" || bad "GH_TOKEN is not confined to a single step env:"
  printf '%s\n' "$RCODE" | awk 'function ind(l){match(l,/^ */);return RLENGTH} /^[[:space:]]*(- )?run:/{r=1;ri=ind($0)} r&&NR>0{ if ($0 ~ /^[[:space:]]*(- )?run:/ || ind($0)>ri) { if ($0 ~ /\$\{\{ *github\.event\.workflow_run\./) bad=1 } else r=0 } END{exit bad}' \
    && ok "no workflow_run expression inside any run: block" || bad "a run: block interpolates github.event.workflow_run (injection risk)"
  printf '%s\n' "$RCODE" | grep -Fq 'sleep 600' && ok "listener sleeps 600 s" || bad "sleep 600 missing"
  printf '%s\n' "$RCODE" | grep -Fq 'scripts/ci/retry_starved_macos.sh' && ok "listener calls scripts/ci/retry_starved_macos.sh" || bad "listener does not call retry_starved_macos.sh"
fi

echo "scripts_macos_workflow_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
