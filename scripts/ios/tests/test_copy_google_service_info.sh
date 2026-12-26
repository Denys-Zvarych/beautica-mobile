#!/usr/bin/env bash
# Phase 633. Falsification harness for scripts/ios/copy_google_service_info.sh (runs on Linux).
# USAGE: ./scripts/ios/tests/test_copy_google_service_info.sh   (from anywhere)
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$HERE")/copy_google_service_info.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# Fake plist (real shape, obviously fake values).
write_plist() { # <path> <bundle id>
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>API_KEY</key>
	<string>fake-not-a-real-key</string>
	<key>BUNDLE_ID</key>
	<string>$2</string>
</dict>
</plist>
PL
}

# run_case <name> <want_rc> <pattern|-> <bundle id in plist|NONE|EMPTY|NOKEY> [flavor|UNSET] [stale]
run_case() {
  local name="$1" want="$2" pat="$3" plist_id="$4" flavor="${5:-staging}" stale="${6:-}" d out rc
  d="$TMP/$name"; mkdir -p "$d/ios" "$d/build/Runner.app"
  case "$plist_id" in
    NONE) ;;
    NOKEY) mkdir -p "$d/ios/config/$flavor"
      printf '<plist version="1.0"><dict><key>API_KEY</key><string>fake-not-a-real-key</string></dict></plist>\n' \
        > "$d/ios/config/$flavor/GoogleService-Info.plist" ;;
    EMPTY) write_plist "$d/ios/config/$flavor/GoogleService-Info.plist" "" ;;
    *) write_plist "$d/ios/config/$flavor/GoogleService-Info.plist" "$plist_id" ;;
  esac
  [ -z "$stale" ] || echo stale > "$d/build/Runner.app/GoogleService-Info.plist"
  if [ "$flavor" = UNSET ]; then
    out="$(env -u FLAVOR_NAME SRCROOT="$d/ios" BUILT_PRODUCTS_DIR="$d/build" PRODUCT_NAME=Runner \
      PRODUCT_BUNDLE_IDENTIFIER=com.beautica.app.staging bash "$SCRIPT" 2>&1)"; rc=$?
  else
    out="$(SRCROOT="$d/ios" FLAVOR_NAME="$flavor" BUILT_PRODUCTS_DIR="$d/build" PRODUCT_NAME=Runner \
      PRODUCT_BUNDLE_IDENTIFIER=com.beautica.app.staging bash "$SCRIPT" 2>&1)"; rc=$?
  fi
  if [ "$rc" -ne "$want" ]; then
    FAIL=$((FAIL + 1)); printf '  FAIL  %s - exit %d, wanted %d\n%s\n' "$name" "$rc" "$want" "$out"; return
  fi
  if [ "$pat" != "-" ] && ! grep -aqF -- "$pat" <<< "$out"; then
    FAIL=$((FAIL + 1)); printf '  FAIL  %s - output lacks %s\n%s\n' "$name" "$pat" "$out"; return
  fi
  if grep -aqF 'fake-not-a-real-key' <<< "$out"; then
    FAIL=$((FAIL + 1)); printf '  FAIL  %s - plist content leaked into output\n' "$name"; return
  fi
  case "$name" in
    missing_removes_stale) [ ! -e "$d/build/Runner.app/GoogleService-Info.plist" ] \
      || { FAIL=$((FAIL + 1)); printf '  FAIL  %s - stale plist not removed\n' "$name"; return; } ;;
    match) cmp -s "$d/ios/config/staging/GoogleService-Info.plist" "$d/build/Runner.app/GoogleService-Info.plist" \
      || { FAIL=$((FAIL + 1)); printf '  FAIL  %s - plist not copied\n' "$name"; return; } ;;
    *) [ ! -e "$d/build/Runner.app/GoogleService-Info.plist" ] \
      || { FAIL=$((FAIL + 1)); printf '  FAIL  %s - plist copied but must not be\n' "$name"; return; } ;;
  esac
  PASS=$((PASS + 1)); printf '  ok    %s\n' "$name"
}

run_case missing 0 "warning: no GoogleService-Info.plist" NONE
run_case wrong_bundle 1 "does not match PRODUCT_BUNDLE_IDENTIFIER" com.beautica.app
run_case match 0 "copied" com.beautica.app.staging
run_case missing_removes_stale 0 "warning: no GoogleService-Info.plist" NONE staging stale
run_case bad_flavor 1 "FLAVOR_NAME must be staging or prod" NONE ../evil
run_case unset_flavor 1 "FLAVOR_NAME is not set" NONE UNSET
run_case empty_bundle_id 1 "has no BUNDLE_ID" EMPTY
run_case no_bundle_id_key 1 "has no BUNDLE_ID" NOKEY

printf '%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
