#!/usr/bin/env bash
# Phase 644 (D1-D3). Upload iOS symbols (dSYMs + Dart split-debug-info + obfuscation map) to Sentry.
#
# D1  The iOS release build used --obfuscate --split-debug-info=build/ios/symbols and
#     --extra-gen-snapshot-options=--save-obfuscation-map=build/ios/obfuscation.map.json (phase 647 passes both).
# D2  Runs `dart run sentry_dart_plugin` (release = `scripts/check_release_version.sh sentry-release`, the same
#     beautica-mobile@<X.Y.Z+B> / dist <B> string Android uses). SENTRY_AUTH_TOKEN comes from the environment, else from
#     $BEAUTICA_SECRETS_DIR/sentry.env (default <repo-root>/../SecretsBeautica; refused unless owned by you and
#     not group/world accessible, i.e. chmod 600). No token => skip message, exit 0.
# D3  No Xcode build-phase upload; phase 647 build_ipa.sh calls this after a successful archive.
#
# USAGE: scripts/ios/upload_sentry_symbols.sh [--dry-run]
#
# Env overrides: SENTRY_DSYM_DIR (default build/ios/archive/Runner.xcarchive/dSYMs), SENTRY_DART_SYMBOLS_DIR
# (default build/ios/symbols), SENTRY_OBFUSCATION_MAP (default build/ios/obfuscation.map.json; absent => uploaded
# without it, with a notice), BEAUTICA_SECRETS_DIR, BEAUTICA_MOBILE_DIR (project root, default = this repo).
#
# How the dSYMs reach Sentry: the plugin only scans build/ios/archive for dSYMs, so they are copied to
# <tmp>/ios/archive/dSYMs and the plugin gets build_path=<tmp>; the pubspec `sentry:` block (Android paths) is untouched
# and iOS paths are passed as --sentry-define overrides.
#
# --dry-run: prints the resolved release/dist/paths and the plugin command (token never printed), uploads nothing,
# stages nothing, exits 0 even without a token or inputs (exception: a refused, bad-permission sentry.env exits 1
# even in dry-run).
# Exit: 0 uploaded/skipped/dry-run, 1 failure (missing inputs with a token, plugin error), 2 usage.
set -euo pipefail
# shellcheck source=scripts/_portable.sh
source "$(dirname "${BASH_SOURCE[0]}")/../_portable.sh"

dry_run=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=1 ;;
    *)
      echo "usage: $0 [--dry-run]" >&2
      exit 2
      ;;
  esac
done

root="${BEAUTICA_MOBILE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
cd "$root"

dsym_dir="${SENTRY_DSYM_DIR:-build/ios/archive/Runner.xcarchive/dSYMs}"
symbols_dir="${SENTRY_DART_SYMBOLS_DIR:-build/ios/symbols}"
map_path="${SENTRY_OBFUSCATION_MAP:-build/ios/obfuscation.map.json}"

release_env="$(./scripts/check_release_version.sh sentry-release)"
SENTRY_RELEASE="$(sed -n 's/^SENTRY_RELEASE=//p' <<< "$release_env")"
SENTRY_DIST="$(sed -n 's/^SENTRY_DIST=//p' <<< "$release_env")"
if [ -z "$SENTRY_RELEASE" ] || [ -z "$SENTRY_DIST" ]; then
  echo "error: could not compute the Sentry release from pubspec.yaml" >&2
  exit 1
fi

# Token: env first, else sentry.env (parsed, never sourced; the value is never printed). Tracing is switched off
# while the token is handled so `bash -x` cannot leak it: the token is only expanded inside this guarded block, which
# also exports it and leaves just the have_token flag behind.
xtrace_was_on=0
case "$-" in *x*) xtrace_was_on=1 ;; esac
set +x
token="${SENTRY_AUTH_TOKEN:-}"
token_note=""
if [ -z "$token" ]; then
  env_file="${BEAUTICA_SECRETS_DIR:-$root/../SecretsBeautica}/sentry.env"
  if [ ! -f "$env_file" ]; then
    token_note="sentry.env not found"
  else
    # Portable stat (pt_stat_*: GNU `-c` on Linux, BSD `-f` on macOS).
    if ! file_mode="$(pt_stat_mode "$env_file" 2>/dev/null)" || ! file_uid="$(pt_stat_uid "$env_file" 2>/dev/null)"; then
      echo "error: cannot stat $env_file" >&2
      exit 1
    fi
    if [ "$file_uid" != "$(id -u)" ] || [ $(( 8#$file_mode & 8#077 )) -ne 0 ]; then
      echo "error: refusing $env_file: must be owned by the current user and not group/world accessible (chmod 600); token not used" >&2
      exit 1
    fi
    token="$(sed -n -E 's/^(export[[:space:]]+)?SENTRY_AUTH_TOKEN=//p' "$env_file" | tail -n 1 \
      | tr -d '\r' | sed -E 's/[[:space:]]+#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//' | tr -d "\"'")"
    [ -n "$token" ] || token_note="sentry.env has no SENTRY_AUTH_TOKEN line"
  fi
fi
have_token=0
if [ -n "$token" ]; then
  have_token=1
  export SENTRY_AUTH_TOKEN="$token"
else
  unset SENTRY_AUTH_TOKEN
fi
unset token
if [ "$xtrace_was_on" -eq 1 ]; then set -x; fi

stage="<tmp>"
[ "$dry_run" -eq 1 ] || stage="$(mktemp -d)"
cleanup() { [ "$dry_run" -eq 1 ] || rm -rf "$stage"; }
trap cleanup EXIT

map_define="dart_symbol_map_path=$map_path"
map_note=""
if [ ! -f "$map_path" ]; then
  map_note="no obfuscation map at $map_path; uploading without it"
fi

cmd=(dart run sentry_dart_plugin
  "--sentry-define=upload_debug_symbols=true"
  "--sentry-define=symbols_path=$symbols_dir"
  "--sentry-define=$map_define"
  "--sentry-define=build_path=$stage")

if [ "$dry_run" -eq 1 ]; then
  echo "dry-run: SENTRY_RELEASE=$SENTRY_RELEASE SENTRY_DIST=$SENTRY_DIST SENTRY_ORG=beautica SENTRY_PROJECT=beautica-mobile"
  echo "dry-run: dSYMs=$dsym_dir (copied to $stage/ios/archive/dSYMs)"
  echo "dry-run: dart symbols=$symbols_dir obfuscation map=$map_path"
  [ -z "$map_note" ] || echo "dry-run: note: $map_note"
  if [ "$have_token" -eq 1 ]; then
    echo "dry-run: SENTRY_AUTH_TOKEN=<redacted> (set)"
  else
    echo "dry-run: SENTRY_AUTH_TOKEN not found (${token_note:-no token}); a real run would skip the upload"
  fi
  echo "dry-run: ${cmd[*]}"
  exit 0
fi

if [ "$have_token" -eq 0 ]; then
  echo "skip: SENTRY_AUTH_TOKEN not set (${token_note:-no token}); iOS symbols NOT uploaded (phase 644 D2)"
  exit 0
fi

[ -d "$dsym_dir" ] || { echo "error: dSYM directory not found: $dsym_dir (archive first)" >&2; exit 1; }
[ -d "$symbols_dir" ] || { echo "error: Dart symbols directory not found: $symbols_dir (build with --split-debug-info)" >&2; exit 1; }
[ -z "$map_note" ] || echo "notice: $map_note"

mkdir -p "$stage/ios/archive"
cp -R "$dsym_dir" "$stage/ios/archive/dSYMs"

export SENTRY_RELEASE SENTRY_DIST
export SENTRY_ORG=beautica SENTRY_PROJECT=beautica-mobile

log="$stage/plugin.log"
set +e
"${cmd[@]}" 2>&1 | tee "$log"
rc=${PIPESTATUS[0]}
set -e
plain="$(sed -E 's/\x1b\[[0-9;]*m//g' "$log")"

if [ "$rc" -ne 0 ]; then
  echo "error: sentry_dart_plugin exited $rc" >&2
  exit 1
fi
if grep -qE '^(Dart symbol map upload failed|Failed to (upload symbols|upload Dart symbol map|create a new release|finalize the new release|download Sentry CLI))' <<< "$plain"; then
  echo "error: sentry_dart_plugin reported a failed upload" >&2
  exit 1
fi
if grep -qE 'upload summary: attempted=[0-9]+, succeeded=[0-9]+, failed=[1-9]' <<< "$plain"; then
  echo "error: sentry_dart_plugin reported failed symbol-map uploads" >&2
  exit 1
fi
echo "iOS symbols uploaded for $SENTRY_RELEASE (dist $SENTRY_DIST)"
