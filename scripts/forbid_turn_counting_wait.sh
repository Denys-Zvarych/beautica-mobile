#!/usr/bin/env bash
# Turn-counting wait guard (phase 692 D6.5).
#
# Refuses, in `test/**` and `integration_test/**`, a counted loop whose body
# waits by turns: a C-style counted `for`, or a `while` with a counter, whose
# body uses `pump()`, `Duration.zero` or `pumpEventQueue`. A slow machine
# spends the turns before the work lands. Wait for a CONDITION instead
# (`until` / `pumpUntilReal` in test/helpers/until.dart).
#
# Existing sites are counted per file in scripts/.turn_counting_wait_allow
# (`<path> <count>`). A count may only shrink: more sites than listed is red,
# and so is fewer (lower or delete the line, so the room cannot be reused).
#
# Not seen: recursive helpers, `do`/`while`, `Iterable.generate` and a single
# `pumpEventQueue()`; review covers those.
#
# TURN_WAIT_ROOT / TURN_WAIT_ALLOW override the tree and the list (self-test).
# Self-test:  ./scripts/forbid_turn_counting_wait.sh --self-test
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
self="$here/$(basename "$0")"
root="${TURN_WAIT_ROOT:-$here/..}"
allow="${TURN_WAIT_ALLOW:-$here/.turn_counting_wait_allow}"

# Prints `<path>:<line>:<loop keyword>` for every offending loop in the files.
scan() {
  perl -e '
    for my $file (@ARGV) {
      open my $fh, "<", $file or die "cannot read $file: $!\n";
      local $/; my $src = <$fh>; close $fh;
      $src = "" unless defined $src;
      # Blank out strings and comments, keeping the newlines (line numbers).
      $src =~ s{
        ( \x27{3}.*?\x27{3} | "{3}.*?"{3}
        | \x27(?:\\.|[^\x27\\\n])*\x27 | "(?:\\.|[^"\\\n])*"
        | //[^\n]* | /\*.*?\*/ )
      }{ my $m = $1; $m =~ s/[^\n]//g; " $m" }gsex;
      my $n = length $src;
      # Index just past the bracket closing the one at $i.
      my $close = sub {
        my ($i, $o, $c) = @_; my $d = 0;
        for (; $i < $n; $i++) {
          my $ch = substr($src, $i, 1);
          if ($ch eq $o) { $d++ } elsif ($ch eq $c) { return $i + 1 unless --$d }
        }
        return $n;
      };
      while ($src =~ /\b(for|while)\s*\(/g) {
        my ($kw, $at, $open) = ($1, $-[0], $+[0] - 1);
        my $resume = pos($src);
        my $end = $close->($open, "(", ")");
        my $head = substr($src, $open + 1, $end - $open - 2);
        my $b = $end;
        $b++ while $b < $n && substr($src, $b, 1) =~ /\s/;
        my $body;
        if (substr($src, $b, 1) eq "{") {
          $body = substr($src, $b, $close->($b, "{", "}") - $b);
        } else {
          my $semi = index($src, ";", $b);
          $body = substr($src, $b, ($semi < 0 ? $n : $semi + 1) - $b);
        }
        my $counted = 0;
        if ($kw eq "for") {
          $counted = $head =~ /;[^;]*;.*(?:\+\+|--|\+=|-=|\b(\w+)\s*=\s*\1\s*[+-])/s;
        } else {
          # A counter is a name that the loop both steps and compares.
          my $loop = "$head\n$body";
          my %step;
          $step{$1} = 1 while $loop =~ /\b(\w+)\s*(?:\+\+|--|\+=|-=)/g;
          $step{$1} = 1 while $loop =~ /(?:\+\+|--)\s*(\w+)/g;
          $step{$1} = 1 while $loop =~ /\b(\w+)\s*=\s*\1\s*[+-]/g;
          for my $v (keys %step) {
            $counted = 1 if $loop =~ /\b\Q$v\E\b\s*(?:\+\+|--)?\s*[<>]/
              || $loop =~ /[<>]=?\s*(?:\+\+|--)?\s*\b\Q$v\E\b/;
          }
        }
        if ($counted
            && $body =~ /\bpump\s*\(\s*\)|\bDuration\s*\.\s*zero\b|\bpumpEventQueue\b/) {
          my $line = 1 + (substr($src, 0, $at) =~ tr/\n//);
          print "$file:$line:$kw\n";
        }
        pos($src) = $resume;
      }
    }
  ' "$@"
}

# check <tree root> <count list>: 0 clean, 1 a count differs from the list.
check() {
  (
    cd "$1"
    files=()
    while IFS= read -r f; do files+=("$f"); done < <(
      for d in test integration_test; do
        [ -d "$d" ] && find "$d" -type f -name '*.dart'
      done | sort
    )
    [ "${#files[@]}" -eq 0 ] && { echo "forbid_turn_counting_wait: no Dart test files under $1" >&2; exit 1; }
    hits="$(scan "${files[@]}")"
    printf '%s\n' "$hits" | awk -F: -v list="$2" '
      BEGIN {
        while ((getline row < list) > 0) {
          sub(/#.*/, "", row)
          if (split(row, f, /[[:space:]]+/) >= 2) allowed[f[1]] = f[2] + 0
        }
      }
      $1 != "" { found[$1]++; lines[$1] = lines[$1] "    " $0 "\n" }
      END {
        for (p in found) if (found[p] > allowed[p] + 0) {
          printf "NEW turn-counting wait in %s: %d site(s), %d allowed.\n%s", p, found[p], allowed[p] + 0, lines[p]
          printf "    Wait for a condition: until / pumpUntilReal (test/helpers/until.dart).\n"
          bad = 1
        }
        for (p in allowed) if (found[p] + 0 < allowed[p]) {
          printf "STALE count for %s: %d listed, %d found. Lower or delete its line in the list.\n", p, allowed[p], found[p] + 0
          bad = 1
        }
        exit bad + 0
      }'
  )
}

if [ "${1:-}" = "--self-test" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  mkdir -p "$tmp/test"
  cat > "$tmp/test/bad_test.dart" <<'DART'
for (var i = 0; i < 50 && !done; i++) {
  await tester.pump();
}
for (int i = 0; i < 9; i += 1) await Future<void>.delayed(Duration.zero);
var n = 0;
while (!done && n++ < 20) {
  await pumpEventQueue();
}
var m = 0;
while (!done) {
  if (++m > 100) fail('gave up');
  await tester.pump();
}
for (var i = 0; i < 9; i = i + 1) await tester.pump();
var k = 0;
while (k < 20) {
  k = k + 1;
  await tester.pump();
}
DART
  cat > "$tmp/test/good_test.dart" <<'DART'
// for (var i = 0; i < 5; i++) await tester.pump();
final s = 'for (var i = 0; i < 5; i++) { await tester.pump(); }';
while (!done()) {
  await tester.pump();
}
for (final k in keys) {
  await tester.pump();
}
for (var i = 0; i < 5; i++) {
  await tester.pumpWidget(build(i));
  await tester.pump(const Duration(milliseconds: 100));
}
for (var i = 0; i < 5; i++) {
  total += i;
}
await pumpEventQueue();
DART
  : > "$tmp/allow"
  out="$(check "$tmp" "$tmp/allow" 2>&1)" && { echo "SELF-TEST FAIL: planted sites passed"; exit 1; }
  got="$(printf '%s\n' "$out" | grep -E '^    test/' | sed 's/^ *//' | tr '\n' ' ')"
  want='test/bad_test.dart:1:for test/bad_test.dart:4:for test/bad_test.dart:6:while test/bad_test.dart:10:while test/bad_test.dart:14:for test/bad_test.dart:16:while '
  [ "$got" = "$want" ] || { echo "SELF-TEST FAIL: flagged [$got], want [$want]"; exit 1; }
  echo "test/bad_test.dart 6" > "$tmp/allow"
  check "$tmp" "$tmp/allow" >/dev/null || { echo "SELF-TEST FAIL: listed count is not accepted"; exit 1; }
  echo "test/bad_test.dart 5" > "$tmp/allow"
  check "$tmp" "$tmp/allow" >/dev/null && { echo "SELF-TEST FAIL: growth past the listed count passed"; exit 1; }
  echo "test/bad_test.dart 7" > "$tmp/allow"
  check "$tmp" "$tmp/allow" >/dev/null && { echo "SELF-TEST FAIL: stale count passed"; exit 1; }
  printf 'test/bad_test.dart 6\ntest/gone_test.dart 1\n' > "$tmp/allow"
  check "$tmp" "$tmp/allow" >/dev/null && { echo "SELF-TEST FAIL: a deleted file kept its count"; exit 1; }
  TURN_WAIT_ROOT="$tmp" TURN_WAIT_ALLOW="$tmp/allow" bash "$self" >/dev/null && { echo "SELF-TEST FAIL: normal mode passed a stale list"; exit 1; }
  echo "SELF-TEST OK: forbid_turn_counting_wait.sh"
  exit 0
fi

check "$root" "$allow"
