// REV-48 — the one formatter of an average rating (phase 783 D6).

import 'package:flutter_test/flutter_test.dart';

import 'package:beautica_mobile/shared/formatters/rating_text.dart';

void main() {
  /// 1.00 to 5.00 in steps of 0.01.
  final List<double> ratings = <double>[
    for (int i = 100; i <= 500; i++) i / 100,
  ];

  test('uk — the digits of toStringAsFixed(1) with a comma', () {
    for (final double r in ratings) {
      expect(
        ratingText(r, 'uk'),
        r.toStringAsFixed(1).replaceAll('.', ','),
        reason: '$r',
      );
    }
  });

  test('en — the digits of toStringAsFixed(1) with a dot', () {
    for (final double r in ratings) {
      expect(ratingText(r, 'en'), r.toStringAsFixed(1), reason: '$r');
    }
  });

  test('an unknown locale keeps the dot', () {
    expect(ratingText(4.45, 'zz'), 4.45.toStringAsFixed(1));
  });

  test('a comma and one decimal for a whole number', () {
    expect(ratingText(4, 'uk'), '4,0');
    expect(ratingText(5, 'uk'), '5,0');
  });
}
