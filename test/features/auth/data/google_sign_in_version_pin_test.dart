// M681 D3 — ledger: the sign-in fix leans on a repeat `initialize` overwriting
// the nonce, which the package calls undefined behaviour. Any bump of these
// packages must be re-verified on a device before the pin moves.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const Map<String, String> _pins = <String, String>{
  'google_sign_in': '7.2.0',
  'google_sign_in_android': '7.2.11',
  'google_sign_in_ios': '6.3.8',
  'google_sign_in_platform_interface': '3.1.0',
};

void main() {
  final String lock = File('pubspec.lock').readAsStringSync();

  for (final MapEntry<String, String> pin in _pins.entries) {
    test('${pin.key} is resolved at ${pin.value}', () {
      // The package's own block: its header up to the next two-space key.
      final RegExpMatch? block = RegExp(
        '^  ${pin.key}:\n((?:    .*\n)+)',
        multiLine: true,
      ).firstMatch(lock);
      expect(block, isNotNull, reason: '${pin.key} missing from pubspec.lock');
      final String? version = RegExp(
        r'^    version: "([^"]+)"',
        multiLine: true,
      ).firstMatch(block!.group(1)!)?.group(1);
      expect(
        version,
        pin.value,
        reason:
            '${pin.key}: re-verify re-initialize-with-nonce on a real device '
            '(M681 D1, manual rows) and M698 A1 + A2 (refusal / dismissal '
            'texts), then update the pin',
      );
    });
  }
}
