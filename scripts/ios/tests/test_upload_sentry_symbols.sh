#!/usr/bin/env bash
# Phase 644. Falsification harness for scripts/ios/upload_sentry_symbols.sh (runs on Linux, no network).
# USAGE: ./scripts/ios/tests/test_upload_sentry_symbols.sh   (from anywhere)
# `dart` is stubbed via PATH; the real secrets dir is never read (BEAUTICA_SECRETS_DIR points at a temp dir).
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/_portable.sh
source "$HERE/../../_portable.sh"
SCRIPT="$(dirname "$HERE")/upload_sentry_symbols.sh"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
FAKE_TOKEN='sntrys_fake_not_a_real_token_123'
PUBSPEC_SHA_BEFORE="$(pt_sha256sum "$ROOT/pubspec.yaml" | cut -d' ' -f1)"
VERSION="$(sed -n -E 's/^version:[[:space:]]*//p' "$ROOT/pubspec.yaml" | tr -d '[:space:]')"

mkdir -p "$TMP/bin" "$TMP/dsyms/App.framework.dSYM" "$TMP/symbols" "$TMP/secrets-empty" "$TMP/secrets"
echo x > "$TMP/symbols/app.ios-arm64.symbols"
printf 'SENTRY_AUTH_TOKEN=%s\n' "$FAKE_TOKEN" > "$TMP/secrets/sentry.env"
chmod 600 "$TMP/secrets/sentry.env"
# Stub dart: records the call; STUB_RC / STUB_OUT steer the outcome.
cat > "$TMP/bin/dart" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
echo "release=$SENTRY_RELEASE dist=$SENTRY_DIST token_len=${#SENTRY_AUTH_TOKEN}" >> "$STUB_LOG"
[ -z "${STUB_OUT:-}" ] || echo "$STUB_OUT"
exit "${STUB_RC:-0}"
STUB
chmod +x "$TMP/bin/dart"

ok() { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$*"; }

# run_case <name> <want_rc> <pattern|-> <forbidden|-> <secrets dir> <token env|-> <dsym dir> <want dart call yes|no> [args...]
run_case() {
  local name="$1" want="$2" pat="$3" forbid="$4" secrets="$5" tok="$6" dsym="$7" call="$8" out rc; shift 8
  rm -f "$TMP/stub.log"
  out="$(env -u SENTRY_AUTH_TOKEN ${tok:+SENTRY_AUTH_TOKEN="$tok"} PATH="$TMP/bin:$PATH" STUB_LOG="$TMP/stub.log" \
    BEAUTICA_SECRETS_DIR="$secrets" SENTRY_DSYM_DIR="$dsym" SENTRY_DART_SYMBOLS_DIR="${SYMS:-$TMP/symbols}" \
    SENTRY_OBFUSCATION_MAP="$TMP/absent.map.json" STUB_RC="${STUB_RC:-0}" STUB_OUT="${STUB_OUT:-}" \
    bash "$SCRIPT" "$@" 2>&1)"; rc=$?
  [ "$rc" -eq "$want" ] || { bad "$name - exit $rc, wanted $want: $out"; return; }
  if [ "$pat" != "-" ] && ! grep -aqF -- "$pat" <<< "$out"; then bad "$name - output lacks '$pat': $out"; return; fi
  if [ "$forbid" != "-" ] && grep -aqF -- "$forbid" <<< "$out"; then bad "$name - output contains '$forbid'"; return; fi
  if grep -aqF -- "$FAKE_TOKEN" <<< "$out"; then bad "$name - token leaked into output"; return; fi
  if [ "$call" = yes ] && [ ! -f "$TMP/stub.log" ]; then bad "$name - dart was not invoked"; return; fi
  if [ "$call" = no ] && [ -f "$TMP/stub.log" ]; then bad "$name - dart was invoked"; return; fi
  ok
}

if bash -n "$SCRIPT"; then ok; else bad "bash -n"; fi

run_case no_token_skips 0 "skip: SENTRY_AUTH_TOKEN not set" - "$TMP/secrets-empty" "" "$TMP/dsyms" no
run_case dry_run_command 0 "dry-run: dart run sentry_dart_plugin" - "$TMP/secrets-empty" "" "$TMP/dsyms" no --dry-run
run_case dry_run_release 0 "SENTRY_RELEASE=beautica-mobile@$VERSION SENTRY_DIST=${VERSION##*+}" - "$TMP/secrets" "" "$TMP/dsyms" no --dry-run
run_case dry_run_paths 0 "symbols_path=$TMP/symbols" - "$TMP/secrets" "" "$TMP/dsyms" no --dry-run
run_case dry_run_redacts 0 "<redacted>" "$FAKE_TOKEN" "$TMP/secrets" "" "$TMP/dsyms" no --dry-run
run_case missing_dsym 1 "dSYM directory not found" - "$TMP/secrets" "" "$TMP/nope" no
run_case unknown_flag 2 "usage:" - "$TMP/secrets" "" "$TMP/dsyms" no --bogus
run_case upload_ok_env_token 0 "iOS symbols uploaded for beautica-mobile@$VERSION" - "$TMP/secrets-empty" "$FAKE_TOKEN" "$TMP/dsyms" yes
if grep -aqF "release=beautica-mobile@$VERSION dist=${VERSION##*+} token_len=${#FAKE_TOKEN}" "$TMP/stub.log"; then ok; else bad "plugin env (release/dist/token) not exported"; fi
if grep -aqF -- "--sentry-define=upload_debug_symbols=true" "$TMP/stub.log"; then ok; else bad "plugin args lack upload_debug_symbols"; fi
run_case upload_ok_secrets_file 0 "iOS symbols uploaded" - "$TMP/secrets" "" "$TMP/dsyms" yes
if grep -aqF "token_len=${#FAKE_TOKEN}" "$TMP/stub.log"; then ok; else bad "token from sentry.env not exported to plugin"; fi
STUB_OUT='Dart symbol map upload summary: attempted=1, succeeded=0, failed=1' \
  run_case plugin_failed_summary 1 "failed symbol-map uploads" - "$TMP/secrets" "" "$TMP/dsyms" yes
# Permission gate: group/world-readable sentry.env is refused (token unused); 600 works; missing/empty file skip reasons.
mkdir -p "$TMP/secrets-644" "$TMP/secrets-nolines"
printf 'SENTRY_AUTH_TOKEN=%s\n' "$FAKE_TOKEN" > "$TMP/secrets-644/sentry.env"
chmod 644 "$TMP/secrets-644/sentry.env"
chmod 600 "$TMP/secrets/sentry.env"
run_case env_file_mode_644_refused 1 "refusing" - "$TMP/secrets-644" "" "$TMP/dsyms" no
run_case env_file_mode_644_refused_dry_run 1 "refusing" - "$TMP/secrets-644" "" "$TMP/dsyms" no --dry-run
printf '# nothing here\n' > "$TMP/secrets-nolines/sentry.env"; chmod 600 "$TMP/secrets-nolines/sentry.env"
run_case skip_file_missing 0 "sentry.env not found" - "$TMP/secrets-empty" "" "$TMP/dsyms" no
run_case skip_no_token_line 0 "no SENTRY_AUTH_TOKEN line" - "$TMP/secrets-nolines" "" "$TMP/dsyms" no
# Trailing comment / whitespace stripped from the parsed value.
mkdir -p "$TMP/secrets-comment"
printf 'export SENTRY_AUTH_TOKEN="%s"   # note\r\n' "$FAKE_TOKEN" > "$TMP/secrets-comment/sentry.env"; chmod 600 "$TMP/secrets-comment/sentry.env"
run_case upload_ok_comment_stripped 0 "iOS symbols uploaded" - "$TMP/secrets-comment" "" "$TMP/dsyms" yes
if grep -aqF "token_len=${#FAKE_TOKEN}" "$TMP/stub.log"; then ok; else bad "comment/whitespace not stripped from token"; fi
if grep -aq "/hom[e]/" "$SCRIPT" "$0"; then bad "hard-coded home path present"; else ok; fi
STUB_RC=3 run_case plugin_nonzero 1 "exited 3" - "$TMP/secrets" "" "$TMP/dsyms" yes

# xtrace must never print the token (script runs under `bash -x`): dry-run + upload, token from env and from sentry.env.
xtrace_case() {
  local name="$1" tok="$2" secrets="$3" call="$4" out rc want_out; shift 4
  rm -f "$TMP/stub.log"
  out="$(env -u SENTRY_AUTH_TOKEN ${tok:+SENTRY_AUTH_TOKEN="$tok"} PATH="$TMP/bin:$PATH" STUB_LOG="$TMP/stub.log" \
    BEAUTICA_SECRETS_DIR="$secrets" SENTRY_DSYM_DIR="$TMP/dsyms" SENTRY_DART_SYMBOLS_DIR="$TMP/symbols" \
    SENTRY_OBFUSCATION_MAP="$TMP/absent.map.json" bash -x "$SCRIPT" "$@" 2>&1)"; rc=$?
  [ "$rc" -eq 0 ] || { bad "$name - exit $rc, wanted 0"; return; }
  want_out="iOS symbols uploaded"; [ "$call" = yes ] || want_out="dry-run:"
  if ! grep -aqF -- "$want_out" <<< "$out"; then bad "$name - output lacks '$want_out'"; return; fi
  if grep -aqF -- "$FAKE_TOKEN" <<< "$out"; then bad "$name - token leaked under bash -x"; return; fi
  if [ "$call" = yes ] && [ ! -f "$TMP/stub.log" ]; then bad "$name - dart was not invoked"; return; fi
  ok
}
xtrace_case xtrace_dry_run_env "$FAKE_TOKEN" "$TMP/secrets-empty" no --dry-run
xtrace_case xtrace_dry_run_file "" "$TMP/secrets" no --dry-run
xtrace_case xtrace_upload_env "$FAKE_TOKEN" "$TMP/secrets-empty" yes
xtrace_case xtrace_upload_file "" "$TMP/secrets" yes

# D1-D3 gap cases: iOS paths via --sentry-define (pubspec untouched), map-absent notice, missing Dart symbols dir.
run_case upload_map_absent_notice 0 "notice: no obfuscation map at $TMP/absent.map.json; uploading without it" - "$TMP/secrets" "" "$TMP/dsyms" yes
if grep -aqF -- "--sentry-define=symbols_path=$TMP/symbols" "$TMP/stub.log" \
  && grep -aqF -- "--sentry-define=dart_symbol_map_path=$TMP/absent.map.json" "$TMP/stub.log" \
  && grep -aqE -- "--sentry-define=build_path=/" "$TMP/stub.log"; then ok; else bad "iOS paths not passed via --sentry-define"; fi
SYMS="$TMP/no-symbols" run_case missing_dart_symbols_dir 1 "Dart symbols directory not found" - "$TMP/secrets" "" "$TMP/dsyms" no
STUB_OUT='Failed to upload symbols' run_case plugin_failed_upload_line 1 "reported a failed upload" - "$TMP/secrets" "" "$TMP/dsyms" yes
# Git-free (works after commit / shallow checkout): hash recorded at start must match after every case incl. stubbed uploads.
if [ "$(pt_sha256sum "$ROOT/pubspec.yaml" | cut -d' ' -f1)" = "$PUBSPEC_SHA_BEFORE" ]; then ok; else bad "pubspec.yaml modified (sentry block must stay untouched)"; fi

printf 'upload_sentry_symbols tests: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
