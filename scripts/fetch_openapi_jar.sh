#!/usr/bin/env bash
# Fetch the openapi-generator JAR that the openapi_generator_cli 6.1.0 wrapper
# looks for, with timeouts + retries + pinned SHA-256 verification (the wrapper itself has
# no timeout/retry and re-downloads on every cache miss; PR #73 stall).
#
# The wrapper resolves: <jarCacheDir>/openapi-generator-cli-<version>.jar
# (openapi_generator_cli-6.1.0/bin/main.dart:173). No download if that file
# exists and matches SHA256; a corrupt one is deleted and fetched again.
# Keep VERSION in sync with scripts/regenerate_api.sh (openapiGeneratorVersion)
# and the actions/cache/restore key in .github/workflows/pr-validate.yml.
# Update SHA256 together with VERSION.
# Usage: scripts/fetch_openapi_jar.sh [cache-dir]
set -euo pipefail

VERSION="7.9.0"
# SHA-256 of the 7.9.0 JAR from Maven Central, identical on the Google mirror
# (maven-central.storage-download.googleapis.com), computed 2026-12-21.
# The env override exists for scripts/test/fetch_openapi_jar_test.sh only.
SHA256="${FETCH_OPENAPI_JAR_TEST_SHA256:-f0cb7839a2ead9040b204519b03f1473b39c7725fd1f43134bb550515cb3dbee}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=scripts/_portable.sh
source "${SCRIPT_DIR}/_portable.sh"
CACHE_DIR="${1:-${PROJECT_ROOT}/.dart_tool/openapi_generator_cache}"
JAR="${CACHE_DIR}/openapi-generator-cli-${VERSION}.jar"
URL="https://repo1.maven.org/maven2/org/openapitools/openapi-generator-cli/${VERSION}/openapi-generator-cli-${VERSION}.jar"

sha256_of() {
  local out
  out="$(pt_sha256sum "$1")"
  printf '%s' "${out%% *}"
}

if [[ -f "${JAR}" ]]; then
  ACTUAL="$(sha256_of "${JAR}")"
  if [[ "${ACTUAL}" == "${SHA256}" ]]; then
    echo "[info] ${JAR} present and verified; nothing to fetch."
    exit 0
  fi
  echo "::warning::${JAR} failed SHA-256 verification (got '${ACTUAL}'); deleting and fetching again."
  rm -f "${JAR}"
fi

mkdir -p "${CACHE_DIR}"
PART="${JAR}.part"
trap 'rm -f "${PART}"' EXIT

echo "Downloading ${URL} ..."
curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 --max-time 180 -o "${PART}" "${URL}"

ACTUAL="$(sha256_of "${PART}")"
if [[ "${SHA256}" != "${ACTUAL}" ]]; then
  echo "ERROR: sha256 mismatch for ${JAR} (expected '${SHA256}', got '${ACTUAL}')." >&2
  exit 1
fi

mv "${PART}" "${JAR}"
trap - EXIT
echo "Fetched ${JAR} (sha256 ${ACTUAL})."
