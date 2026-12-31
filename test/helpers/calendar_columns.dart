// Each weekday letter sits over its day column (phase 778 D8).

import 'package:beautica_mobile/shared/widgets/calendar_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Compares the seven captions of the one [CalendarWeekdayBar] on the page with
/// the seven distinct column centres of the day cells under it.
void expectWeekdayLettersOverColumns(WidgetTester tester) {
  final Finder letters = find.descendant(
    of: find.byType(CalendarWeekdayBar),
    matching: find.byType(Text),
  );
  final List<double> letterX = <double>[
    for (int i = 0; i < 7; i++) tester.getCenter(letters.at(i)).dx,
  ];
  final Set<double> cellX = <double>{
    for (int day = 1; day <= 31; day++)
      for (final Element e
          in find.byKey(Key('booking-calendar-day-$day')).evaluate())
        double.parse(
          tester
              .getCenter(find.byElementPredicate((x) => x == e))
              .dx
              .toStringAsFixed(1),
        ),
  };
  final List<double> columns = cellX.toList()..sort();
  expect(columns, hasLength(7));
  for (int i = 0; i < 7; i++) {
    expect(letterX[i], closeTo(columns[i], 0.5), reason: 'column $i');
  }
}
