#!/usr/bin/env bash
# Phase 632 (D2-g). Falsification harness for scripts/ios/check_pod_privacy_manifests.sh. Uses --lock +
# --manifest-list only (no pod install). Fixtures are never edited: each case copies the ok list to a temp dir
# and deletes lines from the copy.
#
# USAGE: ./scripts/test/test_check_pod_privacy_manifests.sh   (from beautica-mobile/)
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$(dirname "$HERE")")"
GATE="$ROOT/scripts/ios/check_pod_privacy_manifests.sh"
FX="$HERE/fixtures/ios_privacy"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# run_case <name> <want_rc> <pattern|-> <gate args...>   (pattern is grep -F on stdout+stderr)
run_case() {
  local name="$1" want="$2" pat="$3" out rc
  shift 3
  out="$(cd "$ROOT" && bash "$GATE" "$@" 2>&1)"; rc=$?
  if [ "$rc" -ne "$want" ]; then
    FAIL=$((FAIL + 1)); printf '  FAIL  %s - exit %d, wanted %d\n%s\n' "$name" "$rc" "$want" "$out"; return
  fi
  if [ "$pat" != "-" ] && ! grep -aqF -- "$pat" <<< "$out"; then
    FAIL=$((FAIL + 1)); printf '  FAIL  %s - output lacks %s\n%s\n' "$name" "$pat" "$out"; return
  fi
  PASS=$((PASS + 1)); printf '  ok    %s\n' "$name"
}

# without <fixed-string> : copy of the ok list minus matching lines
without() { grep -aFv -- "$1" "$FX/manifests_ok.txt" > "$TMP/list.txt"; printf '%s' "$TMP/list.txt"; }
std=(--lock "$FX/Podfile.lock" --sdk-list "$FX/apple_sdks.txt")

run_case "1 ok list passes"                         0 "OK check_pod_privacy_manifests" "${std[@]}" --manifest-list "$FX/manifests_ok.txt"
run_case "2 FirebaseMessaging missing"              1 "FirebaseMessaging (Apple list name: FirebaseMessaging) has no PrivacyInfo.xcprivacy" "${std[@]}" --manifest-list "$(without 'Pods/FirebaseMessaging/')"
run_case "3 url_launcher_ios (symlinks) missing"    1 "url_launcher_ios" "${std[@]}" --manifest-list "$(without 'plugins/url_launcher_ios/')"
run_case "4 share_plus only example manifest"       1 "share_plus" "${std[@]}" --manifest-list "$(without 'share_plus/ios/share_plus/')"
run_case "5 PromisesObjC missing shows FBLPromises" 1 "Apple list name: FBLPromises" "${std[@]}" --manifest-list "$(without 'Pods/PromisesObjC/')"
run_case "6 engine Flutter.xcframework missing"     1 "Flutter (Apple list name: Flutter)" "${std[@]}" --manifest-list "$(without 'Flutter.xcframework/')"
run_case "7 non-listed pod without manifest"        0 "::notice::flutter_secure_storage_darwin" "${std[@]}" --manifest-list "$FX/manifests_ok.txt"
run_case "8 four GoogleUtilities lines count once"  0 "7 pods, 6 required" "${std[@]}" --manifest-list "$FX/manifests_ok.txt"
printf 'PODS:\n\nDEPENDENCIES:\n  - Flutter\n' > "$TMP/empty.lock"
run_case "9a missing lock"                          2 "lock file unreadable" --lock "$TMP/nope.lock" --sdk-list "$FX/apple_sdks.txt" --manifest-list "$FX/manifests_ok.txt"
run_case "9b empty PODS section"                    2 "no pods found" --lock "$TMP/empty.lock" --sdk-list "$FX/apple_sdks.txt" --manifest-list "$FX/manifests_ok.txt"
: > "$TMP/empty_list.txt"
out10="$(cd "$ROOT" && bash "$GATE" --lock ios/Podfile.lock --sdk-list scripts/ios/apple_privacy_sdks.txt --manifest-list "$TMP/empty_list.txt" 2>&1)"; rc10=$?
if [ "$rc10" -eq 1 ] && grep -aqF 'FirebaseMessaging (Apple list name' <<< "$out10" && grep -aqF 'url_launcher_ios (Apple list name' <<< "$out10"; then
  PASS=$((PASS + 1)); echo "  ok    10 real lock + real Apple list + empty manifests"
else
  FAIL=$((FAIL + 1)); printf '  FAIL  10 real lock - exit %d\n%s\n' "$rc10" "$out10"
fi
# Extra: CRLF + quoted entries + odd indent must parse the same pods.
sed -e 's/^  - \(GoogleUtilities\/Logger\) (8.1.0):/  - "\1 (8.1.0)":/' -e 's/$/\r/' "$FX/Podfile.lock" > "$TMP/crlf.lock"
run_case "11 CRLF + quoted lock lines (extra)"      0 "7 pods, 6 required" --lock "$TMP/crlf.lock" --sdk-list "$FX/apple_sdks.txt" --manifest-list "$FX/manifests_ok.txt"
# Extra: --list-only echoes the given list and exits 0.
run_case "12 --list-only (extra)"                   0 "Flutter.xcframework" --list-only --manifest-list "$FX/manifests_ok.txt"
# Extra: empty / comment-only Apple list fails closed.
printf '# only a comment\n\n' > "$TMP/empty_sdks.txt"
run_case "13 empty Apple SDK list fails closed"     2 "no Apple SDK names" --lock "$FX/Podfile.lock" --sdk-list "$TMP/empty_sdks.txt" --manifest-list "$FX/manifests_ok.txt"
# Extra: a plugin manifest outside /ios/ or /darwin/ (macos) does not count.
sed -e '/plugins\/share_plus\/ios\//d' "$FX/manifests_ok.txt" > "$TMP/macos_only.txt"
echo "ios/.symlinks/plugins/share_plus/macos/share_plus/Sources/share_plus/Resources/PrivacyInfo.xcprivacy" >> "$TMP/macos_only.txt"
run_case "14 share_plus macos-only manifest"        1 "share_plus" "${std[@]}" --manifest-list "$TMP/macos_only.txt"

echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
