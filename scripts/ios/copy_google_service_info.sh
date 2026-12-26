#!/usr/bin/env bash
# Phase 633 (D2/D3). Xcode Run Script body for the Runner target ("Copy GoogleService-Info.plist").
#
# Copies ios/config/<FLAVOR_NAME>/GoogleService-Info.plist into
# ${BUILT_PRODUCTS_DIR}/${PRODUCT_NAME}.app/ when it exists. Absent file => warning + exit 0 (push-less
# build, same as Android without google-services.json). BUNDLE_ID inside the plist must equal
# PRODUCT_BUNDLE_IDENTIFIER, else exit 1. The plist content is never printed.
#
# Env (set by Xcode): SRCROOT (ios/), FLAVOR_NAME (Flavor-<flavor>.xcconfig), BUILT_PRODUCTS_DIR,
# PRODUCT_NAME, PRODUCT_BUNDLE_IDENTIFIER.
set -euo pipefail

: "${SRCROOT:?SRCROOT is not set}"
: "${FLAVOR_NAME:?FLAVOR_NAME is not set}"
: "${BUILT_PRODUCTS_DIR:?BUILT_PRODUCTS_DIR is not set}"
: "${PRODUCT_NAME:?PRODUCT_NAME is not set}"
: "${PRODUCT_BUNDLE_IDENTIFIER:?PRODUCT_BUNDLE_IDENTIFIER is not set}"

case "$FLAVOR_NAME" in
  staging | prod) ;;
  *)
    echo "error: FLAVOR_NAME must be staging or prod, got '${FLAVOR_NAME}'" >&2
    exit 1
    ;;
esac

src="${SRCROOT}/config/${FLAVOR_NAME}/GoogleService-Info.plist"
dest_dir="${BUILT_PRODUCTS_DIR}/${PRODUCT_NAME}.app"

if [ ! -f "$src" ]; then
  # Drop any plist left in the bundle by an earlier incremental build, so a push-less build stays push-less.
  rm -f "${dest_dir}/GoogleService-Info.plist"
  echo "warning: no GoogleService-Info.plist at ios/config/${FLAVOR_NAME}/; building without Firebase (push-less)"
  exit 0
fi

# Reads BUNDLE_ID without echoing anything else from the plist.
read_bundle_id() {
  if [ -x /usr/libexec/PlistBuddy ]; then
    /usr/libexec/PlistBuddy -c 'Print :BUNDLE_ID' "$1" 2>/dev/null || true
  else
    # Portable fallback (XML plist): value of the <string> following <key>BUNDLE_ID</key>.
    awk '
      found && /<string>/ { s = $0; sub(/.*<string>/, "", s); sub(/<\/string>.*/, "", s); print s; exit }
      /<key>BUNDLE_ID<\/key>/ { found = 1 }
    ' "$1"
  fi
}

actual="$(read_bundle_id "$src")"
if [ -z "$actual" ]; then
  echo "error: GoogleService-Info.plist has no BUNDLE_ID (flavor ${FLAVOR_NAME})" >&2
  exit 1
fi
if [ "$actual" != "$PRODUCT_BUNDLE_IDENTIFIER" ]; then
  echo "error: GoogleService-Info.plist BUNDLE_ID '${actual}' does not match PRODUCT_BUNDLE_IDENTIFIER '${PRODUCT_BUNDLE_IDENTIFIER}' (flavor ${FLAVOR_NAME})" >&2
  exit 1
fi

mkdir -p "$dest_dir"
cp "$src" "${dest_dir}/GoogleService-Info.plist"
echo "Firebase: GoogleService-Info.plist copied (${FLAVOR_NAME})"
