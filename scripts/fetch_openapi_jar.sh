#!/usr/bin/env bash
# Fetch the openapi-generator JAR that the openapi_generator_cli 6.1.0 wrapper
# looks for, with timeouts + retries + sha1 verification (the wrapper itself has
# no timeout/retry and re-downloads on every cache miss; PR #73 stall).
#
# The wrapper resolves: <jarCacheDir>/openapi-generator-cli-<version>.jar
# (openapi_generator_cli-6.1.0/bin/main.dart:173). No-op if that file exists.
# Keep VERSION in sync with scripts/regenerate_api.sh (openapiGeneratorVersion)
# and the actions/cache/restore key in .github/workflows/pr-validate.yml.
# Usage: scripts/fetch_openapi_jar.sh [cache-dir]
set -euo pipefail

VERSION="7.9.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CACHE_DIR="${1:-${PROJECT_ROOT}/.dart_tool/openapi_generator_cache}"
JAR="${CACHE_DIR}/openapi-generator-cli-${VERSION}.jar"
URL="https://repo1.maven.org/maven2/org/openapitools/openapi-generator-cli/${VERSION}/openapi-generator-cli-${VERSION}.jar"

if [[ -f "${JAR}" ]]; then
  echo "[info] ${JAR} present; nothing to fetch."
  exit 0
fi

mkdir -p "${CACHE_DIR}"
PART="${JAR}.part"
trap 'rm -f "${PART}"' EXIT

echo "Downloading ${URL} ..."
curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 --max-time 180 -o "${PART}" "${URL}"

EXPECTED="$(curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 --max-time 60 "${URL}.sha1")"
EXPECTED="${EXPECTED%% *}"
# python3 hashlib: no pt_* helper for SHA-1 and sha1sum is GNU-only (phase 659 R30 pattern)
ACTUAL="$(python3 -c 'import hashlib,sys;print(hashlib.sha1(open(sys.argv[1],"rb").read()).hexdigest())' "${PART}")"
if [[ -z "${EXPECTED}" || "${EXPECTED}" != "${ACTUAL}" ]]; then
  echo "ERROR: sha1 mismatch for ${JAR} (expected '${EXPECTED}', got '${ACTUAL}')." >&2
  exit 1
fi

mv "${PART}" "${JAR}"
trap - EXIT
echo "Fetched ${JAR} (sha1 ${ACTUAL})."
