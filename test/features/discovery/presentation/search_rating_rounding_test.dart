// Phase 767 D2 — no card shows less than the chosen rating. The server keeps the
// average with two decimals and filters on it; the card rounds it to one. For
// every average from 1.00 to 5.00 the REAL rating row of the result cards is
// pumped and its text read.

import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/result_card_text.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/result_rating_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_app.dart';

void main() {
  testWidgets('every average that passes a floor is shown at or above it', (
    tester,
  ) async {
    final ValueNotifier<double> average = ValueNotifier<double>(1);
    addTearDown(average.dispose);
    await tester.pumpApp(
      Scaffold(
        body: ValueListenableBuilder<double>(
          valueListenable: average,
          builder: (_, double rating, _) =>
              ResultRatingRow(rating: rating, reviewCount: 3),
        ),
      ),
    );
    final Finder value = find.byWidgetPredicate(
      (Widget w) => w is Text && w.style == ResultCardText.ratingValue,
    );

    final Map<double, int> passed = <double, int>{};
    final Map<double, String> shownAt = <double, String>{};
    // 1.00 … 5.00, each the same double the JSON number «4.46» decodes to.
    final List<double> averages = <double>[
      for (int h = 100; h <= 500; h++)
        double.parse((h / 100).toStringAsFixed(2)),
    ];
    for (final double rating in averages) {
      average.value = rating;
      await tester.pump();
      final String text = tester.widget<Text>(value).data!;
      shownAt[rating] = text;
      for (final double floor in kSearchRatingFloors) {
        if (rating < floor) continue;
        passed[floor] = (passed[floor] ?? 0) + 1;
        expect(
          double.parse(text.replaceAll(',', '.')),
          greaterThanOrEqualTo(floor),
          reason: 'average $rating passes $floor but the card says $text',
        );
      }
    }

    expect(passed, <double, int>{4: 101, 4.5: 51});
    // D2, accepted: 4.46 reads as 4.5 and is still not in «від 4,5».
    expect(shownAt[4.46], '4,5');
  });
}
