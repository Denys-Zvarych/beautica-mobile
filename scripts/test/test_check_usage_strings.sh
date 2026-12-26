#!/usr/bin/env bash
# Phase 631 QA. Falsification harness for scripts/ios/check_usage_strings.sh: the real ios/Runner passes, and each
# rule goes red on a crafted copy (temp dir; real files are never edited).
# USAGE: ./scripts/test/test_check_usage_strings.sh   (from beautica-mobile/)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$(dirname "$HERE")")"
GATE="$ROOT/scripts/ios/check_usage_strings.sh"
REAL="$ROOT/ios/Runner"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# fresh <name> -> copy of the real Runner inputs under $TMP/<name>; prints the dir
fresh() {
  mkdir -p "$TMP/$1/uk.lproj" "$TMP/$1/en.lproj"
  cp "$REAL/Info.plist" "$TMP/$1/Info.plist"
  cp "$REAL/uk.lproj/InfoPlist.strings" "$TMP/$1/uk.lproj/"
  cp "$REAL/en.lproj/InfoPlist.strings" "$TMP/$1/en.lproj/"
  printf '%s' "$TMP/$1"
}
# edit <file> <python-expression on s>; fails the harness if the mutation changed nothing
edit() {
  python3 -I - "$1" "$2" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
o = eval(sys.argv[2])
assert o != s, "mutation changed nothing"
open(sys.argv[1], "w", encoding="utf-8").write(o)
PY
}
# case_ <name> <want_rc> <pattern|-> <dir>
case_() {
  local out rc
  out="$(bash "$GATE" "$4" 2>&1)"; rc=$?
  if [ "$rc" -ne "$2" ] || { [ "$3" != "-" ] && ! grep -aqF -- "$3" <<< "$out"; }; then
    FAIL=$((FAIL + 1)); printf '  FAIL  %s - exit %d, wanted %d\n%s\n' "$1" "$rc" "$2" "$out"
  else
    PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"
  fi
}

case_ "1 real Runner passes" 0 "OK check_usage_strings" "$REAL"

d="$(fresh m2)"
edit "$d/Info.plist" '__import__("re").sub(r"(<key>ITSAppUsesNonExemptEncryption</key>\s*)<false/>","\\1<true/>",s)'
case_ "2 encryption flag true"       1 "ITSAppUsesNonExemptEncryption must be" "$d"

d="$(fresh m3)"
edit "$d/Info.plist" '__import__("re").sub(r"<key>ITSAppUsesNonExemptEncryption</key>\s*<false/>","",s)'
case_ "3 encryption flag removed"    1 "ITSAppUsesNonExemptEncryption must be" "$d"

d="$(fresh m4)"
edit "$d/Info.plist" '__import__("re").sub(r"(<key>NSCameraUsageDescription</key>\s*<string>)[^<]*","\\1  ",s)'
case_ "4 Info.plist purpose empty"   1 "NSCameraUsageDescription is empty" "$d"

d="$(fresh m5)"
edit "$d/uk.lproj/InfoPlist.strings" '__import__("re").sub(r"\"NSCameraUsageDescription\"[^\n]*\n","",s)'
case_ "5 key missing from uk"        1 "uk.lproj/InfoPlist.strings: NSCameraUsageDescription missing or empty" "$d"

d="$(fresh m6)"
edit "$d/en.lproj/InfoPlist.strings" '__import__("re").sub(r"(\"NSCalendarsUsageDescription\"\s*=\s*)\"[^\"]*\"","\\1\" \"",s)'
case_ "6 en value blank"             1 "en.lproj/InfoPlist.strings: NSCalendarsUsageDescription missing or empty" "$d"

d="$(fresh m7)"
printf '"CFBundleDisplayName" = "Beautica";\n' >> "$d/uk.lproj/InfoPlist.strings"
case_ "7 orphan key in strings"      1 "orphan key CFBundleDisplayName" "$d"

d="$(fresh m8)"; rm "$d/en.lproj/InfoPlist.strings"
case_ "8 en strings file missing"    1 "missing file" "$d"

d="$(fresh m9)"
printf '// "NSContactsUsageDescription" = "x";\n/* "NSMicrophoneUsageDescription" = "x"; */\n' >> "$d/uk.lproj/InfoPlist.strings"
case_ "9 commented-out pairs are not orphans" 0 "OK check_usage_strings" "$d"

d="$(fresh m10)"
edit "$d/Info.plist" '__import__("re").sub(r"<key>NS\w*UsageDescription</key>\s*<string>[^<]*</string>","",s)'
case_ "10 no usage keys at all"      1 "no NS*UsageDescription keys" "$d"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
