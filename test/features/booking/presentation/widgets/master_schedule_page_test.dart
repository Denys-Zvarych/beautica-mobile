// Widget test — MasterSchedulePage Kyiv-anchored "today" (mobile-qa,
// 2026-08-03, backlog :226 follow-up).
//
// `MasterSchedulePage._today` (`master_schedule_page.dart:123`) derives via
// `kyivToday(ref.read(clockProvider))` — the SAME Kyiv-day derivation
// `SlotDateScreen` uses (`slot_picker_screen.dart:102`; see
// `slot_picker_test.dart`'s own "Kyiv-anchored today" group), which this
// widget mirrors closely: same `_today`/`_firstMonth`/`_lastMonth` shape in
// `initState`, same past-day gate (`day.isBefore(_today)` inside
// `_availabilityFrom`), same shared `MonthCalendar` rendering the calendar
// grid. Before this test the migration had ZERO coverage — the only existing
// test file that touches this widget
// (`booking_calendar_width_parity_test.dart`) is a pure layout-geometry
// regression guard (calendar width parity between the two booking flows) and
// never exercises a clock boundary at all.
//
// Anchored at the IDENTICAL Kyiv-boundary instant `slot_picker_test.dart`
// uses — 2026-08-01T22:30Z: UTC (and any bare host-local reading of it)
// calendar day = Aug 1; Kyiv calendar day (EEST, +3) = Aug 2 (01:30 local,
// already rolled over) — so a reversion of `_today` from `kyivToday` back to
// a bare device/UTC-day derivation is caught the same way on both flows.

import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/application/salon_booking_schedule_notifier.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/slot_repository.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot.dart';
import 'package:beautica_mobile/features/booking/domain/salon_master_schedule.dart';
import 'package:beautica_mobile/features/booking/domain/working_day.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_schedule_page.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/slot_chip.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/salon/domain/salon_service_catalog.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/month_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/calendar_columns.dart';
import '../../../../helpers/pump_app.dart';

/// Drives [masterId] from the DATE phase into the TIME phase directly
/// through the shared `salonBookingScheduleProvider` — mirrors exactly what
/// `SalonTimeScreen._handleNext` does on a «Далі» press
/// (`enterTimePhase`/[SalonScheduleEntry.viewingTime]). Needed because
/// forward navigation is CTA-driven now (see `master_schedule_page.dart`'s
/// file header), and this file bare-pumps `MasterSchedulePage` with no host
/// screen/CTA above it — a picked date alone no longer swaps the slide.
void _enterTimePhase(WidgetTester tester, String masterId) {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(MasterSchedulePage)),
  );
  container
      .read(salonBookingScheduleProvider.notifier)
      .enterTimePhase(masterId);
}

/// Reports every requested date as a working day (so `MonthCalendar`'s
/// day-gate ONLY reflects `MasterSchedulePage`'s own client-side `_today`
/// past-day check, never the fake's data) and records every
/// `getMasterSlots` call — the DATE (for the pre-existing Kyiv-anchoring
/// group below) and the FULL ordered `serviceIds` it was called with (Phase
/// 270 D3 group) — so a test can assert exactly what the screen resolved
/// "today" to, and exactly which assignment ids it queried.
///
/// [slotsToReturn] is additive (defaults to empty, preserving every
/// pre-existing caller's behaviour): the D2 group below needs a REAL slot to
/// tap so `_selectSlot`'s `onCompleted?.call()` path actually runs.
class _AlwaysWorkingCountingSlotRepository implements SlotRepository {
  _AlwaysWorkingCountingSlotRepository({
    this.slotsToReturn = const <BookingSlot>[],
  });

  final List<BookingSlot> slotsToReturn;
  int getMasterSlotsCallCount = 0;
  DateTime? lastSlotsDate;
  List<String>? lastServiceIds;
  DateTime? lastWorkingDaysFrom;
  DateTime? lastWorkingDaysTo;

  @override
  Future<List<WorkingDay>> getWorkingDays({
    required String masterId,
    required DateTime from,
    required DateTime to,
    List<String>? serviceIds,
    CancelToken? cancelToken,
  }) async {
    lastWorkingDaysFrom = from;
    lastWorkingDaysTo = to;
    final List<WorkingDay> days = <WorkingDay>[];
    for (
      DateTime d = from;
      !d.isAfter(to);
      d = d.add(const Duration(days: 1))
    ) {
      days.add(WorkingDay(date: d, working: true));
    }
    return days;
  }

  @override
  Future<List<BookingSlot>> getMasterSlots({
    required String masterId,
    required List<String> serviceIds,
    required DateTime date,
    CancelToken? cancelToken,
  }) async {
    getMasterSlotsCallCount++;
    lastSlotsDate = date;
    lastServiceIds = serviceIds;
    return slotsToReturn;
  }
}

/// JOB 1 (mobile-qa, 2026-08-23) — a per-DAY slot list, so switching dates on
/// the SAME live `MasterSchedulePage` State exercises `_bucketsFor`'s
/// identity-keyed memo (`master_schedule_page.dart:387-416`) across a genuine
/// cache MISS, not just its warm-cache hit path (every other fixture in this
/// file returns the identical list every call, which never forces a
/// recompute).
///
/// Every call returns a FRESH `List.of(...)` — never the same object twice —
/// mirroring what the real `salonMasterDaySlotsProvider` family does: a
/// different `date` is a different provider instance entirely, so its
/// `AsyncData` always wraps a new list, never the previous date's.
class _PerDaySlotRepository implements SlotRepository {
  _PerDaySlotRepository(this.slotsByDay);

  final Map<int, List<BookingSlot>> slotsByDay;

  @override
  Future<List<WorkingDay>> getWorkingDays({
    required String masterId,
    required DateTime from,
    required DateTime to,
    List<String>? serviceIds,
    CancelToken? cancelToken,
  }) async {
    final List<WorkingDay> days = <WorkingDay>[];
    for (
      DateTime d = from;
      !d.isAfter(to);
      d = d.add(const Duration(days: 1))
    ) {
      days.add(WorkingDay(date: d, working: true));
    }
    return days;
  }

  @override
  Future<List<BookingSlot>> getMasterSlots({
    required String masterId,
    required List<String> serviceIds,
    required DateTime date,
    CancelToken? cancelToken,
  }) async =>
      List<BookingSlot>.of(slotsByDay[date.day] ?? const <BookingSlot>[]);
}

const _kCatalogService = SalonCatalogService(
  id: 'svc-1',
  name: 'Манікюр з покриттям',
  durationLabel: '1 год',
  priceDisplay: '500 ₴',
  durationMinutes: 60,
  priceType: ServicePriceType.fixed,
  priceMin: 500,
);

const _kSchedule = SalonMasterSchedule(
  masterId: 'm1',
  firstName: 'Софія',
  lastName: 'Мельник',
  type: MasterType.salonMaster,
  services: <SalonCatalogService>[_kCatalogService],
  orderedMasterServiceIds: <String>['svc-1'],
);

// Phase 270 D3/D5 fixtures — a master with TWO assigned services. A
// single-service fixture (like [_kSchedule] above) could never distinguish
// "queried the full ordered list" from "queried only the first element",
// since both would have length 1 — see the mutation check on the D3 group
// below.
const _kCatalogServiceB = SalonCatalogService(
  id: 'svc-2',
  name: 'Педикюр',
  durationLabel: '1 год 30 хв',
  priceDisplay: '700 ₴',
  durationMinutes: 90,
  priceType: ServicePriceType.fixed,
  priceMin: 700,
);

const _kMultiSchedule = SalonMasterSchedule(
  masterId: 'm1',
  firstName: 'Софія',
  lastName: 'Мельник',
  type: MasterType.salonMaster,
  services: <SalonCatalogService>[_kCatalogService, _kCatalogServiceB],
  orderedMasterServiceIds: <String>['assign-svc-1', 'assign-svc-2'],
);

// Straddles the Kyiv/UTC day boundary — IDENTICAL to the clock instant the
// "Kyiv-anchored today" group above pins, so Kyiv "today" resolves to Aug 2
// (see that group's own header) in every group in this file.
// future-date-ok: this IS the fake clockProvider "now" (mirrors the identical instant pinned inline in the group above) — the whole point is a fixed instant straddling the Kyiv/UTC day boundary, which a now-relative offset cannot express.
final DateTime _kClockInstant = DateTime.utc(2026, 8, 1, 22, 30);

// JOB 1 fixtures — one slot on Kyiv "today" (Aug 2, morning), a DIFFERENT
// slot on Kyiv "tomorrow" (Aug 3, evening). August is Kyiv summer (EEST,
// UTC+3), so 05:00Z → 08:00 Kyiv (morning, `hour < 12`) and 15:00Z → 18:00
// Kyiv (evening, `hour >= 17`) — bucketing correctness itself is already
// pinned exhaustively by `slot_bucket_heading_tz_test.dart`; this file only
// needs the two buckets to be OBSERVABLY DIFFERENT so a stale-cache hit is
// distinguishable from a correct recompute.
final BookingSlot _kDay2MorningSlot = BookingSlot(
  // future-date-ok: fixed UTC instant, lands in a distinct bucket below.
  startAt: DateTime.utc(2026, 8, 2, 5),
  // future-date-ok: fixed UTC instant, lands in a distinct bucket below.
  endAt: DateTime.utc(2026, 8, 2, 5, 30),
  available: true,
);
final BookingSlot _kDay3EveningSlot = BookingSlot(
  // future-date-ok: fixed UTC instant, lands in a distinct bucket above.
  startAt: DateTime.utc(2026, 8, 3, 15),
  // future-date-ok: fixed UTC instant, lands in a distinct bucket above.
  endAt: DateTime.utc(2026, 8, 3, 15, 30),
  available: true,
);

/// The `label` of every rendered [SlotGroup], in render order — mirrors
/// `slot_bucket_heading_tz_test.dart`'s identical helper (reading the
/// widget's own field keeps this off both Cyrillic literals and
/// `forbid_cyrillic_finder.sh`).
List<String> _renderedGroupLabels(WidgetTester tester) => tester
    .widgetList<SlotGroup>(find.byType(SlotGroup))
    .map((SlotGroup g) => g.label)
    .toList(growable: false);

void main() {
  group('MasterSchedulePage — weekday letters (phase 778 D8)', () {
    for (final double width in <double>[360, 414]) {
      testWidgets('${width.toInt()} dp: each over its day column', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: <Object>[
            slotRepositoryProvider.overrideWith(
              (_) => _AlwaysWorkingCountingSlotRepository(),
            ),
            clockProvider.overrideWithValue(() => _kClockInstant),
          ],
        );
        await tester.pumpAndSettle();

        expectWeekdayLettersOverColumns(tester);
      });
    }
  });

  group('MasterSchedulePage — Kyiv-anchored "today" (mobile-qa, 2026-08-03, '
      'backlog :226)', () {
    testWidgets(
      'the day before Kyiv "today" renders PAST (untappable) even though it '
      'is still the SAME calendar day in UTC — a UTC/device-day _today would '
      'wrongly leave it selectable',
      (tester) async {
        // future-date-ok: this IS the fake clockProvider "now" — a fixed instant straddling the Kyiv/UTC day boundary is the whole point; a now-relative offset cannot express "an instant that crosses the Kyiv day boundary".
        final clockInstant = DateTime.utc(2026, 8, 1, 22, 30);
        final fake = _AlwaysWorkingCountingSlotRepository();

        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: <Object>[
            slotRepositoryProvider.overrideWith((_) => fake),
            clockProvider.overrideWithValue(() => clockInstant),
          ],
        );
        await tester.pumpAndSettle();

        // Still on the date phase, calendar rendered.
        expect(find.byKey(const Key('booking-month-calendar')), findsOneWidget);

        // Aug 1 is already YESTERDAY once "today" correctly resolves to Aug 2
        // in Kyiv — no GestureDetector (the disabled-cell shape), and tapping
        // it triggers no slot fetch / phase change.
        final Finder aug1Cell = find.byKey(const Key('booking-calendar-day-1'));
        expect(aug1Cell, findsOneWidget);
        expect(
          find.descendant(of: aug1Cell, matching: find.byType(GestureDetector)),
          findsNothing,
          reason:
              'Aug 1 is already YESTERDAY in Kyiv (today=Aug 2) even though '
              'it is still the SAME calendar day in UTC — a device/UTC-day '
              '_today would wrongly leave this cell tappable',
        );
        await tester.tap(aug1Cell, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(fake.getMasterSlotsCallCount, 0);
        expect(
          find.byKey(const Key('booking-month-calendar')),
          findsOneWidget,
          reason: 'tapping the disabled past cell must not advance the phase',
        );

        // Aug 2 — the correct Kyiv "today" — is tappable and records the
        // pick. Forward navigation into the TIME phase is CTA-driven now
        // (see `master_schedule_page.dart`'s file header) — there is no host
        // CTA on this bare-pumped page, so the picked date alone leaves the
        // slide on the calendar; drive `enterTimePhase` directly, mirroring
        // `SalonTimeScreen._handleNext`'s «Далі» action.
        final Finder aug2Cell = find.byKey(const Key('booking-calendar-day-2'));
        expect(aug2Cell, findsOneWidget);
        await tester.tapCalendarDay(2);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('booking-month-calendar')),
          findsOneWidget,
          reason:
              'picking a date no longer auto-advances the phase — the '
              'calendar must still be showing until the CTA commits it',
        );
        expect(
          fake.getMasterSlotsCallCount,
          0,
          reason: 'the TIME phase (and its slot fetch) has not opened yet',
        );

        _enterTimePhase(tester, 'm1');
        await tester.pumpAndSettle();

        expect(fake.getMasterSlotsCallCount, 1);
        expect(fake.lastSlotsDate, DateTime(2026, 8, 2));
        expect(
          find.byKey(const Key('booking-month-calendar')),
          findsNothing,
          reason: 'entering the TIME phase must swap away from the calendar',
        );
        expect(
          find.byKey(const Key('salon-schedule-no-slots-empty-state')),
          findsOneWidget,
          reason:
              'the fake returns zero slots for Aug 2 — the time phase must '
              'render the no-slots empty state, confirming the fetch resolved '
              'for the date the tap actually selected',
        );
      },
    );
  });

  group('MasterSchedulePage — N1: tapping a date renders it SELECTED '
      '(regression, 2026-08-23)', () {
    testWidgets(
      'should_renderTappedCellSelected_when_aDateIsPicked — master_schedule_'
      'page.dart:364 must thread the picked date into MonthCalendar.selected',
      (tester) async {
        final fake = _AlwaysWorkingCountingSlotRepository();

        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: <Object>[
            slotRepositoryProvider.overrideWith((_) => fake),
            clockProvider.overrideWithValue(() => _kClockInstant),
          ],
        );
        await tester.pumpAndSettle();

        final Finder calendar = find.byKey(const Key('booking-month-calendar'));
        expect(calendar, findsOneWidget);

        // BEFORE any tap, no cell is selected — `MonthCalendar`'s
        // `_MonthGrid._weekRow` only paints a `NeumorphicInset` recessed
        // trough behind a `CalendarSelectedRun`
        // (`shared/widgets/calendar_grid.dart:215-233`), and
        // `computeSelectedRuns` never emits a run with no day marked
        // `_DayInfo.selected`. This pins the PRE-tap baseline so the
        // post-tap assertion below is a genuine delta, not a trough that
        // was already there for some unrelated reason (e.g. the today
        // ring, which is a `Border`, never a `NeumorphicInset`).
        expect(
          find.descendant(of: calendar, matching: find.byType(NeumorphicInset)),
          findsNothing,
          reason:
              'no date has been picked yet — the calendar must render with '
              'no selection trough at all',
        );

        // Kyiv "today" under `_kClockInstant` is Aug 2 (see the group
        // above) — tap a later, unambiguously-available day so the cell
        // is real and tappable regardless of the past-day gate.
        final Finder aug5Cell = find.byKey(const Key('booking-calendar-day-5'));
        expect(aug5Cell, findsOneWidget);
        await tester.tapCalendarDay(5);
        await tester.pumpAndSettle();

        // Still on the DATE phase — forward navigation is CTA-driven (see
        // this file's header), so the tap must be visible on-screen, not
        // have already swapped away to the TIME phase.
        expect(calendar, findsOneWidget);

        // RENDERED visual proof, not just notifier state: the tapped
        // cell's own week row now paints the `NeumorphicInset` trough
        // (`calendar_grid.dart:215-233`, reached only via
        // `MonthCalendar.selected` → `_DayInfo.selected` →
        // `computeSelectedRuns`) — this is the exact pixel difference a
        // user sees as "the day highlighted". The N1 bug (`selected:
        // null` hardcoded at `master_schedule_page.dart:364`) left this
        // permanently absent no matter what was tapped, while the
        // `AsyncNotifier`/route-level state still recorded the pick —
        // asserting only the latter would NOT have caught the regression.
        expect(
          find.descendant(of: calendar, matching: find.byType(NeumorphicInset)),
          findsOneWidget,
          reason:
              'tapping Aug 5 must paint the selection trough behind that '
              'cell — this is what "the date renders selected" means '
              'visually; N1 shipped with the CTA correctly enabled while '
              'the calendar showed no selection at all',
        );

        // Accessibility corroboration — the tapped cell's OWN semantics
        // node (not the calendar's, not the notifier's) must flip to
        // `selected`. Reached via the SAME `info.selected` that drives the
        // trough above (`month_calendar.dart` `_dayCell`'s
        // `semanticsSelected: info.selected`), so this is a second,
        // independent rendered signal of the same underlying wiring bug.
        final SemanticsData aug5Data = tester
            .getSemantics(aug5Cell)
            .getSemanticsData();
        expect(
          aug5Data.flagsCollection.isSelected,
          Tristate.isTrue,
          reason:
              'the tapped cell must announce itself as selected to a '
              'screen reader',
        );
      },
    );
  });

  group('MasterSchedulePage — D3: the slot query carries EVERY assigned '
      'service (Phase 270)', () {
    testWidgets(
      'should_querySlotsForEveryAssignedService_when_theMasterHasMoreThanOne',
      (tester) async {
        final fake = _AlwaysWorkingCountingSlotRepository();

        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kMultiSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: <Object>[
            slotRepositoryProvider.overrideWith((_) => fake),
            clockProvider.overrideWithValue(() => _kClockInstant),
          ],
        );
        await tester.pumpAndSettle();

        // Kyiv "today" (see the group above) is Aug 2. Picking the date no
        // longer opens the TIME phase by itself (forward navigation is
        // CTA-driven — see the file header); drive `enterTimePhase` directly,
        // as `SalonTimeScreen._handleNext` would on a «Далі» press.
        await tester.tapCalendarDay(2);
        await tester.pumpAndSettle();
        _enterTimePhase(tester, 'm1');
        await tester.pumpAndSettle();

        expect(fake.getMasterSlotsCallCount, 1);
        expect(
          fake.lastServiceIds,
          <String>['assign-svc-1', 'assign-svc-2'],
          reason:
              'the slot query must carry EVERY assigned service\'s own '
              'assignment id, in order — not just the first one '
              '(Phase 270 D3). A single-service fixture could never fail '
              'this assertion, since length 1 == length 1 either way.',
        );
      },
    );
  });

  group('MasterSchedulePage — D2: onCompleted/keepAlive are OPTIONAL '
      '(Phase 270)', () {
    testWidgets('should_renderWithoutOnCompleted_when_thePageIsPumpedStandalone', (
      tester,
    ) async {
      // Pinned instants (not a bare host-local literal, and not compared
      // against the real wall clock via `isPast` — only formatted into a
      // chip key and tapped) — this fixture exists to bridge D2's slot-tap
      // assertion, not to test date arithmetic, so the exact wall-clock
      // hour is irrelevant.
      final BookingSlot slot = BookingSlot(
        startAt: DateTime.utc(
          2026,
          8,
          2,
          9,
        ), // future-date-ok: fixed slot instant just after the pinned clockInstant "today" (Aug 2) — never compared against the real wall clock
        endAt: DateTime.utc(
          2026,
          8,
          2,
          9,
          30,
        ), // future-date-ok: fixed slot instant just after the pinned clockInstant "today" (Aug 2) — never compared against the real wall clock
        available: true,
      );
      final fake = _AlwaysWorkingCountingSlotRepository(
        slotsToReturn: <BookingSlot>[slot],
      );

      await tester.pumpApp(
        // `onCompleted` and `keepAlive` are both DELIBERATELY omitted — D2
        // makes them optional so a bare-pumped page (no host slider to
        // report to) costs nothing.
        const Scaffold(
          body: MasterSchedulePage(
            schedule: _kSchedule,
            avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
          ),
        ),
        overrides: <Object>[
          slotRepositoryProvider.overrideWith((_) => fake),
          clockProvider.overrideWithValue(() => _kClockInstant),
        ],
      );
      await tester.pumpAndSettle();

      // Picking the date no longer opens the TIME phase by itself (forward
      // navigation is CTA-driven now — see the file header); drive
      // `enterTimePhase` directly, as `SalonTimeScreen._handleNext` would on
      // a «Далі» press.
      await tester.tapCalendarDay(2);
      await tester.pumpAndSettle();
      _enterTimePhase(tester, 'm1');
      await tester.pumpAndSettle();

      final Finder slotChip = find.byKey(
        Key('salon-slot-chip-${slot.startAt.toIso8601String()}'),
      );
      expect(slotChip, findsOneWidget);
      // `_selectSlot` is now a plain, synchronous state write — it no longer
      // calls `onCompleted` at all (see `master_schedule_page.dart`'s file
      // header: forward navigation moved entirely to the host CTA), so
      // there's no delayed callback left to bridge with a fixed wait. The
      // test's point survives unchanged: tapping the chip with no
      // `onCompleted` provided must not throw.
      await tester.tap(slotChip);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('SalonMasterSchedule.copyWith — D5: order is preserved verbatim '
      '(Phase 270)', () {
    test(
      'should_preserveAssignmentOrder_when_copyWithChangesAnUnrelatedField',
      () {
        final SalonMasterSchedule updated = _kMultiSchedule.copyWith(
          firstName: 'Оксана',
        );

        expect(
          updated.orderedMasterServiceIds,
          <String>['assign-svc-1', 'assign-svc-2'],
          reason:
              'copyWith must never reorder the chained-visit execution '
              'order (Phase 270 D5) — a reordered list silently '
              "reschedules the client's services.",
        );
      },
    );
  });

  group('MasterSchedulePage — JOB 1: didUpdateWidget refreshes the cached '
      'heading (mobile-qa, 2026-08-23)', () {
    testWidgets(
      'should_refreshCachedHeading_when_theSameStateIsReusedWithADifferentSchedule',
      (tester) async {
        final fake = _AlwaysWorkingCountingSlotRepository();
        final List<Object> overrides = <Object>[
          slotRepositoryProvider.overrideWith((_) => fake),
          clockProvider.overrideWithValue(() => _kClockInstant),
        ];

        // First pump — `initState` caches the SINGLE-service heading.
        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: overrides,
        );
        await tester.pumpAndSettle();
        expect(find.text(_kCatalogService.name), findsOneWidget);

        // Second pump — SAME tree shape (no explicit `key` on
        // `MasterSchedulePage`, so Flutter matches by runtimeType+slot) and
        // the SAME masterId ('m1' on both `_kSchedule` and
        // `_kMultiSchedule`), so this REUSES the same `State` and drives
        // `didUpdateWidget`, not `initState`. The pager can never exercise
        // this path — `salon_time_screen.dart` keys each slide by
        // `schedule.masterId`, so a different master is always a fresh
        // State — only an in-place schedule swap on a LIVE State (e.g. a
        // services refetch) reaches it.
        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kMultiSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: overrides,
        );
        await tester.pumpAndSettle();

        final String joined =
            '${_kCatalogService.name}, ${_kCatalogServiceB.name}';
        expect(
          find.text(joined),
          findsOneWidget,
          reason:
              'didUpdateWidget must recompute the cached heading when the '
              'SAME State is reused with a different `schedule` — a stale '
              'cache would silently show the wrong services on a live '
              'screen',
        );
        expect(
          find.text(_kCatalogService.name),
          findsNothing,
          reason:
              'the stale single-service heading must not survive the '
              'schedule swap',
        );
      },
    );
  });

  group('MasterSchedulePage — JOB 2: _joinServiceNames strips every '
      'Bidi_Control=Yes character (mobile-qa, 2026-08-23)', () {
    // The full Unicode `Bidi_Control=Yes` property set — U+061C ALM,
    // U+200E/U+200F, U+202A-202E, U+2066-2069 — pinned as a PROPERTY, not a
    // couple of hand-picked characters: a future omission from
    // `_bidiControlPattern` (`master_schedule_page.dart:179-181`) fails
    // immediately here instead of silently.
    //
    // As flagged by the 2026-08-23 security re-audit, U+061C (ALM) is
    // CURRENTLY MISSING from that pattern — the "U+061C ALM" case below is
    // EXPECTED TO FAIL (RED) until a follow-up one-character fix lands. It
    // is deliberately left failing rather than weakened or skipped, per
    // that audit's explicit instruction.
    const Map<String, String> bidiControlChars = <String, String>{
      'U+061C ALM': '\u061C',
      'U+200E LRM': '\u200E',
      'U+200F RLM': '\u200F',
      'U+202A LRE': '\u202A',
      'U+202B RLE': '\u202B',
      'U+202C PDF': '\u202C',
      'U+202D LRO': '\u202D',
      'U+202E RLO': '\u202E',
      'U+2066 LRI': '\u2066',
      'U+2067 RLI': '\u2067',
      'U+2068 FSI': '\u2068',
      'U+2069 PDI': '\u2069',
    };

    for (final MapEntry<String, String> entry in bidiControlChars.entries) {
      testWidgets(
        'should_stripFromHeading_when_theServiceNameContains_${entry.key}',
        (tester) async {
          final String dirtyName =
              '${entry.value}${_kCatalogService.name}${entry.value}';
          final SalonCatalogService dirtyService = SalonCatalogService(
            id: 'svc-bidi',
            name: dirtyName,
            durationLabel: _kCatalogService.durationLabel,
            priceDisplay: _kCatalogService.priceDisplay,
            durationMinutes: _kCatalogService.durationMinutes,
            priceType: _kCatalogService.priceType,
            priceMin: _kCatalogService.priceMin,
          );
          final SalonMasterSchedule dirtySchedule = SalonMasterSchedule(
            masterId: _kSchedule.masterId,
            firstName: _kSchedule.firstName,
            lastName: _kSchedule.lastName,
            type: _kSchedule.type,
            services: <SalonCatalogService>[dirtyService],
            orderedMasterServiceIds: const <String>['svc-bidi'],
          );
          final fake = _AlwaysWorkingCountingSlotRepository();

          await tester.pumpApp(
            Scaffold(
              body: MasterSchedulePage(
                schedule: dirtySchedule,
                avatarGradient: const <Color>[
                  Color(0xFFB89A7A),
                  Color(0xFF6A4A28),
                ],
              ),
            ),
            overrides: <Object>[
              slotRepositoryProvider.overrideWith((_) => fake),
              clockProvider.overrideWithValue(() => _kClockInstant),
            ],
          );
          await tester.pumpAndSettle();

          expect(
            find.text(_kCatalogService.name),
            findsOneWidget,
            reason:
                '${entry.key} must be stripped from the rendered heading, '
                'leaving the real service name unchanged',
          );
          expect(
            find.text(dirtyName),
            findsNothing,
            reason: 'the raw, un-sanitized name must never reach the screen',
          );
        },
      );
    }
  });

  group('MasterSchedulePage — JOB 2: _joinServiceNames collapses embedded '
      'whitespace to a single space (mobile-qa, 2026-08-23)', () {
    testWidgets(
      'should_collapseNewlineAndTabToASingleSpace_when_theServiceNameContainsThem',
      (tester) async {
        // Newline + tab embedded between two REAL, unmodified Cyrillic
        // names (`_kCatalogService.name`/`_kCatalogServiceB.name`, already
        // declared above — no new Cyrillic literal introduced here) proves
        // both halves of the collapse in one shot: the whitespace run
        // becomes exactly ONE space (not zero, not two), and the two real
        // names survive the strip byte-for-byte either side of it — the
        // "lossless for real names" half of JOB 2.
        final String dirtyName =
            '${_kCatalogService.name}\n\t${_kCatalogServiceB.name}';
        final SalonCatalogService dirtyService = SalonCatalogService(
          id: 'svc-ws',
          name: dirtyName,
          durationLabel: _kCatalogService.durationLabel,
          priceDisplay: _kCatalogService.priceDisplay,
          durationMinutes: _kCatalogService.durationMinutes,
          priceType: _kCatalogService.priceType,
          priceMin: _kCatalogService.priceMin,
        );
        final SalonMasterSchedule dirtySchedule = SalonMasterSchedule(
          masterId: _kSchedule.masterId,
          firstName: _kSchedule.firstName,
          lastName: _kSchedule.lastName,
          type: _kSchedule.type,
          services: <SalonCatalogService>[dirtyService],
          orderedMasterServiceIds: const <String>['svc-ws'],
        );
        final fake = _AlwaysWorkingCountingSlotRepository();

        await tester.pumpApp(
          Scaffold(
            body: MasterSchedulePage(
              schedule: dirtySchedule,
              avatarGradient: const <Color>[
                Color(0xFFB89A7A),
                Color(0xFF6A4A28),
              ],
            ),
          ),
          overrides: <Object>[
            slotRepositoryProvider.overrideWith((_) => fake),
            clockProvider.overrideWithValue(() => _kClockInstant),
          ],
        );
        await tester.pumpAndSettle();

        final String collapsed =
            '${_kCatalogService.name} ${_kCatalogServiceB.name}';
        expect(
          find.text(collapsed),
          findsOneWidget,
          reason:
              'an embedded newline+tab run must collapse to exactly ONE '
              'space, and both real service-name halves must survive '
              'unchanged either side of it',
        );
        expect(find.text(dirtyName), findsNothing);
      },
    );
  });

  group('MasterSchedulePage — FIX 2: date-step heading is the bare, bold '
      'service name(s), no wrapper sentence (mobile-qa, 2026-08-23)', () {
    testWidgets(
      'should_nameTheSingleService_when_theMasterHasOneAssignedService',
      (tester) async {
        final fake = _AlwaysWorkingCountingSlotRepository();

        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: <Object>[
            slotRepositoryProvider.overrideWith((_) => fake),
            clockProvider.overrideWithValue(() => _kClockInstant),
          ],
        );
        await tester.pumpAndSettle();

        // Built from the fixture's own `.name` field, never a hard-coded
        // Cyrillic literal in this file — `forbid_cyrillic_finder.sh` flags
        // any Cyrillic code point nested inside a `find.text(...)` call
        // regardless of paren depth, so the expected string must be
        // assembled from source, exactly like
        // `booking_success_calendar_test.dart`'s `serviceLabel` pattern.
        //
        // `find.text` requires an EXACT match against the rendered `Text`'s
        // `data`, so this alone also proves the old wrapper sentence
        // («Оберіть зручну дату для «X» — далі підберемо вільний час.») is
        // gone — a survival of that sentence would make this `findsNothing`.
        // The old sentence's ARB keys (`salonScheduleDateIntro`/
        // `salonScheduleDateIntroForServices`) no longer exist at all (FIX 2
        // dropped them from both `app_uk.arb`/`app_en.arb` — service names
        // are data, not translated UI copy), so there is nothing left to
        // assert their absence against.
        expect(
          find.text(_kCatalogService.name),
          findsOneWidget,
          reason:
              'a single-service master must see their OWN service named, '
              'bare and bold, on the date-step heading',
        );
      },
    );

    testWidgets(
      'should_nameAllServicesCommaJoinedInOrder_when_theMasterHasMultipleAssignedServices',
      (tester) async {
        final fake = _AlwaysWorkingCountingSlotRepository();

        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kMultiSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: <Object>[
            slotRepositoryProvider.overrideWith((_) => fake),
            clockProvider.overrideWithValue(() => _kClockInstant),
          ],
        );
        await tester.pumpAndSettle();

        // `_kMultiSchedule.services` is `[_kCatalogService, _kCatalogServiceB]`
        // — asserting BOTH names in THAT order, comma-joined, distinguishes
        // "joined every assigned service in order" from "joined only the
        // first" the same way the D3 group above distinguishes the slot
        // query's service-id list (a single-service fixture could never
        // fail either check).
        final String joined =
            '${_kCatalogService.name}, ${_kCatalogServiceB.name}';
        expect(
          find.text(joined),
          findsOneWidget,
          reason:
              'a multi-service master must see every assigned service '
              'named, comma-joined, in assignment order, bare and bold',
        );
      },
    );
  });

  group('MasterSchedulePage — JOB 1: _bucketsFor recomputes on a genuine '
      'slot-list identity change (mobile-qa, 2026-08-23)', () {
    testWidgets(
      'should_recomputeBuckets_when_switchingDatesOnTheSameLiveState',
      (tester) async {
        final repo = _PerDaySlotRepository(<int, List<BookingSlot>>{
          2: <BookingSlot>[_kDay2MorningSlot],
          3: <BookingSlot>[_kDay3EveningSlot],
        });
        final List<Object> overrides = <Object>[
          slotRepositoryProvider.overrideWith((_) => repo),
          clockProvider.overrideWithValue(() => _kClockInstant),
        ];

        await tester.pumpApp(
          const Scaffold(
            body: MasterSchedulePage(
              schedule: _kSchedule,
              avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
            ),
          ),
          overrides: overrides,
        );
        await tester.pumpAndSettle();

        // Kyiv "today" (Aug 2) — first bucket population. The memo has
        // nothing cached yet, so this is not itself informative about
        // invalidation; it only establishes the STARTING state the
        // date-switch below must move away from.
        await tester.tapCalendarDay(2);
        await tester.pumpAndSettle();
        _enterTimePhase(tester, 'm1');
        await tester.pumpAndSettle();

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(MasterSchedulePage)),
        );
        expect(
          _renderedGroupLabels(tester),
          <String>[l10n.bookingMorningLabel],
          reason: 'Aug 2 has a single morning slot and nothing else',
        );

        // Back to the DATE phase on the SAME live State (no remount — this
        // file's `_kSchedule.masterId` ('m1') never changes, so
        // `MasterSchedulePage`'s `State` — and its `_cachedSlots`/
        // `_cachedBuckets` fields — survive the round trip), then forward
        // into a DIFFERENT date. `clearDate` is invoked the same way
        // `_enterTimePhase` above invokes `enterTimePhase` — directly on the
        // shared notifier, mirroring what the real «Змінити»/edge-swipe/back
        // affordances do on `_clearDate()`.
        ProviderScope.containerOf(
          tester.element(find.byType(MasterSchedulePage)),
        ).read(salonBookingScheduleProvider.notifier).clearDate('m1');
        await tester.pumpAndSettle();

        await tester.tapCalendarDay(3);
        await tester.pumpAndSettle();
        _enterTimePhase(tester, 'm1');
        await tester.pumpAndSettle();

        expect(
          _renderedGroupLabels(tester),
          <String>[l10n.bookingEveningLabel],
          reason:
              'Aug 3 carries a DIFFERENT, freshly-fetched slot list (one '
              'evening slot, no morning slot at all). `_bucketsFor` must '
              'recompute off it rather than reuse Aug 2\'s cached '
              'morning-only split — a stale-cache bug here would silently '
              'keep showing Aug 2\'s slot under Aug 3\'s headings, or show '
              'no evening group at all',
        );
      },
    );
  });

  group('MasterSchedulePage — the booking horizon (phase 762 D3 / 763 D5)', () {
    testWidgets('24 months ahead is reachable, then › is disabled; day 1 is '
        'tappable, day 2 is past the horizon', (tester) async {
      final _AlwaysWorkingCountingSlotRepository fake =
          _AlwaysWorkingCountingSlotRepository();
      await tester.pumpApp(
        const Scaffold(
          body: MasterSchedulePage(
            schedule: _kSchedule,
            avatarGradient: <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
          ),
        ),
        overrides: <Object>[
          slotRepositoryProvider.overrideWith((_) => fake),
          clockProvider.overrideWithValue(() => _kClockInstant),
        ],
      );
      await tester.pumpAndSettle();
      final Finder next = find.byKey(const Key('booking-calendar-next-month'));
      // A disabled chevron has no gesture at all.
      bool enabled() => find
          .descendant(of: next, matching: find.byType(GestureDetector))
          .evaluate()
          .isNotEmpty;
      MonthCalendar calendar() => tester.widget<MonthCalendar>(
        find.byKey(const Key('booking-month-calendar')),
      );
      Finder handler(int d) => find.descendant(
        of: find.byKey(Key('booking-calendar-day-$d')),
        matching: find.byType(GestureDetector),
      );

      // Kyiv today is 2 August 2026: the last bookable day is 1 August 2028.
      for (int i = 0; i < 24; i++) {
        expect(enabled(), isTrue, reason: 'step $i');
        final DateTime month = calendar().visibleMonth;
        expect(
          fake.lastWorkingDaysTo,
          DateTime(month.year, month.month + 1, 0),
        );
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
      expect(calendar().visibleMonth, DateTime(2028, 8));
      expect(enabled(), isFalse);
      await tester.tap(next, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(calendar().visibleMonth, DateTime(2028, 8));

      expect(fake.lastWorkingDaysFrom, DateTime(2028, 8, 1));
      expect(fake.lastWorkingDaysTo, DateTime(2028, 8, 1));
      expect(handler(1), findsOneWidget);
      expect(handler(2), findsNothing);
    });
  });

  group('MasterSchedulePage — opens on the searched month (phase 763)', () {
    for (final (String name, DateTime? searched, DateTime expected)
        in <(String, DateTime?, DateTime)>[
          // future-date-ok: all relative to _kClockInstant (2 August 2026).
          (
            'a day two months ahead',
            DateTime(2026, 10, 20),
            DateTime(2026, 10),
          ),
          // future-date-ok: past relative to the pinned clock.
          ('a past day', DateTime(2026, 5, 3), DateTime(2026, 8)),
          // future-date-ok: past the pinned horizon.
          ('a day past the horizon', DateTime(2029, 3, 1), DateTime(2028, 8)),
          ('no day', null, DateTime(2026, 8)),
        ]) {
      testWidgets('$name → the right month, no day selected', (tester) async {
        await tester.pumpApp(
          Scaffold(
            body: MasterSchedulePage(
              schedule: _kSchedule,
              avatarGradient: const <Color>[
                Color(0xFFB89A7A),
                Color(0xFF6A4A28),
              ],
              initialVisibleDate: searched,
            ),
          ),
          overrides: <Object>[
            slotRepositoryProvider.overrideWith(
              (_) => _AlwaysWorkingCountingSlotRepository(),
            ),
            clockProvider.overrideWithValue(() => _kClockInstant),
          ],
        );
        await tester.pumpAndSettle();

        final MonthCalendar calendar = tester.widget<MonthCalendar>(
          find.byKey(const Key('booking-month-calendar')),
        );
        expect(calendar.visibleMonth, expected);
        expect(calendar.selected, isNull);
      });
    }
  });
}
