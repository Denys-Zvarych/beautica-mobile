#!/usr/bin/env bash
# Phase 632 (D2). Every pod that Apple lists as a "commonly used third-party SDK" must ship a PrivacyInfo.xcprivacy.
# Plain bash + awk/sed/find (macOS bash 3.2 and Ubuntu; no mapfile, no associative arrays).
#
# Usage: scripts/ios/check_pod_privacy_manifests.sh [--lock FILE] [--manifest-list FILE] [--sdk-list FILE] [--list-only]
#   --lock           default ios/Podfile.lock
#   --manifest-list  file with one PrivacyInfo.xcprivacy path per line; without it the list is gathered from
#                    ios/Pods, ios/.symlinks/plugins and the Flutter engine (CI, after `flutter build ios`)
#   --sdk-list       default scripts/ios/apple_privacy_sdks.txt (resolved next to this script)
#   --list-only      print the gathered/given manifest list and exit 0 (used by the CI artifact step)
# Exit: 0 pass, 1 a required pod has no manifest, 2 usage or input error. Run from beautica-mobile/.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
LOCK="ios/Podfile.lock"
MLIST=""
SDKS="$HERE/apple_privacy_sdks.txt"
LIST_ONLY=0

die() { echo "::error::check_pod_privacy_manifests: $*" >&2; exit 2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --lock) [ $# -ge 2 ] || die "--lock needs a value"; LOCK="$2"; shift 2 ;;
    --manifest-list) [ $# -ge 2 ] || die "--manifest-list needs a value"; MLIST="$2"; shift 2 ;;
    --sdk-list) [ $# -ge 2 ] || die "--sdk-list needs a value"; SDKS="$2"; shift 2 ;;
    --list-only) LIST_ONLY=1; shift ;;
    *) die "unknown argument: $1" ;;
  esac
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# --- manifest list (given or gathered) -------------------------------------------------------------
if [ -n "$MLIST" ]; then
  [ -r "$MLIST" ] || die "manifest list unreadable: $MLIST"
  tr -d '\r' < "$MLIST" | sort -u > "$TMP/paths.txt"
else
  [ -d ios/Pods ] || die "ios/Pods is missing: pod install did not run (run after flutter build ios)"
  : > "$TMP/raw.txt"
  find ios/Pods \( -path 'ios/Pods/Target Support Files' -o -path ios/Pods/Headers -o -path ios/Pods/Pods.xcodeproj \) -prune \
    -o -name PrivacyInfo.xcprivacy -print >> "$TMP/raw.txt"
  if [ -d ios/.symlinks/plugins ]; then
    find -L ios/.symlinks/plugins -name PrivacyInfo.xcprivacy -not -path '*/example/*' -not -path '*/test/*' >> "$TMP/raw.txt"
  fi
  froot=""
  if [ -r ios/Flutter/Generated.xcconfig ]; then
    froot="$(sed -n 's/^FLUTTER_ROOT=//p' ios/Flutter/Generated.xcconfig | tr -d '\r' | head -n 1)"
  fi
  if [ -n "$froot" ] && [ -d "$froot/bin/cache/artifacts/engine" ]; then
    find "$froot/bin/cache/artifacts/engine" -path '*Flutter.xcframework/*' -name PrivacyInfo.xcprivacy >> "$TMP/raw.txt"
  else
    echo "::warning::Flutter engine dir not found (FLUTTER_ROOT='$froot'); the Flutter manifest cannot be listed" >&2
  fi
  sort -u "$TMP/raw.txt" > "$TMP/paths.txt"
fi

if [ "$LIST_ONLY" -eq 1 ]; then
  cat "$TMP/paths.txt"
  exit 0
fi

# --- pods from Podfile.lock (D2-b) -----------------------------------------------------------------
[ -r "$LOCK" ] || die "lock file unreadable: $LOCK"
[ -r "$SDKS" ] || die "sdk list unreadable: $SDKS"
awk -v q="'" '
  { sub(/\r$/, "") }
  !inpods { if ($0 ~ /^PODS:[ \t]*$/) inpods = 1; next }
  /^[ \t]*$/ { exit }
  /^[^ \t]/ { exit }
  $0 ~ /^[ \t]*- / {
    match($0, /^[ \t]*/); ind = RLENGTH
    if (base == "") base = ind
    if (ind != base) next
    s = substr($0, ind + 3)
    sub("^[\"" q "]", "", s)
    sub("[ (:\"" q "].*$", "", s)
    sub(/\/.*$/, "", s)
    if (s != "") print s
  }
' "$LOCK" | sort -u > "$TMP/pods.txt"
[ -s "$TMP/pods.txt" ] || die "no pods found in the PODS section of $LOCK"

# --- attribution (D2-d): path -> pod name ------------------------------------------------------------
awk '
  NF == 0 { next }
  {
    p = "/" $0
    if (p ~ /\/example\// || p ~ /\/test\//) next
    if (index(p, "Flutter.xcframework/")) { print "Flutter"; next }
    if (match(p, /\/Pods\/[^\/]+\//)) { print substr(p, RSTART + 6, RLENGTH - 7); next }
    i = index(p, ".symlinks/plugins/")
    if (i) {
      s = substr(p, i + 18)
      if (s !~ /^[^\/]+\/(ios|darwin)\//) next
      sub(/\/.*$/, "", s); if (s != "") print s
    }
  }
' "$TMP/paths.txt" | sort -u > "$TMP/have.txt"

# --- Apple list + aliases (D2-e) ---------------------------------------------------------------------
tr -d '\r' < "$SDKS" | awk '!/^[ \t]*#/ && !/^[ \t]*$/ && !/^alias[ \t]/' > "$TMP/apple.txt"
[ -s "$TMP/apple.txt" ] || die "no Apple SDK names in $SDKS (empty or comment-only list)"
tr -d '\r' < "$SDKS" | awk '/^alias[ \t]+[^ \t]+[ \t]+/ { n = $2; $1 = ""; $2 = ""; sub(/^[ \t]+/, ""); print n "\t" $0 }' > "$TMP/alias.txt"

fail=0; required=0; notices=0; total=0
while IFS= read -r pod; do
  total=$((total + 1))
  name=""
  if grep -Fxq -- "$pod" "$TMP/apple.txt"; then
    name="$pod"
  else
    target="$(awk -F '\t' -v p="$pod" '$1 == p { print $2; exit }' "$TMP/alias.txt")"
    if [ -n "$target" ] && grep -Fxq -- "$target" "$TMP/apple.txt"; then name="$target"; fi
  fi
  if grep -Fxq -- "$pod" "$TMP/have.txt"; then
    [ -n "$name" ] && required=$((required + 1))
    continue
  fi
  if [ -n "$name" ]; then
    required=$((required + 1))
    echo "::error::$pod (Apple list name: $name) has no PrivacyInfo.xcprivacy" >&2
    fail=1
  else
    notices=$((notices + 1))
    echo "::notice::$pod has no PrivacyInfo.xcprivacy (not on Apple's list, not required)"
  fi
done < "$TMP/pods.txt"

if [ "$fail" -ne 0 ]; then
  echo "FAIL check_pod_privacy_manifests: $total pods, $required required, at least one required pod has no manifest" >&2
  exit 1
fi
echo "OK check_pod_privacy_manifests: $total pods, $required required (all with a manifest), $notices without manifest and not required"
exit 0
