#!/usr/bin/env bash
# scripts/regenerate_api.sh
#
# Regenerate the OpenAPI Dart client from the committed spec snapshot.
#
# Normal usage (regenerates api/ in-place):
#   ./scripts/regenerate_api.sh
#
# Check mode (CI — diffs generated output against api/, exits non-zero on drift):
#   ./scripts/regenerate_api.sh --check
#
# To refresh the spec from the running local backend first, then regenerate:
#   dart run tool/openapi/fetch_spec.dart && ./scripts/regenerate_api.sh
#
# Approach: standalone openapi-generator-cli JAR via the openapi_generator_cli
# Dart pub package (dart pub global activate openapi_generator_cli).
# The pub package is NOT in pubspec.yaml dependencies — it is a global tool
# activated once per developer machine / CI runner.
# This approach avoids the irreconcilable analyzer version conflict between
# openapi_generator_annotations (<7.0.0) and riverpod_lint (^8.4.0).
#
# PINNED CLI VERSION: openapi_generator_cli 6.1.0 (wraps JAR 7.9.0).
# CI also activates this exact version — see .github/workflows/pr-validate.yml.
# Changing this version must be done in both places simultaneously.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

cd "${PROJECT_ROOT}"

CHECK_MODE=false
for arg in "$@"; do
  if [[ "$arg" == "--check" ]]; then
    CHECK_MODE=true
  fi
done

# ── Locate the openapi-generator CLI binary ────────────────────────────────────
# Prefer $HOME/.pub-cache/bin; fall back to PATH.
OPENAPI_GEN="${HOME}/.pub-cache/bin/openapi-generator"
if [[ ! -x "${OPENAPI_GEN}" ]]; then
  OPENAPI_GEN="$(command -v openapi-generator 2>/dev/null || true)"
fi
if [[ -z "${OPENAPI_GEN}" ]]; then
  echo "ERROR: openapi-generator not found."
  echo "  Install it with:"
  echo "    dart pub global activate openapi_generator_cli"
  echo "  Then re-run this script."
  exit 1
fi

# BEAUTICA_REGEN_SPEC_FILE is a test hook ONLY (falsifying the fail-closed
# gates below against a deliberately broken spec copy); never set it in CI/dev.
SPEC_FILE="${BEAUTICA_REGEN_SPEC_FILE:-${PROJECT_ROOT}/tool/openapi/api-spec.json}"
if [[ ! -f "${SPEC_FILE}" ]]; then
  echo "ERROR: Spec snapshot not found at tool/openapi/api-spec.json."
  echo "  Fetch it first: dart run tool/openapi/fetch_spec.dart"
  exit 1
fi

# ── Config file for the openapi-generator Dart wrapper ────────────────────────
# The Dart wrapper (openapi_generator_cli pub package) reads
# openapi_generator_config.json from the CWD.  We write it to a temp dir so
# we never pollute the project root.
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

# Point the cache dir at the project's .dart_tool so the JAR is shared across
# runs and not re-downloaded on every invocation.
JAR_CACHE_DIR="${PROJECT_ROOT}/.dart_tool/openapi_generator_cache"
mkdir -p "${JAR_CACHE_DIR}"

cat > "${WORK_DIR}/openapi_generator_config.json" <<EOF
{
  "openapiGeneratorVersion": "7.9.0",
  "additionalCommands": "",
  "downloadUrlOverride": null,
  "jarCacheDir": "${JAR_CACHE_DIR}",
  "customGeneratorUrls": []
}
EOF

# ── Codegen properties ─────────────────────────────────────────────────────────
# enumUnknownDefaultCase=true is LOAD-BEARING (phase 438 D7): it gives every
# built_value enum an `unknown_default_open_api` `fallback: true` case, so a
# backend enum value this build predates decodes to the fallback instead of
# failing the whole response. `--check` (CI) refuses to run without it.
CODEGEN_PROPERTIES="pubName=beautica_api,nullableFields=true,useEnumExtension=true,enumUnknownDefaultCase=true"

assert_enum_unknown_default() {
  if [[ ",${CODEGEN_PROPERTIES}," != *",enumUnknownDefaultCase=true,"* ]]; then
    echo "ERROR: enumUnknownDefaultCase=true is missing from CODEGEN_PROPERTIES."
    echo "  Without it a new backend enum value breaks deserialization in"
    echo "  shipped builds (phase 438 D7). Restore the flag."
    exit 1
  fi
}

# ── Run codegen (fail closed) ──────────────────────────────────────────────────
# The openapi_generator_cli Dart wrapper exits 0 even when the JVM generator
# throws (e.g. `SpecValidationException: attribute tags.X is repeated`), so the
# exit code alone proves nothing. Success requires ALL of: a zero exit code, no
# error marker in the generator output, and a generated `lib/src/api.dart`.
# Callers always generate into a TEMP dir; api/ is only touched afterwards.
run_codegen() {
  local output_dir="$1"
  local log="${WORK_DIR}/codegen.log"
  local rc=0
  # Run from WORK_DIR so the config file is in CWD.
  (
    cd "${WORK_DIR}"
    "${OPENAPI_GEN}" generate \
      -i "${SPEC_FILE}" \
      -g dart-dio \
      -o "${output_dir}" \
      --additional-properties="${CODEGEN_PROPERTIES}"
  ) > "${log}" 2>&1 || rc=$?
  { grep -v "^\[main\] INFO" "${log}" || true; }

  if [[ "${rc}" -ne 0 ]]; then
    echo "ERROR: openapi-generator exited with status ${rc}; api/ left untouched." >&2
    exit 1
  fi
  if grep -Eq '^Exception in thread|^\[main\] ERROR|SpecValidationException|^Caused by:|There were issues with the specification' "${log}"; then
    echo "ERROR: openapi-generator reported an error (see output above); api/ left untouched." >&2
    exit 1
  fi
  if [[ ! -f "${output_dir}/lib/src/api.dart" ]]; then
    echo "ERROR: generator produced no lib/src/api.dart; api/ left untouched." >&2
    exit 1
  fi
}

# ── Post-codegen security patches ─────────────────────────────────────────────
# MEDIUM-1: Clear the cleartext localhost basePath so no code can accidentally
#           construct a BeauticaApi() targeting http://localhost:8080.
#           Individual API classes receive a Dio from dioProvider (which sets
#           the correct HTTPS base URL) — BeauticaApi.basePath is never used.
# MEDIUM-2: Add a @Deprecated annotation on BeauticaApi to prevent direct
#           instantiation that would bypass the app's auth interceptors and
#           cert-pinning. See lib/core/network/dio_provider.dart for usage.
apply_security_patches() {
  local api_dart="$1/lib/src/api.dart"
  if [[ ! -f "${api_dart}" ]]; then
    echo "ERROR: ${api_dart} not found — cannot apply the security patches (fail closed)." >&2
    exit 1
  fi

  # MEDIUM-1: Replace any cleartext http:// basePath with empty string.
  # The generator emits whatever server URL is in the spec; match the whole
  # r'...' literal so future spec changes don't silently leave a bad URL.
  sed -i.bak -e "s|static const String basePath = r'http://[^']*';|static const String basePath = r'';|g" "${api_dart}"
  rm -f "${api_dart}.bak"

  # MEDIUM-2: Add @Deprecated annotation above the BeauticaApi class declaration.
  # Guard with a check so repeated runs don't double-insert.
  if ! grep -q 'Never instantiate BeauticaApi' "${api_dart}"; then
    # POSIX `i\` + backslash-newline text: the one-line `i text\n...` form is GNU-only (BSD sed needs the newline).
    sed -i.bak -e '/^class BeauticaApi {/i\
@Deprecated("Never instantiate BeauticaApi() directly. Use individual API class constructors with ref.watch(dioProvider) instead to ensure auth interceptors and cert-pinning apply. See lib/core/network/dio_provider.dart.")\
// ignore: deprecated_member_use_from_same_package' "${api_dart}"
    rm -f "${api_dart}.bak"
  fi

  # Post-conditions: sed exits 0 when nothing matched, so verify the patches actually landed (fail closed).
  if grep -Eq "basePath = r?['\"]http://" "${api_dart}"; then
    echo "ERROR: cleartext http basePath still present in ${api_dart} after patching" >&2
    exit 1
  fi
  n="$(grep -c 'Never instantiate BeauticaApi' "${api_dart}" || true)"
  if [[ "${n}" != 1 ]]; then
    echo "ERROR: expected exactly 1 @Deprecated BeauticaApi annotation in ${api_dart}, found ${n}" >&2
    exit 1
  fi

  echo "  Security patches applied to ${api_dart}"
}

# ── Build runner inside the generated package ──────────────────────────────────
# Clear the build_runner incremental cache FIRST, before every regen (not just
# on failure). Root cause of a live bug (2026-07-02): running codegen twice in
# close succession left .dart_tool/build stale, so build_runner silently wrote
# 0 outputs and two generated files (public_salon_response.g.dart missing
# builder setters; serializers.g.dart missing several serializer registrations)
# went uncommitted-stale — one broke the compile, the other would have caused a
# silent runtime "Serializer not found" failure. A clean cache is the real
# safety net here; see docs/mobile-phases/mobile-backlog.md (struck-through
# LOW row) for the original prediction of this exact failure mode.
#
# NOTE: `--delete-conflicting-outputs` is a dead flag on the pinned
# build_runner/build versions in api/pubspec.lock — passing it prints
# "W These options have been removed and were ignored: --delete-conflicting-outputs"
# and does nothing. Dropped here; the cache clear above is what actually
# prevents stale/conflicting outputs now.
run_build_runner() {
  local pkg_dir="$1"
  (
    cd "${pkg_dir}"
    rm -rf .dart_tool/build
    dart pub get --no-example 2>&1 | tail -3
    dart run build_runner build 2>&1 | tail -3
    dart format lib/ test/ 2>&1 | tail -1
  )
}

assert_enum_unknown_default

if [[ "${CHECK_MODE}" == "true" ]]; then
  echo "=== regenerate_api.sh --check mode ==="
  echo "Generating into temp dir for diff …"

  TEMP_OUT="${WORK_DIR}/api_fresh"
  mkdir -p "${TEMP_OUT}"
  run_codegen "${TEMP_OUT}"
  apply_security_patches "${TEMP_OUT}"
  run_build_runner "${TEMP_OUT}"

  # Diff ignoring:
  #   pubspec.lock          — always changes with a fresh pub get in the temp dir
  #   pubspec.yaml          — generator emits static boilerplate (name/version/deps)
  #                           unrelated to spec content; field ordering and
  #                           homepage placeholder differ across generator runs
  #   .dart_tool            — build cache; not committed
  #   .gitattributes        — manually added linguist marker, not generated by codegen
  #   .openapi-generator/   — FILES manifest lists paths relative to output dir;
  #                           fresh temp-dir generation will always differ due to
  #                           test/ stubs the generator may or may not list. Only
  #                           the source files under lib/ matter for drift detection.
  #   test/                 — scaffolding stub tests generated by openapi-generator;
  #                           not part of the app's test suite and differ between
  #                           in-place and temp-dir runs. Excluded from drift check.
  DIFF_OUTPUT="$(diff -rq \
    --exclude="pubspec.lock" \
    --exclude="pubspec.yaml" \
    --exclude=".dart_tool" \
    --exclude="*.g.dart.bak" \
    --exclude=".gitattributes" \
    --exclude=".openapi-generator" \
    --exclude=".openapi-generator-ignore" \
    "${PROJECT_ROOT}/api" \
    "${TEMP_OUT}" 2>&1 || true)"

  # Strip diff lines that only mention the test/ scaffolding directory (generated
  # stub tests that differ between runs but carry no semantic content).
  # Match both diff output formats:
  #   "Only in <dir>/test/: <file>"   (directory-only entry)
  #   "Files <a>/test/<f> and <b>/test/<f> differ"  (file-level diff)
  DIFF_OUTPUT="$(echo "${DIFF_OUTPUT}" | grep -v "/test/" || true)"

  if [[ -n "${DIFF_OUTPUT}" ]]; then
    echo "ERROR: api/ is out of date with the committed spec."
    echo "  Run ./scripts/regenerate_api.sh and commit the result."
    echo ""
    # here-string, not `echo ... | head -40`: under pipefail a long
    # DIFF_OUTPUT can SIGPIPE echo when head stops early, reporting this
    # diagnostic print itself as a failure and swapping our `exit 1` below
    # for whatever status the SIGPIPE left behind.
    head -40 <<< "${DIFF_OUTPUT}"
    exit 1
  fi

  echo "OK: api/ matches the committed spec snapshot."
  exit 0
fi

# ── Normal regeneration: generate in a TEMP dir, swap into api/ only on success ─
echo "=== regenerate_api.sh ==="
echo "Generating Dart client (temp dir first; api/ is swapped only on success) …"

OUTPUT_DIR="${PROJECT_ROOT}/api"
FRESH_OUT="${WORK_DIR}/api_fresh"
mkdir -p "${FRESH_OUT}"
run_codegen "${FRESH_OUT}"
apply_security_patches "${FRESH_OUT}"
run_build_runner "${FRESH_OUT}"

# Everything above succeeded (each step exits 1 on failure) — now swap the
# generated parts. Hand-managed files (.gitattributes, .gitignore,
# analysis_options.yaml, .openapi-generator-ignore) and the git-ignored
# pubspec.lock / .dart_tool stay as they are. Stale generated files are dropped
# by replacing whole directories. test/ is generator scaffolding that an
# in-place run never overwrote (it only adds missing stubs), so it is merged
# with `cp -n` to keep the committed stubs byte-stable.
for entry in lib doc README.md pubspec.yaml; do
  if [[ -e "${FRESH_OUT}/${entry}" ]]; then
    rm -rf "${OUTPUT_DIR:?}/${entry}"
    cp -R "${FRESH_OUT}/${entry}" "${OUTPUT_DIR}/${entry}"
  fi
done
# FILES manifest: the generator lists only files it WROTE. An in-place run
# skipped existing test stubs (and the ignore file), so keep a `test/` line only
# for a stub that does not exist in api/ yet (it is about to be written).
NEW_STUBS="${WORK_DIR}/new_stubs.txt"
: > "${NEW_STUBS}"
if [[ -d "${FRESH_OUT}/test" ]]; then
  mkdir -p "${OUTPUT_DIR}/test"
  for f in "${FRESH_OUT}/test/"*; do
    [[ -e "${OUTPUT_DIR}/test/$(basename "${f}")" ]] || echo "test/$(basename "${f}")" >> "${NEW_STUBS}"
  done
  cp -Rn "${FRESH_OUT}/test/." "${OUTPUT_DIR}/test/"
fi
mkdir -p "${OUTPUT_DIR}/.openapi-generator"
cp "${FRESH_OUT}/.openapi-generator/VERSION" "${OUTPUT_DIR}/.openapi-generator/VERSION"
{
  grep -v -e '^test/' -e '^\.openapi-generator-ignore$' "${FRESH_OUT}/.openapi-generator/FILES" || true
  cat "${NEW_STUBS}"
} | LC_ALL=C sort > "${OUTPUT_DIR}/.openapi-generator/FILES"

echo ""
echo "Done. Review the diff, then:"
echo "  git add api/ tool/openapi/api-spec.json"
echo "  git commit -m 'chore(api): regenerate Dart client from updated spec'"
