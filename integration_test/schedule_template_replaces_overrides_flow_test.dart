// M584 (Step 2.7 Rule 3b) — E2E: a weekly-template save/apply SILENTLY replaces
// the range's date overrides on the server (B581 / SCH-D12), and every provider
// schedule view shows the new template at once — no dialog, no notice — while a
// CONFIRMED booking now lying outside the hours stays visible (SCH-56,
// BOOK-E12).
//
// PROD SCENARIO (the one that shipped broken): a date carries a CUSTOM_HOURS
// override 09:00–20:00 and a CONFIRMED booking at 10:00. The master applies a
// template (14:30–21:00 every weekday) over a range covering that date. The
// server deletes the override; the template's 14:30–21:00 now governs the date,
// and the 10:00 booking is OUTSIDE it but kept.
//
// The date is "today" on the injected clock ([kFixedNow], Sun 2026-06-14):
// B581 replaces from max(validFrom, today), and the schedule/day sheet is
// editable only for today and later.
//
// Every view is VISITED BEFORE the apply, so its provider window is cached
// (5-min keepAlive) — the post-apply assertions then prove the REFRESH, not a
// first load. Each journey also asserts the pre-apply state (09:00–20:00 and
// «Повернути до графіка» present), so a fake that never modelled the override
// cannot make the post-apply assertions pass vacuously.
//
// Two journeys: (1) «Застосувати» in the window sheet, (2) the weekly
// template editor's Save.
//
// KEY POLICY: keys everywhere; hour labels / times are fixture data.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/application/master_bookings_view_mode.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/features/schedule/presentation/widgets/schedule_widgets.dart'
    show SlotChip;
import 'package:beautica_mobile/features/schedule/presentation/widgets/slot_colors.dart'
    show SlotState;
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:timezone/timezone.dart' as tz;

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/week_grid_driver.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();

/// The override date == the injected "today" (Kyiv).
DateTime get _today => kyivToday(() => kFixedNow);

const String _oldSummary = '09:00–20:00';
const String _newSummary = '14:30–21:00';

/// Seeds (after boot) a template 14:30–21:00 every weekday + a 09:00–20:00 override and a CONFIRMED
/// 10:00–11:00 booking, both on today.
void _seedProdScenario(FakeBackend fb) {
  final DateTime d = _today;
  final tz.TZDateTime start = tz.TZDateTime(
    beauticaZone,
    d.year,
    d.month,
    d.day,
    10,
  );
  fb
    ..seedUniformWeeklyTemplate(start: '14:30:00', end: '21:00:00')
    ..seedOverrideCustomHours(d, start: '09:00:00', end: '20:00:00')
    ..bookingStatus = 'CONFIRMED'
    ..bookingStartsAt = start.toUtc().toIso8601String()
    ..bookingEndsAt = start
        .add(const Duration(minutes: 60))
        .toUtc()
        .toIso8601String();
}

Finder _gridText(String hhmm) =>
    find.descendant(of: find.byType(WeekTimeGrid), matching: find.text(hhmm));

Finder _bookedChips() => find.byWidgetPredicate(
  (Widget w) => w is SlotChip && w.cell.state == SlotState.booked,
);

Future<void> _openWeekGrid(WidgetTester tester, GoRouter router) async {
  router.go(RouteNames.masterBookings);
  await AppHarness.pumpUntilFound(tester, find.byType(WeekTimeGrid));
  await AppHarness.settle(tester);
}

Future<void> _openSchedule(WidgetTester tester, GoRouter router) async {
  router.go(RouteNames.masterSchedule);
  await AppHarness.pumpUntilFound(
    tester,
    find.byKey(const Key('schedule-day-pencil')),
  );
  await AppHarness.settle(tester);
}

/// Opens today's day sheet; returns after it is on screen.
Future<void> _openDaySheet(WidgetTester tester) async {
  final Finder pencil = find.byKey(const Key('schedule-day-pencil'));
  await tester.ensureVisible(pencil);
  await tester.tap(pencil);
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('override-save')), findsOneWidget);
}

/// Dismisses the open day sheet by tapping its barrier.
Future<void> _closeDaySheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(4, 4));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('override-save')), findsNothing);
}

/// Visits every provider view once so each window is cached, and asserts the
/// PRE-apply (override) state on each.
Future<void> _primeAndAssertOverrideState(
  WidgetTester tester,
  GoRouter router,
) async {
  await _openWeekGrid(tester, router);
  expect(find.byKey(WeekTimeGrid.cardKey('booking-1')), findsWidgets);
  expect(
    _gridText('09:00'),
    findsOneWidget,
    reason: 'baseline: the override 09:00–20:00 opens the shared week window',
  );

  await _openSchedule(tester, router);
  expect(
    find.text(_l10n.scheduleDaySummaryWorking(_oldSummary)),
    findsOneWidget,
    reason: 'baseline: today shows the override hours',
  );
  await _openDaySheet(tester);
  expect(
    find.byKey(const Key('override-delete')),
    findsOneWidget,
    reason: 'baseline: a custom day offers «Повернути до графіка»',
  );
  await _closeDaySheet(tester);
}

/// The post-apply truth, asserted on the week grid, the day view, the schedule
/// screen and its day sheet.
Future<void> _expectTemplateShownAndBookingKept(
  WidgetTester tester,
  GoRouter router,
  FakeBackend fb,
) async {
  // Server truth: B581 deleted the override.
  expect(fb.overridesReplacedByTemplate, <String>[
    '${_today.year}-${_today.month.toString().padLeft(2, '0')}-'
        '${_today.day.toString().padLeft(2, '0')}',
  ]);
  expect(fb.storedOverrideDates, isEmpty);

  // Week view: booking kept, window starts at the booking's hour (not the old
  // override's 09:00) and ends at the template's 21:00.
  await _openWeekGrid(tester, router);
  expect(find.byKey(WeekTimeGrid.cardKey('booking-1')), findsWidgets);
  expect(_gridText('09:00'), findsNothing);
  expect(_gridText('10:00'), findsWidgets);
  expect(_gridText('21:00'), findsWidgets);

  // Day view (same grid, one column): the booking still renders.
  await switchViewMode(
    tester,
    BookingsWeekViewMode.day,
    settle: AppHarness.settle,
  );
  // «День» opens on a page that need not be today's column: page to it.
  tester
      .widget<WeekTimeGrid>(find.byType(WeekTimeGrid))
      .pageController
      .jumpToPage(kyivDaysBetween(kyivWeekStart(_today), _today));
  await AppHarness.settle(tester);
  // fixed-wait-ok: crossing the grid's day-snap settle delay, which
  // pumpAndSettle never fires.
  await tester.pump(WeekTimeGrid.settleDelay);
  await AppHarness.settle(tester);
  expect(find.byKey(WeekTimeGrid.cardKey('booking-1')), findsWidgets);
  expect(_gridText('09:00'), findsNothing);
  await switchViewMode(
    tester,
    BookingsWeekViewMode.threeDays,
    settle: AppHarness.settle,
  );

  // Schedule screen: the template hours, the kept booking as a booked cell,
  // and no custom-day affordance.
  await _openSchedule(tester, router);
  expect(
    find.text(_l10n.scheduleDaySummaryWorking(_newSummary)),
    findsOneWidget,
  );
  expect(find.text(_l10n.scheduleDaySummaryWorking(_oldSummary)), findsNothing);
  expect(
    _bookedChips(),
    findsWidgets,
    reason: 'the 10:00 booking, outside 14:30–21:00, keeps its cell',
  );
  await _openDaySheet(tester);
  expect(
    find.byKey(const Key('override-delete')),
    findsNothing,
    reason: 'the override is gone: no «Повернути до графіка», no custom state',
  );
}

void _expectSilent(WidgetTester tester) {
  expect(find.byType(Dialog), findsNothing);
  expect(find.byType(AlertDialog), findsNothing);
  expect(find.byType(SnackBar), findsNothing);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'applying a template over a date with an override + a CONFIRMED booking: '
    'silent, the template hours win, the booking stays visible, no «Повернути '
    'до графіка»',
    (WidgetTester tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      // After boot: the Kyiv zone is initialised there (`kyivToday`).
      _seedProdScenario(fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

      await _primeAndAssertOverrideState(tester, router);

      // «Застосувати» — «Цей місяць» covers today.
      router.go(RouteNames.scheduleWeeklyEditor);
      final Finder windowCard = find.byKey(
        const Key('weekly-active-window-card'),
      );
      await AppHarness.pumpUntilFound(tester, windowCard);
      await tester.ensureVisible(windowCard);
      await tester.pumpAndSettle();
      await tester.tap(windowCard);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preset-this-month')));
      await tester.pumpAndSettle();

      final int putsBefore = fb.putScheduleCalls;
      await tester.tap(find.byKey(const Key('btn-apply-schedule')));
      await tester.pump();
      _expectSilent(tester);
      await tester.pumpAndSettle();
      _expectSilent(tester);

      expect(fb.putScheduleCalls, putsBefore + 1);
      expect(
        find.byKey(const Key('btn-apply-schedule')),
        findsNothing,
        reason: 'the sheet closed itself with no confirm step (D1)',
      );

      await _expectTemplateShownAndBookingKept(tester, router, fb);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'saving the weekly template editor over a date with an override + a '
    'CONFIRMED booking: silent, the template hours win, the booking stays '
    'visible, no «Повернути до графіка»',
    (WidgetTester tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      // After boot: the Kyiv zone is initialised there (`kyivToday`).
      _seedProdScenario(fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

      await _primeAndAssertOverrideState(tester, router);

      router.go(RouteNames.scheduleWeeklyEditor);
      final Finder tuesday = find.byKey(const Key('weekly-toggle-2'));
      await AppHarness.pumpUntilFound(tester, tuesday);
      await tester.ensureVisible(tuesday);
      await tester.pumpAndSettle();
      // Close Tuesday: a real edit that leaves today's (Sunday) hours alone,
      // so Save is enabled and the override date's template hours stay
      // 14:30–21:00.
      await tester.tap(tuesday);
      await tester.pumpAndSettle();

      final Finder save = find.byKey(const Key('btn-save-weekly-template'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      final int putsBefore = fb.putScheduleCalls;
      await tester.tap(save);
      await tester.pump();
      _expectSilent(tester);
      await tester.pumpAndSettle();
      _expectSilent(tester);

      expect(fb.putScheduleCalls, putsBefore + 1);

      await _expectTemplateShownAndBookingKept(tester, router, fb);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
