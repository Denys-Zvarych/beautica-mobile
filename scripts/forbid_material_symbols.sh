#!/usr/bin/env bash
# DC-F gate — the `material_symbols_icons` package is gone (icons are SVG
# AppIcons). Fails if it returns as a pubspec.yaml dependency or is imported
# from lib/, test/ or integration_test/. Comment lines are ignored.
#
# Usage:
#   ./scripts/forbid_material_symbols.sh              scan the repo
#   ./scripts/forbid_material_symbols.sh --self-test  prove it fails on planted violations

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"

# strip_comments : read grep -n output (path:line:content) on stdin, drop
# lines whose first non-whitespace is `//`, `/*`, `*` or `#`.
strip_comments() {
  awk '
    {
      content = $0
      sub(/^[^:]*:[0-9]+:/, "", content)
      trimmed = content
      sub(/^[ \t]*/, "", trimmed)
      if (trimmed !~ /^(\/\/|\/\*|\*|#)/) print $0
    }
  '
}

# check <root> : exit 1 on a pubspec dependency or import under <root>.
check() {
  local root="$1" MATCHES="" PUB="" IMPORTS="" dirs="" d
  if [ -f "$root/pubspec.yaml" ]; then
    PUB=$(cd "$root" && grep -nE '^[[:space:]]*material_symbols_icons[[:space:]]*:' pubspec.yaml 2>/dev/null | sed 's/^/pubspec.yaml:/' | strip_comments) || true
  fi
  for d in lib test integration_test; do
    [ -d "$root/$d" ] && dirs="$dirs $d"
  done
  if [ -n "$dirs" ]; then
    # shellcheck disable=SC2086
    IMPORTS=$(cd "$root" && grep -arnE 'package:material_symbols_icons' $dirs 2>/dev/null | strip_comments) || true
  fi
  MATCHES="$PUB"
  if [ -n "$IMPORTS" ]; then
    MATCHES="${MATCHES:+$MATCHES
}$IMPORTS"
  fi
  if [ -n "$MATCHES" ]; then
    echo "material_symbols_icons is forbidden (dependency or import) — use AppIcon SVG assets"
    echo "$MATCHES"
    return 1
  fi
}

if [ "${1:-}" = "--self-test" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  mkdir -p "$tmp/lib/x" "$tmp/test" "$tmp/integration_test"
  printf '%s\n' "dependencies:" "  # material_symbols_icons: ^4.0.0" "  flutter:" "    sdk: flutter" > "$tmp/pubspec.yaml"
  printf '%s\n' "// import 'package:material_symbols_icons/symbols.dart';" "final a = 1;" > "$tmp/lib/x/clean.dart"
  if ! check "$tmp" >/dev/null; then
    echo "SELF-TEST FAIL: commented-out lines flagged" >&2; exit 1
  fi
  printf '%s\n' "dependencies:" "  material_symbols_icons: ^4.0.0" > "$tmp/pubspec.yaml"
  printf '%s\n' "import 'package:material_symbols_icons/symbols.dart';" > "$tmp/lib/x/bad.dart"
  printf '%s\n' "import 'package:material_symbols_icons/symbols.dart';" > "$tmp/test/bad_test.dart"
  printf '%s\n' "import 'package:material_symbols_icons/symbols.dart';" > "$tmp/integration_test/bad_flow_test.dart"
  if check "$tmp" >/dev/null; then
    echo "SELF-TEST FAIL: planted violations not rejected" >&2; exit 1
  fi
  n="$(check "$tmp" | grep -c -E '^(pubspec.yaml|lib/|test/|integration_test/)' || true)"
  if [ "$n" -ne 4 ]; then
    echo "SELF-TEST FAIL: expected exactly 4 flagged lines, got $n" >&2; exit 1
  fi
  echo "SELF-TEST OK: $(basename "$0")"
  exit 0
fi

if check "$repo"; then
  echo "forbid_material_symbols: OK"
else
  exit 1
fi
