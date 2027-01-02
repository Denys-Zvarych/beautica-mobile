#!/usr/bin/env bash
# Phase 797 D2: google-services.json must belong to the Firebase project whose
# number starts GOOGLE_SERVER_CLIENT_ID in the env file. Another project with the
# same package name would build fine and stop SMS codes and push.
#
# USAGE: check_google_services.sh <google-services.json> <env.json>
# Exit 0 = same project, 1 = not (or unreadable), 2 = usage.
# Never prints a value from either file.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: check_google_services.sh <google-services.json> <env.json>" >&2
  exit 2
fi

fail() { printf '::error::%s\n' "$1"; exit 1; }

# Both programs slurp (-s) and demand exactly ONE document; the digit test runs
# inside jq, on the raw string (\A..\z): a trailing newline or \u0000 fails it.
# Output: "" = field absent, "bad" = field present but not a project number.
project="$(jq -rs 'if length != 1 then error("documents") else .[0].project_info.project_number end
  | if . == null then "" elif type == "string" and test("\\A[0-9]+\\z") then . else "bad" end' \
  "$1" 2>/dev/null)" ||
  fail "google-services.json cannot be read as one JSON object"
number="$(jq -rs 'if length != 1 then error("documents") else .[0].GOOGLE_SERVER_CLIENT_ID end
  | if . == null or . == "" then "" elif type != "string" then "bad"
    else split("-") | if length > 1 and (.[0] | test("\\A[0-9]+\\z")) then .[0] else "bad" end end' \
  "$2" 2>/dev/null)" ||
  fail "the env file cannot be read as one JSON object"

[ -n "$project" ] || fail "google-services.json has no project_info.project_number"
[ "$project" != "bad" ] || fail "google-services.json project_number is not a number"
[ -n "$number" ] || fail "the env file has no GOOGLE_SERVER_CLIENT_ID"
[ "$number" != "bad" ] || fail "GOOGLE_SERVER_CLIENT_ID does not start with a project number"
[ "$project" = "$number" ] ||
  fail "google-services.json belongs to another Firebase project than GOOGLE_SERVER_CLIENT_ID"

echo "google-services.json matches the project of GOOGLE_SERVER_CLIENT_ID"
