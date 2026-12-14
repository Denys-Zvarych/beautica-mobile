#!/usr/bin/env bash
# Phase 066 gate — no Firebase client config may be tracked by git.
#
# google-services.json (Android) and GoogleService-Info.plist (iOS) are
# injected at build time by the repo-root deploy scripts from
# ${BEAUTICA_SECRETS_DIR:-<repo-root>/../SecretsBeautica}. The repo is public:
# nothing Firebase-specific may be committed. `.gitignore` already covers the
# names, but `git add -f` bypasses it — this gate checks the index itself, by
# name (incl. renamed copies such as "google-services (1).json") and by content
# (a tracked file holding both "project_info" and an api key field, or a plist
# holding both <key>GOOGLE_APP_ID</key> and <key>API_KEY</key>). Exactly two kinds
# of tracked file may spell those keys (phase 633 M1): the two named fixture
# scripts under scripts/ios/tests/ (by full path), and .github/workflows/ios-build.yml
# provided EVERY API_KEY value in it is the known dummy literal. Everything else,
# including any other file in scripts/ios/tests/ and any other line of
# ios-build.yml, stays scanned.
#
# Usage:
#   ./scripts/forbid_google_services_json.sh              check tracked files
#   ./scripts/forbid_google_services_json.sh --self-test  prove it fails on
#                                                         staged dummy files

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"

ci_workflow='.github/workflows/ios-build.yml'
ci_dummy_api_key='A-fake-ci-dummy-key-not-real-0000000000'
allowed_fixtures='scripts/ios/tests/test_copy_google_service_info.sh
scripts/ios/tests/test_upload_sentry_symbols.sh'

# True when every <key>API_KEY</key> in the indexed copy of $1 is followed by the
# dummy literal (same line or the next <string> line).
only_dummy_api_keys() {
  git -C "$repo" show ":$1" 2>/dev/null | awk -v d="<string>$ci_dummy_api_key</string>" '
    want && index($0, "<string>") { if (index($0, d) == 0) bad = 1; want = 0 }
    index($0, "<key>API_KEY</key>") {
      rest = substr($0, index($0, "<key>API_KEY</key>") + 18)
      if (index(rest, "<string>")) { if (index(rest, d) == 0) bad = 1 } else want = 1
    }
    END { exit (bad || want) ? 1 : 0 }'
}

# Prints offending tracked paths for the index selected by GIT_INDEX_FILE.
scan() {
  git -C "$repo" ls-files -- '*google-services*.json' '*GoogleService-Info*.plist'
  # Content tell-tale: files containing "project_info" AND an api key field.
  local with_info
  with_info="$(git -C "$repo" grep -l --cached -e '"project_info"' -- \
    ':!scripts/forbid_google_services_json.sh' ':!test/ci' 2>/dev/null || true)"
  if [ -n "$with_info" ]; then
    local f
    while IFS= read -r f; do
      if git -C "$repo" grep -q --cached -e '"api_key"' -e '"current_key"' -- "$f" 2>/dev/null; then
        printf '%s\n' "$f"
      fi
    done <<<"$with_info"
  fi
  # Content tell-tale (iOS): a plist-shaped file with GOOGLE_APP_ID AND API_KEY.
  local with_app_id
  with_app_id="$(git -C "$repo" grep -l --cached -e '<key>GOOGLE_APP_ID</key>' -- \
    ':!scripts/forbid_google_services_json.sh' ':!test/ci' 2>/dev/null || true)"
  if [ -n "$with_app_id" ]; then
    local g
    while IFS= read -r g; do
      if printf '%s\n' "$allowed_fixtures" | grep -qxF -e "$g"; then
        continue
      fi
      if [ "$g" = "$ci_workflow" ] && only_dummy_api_keys "$g"; then
        continue
      fi
      if git -C "$repo" grep -q --cached -e '<key>API_KEY</key>' -- "$g" 2>/dev/null; then
        printf '%s\n' "$g"
      fi
    done <<<"$with_app_id"
  fi
}

if [ "${1:-}" = "--self-test" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  real_index="$(git -C "$repo" rev-parse --git-path index)"
  case "$real_index" in /*) ;; *) real_index="$repo/$real_index" ;; esac
  stage_and_expect_fail() {
    local path="$1" body="$2" blob
    cp "$real_index" "$tmp/index"
    blob="$(printf '%s' "$body" | git -C "$repo" hash-object -w --stdin)"
    GIT_INDEX_FILE="$tmp/index" git -C "$repo" update-index --add \
      --cacheinfo "100644,$blob,$path"
    if [ -z "$(GIT_INDEX_FILE="$tmp/index" scan)" ]; then
      echo "SELF-TEST FAIL: staged dummy '$path' not detected" >&2
      exit 1
    fi
  }
  stage_and_expect_clean() {
    local path="$1" body="$2" blob
    cp "$real_index" "$tmp/index"
    blob="$(printf '%s' "$body" | git -C "$repo" hash-object -w --stdin)"
    GIT_INDEX_FILE="$tmp/index" git -C "$repo" update-index --add \
      --cacheinfo "100644,$blob,$path"
    if [ -n "$(GIT_INDEX_FILE="$tmp/index" scan)" ]; then
      echo "SELF-TEST FAIL: allow-listed '$path' wrongly flagged" >&2
      exit 1
    fi
  }
  stage_and_expect_fail 'android/app/google-services.json' '{}'
  stage_and_expect_fail 'ios/Runner/GoogleService-Info.plist' '<plist/>'
  stage_and_expect_fail 'android/app/google-services (1).json' '{}'
  stage_and_expect_fail 'docs/innocent.txt' '{"project_info":{},"api_key":[{"current_key":"x"}]}'
  stage_and_expect_fail 'docs/innocent2.txt' '<dict><key>API_KEY</key><string>x</string><key>GOOGLE_APP_ID</key><string>y</string></dict>'
  # M1 (phase 633): the allow-list is exact, not a directory / file exclusion.
  plist_real='<dict><key>GOOGLE_APP_ID</key><string>1:1:ios:a</string>
<key>API_KEY</key>
<string>AIzaSyReal0000000000000000000000000000</string></dict>'
  plist_dummy="<dict><key>GOOGLE_APP_ID</key><string>1:1:ios:a</string>
<key>API_KEY</key>
<string>$ci_dummy_api_key</string></dict>"
  stage_and_expect_fail 'scripts/ios/tests/other.plist' "$plist_real"
  stage_and_expect_fail "$ci_workflow" "$plist_dummy
$plist_real"
  stage_and_expect_fail "$ci_workflow" "$plist_dummy
<key>API_KEY</key><string>AIzaSyReal0000000000000000000000000000</string>"
  stage_and_expect_clean "$ci_workflow" "$plist_dummy"
  stage_and_expect_clean 'scripts/ios/tests/test_copy_google_service_info.sh' "$plist_real"
  echo "SELF-TEST OK: $(basename "$0")"
  exit 0
fi

hits="$(scan | sort -u)"
if [ -n "$hits" ]; then
  echo "FORBIDDEN: Firebase client config is tracked by git:" >&2
  printf '  %s\n' "$hits" >&2
  echo "Remove with: git rm --cached <path>. Config is injected at build time (phase 066)." >&2
  exit 1
fi
echo "forbid_google_services_json: OK"
