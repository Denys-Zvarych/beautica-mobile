#!/usr/bin/env bash
# Self-test of scripts/ci/api_certificate_probe.sh (phase 787 D15) with the REAL curl against local
# TLS servers and made-up roots: a fake curl would not notice that only the last --cacert counts.
# A wrapper notes the arguments (made-up roots are in no system list, so --capath needs that).
# SUBJECT (env) points at another copy of the script, for falsification; such a copy finds
# assets/certs through its second argument only.
#
# USAGE: ./scripts/test/api_certificate_probe_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
subject="${SUBJECT:-$here/../ci/api_certificate_probe.sh}"
real_certs="$here/../../assets/certs"
real_curl="$(command -v curl)"
real_sleep="$(command -v sleep)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/c1_test.XXXXXX")"
pids=()
cleanup() {
  [ "${#pids[@]}" -eq 0 ] || kill "${pids[@]}" 2>/dev/null
  rm -rf "$tmp"
}
trap cleanup EXIT
rc=0
export NO_PROXY=127.0.0.1 no_proxy=127.0.0.1
fail() { echo "  FAIL  $1"; rc=1; }
die() { echo "FAIL: $1"; exit 1; }

mkdir "$tmp/bin" "$tmp/seen" "$tmp/certs" "$tmp/ca"
cat >"$tmp/bin/curl" <<'WRAP'
#!/usr/bin/env bash
echo call >>"$T/seen/calls"
printf '%s\n' "$@" >"$T/seen/args"
prev=
for a in "$@"; do
  case "$prev" in
    --cacert) cp "$a" "$T/seen/roots" ;;
    --capath) [ -d "$a" ] && ls -A "$a" >"$T/seen/capath" ;;
  esac
  prev="$a"
done
[ -z "${FAKE_ONLY:-}" ] || { printf 200; exit 0; }
exec "$REAL_CURL" "$@"
WRAP
cat >"$tmp/bin/sleep" <<'FAKE'
#!/usr/bin/env bash
echo "$1" >>"$T/seen/sleeps"
FAKE
chmod +x "$tmp/bin/curl" "$tmp/bin/sleep"

# --- made-up roots and leaves ---
cat >"$tmp/req.cnf" <<'CNF'
[req]
distinguished_name = dn
[dn]
[v3_ca]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign,cRLSign
CNF
root() { # <name>
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "$tmp/$1.key" -out "$tmp/$1.pem" -days 3 \
    -subj "/CN=made-up $1" -config "$tmp/req.cnf" -extensions v3_ca >/dev/null 2>&1 || die "openssl root $1"
}
leaf() { # <name> <root> <subject alternative name> [<extra `openssl ca` args>]
  local name="$1" ca="$2" san="$3"
  shift 3
  printf 'basicConstraints = CA:FALSE\nextendedKeyUsage = serverAuth\nsubjectAltName = %s\n' "$san" >"$tmp/$name.ext"
  openssl req -newkey rsa:2048 -nodes -keyout "$tmp/$name.key" -out "$tmp/$name.csr" -subj "/CN=made-up $name" \
    -config "$tmp/req.cnf" >/dev/null 2>&1 || die "openssl request $name"
  # `openssl ca`, because only it can date a certificate into the past on OpenSSL and LibreSSL alike.
  : >"$tmp/ca/index.txt"
  echo 01 >"$tmp/ca/serial"
  cat >"$tmp/ca/ca.cnf" <<CNF
[ca]
default_ca = d
[d]
database = $tmp/ca/index.txt
new_certs_dir = $tmp/ca
serial = $tmp/ca/serial
default_md = sha256
default_days = 2
policy = p
[p]
commonName = supplied
CNF
  openssl ca -batch -notext -config "$tmp/ca/ca.cnf" -cert "$tmp/$ca.pem" -keyfile "$tmp/$ca.key" \
    -extfile "$tmp/$name.ext" -in "$tmp/$name.csr" -out "$tmp/$name.pem" "$@" >/dev/null 2>&1 || die "openssl sign $name"
}
root first
root second
root stranger
ip='IP:127.0.0.1'
leaf by_first first "$ip"
leaf by_second second "$ip"
leaf by_stranger stranger "$ip"
leaf run_out first "$ip" -startdate 200101000000Z -enddate 200102000000Z
leaf wrong_name first 'DNS:other.invalid'
cp "$tmp/first.pem" "$tmp/certs/isrg_root_x1.pem"
cp "$tmp/second.pem" "$tmp/certs/isrg_root_x2.pem"
# Like assets/certs: two more files that the check must NOT trust.
cp "$tmp/stranger.pem" "$tmp/certs/isrg_root_ye.pem"
cp "$tmp/stranger.pem" "$tmp/certs/isrg_root_yr.pem"

cat >"$tmp/server.py" <<'PY'
import http.server, os, ssl, sys

cert, key, status, port_file = sys.argv[1:5]


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(int(status))
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass


server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(cert, key)
server.socket = context.wrap_socket(server.socket, server_side=True)
with open(port_file + ".new", "w") as out:
    out.write(str(server.server_address[1]))
os.rename(port_file + ".new", port_file)
server.serve_forever()
PY
serve() { # <leaf> <status>
  python3 -I "$tmp/server.py" "$tmp/$1.pem" "$tmp/$1.key" "$2" "$tmp/$1.$2.port" >/dev/null 2>&1 &
  pids+=("$!")
}
url() { # <leaf> <status>  — waits for the server's port
  local i=0
  while [ ! -s "$tmp/$1.$2.port" ]; do
    i=$((i + 1))
    [ "$i" -lt 200 ] || return 1
    "$real_sleep" 0.05
  done
  printf 'https://127.0.0.1:%s/' "$(cat "$tmp/$1.$2.port")"
}
for s in by_first by_second by_stranger run_out wrong_name; do serve "$s" 200; done
serve by_first 503

run() { # <args...>
  rm -f "$tmp/seen/"*
  out="$(T="$tmp" REAL_CURL="$real_curl" PATH="$tmp/bin:$PATH" bash "$subject" "$@" 2>&1)"
  got=$?
}
calls() { grep -c call "$tmp/seen/calls" 2>/dev/null || echo 0; }
# check <name> <want rc> <want output> <want calls> <args...>
check() {
  local name="$1" want="$2" line="$3" n="$4"
  shift 4
  run "$@"
  if [ "$got" -ne "$want" ] || [ "$out" != "$line" ]; then
    fail "$name - exit $got, output '$out'"
  elif [ "$(calls)" -ne "$n" ]; then
    fail "$name - $(calls) calls, wanted $n"
  else
    echo "  ok    $name"
  fi
}
c='::error::C1:'
check "signed by the first root" 0 'C1: ok' 1 "$(url by_first 200)" "$tmp/certs"
[ "$(grep -cx -- --cacert "$tmp/seen/args")" -eq 1 ] && echo "  ok    one --cacert" || fail "not exactly one --cacert"
if [ -f "$tmp/seen/capath" ] && [ ! -s "$tmp/seen/capath" ]; then echo "  ok    --capath is an empty directory"; else fail "no --capath with an empty directory"; fi
grep -qx -- --connect-timeout "$tmp/seen/args" && grep -qx -- --max-time "$tmp/seen/args" && echo "  ok    time limits" || fail "no time limits"
check "signed by the second root" 0 'C1: ok' 1 "$(url by_second 200)" "$tmp/certs"
check "signed by a stranger" 1 "$c failed" 1 "$(url by_stranger 200)" "$tmp/certs"
check "run out" 1 "$c failed" 1 "$(url run_out 200)" "$tmp/certs"
check "wrong name" 1 "$c failed" 1 "$(url wrong_name 200)" "$tmp/certs"
check "503 is ok: the handshake was good" 0 'C1: ok' 1 "$(url by_first 503)" "$tmp/certs"

free="$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
check "nobody listens" 1 "$c no answer" 3 "https://127.0.0.1:$free/" "$tmp/certs"
[ "$(tr '\n' ' ' <"$tmp/seen/sleeps" 2>/dev/null)" = "20 20 " ] && echo "  ok    waited 20 s twice" || fail "waits differ from 20, 20"

# Of the four real files exactly x1 and x2 are trusted.
if [ -z "${SUBJECT:-}" ]; then
  check "the real roots do not sign a made-up leaf" 1 "$c failed" 1 "$(url by_first 200)"
else
  check "the real roots do not sign a made-up leaf" 1 "$c failed" 1 "$(url by_first 200)" "$real_certs"
fi
{ cat "$real_certs/isrg_root_x1.pem"; echo; cat "$real_certs/isrg_root_x2.pem"; echo; } >"$tmp/want_roots"
cmp -s "$tmp/want_roots" "$tmp/seen/roots" && echo "  ok    trust = isrg_root_x1 + isrg_root_x2" || fail "the trusted roots are not exactly x1 + x2"

# The default address, without a call to it.
export FAKE_ONLY=1
check "default address" 0 'C1: ok' 1
unset FAKE_ONLY
grep -qxF -- 'https://api.beautica.app/api/v1/app/config' "$tmp/seen/args" && echo "  ok    asks the prod API" || fail "wrong default address"

rm "$tmp/certs/isrg_root_x2.pem"
check "a certificate file is missing" 2 "$c a certificate file is missing" 0 "$(url by_first 200)" "$tmp/certs"

[ "$rc" -eq 0 ] || exit 1
echo "SELF-TEST OK: api_certificate_probe_test.sh"
