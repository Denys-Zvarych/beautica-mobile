#!/usr/bin/env bash
# Phase 680 D2: scripts/fetch_openapi_jar.sh verifies the JAR on every run. `curl` is stubbed (writes a
# fixture to the -o path, logs the call); the pinned SHA256 is replaced by the fixture's via the test-only env var.
#
# USAGE: ./scripts/test/fetch_openapi_jar_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS="$(dirname "$HERE")"
# shellcheck source=scripts/_portable.sh
source "$SCRIPTS/_portable.sh"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $1"; }

TMP="$(mktemp -d "${TMPDIR:-/tmp}/fetch_jar_test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
cat > "$TMP/bin/curl" <<'STUB'
#!/usr/bin/env bash
out=""
while [ "$#" -gt 0 ]; do
  [ "$1" = "-o" ] && { out="$2"; shift; }
  shift
done
echo call >> "$STUB_LOG"
printf '%s' "$STUB_BODY" > "$out"
STUB
chmod +x "$TMP/bin/curl"

printf '%s' good-jar > "$TMP/good"
GOOD_SHA="$(pt_sha256sum "$TMP/good")"; GOOD_SHA="${GOOD_SHA%% *}"
NAME='openapi-generator-cli-7.9.0.jar'

# run <case dir> <body the stub serves>; sets RC, OUT, CALLS.
run() {
  : > "$TMP/$1.log"
  OUT="$(PATH="$TMP/bin:$PATH" STUB_LOG="$TMP/$1.log" STUB_BODY="$2" FETCH_OPENAPI_JAR_TEST_SHA256="$GOOD_SHA" \
    bash "$SCRIPTS/fetch_openapi_jar.sh" "$TMP/$1" 2>&1)"
  RC=$?
  CALLS="$(grep -c call "$TMP/$1.log")"
}
is_good() { cmp -s "$TMP/good" "$TMP/$1/$NAME"; }

run fresh good-jar
[ "$RC" = 0 ] && [ "$CALLS" = 1 ] && is_good fresh && ok "good download: exit 0" || bad "good download (rc=$RC calls=$CALLS) $OUT"

run fresh good-jar
[ "$RC" = 0 ] && [ "$CALLS" = 0 ] && ok "present good file: no download" || bad "present good file (rc=$RC calls=$CALLS) $OUT"

mkdir -p "$TMP/corrupt"; printf '%s' tampered > "$TMP/corrupt/$NAME"
run corrupt good-jar
[ "$RC" = 0 ] && [ "$CALLS" = 1 ] && is_good corrupt && grep -q '::warning::' <<< "$OUT" \
  && ok "present corrupt file: warning, re-fetch, exit 0" || bad "present corrupt file (rc=$RC calls=$CALLS) $OUT"

run mismatch tampered
[ "$RC" = 1 ] && [ ! -e "$TMP/mismatch/$NAME" ] && [ ! -e "$TMP/mismatch/$NAME.part" ] \
  && ok "fresh download mismatch: exit 1, no JAR left" || bad "fresh mismatch (rc=$RC) $OUT"

echo "fetch_openapi_jar_test: $PASS ok, $FAIL failed"
[ "$FAIL" = 0 ] || exit 1
echo "SELF-TEST OK: fetch_openapi_jar_test.sh"
