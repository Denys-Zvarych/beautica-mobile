// Phase 608 — the day calendar sheet: ≤ 4 days, blocked days, digit markers,
// month pager bounded to the 30-day window, «Готово» returns the picked set.

import 'package:beautica_mobile/features/free_hours/domain/free_hours_day.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_day_picker_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/pump_app.dart';

final DateTime _today = DateTime(2026, 12, 5);

FreeHoursCalendar _calendar({
  Map<DateTime, FreeHoursDayInfo> overrides =
      const <DateTime, FreeHoursDayInfo>{},
}) => FreeHoursCalendar(
  today: _today,
  days: <DateTime, FreeHoursDayInfo>{
    for (int i = 0; i < kFreeHoursWindowDays; i++)
      DateTime(2026, 12, 5 + i): const FreeHoursDayInfo(
        block: FreeHoursDayBlock.none,
      ),
    ...overrides,
  },
);

Key _day(int d) => Key('booking-calendar-day-$d');

void main() {
  Set<DateTime>? result;

  Future<void> pumpSheet(
    WidgetTester tester, {
    required FreeHoursCalendar calendar,
    Set<DateTime> initial = const <DateTime>{},
  }) async {
    result = null;
    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) => Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('open'),
                  onPressed: () async {
                    result = await showModalBottomSheet<Set<DateTime>>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => FreeHoursDayPickerSheet(
                        calendar: calendar,
                        initial: initial,
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(router);
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
  }

  AppLocalizations l10n(WidgetTester t) =>
      AppLocalizations.of(t.element(find.byType(FreeHoursDayPickerSheet)));

  testWidgets('«Готово» is disabled with no day and returns the picked set', (
    tester,
  ) async {
    await pumpSheet(tester, calendar: _calendar());
    expect(find.text(l10n(tester).freeHoursUpToDaysHint), findsOneWidget);

    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(find.byType(FreeHoursDayPickerSheet), findsOneWidget);

    await tester.tap(find.byKey(_day(8)));
    await tester.tap(find.byKey(_day(9)));
    await tester.pump();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(result, <DateTime>{DateTime(2026, 12, 8), DateTime(2026, 12, 9)});
  });

  testWidgets('a 5th day is refused: hint switches to the maximum', (
    tester,
  ) async {
    await pumpSheet(tester, calendar: _calendar());
    for (final int d in <int>[8, 9, 10, 11]) {
      await tester.tap(find.byKey(_day(d)));
      await tester.pump();
    }
    expect(find.text(l10n(tester).freeHoursMaxDaysHint), findsOneWidget);
    await tester.tap(find.byKey(_day(12)));
    await tester.pump();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(result!.length, kFreeHoursMaxDays);
    expect(result, isNot(contains(DateTime(2026, 12, 12))));
  });

  testWidgets('a picked day toggles off again; initial days are pre-picked', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      calendar: _calendar(),
      initial: <DateTime>{DateTime(2026, 12, 8)},
    );
    await tester.tap(find.byKey(_day(8)));
    await tester.pump();
    // Nothing picked → «Готово» is disabled again.
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(find.byType(FreeHoursDayPickerSheet), findsOneWidget);
    expect(result, isNull);
  });

  testWidgets('a blocked day (day off) is not pickable', (tester) async {
    await pumpSheet(
      tester,
      calendar: _calendar(
        overrides: <DateTime, FreeHoursDayInfo>{
          DateTime(2026, 12, 8): const FreeHoursDayInfo(
            block: FreeHoursDayBlock.dayOff,
          ),
        },
      ),
    );
    await tester.tap(find.byKey(_day(8)), warnIfMissed: false);
    await tester.tap(find.byKey(_day(9)));
    await tester.pump();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(result, <DateTime>{DateTime(2026, 12, 9)});
  });

  testWidgets('a booking count shows as a digit under the day number', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      calendar: _calendar(
        overrides: <DateTime, FreeHoursDayInfo>{
          DateTime(2026, 12, 9): const FreeHoursDayInfo(
            block: FreeHoursDayBlock.none,
            bookings: 3,
          ),
        },
      ),
    );
    expect(
      find.descendant(of: find.byKey(_day(9)), matching: find.text('3')),
      findsOneWidget,
    );
  });

  testWidgets('the pager covers today\'s month and the next one only', (
    tester,
  ) async {
    await pumpSheet(tester, calendar: _calendar());
    // i18n-finder-ok: month caption comes from monthNominative(), a fixed helper, not an ARB string
    expect(find.text('Грудень 2026'), findsOneWidget);
    await tester.fling(
      find.byKey(kFreeHoursSheetPagerKey),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();
    // i18n-finder-ok: month caption comes from monthNominative(), a fixed helper, not an ARB string
    expect(find.text('Січень 2027'), findsOneWidget);
    // Window ends Jan 3 → no third page.
    await tester.fling(
      find.byKey(kFreeHoursSheetPagerKey),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();
    // i18n-finder-ok: month caption comes from monthNominative(), a fixed helper, not an ARB string
    expect(find.text('Січень 2027'), findsOneWidget);
  });
}
