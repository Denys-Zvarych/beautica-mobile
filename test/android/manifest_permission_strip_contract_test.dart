/// USE_BIOMETRIC / USE_FINGERPRINT arrive via androidx.biometric
/// (google_sign_in_android -> androidx.credentials). The app has no biometric
/// feature, so the source manifest strips them; the release permission set is
/// pinned by android/release-permissions.allow.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _manifestPath = 'android/app/src/main/AndroidManifest.xml';
const List<String> _stripped = <String>['USE_BIOMETRIC', 'USE_FINGERPRINT'];

/// One entry per permission that is not stripped by exactly one live tag.
List<String> _stripViolations(String xml) {
  final Iterable<String> tags = RegExp(r'<uses-permission\b[^>]*>')
      .allMatches(xml.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ''))
      .map((RegExpMatch m) => m.group(0)!);
  return <String>[
    for (final String p in _stripped)
      if (tags
              .where((t) => t.contains('android:name="android.permission.$p"'))
              .where((t) => t.contains('tools:node="remove"'))
              .length !=
          1)
        p,
  ];
}

void main() {
  late String manifest;

  setUpAll(() => manifest = File(_manifestPath).readAsStringSync());

  test('USE_BIOMETRIC and USE_FINGERPRINT are stripped', () {
    expect(_stripViolations(manifest), isEmpty);
  });

  for (final String p in _stripped) {
    test('detector reports $p when its strip is commented out', () {
      final String line = manifest
          .split('\n')
          .firstWhere((String l) => l.contains('permission.$p"'));
      final String mutated = manifest.replaceFirst(line, '<!-- $line -->');
      expect(_stripViolations(mutated), <String>[p]);
    });
  }
}
