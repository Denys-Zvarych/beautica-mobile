// Phase 759 — the promoted [ResultRatingRow].

import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/result_rating_row.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

void main() {
  Future<void> pump(WidgetTester tester, double? rating, int? count) =>
      tester.pumpApp(
        Scaffold(
          body: ResultRatingRow(rating: rating, reviewCount: count),
        ),
      );

  testWidgets('star, one-decimal rating and the review count', (tester) async {
    await pump(tester, 4.46, 12);
    expect(find.byType(AppIcon), findsOneWidget);
    expect(find.text('4.5'), findsOneWidget);
    expect(find.text(_l10n.searchResultReviewCount(12)), findsOneWidget);
  });

  for (final (double? rating, int? count) in <(double?, int?)>[
    (null, 5),
    (0, 5),
    (4.8, 0),
    (4.8, null),
  ]) {
    testWidgets('no reviews for rating $rating / count $count', (tester) async {
      await pump(tester, rating, count);
      expect(find.text(_l10n.searchResultNoReviews), findsOneWidget);
      expect(find.byType(AppIcon), findsNothing);
    });
  }
}
