// M583 / SCH-51 / SCH-55 — E2E: «Скинути до основного графіка» on a custom-hours day,
// through the REAL `DayHoursSheet` + Dio boundary against `FakeBackend`.
//
// A date can carry its own hours (override 09:00–20:00) that differ from the
// weekly template (14:30–21:00). The per-date sheet now (a) says so and shows
// the template's hours, and (b) gates the reset on bookings, exactly like the
// save gate (`schedule_override_conflict_flow_test.dart`):
//   `POST /overrides/conflicts {kind: CLEAR}` → none → `DELETE`;
//   some → `DayOffConflictDialog` → confirm → `DELETE ?cancelOverlapping=true`;
//   «Залишити як є» → nothing written.
//
// Four journeys (Step 2.7 Rule 3b):
//   1. custom-day notice + template hours visible; reset with NO conflicts →
//      no dialog, plain DELETE (cancelOverlapping=false), the day grid now
//      shows the TEMPLATE hours.
//   2. a CONFIRMED booking outside the template → dialog → confirm → DELETE
//      carries cancelOverlapping=true, the booking is declined server-side AND
//      leaves the grid (the grid is widened for a booking until it is gone, so
//      its hour row disappearing proves the bookings read was refreshed).
//   3. same conflict → «Залишити як є» → NOTHING written (no DELETE, booking
//      still CONFIRMED, sheet still open).
//   4. a booking lands right AFTER the clean preview → the plain DELETE 409s
//      (SCH-51) → the sheet re-previews → dialog → confirm → DELETE with
//      cancelOverlapping=true.
//
// Clock: fixture and app run on ONE pinned clock (`kFixedNow`, M15) — the
// override/booking dates are derived from it, never from the host clock.
//
// KEY POLICY: taps/finders are key-based. Copy is asserted through the pinned
// UK `AppLocalizations` object (`l10n.<key>`), never a Cyrillic literal. The
// hour-axis labels («09:00» …) are times, not copy.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/api_date.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

/// "Today" on the pinned app clock, as the Kyiv calendar day.
// `kFixedNow` is 12:00Z: Kyiv (UTC+2/+3) is 14:00–15:00 the SAME calendar day,
// so the Kyiv day is read straight off the UTC fields. (Not `kyivToday` — it
// needs tz data initialised, which only happens at harness boot, after the
// fixtures below are built.)
final DateTime _kyivToday = DateTime(
  kFixedNow.year,
  kFixedNow.month,
  kFixedNow.day,
);

/// `YYYY-MM-DD` of [_kyivToday] — the override's wire date.
final String _iso = toApiDate(_kyivToday);

const String _templateStart = '14:30:00';
const String _templateEnd = '21:00:00';
const String _templateSpan = '14:30–21:00';

/// The seeded effective day: a CUSTOM-hours override 09:00–20:00 on today.
Map<String, dynamic> _overrideDay() => <String, dynamic>{
  'date': _iso,
  'source': 'OVERRIDE_CUSTOM',
  'intervals': <Map<String, dynamic>>[
    <String, dynamic>{'startTime': '09:00:00', 'endTime': '20:00:00'},
  ],
  'times': const <dynamic>[],
  'windowStart': null,
  'windowEnd': null,
};

/// One conflict row, wire-shaped as `OverrideConflictResponse`.
Map<String, dynamic> _conflictRow() => <String, dynamic>{
  'bookingId': 'booking-1',
  'appointmentId': null,
  'date': _iso,
  'startsAt': _bookingStart().toIso8601String(),
  'endsAt': _bookingEnd().toIso8601String(),
  'clientDisplayName': 'Олена Гриценко',
  'serviceName': 'Манікюр з покриттям',
};

// 10:00–11:00 Kyiv on _kyivToday. 2026-06-14 is inside EEST (UTC+3), so the
// pinned day maps to 07:00Z–08:00Z with no DST ambiguity.
DateTime _bookingStart() =>
    DateTime.utc(_kyivToday.year, _kyivToday.month, _kyivToday.day, 7);
DateTime _bookingEnd() =>
    DateTime.utc(_kyivToday.year, _kyivToday.month, _kyivToday.day, 8);

/// A backend whose template (14:30–21:00 every day) differs from today's
/// override (09:00–20:00). With [withBooking] a CONFIRMED 10:00–11:00 booking
/// sits inside the override but outside the template, and the CLEAR preview
/// reports it.
FakeBackend _seedBackend({required bool withBooking}) {
  final FakeBackend fb = FakeBackend()
    ..seedWeeklyTemplateEveryDay(_templateStart, _templateEnd)
    ..seedEffectiveSchedule(<Map<String, dynamic>>[_overrideDay()]);
  if (withBooking) {
    fb
      ..bookingStatus = 'CONFIRMED'
      ..bookingStartsAt = _bookingStart().toIso8601String()
      ..bookingEndsAt = _bookingEnd().toIso8601String()
      ..conflictPreviewRows = <Map<String, dynamic>>[_conflictRow()];
  }
  return fb;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  final AppLocalizationsUk l10n = AppLocalizationsUk();

  final Finder pencil = find.byKey(const Key('schedule-day-pencil'));
  final Finder deleteBtn = find.byKey(const Key('override-delete'));
  final Finder dialog = find.byKey(const Key('day-off-conflict-dialog'));
  // Hour-axis labels of the day grid (times, not copy).
  final Finder overrideRow = find.text('09:00');
  final Finder bookingRow = find.text('10:00');
  final Finder templateRow = find.text('14:00');

  Future<void> openSheet(WidgetTester tester, FakeBackend fb) async {
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
    router.go(RouteNames.masterSchedule);
    await AppHarness.pumpUntilFound(tester, pencil);
    await AppHarness.settle(tester);
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await tester.pumpAndSettle();
  }

  Future<void> tapReset(WidgetTester tester) async {
    await tester.ensureVisible(deleteBtn);
    await tester.pumpAndSettle();
    await tester.tap(deleteBtn);
    await tester.pumpAndSettle();
  }

  void expectTemplateDay() {
    expect(
      find.text(l10n.scheduleDaySummaryWorking(_templateSpan)),
      findsOneWidget,
      reason: 'the day panel must read the template hours after the reset',
    );
    expect(templateRow, findsWidgets, reason: 'grid starts at the template');
    expect(overrideRow, findsNothing, reason: 'override hours are gone');
    expect(bookingRow, findsNothing, reason: 'no booking hour row remains');
  }

  testWidgets(
    'custom day shows the notice + template hours; reset with no conflicts '
    'clears with a plain DELETE and the grid shows the template hours',
    (WidgetTester tester) async {
      final FakeBackend fb = _seedBackend(withBooking: false);
      await openSheet(tester, fb);

      expect(overrideRow, findsWidgets, reason: 'precondition: override grid');
      expect(
        find.byKey(const Key('override-custom-day-notice')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.scheduleOverrideIsCustom),
        findsOneWidget,
        reason: 'the custom-day header copy',
      );
      expect(
        find.text(l10n.scheduleOverrideTemplateHours(_templateSpan)),
        findsOneWidget,
        reason: 'the notice must show the TEMPLATE hours for comparison',
      );
      expect(
        find.descendant(
          of: deleteBtn,
          matching: find.text(
            l10n.scheduleOverrideResetWithHours(_templateSpan),
          ),
        ),
        findsOneWidget,
        reason: 'the reset button names the template hours it restores',
      );

      await tapReset(tester);

      expect(dialog, findsNothing, reason: 'no conflicts → no dialog');
      expect(fb.lastConflictQueryBody?['kind'], 'CLEAR');
      expect(fb.lastConflictQueryBody?['from'], _iso);
      expect(fb.clearOverrideCalls, 1);
      expect(fb.clearOverrideCancelFlags, <bool>[false]);
      expect(fb.putOverrideCalls, 0, reason: 'reset is a DELETE, never a PUT');
      expect(fb.clearedOverrideDates, <String>[_iso]);
      expect(deleteBtn, findsNothing, reason: 'the sheet dismissed itself');
      expectTemplateDay();
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a booking outside the template: dialog → confirm → DELETE carries '
    'cancelOverlapping=true, the booking is declined and leaves the grid',
    (WidgetTester tester) async {
      final FakeBackend fb = _seedBackend(withBooking: true);
      await openSheet(tester, fb);

      expect(bookingRow, findsWidgets, reason: 'precondition: booked hour row');

      await tapReset(tester);

      expect(dialog, findsOneWidget);
      expect(fb.lastConflictQueryBody?['kind'], 'CLEAR');
      expect(fb.clearOverrideCalls, 0, reason: 'no write before confirmation');
      expect(fb.bookingStatus, 'CONFIRMED');

      await tester.tap(find.byKey(const Key('day-off-conflict-confirm')));
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(
        fb.clearOverrideCalls,
        1,
        reason: 'exactly the one confirmed DELETE',
      );
      expect(fb.clearOverrideCancelFlags, <bool>[true]);
      expect(fb.clearCancelOverlappingWrites, 1);
      expect(fb.putOverrideCalls, 0);
      expect(fb.bookingStatus, 'DECLINED', reason: 'declined with the reset');
      expect(deleteBtn, findsNothing, reason: 'the sheet dismissed itself');
      expectTemplateDay();
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a booking outside the template, backing out via «Залишити як є»: '
    'NOTHING is written and the sheet stays open',
    (WidgetTester tester) async {
      final FakeBackend fb = _seedBackend(withBooking: true);
      await openSheet(tester, fb);

      await tapReset(tester);
      expect(dialog, findsOneWidget);

      await tester.tap(find.byKey(const Key('day-off-conflict-keep')));
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(fb.lastConflictQueryBody?['kind'], 'CLEAR');
      expect(fb.clearOverrideCalls, 0, reason: 'backing out writes nothing');
      expect(fb.clearCancelOverlappingWrites, 0);
      expect(fb.putOverrideCalls, 0);
      expect(fb.bookingStatus, 'CONFIRMED', reason: 'booking left untouched');
      expect(deleteBtn, findsOneWidget, reason: 'the sheet stays open');
      expect(
        find.byKey(const Key('override-custom-day-notice')),
        findsOneWidget,
        reason: 'the day is still a custom-hours day',
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a booking appears after the clean preview: the plain DELETE 409s, the '
    'sheet re-previews, asks, and the confirmed DELETE carries '
    'cancelOverlapping=true',
    (WidgetTester tester) async {
      final FakeBackend fb = _seedBackend(withBooking: false)
        ..bookingStartsAt = _bookingStart().toIso8601String()
        ..bookingEndsAt = _bookingEnd().toIso8601String()
        ..conflictAppearsAfterNextClearPreview = <Map<String, dynamic>>[
          _conflictRow(),
        ];
      await openSheet(tester, fb);

      await tapReset(tester);

      // First preview was clean → plain DELETE → rejected 409 → re-preview →
      // the booking is now reported → the dialog asks.
      expect(
        fb.clearOverrideConflictRejections,
        1,
        reason: 'the unconfirmed DELETE must be refused by the gate',
      );
      expect(
        fb.conflictQueryBodies
            .where((Map<String, dynamic> b) => b['kind'] == 'CLEAR')
            .length,
        2,
        reason: 'a 409 re-previews rather than retrying silently',
      );
      expect(dialog, findsOneWidget);
      expect(fb.clearOverrideCalls, 0, reason: 'nothing accepted yet');
      expect(fb.bookingStatus, 'CONFIRMED');

      await tester.tap(find.byKey(const Key('day-off-conflict-confirm')));
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(fb.clearOverrideCalls, 1);
      expect(fb.clearOverrideCancelFlags, <bool>[true]);
      expect(fb.clearCancelOverlappingWrites, 1);
      expect(fb.bookingStatus, 'DECLINED');
      expect(deleteBtn, findsNothing, reason: 'the sheet dismissed itself');
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
