// Phase 608 — the day calendar sheet: ≤ 3 days, blocked days, digit markers,
// month pager with no limit (per-month data, refreshed on open, spinner while
// a month loads), «Готово» returns the picked set.

import 'dart:async';

import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_day.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_day_picker_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/pump_app.dart';

final DateTime _today = DateTime(2026, 12, 6);

/// Days off of the fake schedule (the same data «Графік» reads).
final Set<DateTime> _daysOff = <DateTime>{
  DateTime(2026, 12, 8),
  DateTime(2027, 1, 15),
};

/// What `freeHoursMonthProvider` resolves for [month]: past days `past`, the
/// fake schedule's days off `dayOff`, every other day selectable.
Map<DateTime, FreeHoursDayInfo> _monthData(
  DateTime month, {
  Map<DateTime, FreeHoursDayInfo> overrides =
      const <DateTime, FreeHoursDayInfo>{},
}) {
  final int last = DateTime(month.year, month.month + 1, 0).day;
  return <DateTime, FreeHoursDayInfo>{
    for (int n = 1; n <= last; n++)
      DateTime(month.year, month.month, n): FreeHoursDayInfo(
        block: DateTime(month.year, month.month, n).isBefore(_today)
            ? FreeHoursDayBlock.past
            : _daysOff.contains(DateTime(month.year, month.month, n))
            ? FreeHoursDayBlock.dayOff
            : FreeHoursDayBlock.none,
      ),
    ...overrides,
  };
}

Key _day(int d) => Key('booking-calendar-day-$d');

void main() {
  Set<DateTime>? result;
  final Map<DateTime, int> monthBuilds = <DateTime, int>{};
  final Map<DateTime, Completer<void>> gates = <DateTime, Completer<void>>{};
  final Map<DateTime, int> monthDisposals = <DateTime, int>{};

  setUp(() {
    monthBuilds.clear();
    monthDisposals.clear();
    gates.clear();
  });

  Future<void> pumpSheet(
    WidgetTester tester, {
    Set<DateTime> initial = const <DateTime>{},
    Map<DateTime, FreeHoursDayInfo> overrides =
        const <DateTime, FreeHoursDayInfo>{},
    Map<DateTime, int> counts = const <DateTime, int>{},
    void Function(ProviderContainer container)? onBeforeOpen,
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
                      builder: (_) => FreeHoursDayPickerSheet(initial: initial),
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
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        freeHoursTodayProvider.overrideWithValue(_today),
        ownScheduleScopeProvider.overrideWithValue(
          const ScheduleScope.own(masterId: 'm1'),
        ),
        freeHoursMonthProvider.overrideWith((Ref ref, key) async {
          final DateTime month = key.$1;
          monthBuilds[month] = (monthBuilds[month] ?? 0) + 1;
          ref.onDispose(
            () => monthDisposals[month] = (monthDisposals[month] ?? 0) + 1,
          );
          final Completer<void>? gate = gates[month];
          if (gate != null) await gate.future;
          return _monthData(month, overrides: overrides);
        }),
        freeHoursMonthBookingCountsProvider.overrideWith(
          (Ref ref, _) async => counts,
        ),
      ],
    );
    if (onBeforeOpen != null) {
      onBeforeOpen(
        ProviderScope.containerOf(
          tester.element(find.byKey(const Key('open'))),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
  }

  /// One page back.
  Future<void> prevMonth(WidgetTester tester) async {
    await tester.fling(
      find.byKey(kFreeHoursSheetPagerKey),
      const Offset(300, 0),
      1000,
    );
    await tester.pumpAndSettle();
  }

  /// One page forward.
  Future<void> nextMonth(WidgetTester tester) async {
    await tester.fling(
      find.byKey(kFreeHoursSheetPagerKey),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();
  }

  AppLocalizations l10n(WidgetTester t) =>
      AppLocalizations.of(t.element(find.byType(FreeHoursDayPickerSheet)));

  testWidgets('«Готово» is disabled with no day and returns the picked set', (
    tester,
  ) async {
    await pumpSheet(tester);
    expect(find.text(l10n(tester).freeHoursUpToDaysHint), findsOneWidget);

    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(find.byType(FreeHoursDayPickerSheet), findsOneWidget);

    await tester.tap(find.byKey(_day(9)));
    await tester.tap(find.byKey(_day(10)));
    await tester.pump();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(result, <DateTime>{DateTime(2026, 12, 9), DateTime(2026, 12, 10)});
  });

  testWidgets('a 4th day is refused: hint switches to the maximum', (
    tester,
  ) async {
    await pumpSheet(tester);
    for (final int d in <int>[9, 10, 11]) {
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
    await pumpSheet(tester, initial: <DateTime>{DateTime(2026, 12, 9)});
    await tester.tap(find.byKey(_day(9)));
    await tester.pump();
    // Nothing picked → «Готово» is disabled again.
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(find.byType(FreeHoursDayPickerSheet), findsOneWidget);
    expect(result, isNull);
  });

  testWidgets('a blocked day (day off) is not pickable', (tester) async {
    await pumpSheet(tester);
    await tester.tap(find.byKey(_day(8)), warnIfMissed: false);
    await tester.tap(find.byKey(_day(9)));
    await tester.pump();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(result, <DateTime>{DateTime(2026, 12, 9)});
  });

  testWidgets('a fully booked day is not pickable', (tester) async {
    await pumpSheet(
      tester,
      overrides: <DateTime, FreeHoursDayInfo>{
        DateTime(2026, 12, 9): const FreeHoursDayInfo(
          block: FreeHoursDayBlock.full,
        ),
      },
    );
    await tester.tap(find.byKey(_day(9)), warnIfMissed: false);
    await tester.tap(find.byKey(_day(10)));
    await tester.pump();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(result, <DateTime>{DateTime(2026, 12, 10)});
  });

  testWidgets('a booking count shows as a digit under the day number', (
    tester,
  ) async {
    await pumpSheet(tester, counts: <DateTime, int>{DateTime(2026, 12, 9): 3});
    expect(
      find.descendant(of: find.byKey(_day(9)), matching: find.text('3')),
      findsOneWidget,
    );
  });

  testWidgets('no month limit: Feb 2027 and Dec 2027 can be reached', (
    tester,
  ) async {
    await pumpSheet(tester);
    // i18n-finder-ok: month caption comes from monthNominative(), a fixed helper, not an ARB string
    expect(find.text('Грудень 2026'), findsOneWidget);
    for (int i = 0; i < 2; i++) {
      await nextMonth(tester);
    }
    // i18n-finder-ok: month caption comes from monthNominative(), a fixed helper, not an ARB string
    expect(find.text('Лютий 2027'), findsOneWidget);
    for (int i = 0; i < 10; i++) {
      await nextMonth(tester);
    }
    // i18n-finder-ok: month caption comes from monthNominative(), a fixed helper, not an ARB string
    expect(find.text('Грудень 2027'), findsOneWidget);
    // And one more: there is no last page.
    await nextMonth(tester);
    // i18n-finder-ok: month caption comes from monthNominative(), a fixed helper, not an ARB string
    expect(find.text('Січень 2028'), findsOneWidget);
  });

  testWidgets(
    'a working day of Feb 2027 is pickable, a day off in Jan is not',
    (tester) async {
      await pumpSheet(tester);
      await nextMonth(tester);
      // Jan 15 2027 is a day off in the fake schedule.
      await tester.tap(find.byKey(_day(15)), warnIfMissed: false);
      await tester.tap(find.byKey(_day(16)));
      await nextMonth(tester);
      await tester.tap(find.byKey(_day(10)));
      await tester.pump();
      await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
      await tester.pumpAndSettle();
      expect(result, <DateTime>{DateTime(2027, 1, 16), DateTime(2027, 2, 10)});
    },
  );

  testWidgets('an unloaded month shows a spinner, never grey days', (
    tester,
  ) async {
    final Completer<void> jan = gates[DateTime(2027, 1)] = Completer<void>();
    await pumpSheet(tester);
    await tester.fling(
      find.byKey(kFreeHoursSheetPagerKey),
      const Offset(-300, 0),
      1000,
    );
    // The spinner never settles (no pumpAndSettle): pump until the pager has
    // reached January, whatever the fling's duration.
    await tester.pumpUntilFound(find.text('${monthNominative(1)} 2027'));
    // …and December has scrolled out (its day cells are gone).
    await tester.pumpUntilGone(find.byKey(_day(16)));
    expect(find.byKey(kFreeHoursSheetMonthLoadingKey), findsOneWidget);
    expect(find.byKey(_day(16)), findsNothing);

    jan.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(kFreeHoursSheetMonthLoadingKey), findsNothing);
    await tester.tap(find.byKey(_day(16)));
    await tester.pump();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(result, <DateTime>{DateTime(2027, 1, 16)});
  });

  testWidgets('opening the sheet refreshes the shown month and prefetches the '
      'next; scrolling loads the following one', (tester) async {
    await pumpSheet(
      tester,
      // A copy of December already cached before the sheet opens (the
      // «Графік» data may be minutes old).
      onBeforeOpen: (ProviderContainer c) =>
          c.listen(freeHoursMonthProvider(DateTime(2026, 12)), (_, _) {}),
    );
    expect(monthBuilds[DateTime(2026, 12)], 2, reason: 'cached copy refreshed');
    expect(monthBuilds[DateTime(2027, 1)], 1, reason: 'next month prefetched');
    expect(monthBuilds[DateTime(2027, 2)], isNull);

    await nextMonth(tester);
    expect(monthBuilds[DateTime(2027, 2)], 1, reason: 'next-next on demand');
    expect(monthBuilds[DateTime(2027, 1)], 1, reason: 'held, not refetched');
  });

  testWidgets('only the visible month ±1 stay held: a far month is released '
      'and loads again (spinner) when you come back', (tester) async {
    await pumpSheet(tester);
    for (int i = 0; i < 3; i++) {
      await nextMonth(tester);
    }
    // On March 2027: Feb–Apr held, Dec and Jan released.
    expect(monthDisposals[DateTime(2026, 12)], 1);
    expect(monthDisposals[DateTime(2027, 1)], 1);
    expect(monthDisposals[DateTime(2027, 2)], isNull);
    expect(monthDisposals[DateTime(2027, 3)], isNull);
    expect(monthBuilds[DateTime(2027, 4)], 1, reason: 'next prefetched');

    gates[DateTime(2026, 12)] = Completer<void>();
    for (int i = 0; i < 2; i++) {
      await prevMonth(tester);
    }
    await tester.fling(
      find.byKey(kFreeHoursSheetPagerKey),
      const Offset(300, 0),
      1000,
    );
    await tester.pumpUntilFound(find.text('${monthNominative(12)} 2026'));
    await tester.pumpUntilGone(find.byKey(_day(16)));
    expect(monthBuilds[DateTime(2026, 12)], 2, reason: 'loaded again');
    expect(find.byKey(kFreeHoursSheetMonthLoadingKey), findsOneWidget);
  });

  testWidgets('«Сьогодні» from 3 pages away jumps back and picks today once '
      'its month has loaded', (tester) async {
    await pumpSheet(tester);
    for (int i = 0; i < 3; i++) {
      await nextMonth(tester);
    }
    // December was released on the way; it loads again, slowly.
    final Completer<void> dec = gates[DateTime(2026, 12)] = Completer<void>();
    await tester.tap(find.byKey(const Key('master-bookings-today')));
    await tester.pump();
    await tester.pump();
    expect(find.text('${monthNominative(12)} 2026'), findsOneWidget);
    expect(find.byKey(kFreeHoursSheetMonthLoadingKey), findsOneWidget);
    // A jump, not an animation through Feb and Jan.
    expect(monthBuilds[DateTime(2027, 2)], 1);

    dec.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
    expect(result, <DateTime>{_today});
  });
}
