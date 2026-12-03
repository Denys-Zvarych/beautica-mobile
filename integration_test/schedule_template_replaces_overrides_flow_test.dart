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
// «Скинути до основного графіка» present), so a fake that never modelled the override
// cannot make the post-apply assertions pass vacuously.
//
// B581 rev. 2 / SCH-D12 option (f): a template save replaces an override ONLY on
// a date whose weekday changed or that newly entered the range; the fake models
// exactly that. So the two REPLACE journeys each change what the date sees:
// (1) «Застосувати» in the window sheet only STAGES the range (M585 rev. 2,
// SCH-57) — the template starts AFTER today, so staging «Цей місяць» makes
// today newly covered and the editor's Save replaces the override; (2) the
// weekly template editor's Save of an edit to today's weekday (a break added on
// Sunday), which changes that weekday.
//
// Two more journeys (M584 rev. 2, SCH-56; a 3b twin runs on a genuine TEMPLATE
// day off via FakeBackend.emitTemplateDayOff): (3) a kept booking on a weekday the
// editor turns off → «Графік» shows the grid + legend + the strip dot, and
// (4) the SCH-D12 regression: a range-only save over an overridden date whose
// weekday is unchanged KEEPS the override («Скинути до основного графіка» stays).
//
// KEY POLICY: keys everywhere; hour labels / times are fixture data.

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/application/master_bookings_view_mode.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/features/schedule/presentation/widgets/schedule_widgets.dart'
    show SlotChip, SlotLegend, WeekStripDay;
import 'package:beautica_mobile/features/schedule/presentation/widgets/slot_colors.dart'
    show SlotState;
import 'package:beautica_mobile/features/schedule/presentation/weekly_template_editor_screen.dart'
    show WeeklyTemplateEditorScreen;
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
void _seedProdScenario(FakeBackend fb, {String? templateValidFrom}) {
  final DateTime d = _today;
  final tz.TZDateTime start = tz.TZDateTime(
    beauticaZone,
    d.year,
    d.month,
    d.day,
    10,
  );
  fb
    ..seedUniformWeeklyTemplate(
      start: '14:30:00',
      end: '21:00:00',
      validFrom: templateValidFrom ?? '2026-06-14',
    )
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
    reason: 'baseline: a custom day offers «Скинути до основного графіка»',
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
    reason:
        'the override is gone: no «Скинути до основного графіка», no custom state',
  );
}

/// The under-number dot colour of the week-strip cell for [dayNumber] (the lone
/// 5x5 circular [Container] inside that cell).
Color? _stripDotColor(WidgetTester tester, int dayNumber) {
  final WeekStripDay cell = tester
      .widgetList<WeekStripDay>(find.byType(WeekStripDay))
      .singleWhere((WeekStripDay c) => c.day == dayNumber);
  final Finder dot = find.descendant(
    of: find.byWidget(cell),
    matching: find.byWidgetPredicate((Widget w) {
      if (w is! Container) return false;
      final Decoration? deco = w.decoration;
      if (deco is! BoxDecoration || deco.shape != BoxShape.circle) return false;
      final BoxConstraints? c = w.constraints;
      return c != null && c.maxWidth == 5 && c.maxHeight == 5;
    }),
  );
  expect(dot, findsOneWidget);
  return (tester.widget<Container>(dot).decoration! as BoxDecoration).color;
}

/// The weekly editor's list scrollable (its day cards are built lazily).
Finder _editorScrollable() => find
    .descendant(
      of: find.descendant(
        of: find.byType(WeeklyTemplateEditorScreen),
        matching: find.byType(ListView),
      ),
      matching: find.byType(Scrollable),
    )
    .first;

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
    'staging a range then saving the template over a date with an override + a '
    'CONFIRMED booking: silent, the template hours win, the booking stays visible, no «Повернути '
    'до графіка»',
    (WidgetTester tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      // After boot: the Kyiv zone is initialised there (`kyivToday`). The
      // template starts tomorrow, so today is OUTSIDE its range until the apply
      // — only then does it newly enter the range (SCH-D12 (ii)).
      final DateTime tomorrow = kyivAddDays(_today, 1);
      _seedProdScenario(
        fb,
        templateValidFrom:
            '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-'
            '${tomorrow.day.toString().padLeft(2, '0')}',
      );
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
      final String? validToBefore = fb.lastWeeklyValidTo;
      await tester.tap(find.byKey(const Key('btn-apply-schedule')));
      await tester.pump();
      _expectSilent(tester);
      await tester.pumpAndSettle();
      _expectSilent(tester);

      // «Застосувати» only stages: the sheet closed, nothing was written.
      expect(
        find.byKey(const Key('btn-apply-schedule')),
        findsNothing,
        reason: 'the sheet closed itself with no confirm step (D1)',
      );
      expect(fb.putScheduleCalls, putsBefore);
      expect(fb.lastWeeklyValidTo, validToBefore);

      // The editor's Save commits the staged range (one PUT) and the override
      // is replaced silently.
      final Finder save = find.byKey(const Key('btn-save-weekly-template'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pump();
      _expectSilent(tester);
      await tester.pumpAndSettle();
      _expectSilent(tester);

      expect(fb.putScheduleCalls, putsBefore + 1);
      expect(fb.lastWeeklyValidTo, isNotNull);

      await _expectTemplateShownAndBookingKept(tester, router, fb);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'saving a change to the override date\'s weekday over an override + a '
    'CONFIRMED booking: silent, the template hours win, the booking stays '
    'visible, no «Скинути до основного графіка»',
    (WidgetTester tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      // After boot: the Kyiv zone is initialised there (`kyivToday`).
      _seedProdScenario(fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

      await _primeAndAssertOverrideState(tester, router);

      router.go(RouteNames.scheduleWeeklyEditor);
      final Finder addBreak = find.byKey(const Key('weekly-day-7-add-break'));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('weekly-day-1')),
      );
      // The day cards are lazily built: scroll Sunday (the last card) in.
      await tester.scrollUntilVisible(
        addBreak,
        120,
        scrollable: _editorScrollable(),
      );
      await tester.pumpAndSettle();
      // Carve a break out of Sunday (today's weekday): a real change to that
      // weekday's intervals (SCH-D12 (i)) that leaves the day's span — and so
      // its «14:30–21:00» summary — alone.
      await tester.tap(addBreak);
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

  // ── M584 rev. 2 (SCH-56) ──────────────────────────────────────────────────

  testWidgets(
    'a CONFIRMED booking on a weekday the editor turns off: «Графік» shows the '
    'hour grid with the booking and the legend (not the day-off empty state), '
    'and the strip marks that day with the «Заброньовано» dot while another '
    'day is selected',
    (WidgetTester tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      final DateTime d = _today;
      final tz.TZDateTime start = tz.TZDateTime(
        beauticaZone,
        d.year,
        d.month,
        d.day,
        15,
      );
      fb
        ..seedUniformWeeklyTemplate(start: '14:30:00', end: '21:00:00')
        ..bookingStatus = 'CONFIRMED'
        ..bookingStartsAt = start.toUtc().toIso8601String()
        ..bookingEndsAt = start
            .add(const Duration(minutes: 60))
            .toUtc()
            .toIso8601String();
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

      // Visit «Графік» first so its window is cached: the post-save assertions
      // prove the REFRESH. Today is a working day: the working summary shows.
      await _openSchedule(tester, router);
      expect(
        find.text(_l10n.scheduleDaySummaryWorking(_newSummary)),
        findsOneWidget,
      );

      // Turn today's weekday (Sunday) off and Save.
      router.go(RouteNames.scheduleWeeklyEditor);
      final Finder sunday = find.byKey(const Key('weekly-toggle-7'));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('weekly-day-1')),
      );
      await tester.scrollUntilVisible(
        sunday,
        120,
        scrollable: _editorScrollable(),
      );
      await tester.pumpAndSettle();
      await tester.tap(sunday);
      await tester.pumpAndSettle();
      final Finder save = find.byKey(const Key('btn-save-weekly-template'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      final int putsBefore = fb.putScheduleCalls;
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(fb.putScheduleCalls, putsBefore + 1);

      // «Графік»: no day-off empty state; the booking is a booked cell; the
      // legend shows.
      router.go(RouteNames.masterSchedule);
      await AppHarness.pumpUntilFound(tester, _bookedChips());
      await AppHarness.settle(tester);
      expect(find.byKey(const Key('schedule-day-off-empty')), findsNothing);
      expect(_bookedChips(), findsWidgets);
      expect(find.byType(SlotLegend), findsOneWidget);
      // M584 rev. 3 (SCH-56): only the booked span (15:00-16:00 → 2 cells);
      // no cell before the booking and none after it.
      expect(find.byType(SlotChip), findsNWidgets(2));
      expect(_bookedChips(), findsNWidgets(2));

      // Select another day: today's strip cell now carries the booked dot.
      expect(_stripDotColor(tester, d.day), BrandColors.accentDeep);
      final Finder other = find.descendant(
        of: find.byType(WeekStripDay),
        matching: find.text('${d.day - 1}'),
      );
      await tester.tap(other.first);
      await tester.pumpAndSettle();
      expect(_stripDotColor(tester, d.day), SlotState.booked.accent);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'a CONFIRMED booking on a TEMPLATE day off (the server answers source '
    'TEMPLATE, not NO_SCHEDULE): «Графік» shows the hour grid with the booking '
    'and the legend, the strip dot shows, and the day sheet has no «Повернути '
    'до графіка»',
    (WidgetTester tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      final DateTime d = _today;
      final tz.TZDateTime start = tz.TZDateTime(
        beauticaZone,
        d.year,
        d.month,
        d.day,
        15,
      );
      fb
        ..seedUniformWeeklyTemplate(start: '14:30:00', end: '21:00:00')
        ..emitTemplateDayOff = true
        ..bookingStatus = 'CONFIRMED'
        ..bookingStartsAt = start.toUtc().toIso8601String()
        ..bookingEndsAt = start
            .add(const Duration(minutes: 60))
            .toUtc()
            .toIso8601String();
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

      // Baseline: today is a working day with the working summary.
      await _openSchedule(tester, router);
      expect(
        find.text(_l10n.scheduleDaySummaryWorking(_newSummary)),
        findsOneWidget,
      );

      // Turn today's weekday (Sunday) off and Save.
      router.go(RouteNames.scheduleWeeklyEditor);
      final Finder sunday = find.byKey(const Key('weekly-toggle-7'));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('weekly-day-1')),
      );
      await tester.scrollUntilVisible(
        sunday,
        120,
        scrollable: _editorScrollable(),
      );
      await tester.pumpAndSettle();
      await tester.tap(sunday);
      await tester.pumpAndSettle();
      final Finder save = find.byKey(const Key('btn-save-weekly-template'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      final int putsBefore = fb.putScheduleCalls;
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(fb.putScheduleCalls, putsBefore + 1);

      router.go(RouteNames.masterSchedule);
      await AppHarness.pumpUntilFound(tester, _bookedChips());
      await AppHarness.settle(tester);
      expect(find.byKey(const Key('schedule-day-off-empty')), findsNothing);
      expect(_bookedChips(), findsWidgets);
      expect(find.byType(SlotLegend), findsOneWidget);

      // Another day selected: today's strip cell carries the booked dot.
      final Finder other = find.descendant(
        of: find.byType(WeekStripDay),
        matching: find.text('${d.day - 1}'),
      );
      await tester.tap(other.first);
      await tester.pumpAndSettle();
      expect(_stripDotColor(tester, d.day), SlotState.booked.accent);

      // Back on today: a template day off has nothing to revert.
      final Finder today = find.descendant(
        of: find.byType(WeekStripDay),
        matching: find.text('${d.day}'),
      );
      await tester.tap(today.first);
      await tester.pumpAndSettle();
      await _openDaySheet(tester);
      expect(find.byKey(const Key('override-delete')), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'SCH-D12 regression: a range-only save over an overridden date whose '
    'weekday is unchanged KEEPS the override — «Скинути до основного графіка» stays',
    (WidgetTester tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      // Template already covers today (validFrom == today) and today's weekday
      // is not touched by the apply below.
      _seedProdScenario(fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

      await _primeAndAssertOverrideState(tester, router);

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
      await tester.tap(find.byKey(const Key('btn-apply-schedule')));
      await tester.pumpAndSettle();

      final int putsBefore = fb.putScheduleCalls;
      final Finder save = find.byKey(const Key('btn-save-weekly-template'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(fb.putScheduleCalls, putsBefore + 1, reason: 'the range saved');
      expect(fb.lastWeeklyValidTo, isNotNull);

      // The server kept the override …
      expect(fb.overridesReplacedByTemplate, isEmpty);
      expect(fb.storedOverrideDates, hasLength(1));

      // … so «Графік» still shows the override hours and the day sheet still
      // offers «Скинути до основного графіка».
      await _openSchedule(tester, router);
      expect(
        find.text(_l10n.scheduleDaySummaryWorking(_oldSummary)),
        findsOneWidget,
      );
      await _openDaySheet(tester);
      expect(find.byKey(const Key('override-delete')), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
