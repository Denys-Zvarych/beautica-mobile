#!/usr/bin/env bash
# Harness for the post-codegen guards of scripts/regenerate_api.sh (phase 659 R54): apply_security_patches post-conditions
# and the run_codegen exit status. Extracts the two functions from the script, so it needs neither the openapi generator,
# Java nor Dart. REGEN_SCRIPT overrides the subject (used to falsify against the pre-fix script).
#
# USAGE: ./scripts/test/regenerate_api_patches_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SUBJECT="${REGEN_SCRIPT:-$(dirname "$HERE")/regenerate_api.sh}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/regen_api_test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# Function bodies only: everything between `name() {` and the first column-0 `}`.
extract() { sed -n "/^$1() {/,/^}/p" "$SUBJECT"; }
extract apply_security_patches > "$TMP/patch_fn.sh"
extract run_codegen > "$TMP/codegen_fn.sh"
[ -s "$TMP/patch_fn.sh" ] && [ -s "$TMP/codegen_fn.sh" ] || { echo "FAIL: cannot extract functions from $SUBJECT"; exit 1; }

DEP='@Deprecated("Never instantiate BeauticaApi() directly. Use individual API class constructors.")'
IGN='// ignore: deprecated_member_use_from_same_package'

# mk_api <case> <basePath line> <annotation style: none|oneline|wrapped|double>: prints the package dir.
mk_api() {
  local d="$TMP/$1/pkg"; mkdir -p "$d/lib/src"
  {
    printf 'part of beautica_api;\n\n'
    case "$3" in
      oneline) printf '%s\n%s\n' "$DEP" "$IGN" ;;
      wrapped) printf '@Deprecated(\n    "Never instantiate BeauticaApi() directly. Use individual API class constructors.")\n%s\n' "$IGN" ;;
      double) printf '%s\n%s\n%s\n%s\n' "$DEP" "$IGN" "$DEP" "$IGN" ;;
    esac
    printf 'class BeauticaApi {\n  %s\n}\n' "$2"
  } > "$d/lib/src/api.dart"
  printf '%s' "$d"
}

# patch <dir>: runs the extracted function under the script's own shell options; prints combined output + RC=<n>.
patch() {
  ( set -euo pipefail; . "$TMP/patch_fn.sh"; apply_security_patches "$1" ) 2>&1
  printf 'RC=%s\n' "$?"
}

# expect <name> <want_rc> <pattern-in-output> <output>
expect() {
  local name="$1" want="$2" pat="$3" out="$4" rc
  rc="$(printf '%s\n' "$out" | sed -n 's/^RC=//p' | tail -n 1)"
  if [ "$rc" = "$want" ] && grep -Eq -- "$pat" <<< "$out"; then
    PASS=$((PASS + 1)); echo "ok   $name"
  else
    FAIL=$((FAIL + 1)); echo "FAIL $name (want rc=$want /$pat/, got rc=$rc)"; printf '%s\n' "$out" | sed 's/^/     | /'
  fi
}
count() { grep -c 'Never instantiate BeauticaApi' "$1/lib/src/api.dart" || true; }
check_count() {
  if [ "$(count "$2")" = "$3" ]; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1 (annotations: $(count "$2"), want $3)"; fi
}

BP="static const String basePath = r'http://localhost:8080';"

# --- (c) annotation guard + post-count -------------------------------------------------------------------------------
d="$(mk_api raw "$BP" none)"; out="$(patch "$d")"
expect "raw class gets the annotation, exit 0" 0 "Security patches applied" "$out"
check_count "raw class ends with exactly 1 annotation" "$d" 1
out="$(patch "$d")"; expect "second run is idempotent" 0 "Security patches applied" "$out"
check_count "idempotent run keeps exactly 1 annotation" "$d" 1

d="$(mk_api wrapped "$BP" wrapped)"; out="$(patch "$d")"
expect "dart-format wrapped (two-line) annotation is recognised, exit 0" 0 "Security patches applied" "$out"
check_count "wrapped annotation is not doubled" "$d" 1

d="$(mk_api double "$BP" double)"; out="$(patch "$d")"
expect "two annotations fail closed" 1 "expected exactly 1 @Deprecated BeauticaApi annotation .*found 2" "$out"

d="$TMP/noclass/pkg"; mkdir -p "$d/lib/src"; printf "class Other {\n  %s\n}\n" "$BP" > "$d/lib/src/api.dart"
out="$(patch "$d")"; expect "class renamed (sed matches nothing) fails closed" 1 "found 0" "$out"

# --- (d) basePath ----------------------------------------------------------------------------------------------------
d="$(mk_api bp127 "static const String basePath = r'http://127.0.0.1:8080';" none)"; out="$(patch "$d")"
expect "raw http://127.0.0.1 basePath is cleared" 0 "Security patches applied" "$out"
if grep -q "basePath = r'';" "$d/lib/src/api.dart"; then PASS=$((PASS + 1)); echo "ok   basePath rewritten to r''"; else FAIL=$((FAIL + 1)); echo "FAIL basePath not rewritten"; fi

d="$(mk_api bpremote "static const String basePath = r'http://api.example.com';" none)"; out="$(patch "$d")"
expect "any cleartext http host is cleared, not only localhost" 0 "Security patches applied" "$out"
grep -q "basePath = r'';" "$d/lib/src/api.dart" && { PASS=$((PASS + 1)); echo "ok   remote http basePath rewritten"; } || { FAIL=$((FAIL + 1)); echo "FAIL remote http basePath kept"; }

d="$(mk_api bpnonraw "static const String basePath = 'http://x';" none)"; out="$(patch "$d")"
expect "non-raw http basePath the sed cannot clear fails closed" 1 "cleartext http basePath still present" "$out"

d="$(mk_api bphttps "static const String basePath = r'https://api.beautica.app';" none)"; out="$(patch "$d")"
expect "https basePath is left alone, exit 0" 0 "Security patches applied" "$out"
grep -q "r'https://api.beautica.app'" "$d/lib/src/api.dart" && { PASS=$((PASS + 1)); echo "ok   https basePath untouched"; } || { FAIL=$((FAIL + 1)); echo "FAIL https basePath modified"; }

d="$TMP/noapi/pkg"; mkdir -p "$d/lib/src"; out="$(patch "$d")"
expect "missing api.dart fails closed (Q4)" 1 "ERROR: .* not found .*fail closed" "$out"

# --- (b) generator exit status must survive the INFO filter -----------------------------------------------------------
mkgen() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$TMP/$1"; chmod +x "$TMP/$1"; }
codegen() { # <generator script>
  ( set -euo pipefail; WORK_DIR="$TMP"; SPEC_FILE=/dev/null; CODEGEN_PROPERTIES=x; OPENAPI_GEN="$1"
    . "$TMP/codegen_fn.sh"; run_codegen "$TMP/out"; echo "after-codegen" ) 2>&1
  printf 'RC=%s\n' "$?"
}
mkgen gen_fail.sh 'echo "[main] INFO noise"; echo "real error" >&2; exit 3'
out="$(codegen "$TMP/gen_fail.sh")"; expect "generator exit 3 fails closed (rc 1, status reported)" 1 "real error" "$out"
grep -q "exited with status 3" <<< "$out" && { PASS=$((PASS + 1)); echo "ok   generator status reported"; } || { FAIL=$((FAIL + 1)); echo "FAIL generator status not reported"; }
grep -q after-codegen <<< "$out" && { FAIL=$((FAIL + 1)); echo "FAIL script continued after generator failure"; } || { PASS=$((PASS + 1)); echo "ok   nothing runs after a failed generator"; }
mkgen gen_info.sh 'echo "[main] INFO only"; echo "[main] INFO more"; mkdir -p "${7}/lib/src"; : > "${7}/lib/src/api.dart"'
out="$(codegen "$TMP/gen_info.sh")"; expect "all-INFO output (grep exit 1) still succeeds" 0 "after-codegen" "$out"
grep -q "INFO" <<< "$out" && { FAIL=$((FAIL + 1)); echo "FAIL INFO lines not filtered"; } || { PASS=$((PASS + 1)); echo "ok   INFO lines filtered"; }

# Q4: exit 0 is not proof of success (the Dart wrapper exits 0 on a JVM throw, or when nothing was generated).
rm -rf "$TMP/out"
mkgen gen_specerr.sh 'echo "Exception: SpecValidationException: tags.X is repeated"; mkdir -p "${7}/lib/src"; : > "${7}/lib/src/api.dart"; exit 0'
out="$(codegen "$TMP/gen_specerr.sh")"; expect "exit 0 + SpecValidationException fails closed" 1 "reported an error" "$out"
rm -rf "$TMP/out"
mkgen gen_noapi.sh 'echo "[main] INFO done"; exit 0'
out="$(codegen "$TMP/gen_noapi.sh")"; expect "exit 0 but no api.dart fails closed" 1 "produced no lib/src/api.dart" "$out"

echo "regenerate_api_patches_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
echo "SELF-TEST OK: regenerate_api_patches_test.sh"
