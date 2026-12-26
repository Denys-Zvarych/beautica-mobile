/// Plural forms of the labels that count services (MAS-67).
library;

import 'package:flutter/widgets.dart';

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uk — the service count agrees with the number', () {
    final l10n = lookupAppLocalizations(const Locale('uk'));
    const words = {
      1: 'послуга',
      2: 'послуги',
      5: 'послуг',
      11: 'послуг',
      21: 'послуга',
      22: 'послуги',
    };

    for (final MapEntry(key: n, value: word) in words.entries) {
      expect(
        l10n.servicesCategorySectionSemantics('Брови', n),
        'Категорія Брови, $n $word',
      );
      expect(
        l10n.masterProfileCategorySemantics('Брови', n),
        'Категорія Брови, $n $word. Перейти до списку',
      );
      expect(
        l10n.publicMasterProfileCategorySemantics('Брови', n),
        'Категорія Брови, $n $word',
      );
      expect(
        l10n.salonServiceCategoryHeaderSemanticLabel('Брови', n, 'згорнуто'),
        'Брови, $n $word, згорнуто',
      );
      expect(l10n.searchServicesFilterChip(n), '$n $word');
      // Accusative after «щонайбільше»: «послугу» for one.
      final accusative = word == 'послуга' ? 'послугу' : word;
      expect(
        l10n.bookingMaxServicesReached(n),
        'Можна обрати щонайбільше $n $accusative за один візит.',
      );
    }
  });

  test('en — singular only for one', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    for (final n in const [1, 2, 5, 11, 21, 22]) {
      final word = n == 1 ? 'service' : 'services';
      expect(
        l10n.servicesCategorySectionSemantics('Brows', n),
        'Category Brows, $n $word',
      );
      expect(
        l10n.masterProfileCategorySemantics('Brows', n),
        'Category Brows, $n $word. Go to list',
      );
      expect(
        l10n.publicMasterProfileCategorySemantics('Brows', n),
        'Category Brows, $n $word',
      );
      expect(
        l10n.salonServiceCategoryHeaderSemanticLabel('Brows', n, 'collapsed'),
        'Brows, $n $word, collapsed',
      );
      expect(l10n.searchServicesFilterChip(n), '$n $word');
      expect(
        l10n.bookingMaxServicesReached(n),
        'You can pick at most $n $word per visit.',
      );
    }
  });
}
