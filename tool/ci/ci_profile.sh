#!/usr/bin/env bash
# What this run owes (phase 692 D1, D2). Run by the `plan` job and recomputed by pr_gate.sh, both from
# the BASE copy. cwd = the checkout under test.
#
# env: EVENT_NAME, LABELS (comma-joined; UNSET = unreadable), PR_BASE_REF, REF_NAME,
#      BASE_SHA (first parent of the merge commit), HEAD_SHA, GITHUB_OUTPUT, GITHUB_STEP_SUMMARY.
# outputs (stdout, and GITHUB_OUTPUT when set):
#   profile pr|full          pr = pull_request with base dev and no full-ci label; anything else full
#   docs_only true|false     pr only: every changed path is docs/** or **/*.md (gates only)
#   patrol_matrix <json>     matrix.include of the patrol job; [] = no patrol
#   profile_drive true|false
#   extra_flows a,b          pr only: up to 10 changed flow files that join the emulator set
#   deferred_flows a,b       the changed flows over the limit (they run after the merge)
#   ci_files true|false      the diff touches a CI file (D13; a warning only)
# Exit 1: build/, .dart_tool/ or trusted/ in the diff, or an unreadable flow list.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
event="${EVENT_NAME:-}"
labels_ok=false; [ "${LABELS+set}" = set ] && labels_ok=true
labels=",${LABELS:-},"
has_label() { [[ "$labels" == *",$1,"* ]]; }

# A change here can only be proven on a device: it asks for the Patrol run.
is_native_path() {
  case "$1" in
    android/* | */AndroidManifest.xml | AndroidManifest.xml) return 0 ;;
    integration_test/patrol/*) return 0 ;;
    lib/routing/*) return 0 ;;
    lib/main.dart | pubspec.yaml) return 0 ;;
    .github/workflows/pr-validate.yml) return 0 ;;
  esac
  return 1
}

is_ci_file() {
  case "$1" in
    .github/* | tool/ci/* | scripts/ci/* | scripts/verify_guards.sh | dart_test.yaml | flutter_test_config.dart | */flutter_test_config.dart | test/ci/*) return 0 ;;
  esac
  return 1
}

fixed="$(for f in "$here/device_smoke_flows.txt" "$here/host_exclude_flows.txt"; do
  sed -e 's/#.*//' -e 's/[[:space:]]//g' "$f" || exit 1
done)" || { echo "ci_profile RED: cannot read the flow lists"; exit 1; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
: >"$tmp/flows"
: >"$tmp/removed"
docs_only=false native=false ci_files=false diff_ok=false

if [ "$event" = pull_request ]; then
  sha='^[0-9a-f]{40}$'
  if [[ "${BASE_SHA:-}" =~ $sha ]] && [[ "${HEAD_SHA:-}" =~ $sha ]] &&
     git -c core.quotepath=false diff -z --name-status -M "$BASE_SHA" "$HEAD_SHA" >"$tmp/diff" 2>/dev/null &&
     [ -s "$tmp/diff" ]; then
    diff_ok=true; docs_only=true
    while IFS= read -r -d '' st; do
      a="" b=""
      IFS= read -r -d '' a || { diff_ok=false; break; }
      case "$st" in R* | C*) IFS= read -r -d '' b || { diff_ok=false; break; } ;; esac
      for p in "$a" ${b:+"$b"}; do
        case "$p" in
          build | build/* | .dart_tool | .dart_tool/* | trusted | trusted/*)
            echo "::error::the diff contains build/, .dart_tool/ or trusted/ (path withheld: PR-controlled); they are never committed"
            exit 1 ;;
        esac
        case "$p" in docs/* | *.md) ;; *) docs_only=false ;; esac
        if is_native_path "$p"; then native=true; fi
        if is_ci_file "$p"; then ci_files=true; fi
        # A guard or script test that changes (a new one is free).
        case "$st:$p" in A*) ;; *:scripts/forbid_*.sh | *:scripts/test/*.sh | *:scripts/perf/tests/*.test.sh) ci_files=true ;; esac
      done
      new="${b:-$a}"
      case "$st:$a" in
        D*:test/*_test.dart | D*:integration_test/*_test.dart) echo "$a" >>"$tmp/removed" ;;
        R*:test/*_test.dart | R*:integration_test/*_test.dart)
          case "$b" in test/*_test.dart | integration_test/*_test.dart) ;; *) echo "$a" >>"$tmp/removed" ;; esac ;;
      esac
      case "$st" in
        D*) ;;
        *) if [[ "$new" =~ ^integration_test/[A-Za-z0-9_]+_test\.dart$ ]]; then
             name="${new#integration_test/}"
             grep -qxF -- "$name" <<<"$fixed" || echo "$name" >>"$tmp/flows"
           fi ;;
      esac
    done <"$tmp/diff"
  fi
fi

profile=full
if [ "$event" = pull_request ] && [ "${PR_BASE_REF:-}" = dev ] && [ "$labels_ok" = true ] &&
   [ "$diff_ok" = true ] && ! has_label full-ci; then
  profile=pr
fi
[ "$profile" = pr ] || docs_only=false

both='[{"api-level":34,"target":"default"},{"api-level":36,"target":"google_apis"}]'
api34='[{"api-level":34,"target":"default"}]'
patrol='[]'
if [ "$event" = pull_request ] && { [ "$labels_ok" = false ] || has_label run-patrol; }; then
  patrol="$both"
elif [ "$profile" = pr ]; then
  if [ "$native" = true ]; then patrol="$api34"; fi
elif ! { [ "$event" = push ] && [ "${REF_NAME:-}" = main ]; }; then
  patrol="$both"
fi

drive=false
if [ "$event" = workflow_dispatch ] ||
   { [ "$event" = push ] && [ "${REF_NAME:-}" = dev ]; } ||
   { [ "$event" = pull_request ] && { [ "$labels_ok" = false ] || has_label run-patrol; }; }; then
  drive=true
fi

extra="" deferred=""
if [ "$profile" = pr ]; then
  LC_ALL=C sort -u "$tmp/flows" >"$tmp/sorted"
  extra="$(sed -n '1,10p' "$tmp/sorted" | paste -sd, -)"
  deferred="$(sed -n '11,$p' "$tmp/sorted" | paste -sd, -)"
fi

if [ -s "$tmp/removed" ]; then
  echo "::warning::this PR removes test files: $(tr -c 'A-Za-z0-9_./\n' '?' <"$tmp/removed" | paste -sd' ' -)"
fi

emit() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf '%s=%s\n' "$1" "$2" >>"$GITHUB_OUTPUT"; fi
  printf '%s=%s\n' "$1" "$2"
}
emit profile "$profile"
emit docs_only "$docs_only"
emit patrol_matrix "$patrol"
emit profile_drive "$drive"
emit extra_flows "$extra"
emit deferred_flows "$deferred"
emit ci_files "$ci_files"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### CI profile: \`$profile\` (docs only: $docs_only, patrol: \`$patrol\`)"
    [ -z "$extra" ] || echo "Changed flows on the emulator: ${extra//,/, }"
    [ -z "$deferred" ] || echo "Changed flows that run after the merge: ${deferred//,/, }"
  } >>"$GITHUB_STEP_SUMMARY"
fi
