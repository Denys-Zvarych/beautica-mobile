// Phase 608 — goldens for the «Вільні години» card (the picture that is
// shared) and its editing preview with the «×» badges.
//
// Self-referential tripwire (generated from the current build), NOT acceptance
// evidence: acceptance is the user's approval of the running app and the
// approved preview `docs/signup-designs/FreeSlotsTodayEntry/`.
//
// Cells: one day / a 3-day range / 3 dense days that all fit (shrunk chips) / 3 days too dense for the floor (the «+ ще N» chip) / the
// editing preview. Matrix 360×1.0, 320×1.0, 320×1.3.

import 'package:alchemist/alchemist.dart' show PumpWidget;
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_post_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/golden_pump.dart';

List<String> _times(int n, {int from = 9}) => <String>[
  for (int i = 0; i < n; i++)
    '${(from + i ~/ 2).toString().padLeft(2, '0')}:${i.isEven ? '00' : '30'}',
];

FreeHoursCardDay _day(int offset, String header, List<String> times) =>
    FreeHoursCardDay(
      day: DateTime(2026, 12, 5 + offset),
      header: header,
      times: times,
    );

/// The card is fixed 9:16; give it a 9:16 box at the cell's width.
Widget _card(
  double width,
  List<FreeHoursCardDay> days, {
  bool editing = false,
}) => SizedBox(
  width: width,
  height: width * 16 / 9,
  child: FreeHoursPostCard(
    days: days,
    editing: editing,
    onRemoveTime: editing ? (DateTime _, String _) {} : null,
  ),
);

/// Default pump + the card's background image decoded before capture.
PumpWidget _pump(double width) {
  final PumpWidget base = goldenPumpWidget(width: width);
  return (WidgetTester tester, Widget w) async {
    await base(tester, w);
    final BuildContext ctx = tester.element(find.byType(FreeHoursPostCard));
    await tester.runAsync(() => precacheImage(kFreeHoursBackground, ctx));
    await tester.pumpAndSettle();
  };
}

void main() {
  const List<(double, double)> matrix = <(double, double)>[
    (360, 1.0),
    (320, 1.0),
    (320, 1.3),
  ];

  final Map<String, List<FreeHoursCardDay>> scenes =
      <String, List<FreeHoursCardDay>>{
        'one_day': <FreeHoursCardDay>[
          _day(0, 'Сьогодні, 5 грудня', _times(6, from: 14)),
        ],
        'range_3_days': <FreeHoursCardDay>[
          _day(0, 'Сьогодні, 5 грудня', _times(4, from: 14)),
          _day(1, 'Завтра, 6 грудня', _times(6, from: 10)),
          _day(2, 'Понеділок, 7 грудня', _times(3, from: 12)),
        ],
        'dense_3_days_all': <FreeHoursCardDay>[
          _day(0, 'Сьогодні, 5 грудня', _times(18, from: 9)),
          _day(1, 'Завтра, 6 грудня', _times(18, from: 9)),
          _day(2, 'Понеділок, 7 грудня', _times(18, from: 9)),
        ],
        'dense_3_days_more': <FreeHoursCardDay>[
          _day(0, 'Сьогодні, 5 грудня', _times(30, from: 9)),
          _day(1, 'Завтра, 6 грудня', _times(30, from: 9)),
          _day(2, 'Понеділок, 7 грудня', _times(30, from: 9)),
        ],
      };

  for (final (double width, double scale) in matrix) {
    final String suffix = widthScaleSuffix(width, scale);
    for (final MapEntry<String, List<FreeHoursCardDay>> e in scenes.entries) {
      goldenTest(
        'free_hours_post_card ${e.key} $suffix',
        fileName: 'free_hours_post_card_${e.key}_$suffix',
        constraints: BoxConstraints.tight(Size(width, width * 16 / 9)),
        textScaleFactor: scale,
        pumpWidget: _pump(width),
        builder: () => _card(width, e.value),
      );
    }
    goldenTest(
      'free_hours_post_card editing $suffix',
      fileName: 'free_hours_post_card_editing_$suffix',
      constraints: BoxConstraints.tight(Size(width, width * 16 / 9)),
      textScaleFactor: scale,
      pumpWidget: _pump(width),
      builder: () => _card(width, scenes['range_3_days']!, editing: true),
    );
  }
}
