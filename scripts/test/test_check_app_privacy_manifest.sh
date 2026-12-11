#!/usr/bin/env bash
# Phase 632 QA. Falsification harness for scripts/ios/check_app_privacy_manifest.py: the real files must pass,
# and each rule must go red on a crafted copy (temp dir; real files are never edited).
# USAGE: ./scripts/test/test_check_app_privacy_manifest.sh   (from beautica-mobile/)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$(dirname "$HERE")")"
GATE="$ROOT/scripts/ios/check_app_privacy_manifest.py"
PL="$ROOT/ios/Runner/PrivacyInfo.xcprivacy"
PB="$ROOT/ios/Runner.xcodeproj/project.pbxproj"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# case <name> <want_rc> <pattern|-> <plist> <pbxproj>
case_() {
  local out rc
  out="$(python3 -I "$GATE" --plist "$4" --pbxproj "$5" 2>&1)"; rc=$?
  if [ "$rc" -ne "$2" ] || { [ "$3" != "-" ] && ! grep -aqF -- "$3" <<< "$out"; }; then
    FAIL=$((FAIL + 1)); printf '  FAIL  %s - exit %d, wanted %d\n%s\n' "$1" "$rc" "$2" "$out"
  else
    PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"
  fi
}
# mut <name> <file> <python-expression on s>  -> writes $TMP/<name>, prints path (must differ from source)
mut() {
  python3 -I - "$2" "$TMP/$1" "$3" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
o = eval(sys.argv[3])
assert o != s, "mutation changed nothing"
open(sys.argv[2], "w", encoding="utf-8").write(o)
PY
  printf '%s' "$TMP/$1"
}

case_ "1 real manifest + pbxproj pass" 0 "OK check_app_privacy_manifest" "$PL" "$PB"
case_ "2 tracking true"            1 "NSPrivacyTracking must be" "$(mut p2 "$PL" 's.replace("<key>NSPrivacyTracking</key>\n\t<false/>","<key>NSPrivacyTracking</key>\n\t<true/>")')" "$PB"
case_ "3 tracking domain listed"   1 "TrackingDomains must be an empty" "$(mut p3 "$PL" 's.replace("<key>NSPrivacyTrackingDomains</key>\n\t<array/>","<key>NSPrivacyTrackingDomains</key>\n\t<array><string>x.example</string></array>")')" "$PB"
case_ "4 a type has Tracking true" 1 "Tracking must be false" "$(mut p4 "$PL" 's.replace("<key>NSPrivacyCollectedDataTypeTracking</key>\n\t\t\t<false/>","<key>NSPrivacyCollectedDataTypeTracking</key>\n\t\t\t<true/>",1)')" "$PB"
case_ "5 misnamed constant"        1 "not an Apple" "$(mut p5 "$PL" 's.replace("TypePhotosorVideos","TypePhotosOrVideos")')" "$PB"
case_ "6 empty purposes"           1 "at least one purpose" "$(mut p6 "$PL" 's.replace("<array>\n\t\t\t\t<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>\n\t\t\t</array>","<array/>",1)')" "$PB"
case_ "7 unknown purpose"          1 "unknown purpose" "$(mut p7 "$PL" 's.replace("PurposeAppFunctionality</string>","PurposeFunctionality</string>",1)')" "$PB"
case_ "8 duplicated type"          1 "duplicated type" "$(mut p8 "$PL" 's.replace("TypeEmailAddress","TypeName",1)')" "$PB"
case_ "9 malformed XML"            2 "not a readable plist" "$(mut p9 "$PL" 's.replace("</dict>\n</plist>","</plist>")')" "$PB"
case_ "10 API types key removed"   1 "AccessedAPITypes" "$(mut p10 "$PL" 's.replace("<key>NSPrivacyAccessedAPITypes</key>\n\t<array/>","")')" "$PB"
case_ "11 build file removed from Runner Resources" 1 "not in the Runner target's Resources" "$PL" "$(mut b11 "$PB" 's.replace("\t\t\t\tA632000000000000000000B1 /* PrivacyInfo.xcprivacy in Resources */,\n","")')"
case_ "12 file reference removed"  1 "no PBXFileReference" "$PL" "$(mut b12 "$PB" 's.replace("/* PrivacyInfo.xcprivacy */ = {isa = PBXFileReference;","/* Other.xcprivacy */ = {isa = PBXFileReference;")')"
case_ "13 manifest moved to the test target's phase" 1 "not in the Runner target's Resources" "$PL" "$(mut b13 "$PB" 's.replace("\t\t\t\tA632000000000000000000B1 /* PrivacyInfo.xcprivacy in Resources */,\n","").replace("files = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n\t\t97C146EC","files = (\n\t\t\t\tA632000000000000000000B1 /* PrivacyInfo.xcprivacy in Resources */,\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n\t\t97C146EC",1)')"
case_ "14 missing plist file"       2 "not a readable plist" "$TMP/none.xcprivacy" "$PB"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
