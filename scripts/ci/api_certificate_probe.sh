#!/usr/bin/env bash
# Phase 787 D15: does the API's certificate still end at a root that every supported app
# build trusts? Installed apps (all builds up to 24) have only ISRG Root X1 and X2.
# Keep those two until APP_ANDROID_MIN_VERSION_CODE reaches the first build with four
# roots (798). The log is public: it says only `C1` with ok, failed or no answer.
#
# USAGE: api_certificate_probe.sh [<url> [<certificates dir>]]   (arguments: for the test)
# Exit 0 = ok, 1 = failed or no answer, 2 = a certificate file is missing.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
url="${1:-https://api.beautica.app/api/v1/app/config}"
certs="${2:-$here/../../assets/certs}"

work="$(mktemp -d "${TMPDIR:-/tmp}/c1.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# curl uses only the LAST --cacert, so both roots go into one file. --capath to an empty
# directory keeps the system's list out.
mkdir "$work/capath"
for root in isrg_root_x1.pem isrg_root_x2.pem; do
  if [ ! -s "$certs/$root" ]; then
    echo "::error::C1: a certificate file is missing" >&2
    exit 2
  fi
  cat "$certs/$root" >>"$work/roots.pem"
  echo >>"$work/roots.pem"
done

# Three tries, 20 s apart. Any HTTP status is ok: the handshake was good.
for try in 1 2 3; do
  rc=0
  code="$(curl -q -s \
    --cacert "$work/roots.pem" --capath "$work/capath" \
    --connect-timeout 10 --max-time 20 \
    -o /dev/null -w '%{http_code}' \
    "$url" 2>/dev/null)" || rc=$?
  # 51/60: wrong name, run out, or not signed by X1 or X2. Red at once.
  if [ "$rc" -eq 51 ] || [ "$rc" -eq 60 ]; then
    echo "::error::C1: failed"
    exit 1
  fi
  if [ -n "$code" ] && [ "$code" != 000 ]; then
    echo "C1: ok"
    exit 0
  fi
  [ "$try" -eq 3 ] || sleep 20
done
echo "::error::C1: no answer"
exit 1
