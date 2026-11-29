// M563 rev. 2 / SCH-50 — a provider edits a date that carries «додаткові
// години» as ORDINARY hours, end to end over the REAL `Dio` boundary +
// generated clients against `FakeBackend`:
//
//   «Графік» → the date shows its merged hours as plain discrete times (no
//   dot, no «+» line) → pencil → the editor is prefilled with the MERGED day →
//   remove the extra time → «Зберегти» → the conflicts preview AND the PUT both
//   carry `replaceExtraHours: true` → the schedule reloads WITHOUT the removed
//   time (a removed extra never comes back).
//
// The fixture mirrors the REAL wire for an explicit-times day: `intervals` /
// `availableIntervals` hold the derived `[min..max]` window while `times` /
// `availableTimes` hold the declared starts (the shape that hid the original
// `isMergedExplicitTimes` bug from widget tests built on empty windows).
//
// A second journey pins the unchanged path: a date WITHOUT extras never sends
// the `replaceExtraHours` key (preview or PUT).
//
// Widget coverage of the sheet lives in
// `test/features/schedule/presentation/day_hours_sheet_test.dart`; this file
// proves the wire path + the post-write refetch only this tier can.
//
// CLOCKS (M15): the app runs on the injected `kFixedNow`; every fixture day is
// derived from `kyivToday(() => kFixedNow)`, never the host clock. Copy is
// never re-typed — keys only.
// Standalone: `flutter test integration_test/schedule_extra_hours_edit_flow_test.dart -d flutter-tester`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/schedule/presentation/widgets/schedule_widgets.dart'
    show WeekStripDay;
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

/// Kyiv "today" as the app under test computes it (injected clock).
final DateTime _kyivToday = kyivToday(() => kFixedNow);

/// The date under edit: the day after the pinned "today" (never past, and
/// never the landing selection, so the test really selects it).
DateTime _editDay() =>
    DateTime(_kyivToday.year, _kyivToday.month, _kyivToday.day + 1);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  // The schedule strip's cells carry no key: match the cell by its day-of-month
  // (a data value, never localised copy).
  Finder stripCell(DateTime day) => find.byWidgetPredicate(
    (Widget w) => w is WeekStripDay && w.day == day.day,
  );

  /// Boots with [editDay] seeded by [seedDay], opens «Графік», selects the date
  /// and opens its per-date sheet.
  Future<(FakeBackend, DateTime)> openSheet(
    WidgetTester tester,
    Map<String, dynamic> Function(DateTime day) seedDay,
  ) async {
    final FakeBackend fb = FakeBackend()
      ..currentRole = UserRole.independentMaster;
    final GoRouter router = await AppHarness.boot(tester, fb);
    // `_kyivToday` reads the tz database, which `boot` primes.
    final DateTime day = _editDay();
    fb.seedEffectiveSchedule(<Map<String, dynamic>>[
      FakeBackend.seedEffectiveScheduleDay(
        _kyivToday,
        intervals: const <(String, String)>[('09:00:00', '18:00:00')],
      ),
      seedDay(day),
    ]);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

    router.go(RouteNames.masterSchedule);
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('schedule-day-pencil')),
    );
    await AppHarness.settle(tester);

    // kFixedNow is a Sunday: the next day is in the next week — page forward.
    if (stripCell(day).evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('schedule-week-next')));
      await AppHarness.settle(tester);
    }
    await tester.tap(stripCell(day));
    await AppHarness.settle(tester);
    return (fb, day);
  }

  Future<void> openPencil(WidgetTester tester) async {
    final Finder pencil = find.byKey(const Key('schedule-day-pencil'));
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await AppHarness.settle(tester);
  }

  Future<void> tapSave(WidgetTester tester) async {
    final Finder save = find.byKey(const Key('override-save'));
    await tester.ensureVisible(save);
    await AppHarness.settle(tester);
    await tester.tap(save);
    await AppHarness.settle(tester);
  }

  testWidgets(
    'M563 r2: a date with extras shows plain times, opens merged, and saving '
    'a removed extra time replaces the day — PUT carries replaceExtraHours '
    'and the time does not come back',
    (tester) async {
      final (FakeBackend fb, DateTime day) = await openSheet(
        tester,
        (DateTime d) => FakeBackend.seedEffectiveScheduleDayWithExtraTimes(
          d,
          baseTimes: const <String>['10:00:00'],
          extraTimes: const <String>['09:00:00'],
        ),
      );

      // «Графік» shows the merged times exactly like ordinary ones.
      expect(
        find.byKey(const Key('schedule-discrete-chip-09:00')),
        findsOneWidget,
        reason: 'the extra time renders as an ordinary discrete time',
      );
      expect(
        find.byKey(const Key('schedule-discrete-chip-10:00')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('week-strip-day-extra-dot')), findsNothing);
      expect(find.byKey(const Key('schedule-day-extra-marker')), findsNothing);

      await openPencil(tester);

      // Editor prefilled with the MERGED day, no extras row.
      expect(find.byKey(const Key('override-chip-09:00')), findsOneWidget);
      expect(find.byKey(const Key('override-chip-10:00')), findsOneWidget);
      expect(find.byKey(const Key('override-extra-hours-row')), findsNothing);

      // Remove the extra 09:00.
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('override-chip-09:00')),
          matching: find.byIcon(Icons.close_rounded),
        ),
      );
      await AppHarness.settle(tester);
      expect(find.byKey(const Key('override-chip-09:00')), findsNothing);

      await tapSave(tester);

      // Preview + PUT: exactly one each, both carry the flag, edited hours only.
      expect(fb.conflictQueryBodies, hasLength(1));
      expect(fb.conflictQueryBodies.single['replaceExtraHours'], isTrue);
      expect(fb.overrideBodies, hasLength(1));
      expect(fb.overrideBodies.single['replaceExtraHours'], isTrue);
      expect(fb.overrideBodies.single['cancelOverlapping'], isFalse);
      expect(
        (fb.overrideBodies.single['times'] as List<dynamic>).map(
          (dynamic t) => '$t'.substring(0, 5),
        ),
        <String>['10:00'],
        reason: 'the removed 09:00 must not be written',
      );

      // The schedule reloaded WITHOUT the removed time.
      await AppHarness.pumpUntilGone(
        tester,
        find.byKey(const Key('schedule-discrete-chip-09:00')),
      );
      expect(
        find.byKey(const Key('schedule-discrete-chip-10:00')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('override-save')), findsNothing);
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'M563 r2: a date WITHOUT extras saves exactly as before — neither the '
    'preview nor the PUT carries replaceExtraHours',
    (tester) async {
      final (FakeBackend fb, DateTime day) = await openSheet(
        tester,
        (DateTime d) => FakeBackend.seedEffectiveScheduleDay(
          d,
          intervals: const <(String, String)>[('09:00:00', '18:00:00')],
        ),
      );
      expect(day, _editDay());

      await openPencil(tester);
      await tapSave(tester);

      expect(fb.conflictQueryBodies, hasLength(1));
      expect(
        fb.conflictQueryBodies.single.containsKey('replaceExtraHours'),
        isFalse,
      );
      expect(fb.overrideBodies, hasLength(1));
      expect(
        fb.overrideBodies.single.containsKey('replaceExtraHours'),
        isFalse,
      );
      expect(find.byKey(const Key('override-save')), findsNothing);
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
