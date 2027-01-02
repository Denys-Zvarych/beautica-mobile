#!/usr/bin/env bash
# Self-test of scripts/ci/app_check_probe.sh (phase 787 D6-D10) with a fake curl and a fake sleep.
# Every key, id and answer is made up; no call leaves the machine.
# SUBJECT (env) points at another copy of the script, for falsification.
#
# USAGE: ./scripts/test/app_check_probe_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
subject="${SUBJECT:-$here/../ci/app_check_probe.sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/a1_test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
rc=0
key='MADE-UP-marker_key-7f3a'
project=111222333
app="1:$project:android:aaaa1111"
cert=D183DB13D0048C08DF44C5B373FD1405F0610173

mkdir "$tmp/bin" "$tmp/seen"
cat >"$tmp/bin/curl" <<'FAKE'
#!/usr/bin/env bash
n=$(($(cat "$T/seen/n" 2>/dev/null || echo 0) + 1))
echo "$n" >"$T/seen/n"
printf '%s\n' "$@" >"$T/seen/args.$n"
cat >"$T/seen/stdin.$n"
line="$(sed -n "${n}p" "$T/queue")"
[ -n "$line" ] || line="$(tail -n 1 "$T/queue")"
read -r code crc file <<<"$line"
out=
prev=
for a in "$@"; do
  [ "$prev" = -o ] && out="$a"
  prev="$a"
done
cp "$T/$file" "$out"
echo 'curl: GOOGLE-TEXT-marker on stderr' >&2
printf '%s' "$code"
exit "$crc"
FAKE
cat >"$tmp/bin/sleep" <<'FAKE'
#!/usr/bin/env bash
echo "$1" >>"$T/seen/sleeps"
FAKE
chmod +x "$tmp/bin/curl" "$tmp/bin/sleep"

# Google's answers (D7), each with a marker that must never be printed.
json() { printf '{"error":{"code":%s,"message":"%s","status":"%s"%s}}' "$1" "$2 GOOGLE-TEXT-marker" "$3" "${4:-}" >"$tmp/$5"; }
json 403 'Permission denied on the service.' ACCESS_DENIED '' api_off
json 403 'Requests from this Android client application are blocked.' PERMISSION_DENIED '' blocked
json 400 'App not registered: x.' FAILED_PRECONDITION '' unregistered
json 400 'API key not valid. Please pass a valid API key.' INVALID_ARGUMENT ',"details":[{"reason":"API_KEY_INVALID"}]' badkey
json 400 "Unable to call Play Integrity API's DecodeIntegrityToken method; x." FAILED_PRECONDITION '' registered
json 400 'Something new.' INVALID_ARGUMENT '' odd400
json 404 'Not found.' NOT_FOUND '' notfound
json 401 'Permission denied on the service.' ACCESS_DENIED '' mismatch
printf '<html>403 GOOGLE-TEXT-marker</html>' >"$tmp/html"
: >"$tmp/empty"
printf '{"error":{"code":403,"message":"GOOGLE-TEXT-marker' >"$tmp/broken"

# Built with jq and unquoted field names: a tracked file that spells them as JSON looks like a real
# Firebase file to scripts/forbid_google_services_json.sh.
keys() { jq -cn '[$ARGS.positional[] | {current_key: .}]' --args "$@"; }
client() { # <package> <app id> <keys json>
  jq -cn --arg pkg "$1" --arg app "$2" --argjson keys "$3" \
    '{client_info: {mobilesdk_app_id: $app, android_client_info: {package_name: $pkg}}, api_key: $keys}'
}
file() { printf '%s' "$1" >"$tmp/gs.json"; }
gs() { jq -cn --arg n "$project" --argjson clients "[$1]" '{project_info: {project_number: $n}, client: $clients}'; }
good="$(gs "$(client com.beautica.app.staging "1:$project:android:bbbb2222" "$(keys MADE-UP-other)"),$(client com.beautica.app "$app" "$(keys "$key" MADE-UP-second)")")"
file "$good"

fail() { echo "  FAIL  $1"; rc=1; }

# queue "<code> <curl rc> <body>"...
queue() {
  printf '%s\n' "$@" >"$tmp/queue"
  rm -f "$tmp/seen/"*
}
calls() { cat "$tmp/seen/n" 2>/dev/null || echo 0; }

run() { out="$(T="$tmp" PATH="$tmp/bin:$PATH" bash "$subject" "$tmp/gs.json" "$@" 2>&1)"; got=$?; }

url_of() { printf 'https://firebaseappcheck.googleapis.com/v1/projects/%s/apps/%s:exchangePlayIntegrityToken' "$project" "$1"; }
# Every call of a run, retries included: address, both headers, the key on stdin and never an argument.
# carried <calls> <app id>
carried() {
  local i=1 a
  while [ "$i" -le "$1" ]; do
    a="$tmp/seen/args.$i"
    grep -qxF -- "$(url_of "$2")" "$a" && grep -qxF -- 'X-Android-Package: com.beautica.app' "$a" &&
      grep -qxF -- "X-Android-Cert: $cert" "$a" && ! grep -qF -- "$key" "$a" &&
      ! grep -qxE -- '-[[:alnum:]]*[kL][[:alnum:]]*|--insecure|--location(-trusted)?' "$a" && # TLS checked, no redirect
      [ "$(cat "$tmp/seen/stdin.$i")" = "header = \"X-Goog-Api-Key: $key\"" ] || return 1
    i=$((i + 1))
  done
}

# check <name> <want rc> <want line after the mask line> <want calls> <args...>
check() {
  local name="$1" want="$2" line="$3" n="$4"
  shift 4
  local asked="$app"
  case " $* " in *' --wrong-app '*) asked="1:$project:android:0000000000000000" ;; esac
  run "$@"
  if [ "$got" -ne "$want" ]; then
    fail "$name - exit $got, wanted $want"
  elif [ "$out" != "::add-mask::$key
$line" ]; then
    # Exact output: the key stands in the mask line only, which is the first; no word of D7, no text of Google.
    fail "$name - output differs from mask line + '$line'"
  elif [ "$(calls)" -ne "$n" ]; then
    fail "$name - $(calls) calls, wanted $n"
  elif ! carried "$n" "$asked"; then
    fail "$name - a call carries a wrong address or header, the key as an argument, or -k/-L"
  else
    echo "  ok    $name"
  fi
}

# --- D7, both modes: one call when the answer is clear ---
# row <name> <code> <body> <daily rc> <daily line> <release rc> <release line>
row() {
  queue "$2 0 $3"
  check "$1, daily" "$4" "$5" 1 daily
  queue "$2 0 $3"
  check "$1, release" "$6" "$7" 1 release
}
e='::error::A1:'
w='::warning::A1:'
row "API off" 403 api_off 1 "$e failed (1)" 1 "$e failed (1)"
row "key blocked" 403 blocked 1 "$e failed (2)" 1 "$e failed (2)"
row "app not registered" 400 unregistered 1 "$e failed (3)" 1 "$e failed (3)"
row "key invalid" 400 badkey 1 "$e failed (4)" 1 "$e failed (4)"
row "registered" 400 registered 0 'A1: ok' 0 'A1: ok'
for other in "404 notfound" "200 empty" "400 odd400" "400 html" "403 html" "403 empty" "403 broken" "403 mismatch"; do
  row "$other" "${other% *}" "${other#* }" 1 "$e failed (5)" 0 "$w failed (5)"
done

# --- What each call carries ---
queue "400 0 registered"
run daily
args="$tmp/seen/args.1"
want_url="$(url_of "$app")"
grep -qxF -- "$want_url" "$args" && echo "  ok    address has the project and the app id" || fail "wrong address"
grep -qxF -- 'X-Android-Package: com.beautica.app' "$args" && echo "  ok    package header" || fail "no package header"
grep -qxF -- "X-Android-Cert: $cert" "$args" && echo "  ok    older Play key, no colons" || fail "wrong certificate header"
if grep -qF -- "$key" "$args"; then fail "the key is among the arguments"; else echo "  ok    the key is no argument"; fi
[ "$(cat "$tmp/seen/stdin.1")" = "header = \"X-Goog-Api-Key: $key\"" ] && echo "  ok    the key of our package goes in on stdin" || fail "the key header on stdin is wrong"
grep -qxF -- '--connect-timeout' "$args" && grep -qxF -- '--max-time' "$args" && echo "  ok    time limits" || fail "no time limits"

# --- D8: retries; the fake sleep notes what was asked for ---
sleeps() { tr '\n' ' ' <"$tmp/seen/sleeps" 2>/dev/null; }
queue "503 0 html" "503 0 html" "400 0 registered"
check "503 twice, then good" 0 'A1: ok' 3 daily
[ "$(sleeps)" = "20 20 " ] && echo "  ok    waited 20 s twice" || fail "waits were: $(sleeps)"
for dead in "503 0 html" "429 0 empty" "000 7 empty" "000 28 empty" "200 18 registered"; do
  queue "$dead"
  check "$dead three times, daily" 1 "$e no answer" 3 daily
  [ "$(sleeps)" = "20 20 " ] || fail "$dead - waits were: $(sleeps)"
  queue "$dead"
  check "$dead three times, release" 0 "$w no answer" 3 release
done

# --- Self-test of the workflow: never green ---
queue "400 0 unregistered"
check "self-test, number 3" 1 '::error::A1 self-test: failed (3)' 1 daily --wrong-app
grep -qxF -- "https://firebaseappcheck.googleapis.com/v1/projects/$project/apps/1:$project:android:0000000000000000:exchangePlayIntegrityToken" "$tmp/seen/args.1" &&
  echo "  ok    self-test asks for a made-up app id" || fail "self-test used the real app id"
queue "400 0 registered"
check "self-test answered ok is red too" 1 '::error::A1 self-test: ok' 1 daily --wrong-app
queue "403 0 blocked"
check "self-test, another number" 1 '::error::A1 self-test: failed (2)' 1 daily --wrong-app

# --- Exit 2: fixed text, no call, no value ---
bad() { # <name> <want text> <args after the file...>
  local name="$1" text="$2"
  shift 2
  queue "400 0 registered"
  run "$@"
  if [ "$got" -eq 2 ] && [ "$out" = "::error::A1: $text" ] && [ "$(calls)" -eq 0 ]; then
    echo "  ok    $name"
  else
    fail "$name - exit $got, $(calls) calls, or another text"
  fi
}
usage='usage: app_check_probe.sh <google-services.json> <daily|release> [--wrong-app]'
bad "missing mode" "$usage"
bad "unknown mode" "the mode must be daily or release" weekly
third='the third argument can only be --wrong-app, in daily mode'
bad "self-test in a release" "$third" release --wrong-app
bad "unknown third argument" "$third" daily --other
rm "$tmp/gs.json"
bad "file missing" "the file is missing" daily
file "not json $key"
bad "not JSON" "the file is not usable JSON" daily
file "$good $good"
bad "two documents" "the file is not usable JSON" daily
file "$(jq -cn --argjson c "$(client com.beautica.app "$app" "$(keys "$key")")" '{client: [$c]}')"
bad "no project number" "no project number in the file" daily
file "$(gs "$(client com.other.app "$app" "$(keys "$key")")")"
bad "no client for the package" "no client for the package in the file" daily
file "$(gs "$(client com.beautica.app "x/../y" "$(keys "$key")")")"
bad "app id with another shape" "the app id is not usable" daily
file "$(gs "$(client com.beautica.app "$app" '[]')")"
bad "no api_key" "no api_key for the package in the file" daily
nl=$'\n'
file "$(gs "$(client com.beautica.app "$app" "$(keys "$key\"${nl}url = x")")")"
bad "key that could break the curl config" "the api_key is not usable" daily

[ "$rc" -eq 0 ] || exit 1
echo "SELF-TEST OK: app_check_probe_test.sh"
