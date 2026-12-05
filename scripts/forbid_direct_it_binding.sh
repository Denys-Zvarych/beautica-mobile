#!/usr/bin/env bash
# Direct integration-binding gate (603 WP5, S8).
#
# THE RULE
# --------
# A flow file `integration_test/*_test.dart` initialises its test binding ONLY
# through `ensureE2eBinding()` (integration_test/support/app_harness.dart).
# The default (no define) is the LIVE `IntegrationTestWidgetsFlutterBinding`,
# so the emulator behaves as before; `--dart-define=E2E_BINDING=fake` selects
# the host fake-clock binding. A flow that calls
# `IntegrationTestWidgetsFlutterBinding.ensureInitialized()` itself pins the
# live binding and makes the host tier throw `Binding is already initialized`.
# Comment lines (`//`, `/*`, `*`) are skipped. Aggregators (`all_tests*.dart`),
# `perf/` and `support/` are out of scope: the rule covers flow files only.
# Why: docs/mobile-phases/phase-603-ci-single-pr-delivery.md § Decision 2 (S8)
#
# Usage:
#   ./scripts/forbid_direct_it_binding.sh              scan integration_test/*_test.dart
#   ./scripts/forbid_direct_it_binding.sh --self-test  prove it fails on a planted violation

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"

# check <root> : exit 1 on a direct init in a flow file under <root>.
check() {
  local root="$1" MATCHES
  MATCHES=$(cd "$root" && grep -aHnE 'IntegrationTestWidgetsFlutterBinding[[:space:]]*\.[[:space:]]*ensureInitialized' integration_test/*_test.dart 2>/dev/null | awk -F: '
    {
      content = $0
      sub(/^[^:]*:[0-9]+:/, "", content)
      trimmed = content
      sub(/^[ \t]*/, "", trimmed)
      if (trimmed !~ /^(\/\/|\/\*|\*)/) print $0
    }
  ') || true
  if [ -n "$MATCHES" ]; then
    echo 'Direct IntegrationTestWidgetsFlutterBinding.ensureInitialized() in a flow file — use ensureE2eBinding() (integration_test/support/app_harness.dart)'
    echo "$MATCHES"
    return 1
  fi
}

if [ "${1:-}" = "--self-test" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  mkdir -p "$tmp/integration_test/perf"
  printf '%s\n' \
    "// IntegrationTestWidgetsFlutterBinding.ensureInitialized() in a comment" \
    "void main() { ensureE2eBinding(); }" \
    > "$tmp/integration_test/clean_flow_test.dart"
  printf '%s\n' \
    "void main() { IntegrationTestWidgetsFlutterBinding.ensureInitialized(); }" \
    > "$tmp/integration_test/all_tests.dart"
  cp "$tmp/integration_test/all_tests.dart" "$tmp/integration_test/perf/p_test.dart"
  if ! check "$tmp" >/dev/null; then
    echo "SELF-TEST FAIL: comment/aggregator/perf flagged" >&2; exit 1
  fi
  printf '%s\n' \
    "void main() {" \
    "  IntegrationTestWidgetsFlutterBinding.ensureInitialized();" \
    "}" \
    > "$tmp/integration_test/bad_flow_test.dart"
  if check "$tmp" >/dev/null; then
    echo "SELF-TEST FAIL: planted direct init not rejected" >&2; exit 1
  fi
  n="$(check "$tmp" | grep -c 'bad_flow_test.dart' || true)"
  if [ "$n" -ne 1 ]; then
    echo "SELF-TEST FAIL: expected exactly 1 flagged line, got $n" >&2; exit 1
  fi
  echo "SELF-TEST OK: $(basename "$0")"
  exit 0
fi

if check "$repo"; then
  echo "forbid_direct_it_binding: OK"
else
  exit 1
fi
