#!/usr/bin/env bash
# Phase 787 D6-D10: one call to Google's App Check with a made-up token. It creates nothing.
# The log is public: it says only `A1` with ok, failed (<n>) or no answer, and never
# Google's text. The API key goes to curl on stdin and stands in one line, the mask line.
# The numbers are explained in the private runbook.
#
# USAGE: app_check_probe.sh <google-services.json> <daily|release> [--wrong-app]
# --wrong-app (daily only) asks for a made-up app id: the proof that red is red.
# Exit 0 = ok (release: also a warning), 1 = red, 2 = usage or unusable file.
set -euo pipefail

package=com.beautica.app
# SHA-1 of the OLDER Play signing key, without colons. Public. A real phone with the app
# from Play carries it and it is the one most easily forgotten (D9). Never remove.
cert=D183DB13D0048C08DF44C5B373FD1405F0610173

die() { printf '::error::A1: %s\n' "$1" >&2; exit 2; }

[ "$#" -ge 2 ] && [ "$#" -le 3 ] || die "usage: app_check_probe.sh <google-services.json> <daily|release> [--wrong-app]"
file="$1"
mode="$2"
case "$mode" in daily | release) ;; *) die "the mode must be daily or release" ;; esac
label=A1
wrong=0
if [ "$#" -eq 3 ]; then
  [ "$3" = "--wrong-app" ] && [ "$mode" = daily ] || die "the third argument can only be --wrong-app, in daily mode"
  wrong=1
  label='A1 self-test'
fi
[ -f "$file" ] || die "the file is missing"

# One JSON document, then the first client of our package.
read_field() {
  jq -rs --arg pkg "$package" "if length != 1 then error(\"documents\") else .[0] end | $1" "$file" 2>/dev/null
}
client='first(.client[]? | select(.client_info.android_client_info.package_name == $pkg))'
project="$(read_field '.project_info.project_number // ""')" || die "the file is not usable JSON"
app="$(read_field "$client | .client_info.mobilesdk_app_id // \"\"")" || die "the file is not usable JSON"
key="$(read_field "$client | .api_key[0].current_key // \"\"")" || die "the file is not usable JSON"

# The shapes are checked because the values go into an address, a curl config and the log.
digits='^[0-9]+$'
app_shape='^1:[0-9]+:android:[0-9a-f]+$'
key_shape='^[A-Za-z0-9_-]+$'
[[ "$project" =~ $digits ]] || die "no project number in the file"
[ -n "$app" ] || die "no client for the package in the file"
[[ "$app" =~ $app_shape ]] || die "the app id is not usable"
[ -n "$key" ] || die "no api_key for the package in the file"
[[ "$key" =~ $key_shape ]] || die "the api_key is not usable"

printf '::add-mask::%s\n' "$key"

[ "$wrong" -eq 0 ] || app="1:${project}:android:0000000000000000"
url="https://firebaseappcheck.googleapis.com/v1/projects/${project}/apps/${app}:exchangePlayIntegrityToken"

work="$(mktemp -d "${TMPDIR:-/tmp}/a1.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# Prints the HTTP status, or 000 when there was no answer.
call() {
  local code
  if code="$(printf 'header = "X-Goog-Api-Key: %s"\n' "$key" |
    curl -q -s -K - \
      --connect-timeout 10 --max-time 20 \
      -H 'Content-Type: application/json' \
      -H "X-Android-Package: $package" \
      -H "X-Android-Cert: $cert" \
      --data '{"playIntegrityToken":"made-up-token"}' \
      -o "$work/body" -w '%{http_code}' \
      "$url" 2>/dev/null)"; then
    printf '%s' "$code"
  else
    printf '000'
  fi
}

# True when the body is one JSON document and the jq test holds.
body() {
  jq -es "length == 1 and (.[0] | $1)" "$work/body" >/dev/null 2>&1
}

# D7. Prints ok or the number.
classify() {
  case "$1" in
    403)
      if ! body '.error.code == 403'; then
        echo 5
      elif body '.error.message | startswith("Permission denied on the service.")'; then
        echo 1
      else
        echo 2
      fi
      ;;
    400)
      if body 'any(.error.details[]?; .reason == "API_KEY_INVALID")'; then
        echo 4
      elif body '.error.message | startswith("App not registered:")'; then
        echo 3
      elif body '.error.message | startswith("Unable to call Play Integrity API'"'"'s DecodeIntegrityToken method;")'; then
        echo ok
      else
        echo 5
      fi
      ;;
    *) echo 5 ;;
  esac
}

# D8: three tries, 20 s apart, for 429, 5xx and no connection.
answer='no answer'
for try in 1 2 3; do
  : >"$work/body"
  code="$(call)"
  case "$code" in
    000 | 429 | 5??) ;;
    *)
      answer="$(classify "$code")"
      break
      ;;
  esac
  [ "$try" -eq 3 ] || sleep 20
done

case "$answer" in
  ok) word=ok ;;
  'no answer') word='no answer' ;;
  *) word="failed ($answer)" ;;
esac

# A self-test is never green: it is red through number 3, and red with anything else too.
if [ "$wrong" -eq 0 ] && [ "$answer" = ok ]; then
  printf '%s: %s\n' "$label" "$word"
  exit 0
fi
if [ "$mode" = release ]; then
  case "$answer" in
    5 | 'no answer')
      printf '::warning::%s: %s\n' "$label" "$word"
      exit 0
      ;;
  esac
fi
printf '::error::%s: %s\n' "$label" "$word"
exit 1
