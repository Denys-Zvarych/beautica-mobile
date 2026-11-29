// M563 / SCH-50 — provider schedule marks a date that carries «додаткові
// години» and removes them through the per-date sheet, end to end over the REAL
// `Dio` boundary + generated `MasterExtraHoursControllerApi` against
// `FakeBackend`:
//
//   «Графік» → the date shows the strip dot and the day-detail line
//   `schedule-day-extra-marker` → pencil → the per-date sheet lists the extras
//   read-only → «Прибрати» →
//     (a) no bookings inside: `POST …/extra-hours/conflicts` then ONE
//         `DELETE …/extra-hours/{date}` (cancelOverlapping=false) → marker gone;
//     (b) bookings inside: the conflict dialog gates the write → confirm →
//         `DELETE …?cancelOverlapping=true` → marker gone.
//
// Widget-level coverage of the gate lives in
// `test/features/schedule/presentation/day_hours_sheet_test.dart` (mocked repo);
// this file proves the wire path + the post-write refetch only this tier can.
//
// CLOCKS (M15): the app runs on the injected `kFixedNow`; every fixture day is
// derived from `kyivToday(() => kFixedNow)`, never the host clock. Copy is
// never re-typed — keys only.
// Standalone: `flutter test integration_test/schedule_extra_hours_remove_flow_test.dart -d flutter-tester`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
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

/// The date carrying extras: the day after the pinned "today" (never past, and
/// never the landing selection, so its strip dot is not masked by selection).
DateTime _extrasDay() =>
    DateTime(_kyivToday.year, _kyivToday.month, _kyivToday.day + 1);

String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> _conflictRow(DateTime day) => <String, dynamic>{
  'bookingId': 'booking-1',
  'appointmentId': null,
  'date': _isoDate(day),
  'startsAt': '${_isoDate(day)}T16:00:00Z',
  'endsAt': '${_isoDate(day)}T17:00:00Z',
  'clientDisplayName': 'Олена Гриценко',
  'serviceName': 'Манікюр з покриттям',
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  /// The strip cell of [day] — keyed per date (`week-strip-day-<yyyy-mm-dd>`).
  Finder stripCell(DateTime day) =>
      find.byKey(Key('week-strip-day-${_isoDate(day)}'));

  /// The extras dot inside [day]'s strip cell.
  Finder stripDot(DateTime day) => find.descendant(
    of: stripCell(day),
    matching: find.byKey(const Key('week-strip-day-extra-dot')),
  );

  /// Boots, seeds one extras date, opens «Графік», selects the extras date and
  /// opens its per-date sheet.
  Future<(FakeBackend, DateTime)> openExtrasSheet(
    WidgetTester tester, {
    bool withConflict = false,
  }) async {
    final FakeBackend fb = FakeBackend()
      ..currentRole = UserRole.independentMaster;
    final GoRouter router = await AppHarness.boot(tester, fb);
    // `_kyivToday` reads the tz database, which `boot` primes.
    final DateTime day = _extrasDay();
    fb.seedEffectiveSchedule(<Map<String, dynamic>>[
      FakeBackend.seedEffectiveScheduleDay(
        _kyivToday,
        intervals: const <(String, String)>[('09:00:00', '18:00:00')],
      ),
    ]);
    fb.seedNoScheduleDays(<DateTime>[day]);
    fb.seedExtraHours(day, const <(String, String)>[('18:00:00', '19:30:00')]);
    if (withConflict) {
      fb.extraHoursConflictRows = <Map<String, dynamic>>[_conflictRow(day)];
    }
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

    router.go(RouteNames.masterSchedule);
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('schedule-day-pencil')),
    );
    await AppHarness.settle(tester);

    // The day after "today" falls into next week when today is the strip's
    // last day (kFixedNow is a Sunday) — page forward until it is on screen.
    if (stripCell(day).evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('schedule-week-next')));
      await AppHarness.settle(tester);
    }
    expect(
      stripDot(day),
      findsOneWidget,
      reason: 'the strip dot marks the date carrying extras',
    );
    await tester.tap(stripCell(day));
    await AppHarness.settle(tester);
    expect(
      find.byKey(const Key('schedule-day-extra-marker')),
      findsOneWidget,
      reason: 'the day detail carries the «+ додаткові години» line',
    );

    final Finder pencil = find.byKey(const Key('schedule-day-pencil'));
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await AppHarness.settle(tester);
    expect(find.byKey(const Key('override-extra-hours-row')), findsOneWidget);
    return (fb, day);
  }

  testWidgets(
    'M563: no bookings inside → «Прибрати» previews then DELETEs once '
    '(cancelOverlapping=false); the marker and dot are gone',
    (tester) async {
      final (FakeBackend fb, DateTime day) = await openExtrasSheet(tester);
      expect(fb.extraHoursPreviewCalls, 0, reason: 'nothing runs on open');

      await tester.tap(find.byKey(const Key('override-extra-hours-remove')));
      await AppHarness.settle(tester);

      expect(find.byKey(const Key('day-off-conflict-dialog')), findsNothing);
      expect(fb.extraHoursPreviewCalls, 1);
      expect(fb.lastExtraHoursPreviewBody?['intervals'], isEmpty);
      expect(fb.lastExtraHoursPreviewBody?['times'], isEmpty);
      expect(fb.lastExtraHoursPreviewBody?['date'], _isoDate(day));
      expect(fb.extraHoursDeleteCalls, 1);
      expect(fb.lastExtraHoursDeleteDate, _isoDate(day));
      expect(fb.extraHoursDeleteCancelOverlapping, <String?>['false']);
      expect(fb.putOverrideCalls, 0, reason: 'never touches the base override');

      await AppHarness.pumpUntilGone(
        tester,
        find.byKey(const Key('schedule-day-extra-marker')),
      );
      expect(find.byKey(const Key('override-extra-hours-row')), findsNothing);
      expect(stripDot(day), findsNothing);
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'M563: bookings inside → dialog gates the write; confirming DELETEs with '
    'cancelOverlapping=true; the marker is gone',
    (tester) async {
      final (FakeBackend fb, DateTime day) = await openExtrasSheet(
        tester,
        withConflict: true,
      );

      await tester.tap(find.byKey(const Key('override-extra-hours-remove')));
      await AppHarness.settle(tester);

      expect(find.byKey(const Key('day-off-conflict-dialog')), findsOneWidget);
      expect(fb.extraHoursPreviewCalls, 1);
      expect(
        fb.extraHoursDeleteCalls,
        0,
        reason: 'no write before the master confirms',
      );

      await tester.tap(find.byKey(const Key('day-off-conflict-confirm')));
      await AppHarness.settle(tester);

      expect(fb.extraHoursDeleteCalls, 1);
      expect(fb.lastExtraHoursDeleteDate, _isoDate(day));
      expect(fb.extraHoursDeleteCancelOverlapping, <String?>['true']);
      expect(fb.putOverrideCalls, 0);

      await AppHarness.pumpUntilGone(
        tester,
        find.byKey(const Key('schedule-day-extra-marker')),
      );
      expect(find.byKey(const Key('day-off-conflict-dialog')), findsNothing);
      expect(stripDot(day), findsNothing);
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
