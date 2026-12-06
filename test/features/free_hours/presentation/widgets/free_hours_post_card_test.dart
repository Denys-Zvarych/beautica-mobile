// Phase 608 — the card: `editing:false` is the exported picture (no «×», no
// master name or link text); `editing:true` carries the «×» badges.

import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_post_card.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

final DateTime _d1 = DateTime(2026, 12, 5);
final DateTime _d2 = DateTime(2026, 12, 6);

List<FreeHoursCardDay> _days() => <FreeHoursCardDay>[
  FreeHoursCardDay(
    day: _d1,
    header: 'Сьогодні, 5 грудня',
    times: const <String>['16:00', '17:00'],
  ),
  FreeHoursCardDay(
    day: _d2,
    header: 'Завтра, 6 грудня',
    times: const <String>['10:00', '10:30', '11:00'],
  ),
];

AppLocalizations l10n(WidgetTester t) =>
    AppLocalizations.of(t.element(find.byType(FreeHoursPostCard)));

void main() {
  testWidgets('export card (editing:false): headline, dates line, every time, '
      'NO «×», no master name, no link text', (tester) async {
    await tester.pumpApp(
      SizedBox(
        width: 360,
        height: 450,
        child: FreeHoursPostCard(days: _days(), datesLine: '5–6 грудня'),
      ),
      width: 360,
    );
    expect(find.text(l10n(tester).freeHoursTitle), findsOneWidget);
    // i18n-finder-ok: caller-supplied data, not UI copy
    expect(find.text('5–6 грудня'), findsOneWidget);
    // i18n-finder-ok: caller-supplied data, not UI copy
    expect(find.text('Сьогодні, 5 грудня'), findsOneWidget);
    for (final String t in <String>[
      '16:00',
      '17:00',
      '10:00',
      '10:30',
      '11:00',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.byKey(freeHoursRemoveTimeKey(_d1, '16:00')), findsNothing);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    // Nothing master-specific / no link on the picture (A5): only the brand
    // wordmark and the app's own copy are text.
    expect(find.textContaining('beautica.app'), findsNothing);
    expect(find.textContaining('/book/'), findsNothing);
    // i18n-finder-ok: caller-supplied data, not UI copy
    expect(find.text('Олена Коваль'), findsNothing);
  });

  testWidgets('editing card: a «×» per time; tap reports (day, time)', (
    tester,
  ) async {
    final List<(DateTime, String)> removed = <(DateTime, String)>[];
    await tester.pumpApp(
      SizedBox(
        width: 360,
        height: 450,
        child: FreeHoursPostCard(
          days: _days(),
          datesLine: '5–6 грудня',
          editing: true,
          onRemoveTime: (DateTime d, String t) => removed.add((d, t)),
        ),
      ),
      width: 360,
    );
    expect(find.byKey(freeHoursRemoveTimeKey(_d2, '10:30')), findsOneWidget);
    await tester.tap(find.byKey(freeHoursRemoveTimeKey(_d2, '10:30')));
    await tester.pump();
    expect(removed, <(DateTime, String)>[(_d2, '10:30')]);
  });

  testWidgets('no days → the pick-a-day hint instead of a grid', (
    tester,
  ) async {
    await tester.pumpApp(
      const SizedBox(
        width: 360,
        height: 450,
        child: FreeHoursPostCard(
          days: <FreeHoursCardDay>[],
          datesLine: '',
          editing: true,
        ),
      ),
      width: 360,
    );
    expect(find.text(l10n(tester).freeHoursPickDayHint), findsOneWidget);
  });

  testWidgets('system text scale ×1.3 does not change the card text sizes', (
    tester,
  ) async {
    Future<(Size, Size)> sizesAt(double scale) async {
      await tester.pumpApp(
        SizedBox(
          width: 360,
          height: 450,
          child: FreeHoursPostCard(days: _days(), datesLine: '5–6 грудня'),
        ),
        width: 360,
        textScaleFactor: scale,
      );
      return (
        tester.getSize(find.text(l10n(tester).freeHoursTitle)),
        tester.getSize(find.text('16:00')),
      );
    }

    final (Size title1, Size chip1) = await sizesAt(1.0);
    final (Size title13, Size chip13) = await sizesAt(1.3);
    expect(title13, title1);
    expect(chip13, chip1);
  });
}
