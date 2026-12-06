// Phase 608 — the card: `editing:false` is the exported picture (no «×», no
// master name or link text); `editing:true` carries the «×» badges.

import 'package:beautica_mobile/features/free_hours/domain/free_hours_card_fit.dart';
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
  testWidgets('the card is a 9:16 Story picture', (tester) async {
    await tester.pumpApp(
      SizedBox(
        width: 360,
        height: 900,
        child: FreeHoursPostCard(days: _days()),
      ),
      width: 360,
    );
    final Size picture = tester.getSize(
      find
          .descendant(
            of: find.byType(FreeHoursPostCard),
            matching: find.byType(FittedBox),
          )
          .first,
    );
    expect(picture.width / picture.height, closeTo(9 / 16, 0.001));
    expect(
      kFreeHoursDesignWidth / kFreeHoursDesignHeight,
      closeTo(9 / 16, 0.0001),
    );
  });

  testWidgets('export card (editing:false): headline, every time, '
      'NO «×», no master name, no link text', (tester) async {
    await tester.pumpApp(
      SizedBox(
        width: 360,
        height: 640,
        child: FreeHoursPostCard(days: _days()),
      ),
      width: 360,
    );
    expect(find.text(l10n(tester).freeHoursTitle), findsOneWidget);
    // The dates line under the title is gone: each day has its own header.
    // i18n-finder-ok: caller-supplied data, not UI copy
    expect(find.text('5–6 грудня'), findsNothing);
    expect(find.textContaining('грудня'), findsNWidgets(2));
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
        height: 640,
        child: FreeHoursPostCard(
          days: _days(),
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
        height: 640,
        child: FreeHoursPostCard(days: <FreeHoursCardDay>[], editing: true),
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
          height: 640,
          child: FreeHoursPostCard(days: _days()),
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

  testWidgets('4 days (2 × 18 times + 2 empty) '
      'do not overflow the card', (tester) async {
    final List<String> times = <String>[
      for (int i = 0; i < 18; i++)
        '${(9 + i ~/ 2).toString().padLeft(2, '0')}:${i.isEven ? '00' : '30'}',
    ];
    final List<FreeHoursCardDay> days = <FreeHoursCardDay>[
      FreeHoursCardDay(
        day: DateTime(2026, 12, 7),
        header: 'Завтра, 7 грудня',
        times: times,
      ),
      FreeHoursCardDay(
        day: DateTime(2027, 1, 13),
        header: 'Середа, 13 січня',
        times: times,
      ),
      FreeHoursCardDay(
        day: DateTime(2027, 2, 24),
        header: 'Середа, 24 лютого',
        times: const <String>[],
      ),
      FreeHoursCardDay(
        day: DateTime(2027, 3, 17),
        header: 'Середа, 17 березня',
        times: const <String>[],
      ),
    ];
    await tester.pumpApp(
      SizedBox(
        width: 320,
        height: 400,
        child: FreeHoursPostCard(
          days: days,
          editing: true,
          onRemoveTime: (DateTime d, String t) {},
        ),
      ),
      width: 320,
    );
    expect(tester.takeException(), isNull);
    // i18n-finder-ok: caller-supplied data, not UI copy
    expect(find.text('Середа, 24 лютого'), findsOneWidget);
    // i18n-finder-ok: caller-supplied data, not UI copy
    expect(find.text('Середа, 17 березня'), findsOneWidget);
    // Every time is drawn (the last of each 18) and nothing is cut to «+ ще N».
    expect(find.text('17:30'), findsNWidgets(2));
    expect(find.text(l10n(tester).freeHoursMore(1)), findsNothing);
    expect(find.textContaining('+ '), findsNothing);
  });

  group('salon master name (phase 610, GST-D17)', () {
    testWidgets('no name by default: no name line, the title stays alone', (
      tester,
    ) async {
      await tester.pumpApp(
        SizedBox(
          width: 360,
          height: 640,
          child: FreeHoursPostCard(days: _days()),
        ),
        width: 360,
      );
      expect(find.byKey(freeHoursMasterNameKey), findsNothing);
    });

    testWidgets('a name is one non-scaling ellipsised line directly under the '
        'title', (tester) async {
      await tester.pumpApp(
        SizedBox(
          width: 360,
          height: 640,
          child: FreeHoursPostCard(
            days: _days(),
            masterName: 'Олександра-Вікторія Коваленко-Шевченко-Мартинюк',
          ),
        ),
        width: 360,
      );
      final Finder nameFinder = find.byKey(freeHoursMasterNameKey);
      expect(nameFinder, findsOneWidget);
      final Text name = tester.widget<Text>(nameFinder);
      expect(name.maxLines, 1);
      expect(name.overflow, TextOverflow.ellipsis);
      expect(name.textScaler, TextScaler.noScaling);
      final Finder title = find.text(l10n(tester).freeHoursTitle);
      expect(
        tester.getTopLeft(nameFinder).dy,
        greaterThan(tester.getBottomLeft(title).dy),
      );
      // Same left edge as the title.
      expect(
        tester.getTopLeft(nameFinder).dx,
        closeTo(tester.getTopLeft(title).dx, 0.01),
      );
      // Every time is still drawn: the name only shrinks the fit input.
      expect(find.text('10:30'), findsOneWidget);
    });
  });
}
