// Phase 667 — validateMasterInstagram (promoted out of ContactsEditScreen).

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/shared/validators/master_instagram_validator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final AppLocalizations l10n = AppLocalizationsUk();

  group('validateMasterInstagram', () {
    test('null, empty and whitespace are valid (optional)', () {
      expect(validateMasterInstagram(null, l10n), isNull);
      expect(validateMasterInstagram('', l10n), isNull);
      expect(validateMasterInstagram('   ', l10n), isNull);
    });

    test('handle, @handle and instagram.com URLs are valid', () {
      for (final String v in <String>[
        '@handle',
        'handle',
        'https://instagram.com/x',
        'https://www.instagram.com/a/b',
        '  @handle  ',
      ]) {
        expect(validateMasterInstagram(v, l10n), isNull, reason: v);
      }
    });

    test('31-char handle, http://, other host, spaces are rejected', () {
      for (final String v in <String>[
        'a' * 31,
        'http://instagram.com/x',
        'https://example.com/x',
        'bad handle',
      ]) {
        expect(
          validateMasterInstagram(v, l10n),
          l10n.masterEditInstagramError,
          reason: v,
        );
      }
    });

    test('a 30-char handle is valid (boundary)', () {
      expect(validateMasterInstagram('a' * 30, l10n), isNull);
    });
  });

  group('normalizeMasterInstagram', () {
    test('strips ONE leading @ and trims', () {
      expect(normalizeMasterInstagram('@iryna_test'), 'iryna_test');
      expect(normalizeMasterInstagram('  @iryna_test  '), 'iryna_test');
      expect(normalizeMasterInstagram('@@x'), '@x');
    });

    test('leaves a plain handle, a URL, empty and null untouched', () {
      expect(normalizeMasterInstagram('iryna_test'), 'iryna_test');
      expect(
        normalizeMasterInstagram('https://instagram.com/x'),
        'https://instagram.com/x',
      );
      expect(normalizeMasterInstagram(''), '');
      expect(normalizeMasterInstagram(null), '');
    });
  });
}
