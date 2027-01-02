#!/usr/bin/env bash
# Self-test of scripts/ci/check_google_services.sh (phase 797 D2) on made-up files.
# SUBJECT (env) points at another copy of the script, for falsification.
#
# USAGE: ./scripts/test/check_google_services_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
subject="${SUBJECT:-$here/../ci/check_google_services.sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/gs_check.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
rc=0
# A marker in every made-up file: it must never reach the output.
secret='MADE-UP-SECRET-7f3a'

gs() { printf '%s' "$1" >"$tmp/gs.json"; }
env_file() { printf '%s' "$1" >"$tmp/env.json"; }
good_gs="{\"project_info\":{\"project_number\":\"111222333\"},\"k\":\"$secret\"}"
good_env="{\"GOOGLE_SERVER_CLIENT_ID\":\"111222333-abc.apps.googleusercontent.com\",\"k\":\"$secret\"}"

# check <name> <want_rc> <pattern>
check() {
  local out got
  out="$(bash "$subject" "$tmp/gs.json" "$tmp/env.json" 2>&1)"
  got=$?
  if [ "$got" -ne "$2" ]; then
    echo "  FAIL  $1 - exit $got, wanted $2"; rc=1
  elif ! grep -qF -- "$3" <<<"$out"; then
    echo "  FAIL  $1 - output lacks: $3"; rc=1
  elif grep -qE "$secret|111222333|999888777" <<<"$out"; then
    echo "  FAIL  $1 - output carries file content"; rc=1
  else
    echo "  ok    $1"
  fi
}

gs "$good_gs"; env_file "$good_env"
check "same project number" 0 "matches the project"
gs "{\"project_info\":{\"project_number\":\"999888777\"},\"k\":\"$secret\"}"
check "foreign project number" 1 "another Firebase project"
gs "{\"project_info\":{},\"k\":\"$secret\"}"
check "no project number" 1 "has no project_info.project_number"
gs "not json $secret"
check "google-services.json not JSON" 1 "cannot be read as one JSON object"
gs "$good_gs $good_gs"
check "google-services.json holds two documents" 1 "cannot be read as one JSON object"
gs ""
check "google-services.json empty" 1 "cannot be read as one JSON object"
gs "{\"project_info\":\"$secret\"}"
check "project_info is a string" 1 "cannot be read as one JSON object"
gs "{\"project_info\":{\"project_number\":\"111222333\\n\"},\"k\":\"$secret\"}"
check "project number with a trailing newline" 1 "project_number is not a number"
gs "{\"project_info\":{\"project_number\":\"111222333\\u0000\"},\"k\":\"$secret\"}"
check "project number with a NUL" 1 "project_number is not a number"
gs "$good_gs"; env_file "{\"k\":\"$secret\"}"
check "no client id" 1 "has no GOOGLE_SERVER_CLIENT_ID"
env_file "not json $secret"
check "env file not JSON" 1 "cannot be read as one JSON object"
env_file "$good_env $good_env"
check "env file holds two documents" 1 "cannot be read as one JSON object"
env_file "{\"GOOGLE_SERVER_CLIENT_ID\":\"111222333\\n-abc\"}"
check "client id number with a trailing newline" 1 "does not start with a project number"
env_file "{\"GOOGLE_SERVER_CLIENT_ID\":\"111222333\"}"
check "client id without the dash part" 1 "does not start with a project number"

[ "$rc" -eq 0 ] || exit 1
echo "SELF-TEST OK: check_google_services_test.sh"
