// Phase 14.1 — Widget tests for SlotDateScreen + SlotTimeScreen.
//
// Covers the phase doc's acceptance criteria:
//   1. Day selection loads that day's slots via SlotRepository.
//   2. "Далі" only advances once a day is selected.
//   3. Unavailable slots are not tappable (selection stays unset).
//   4. Selecting an available slot navigates to /booking/confirm with the
//      correct (masterId, serviceId, startAt) extras, threading a non-null
//      rescheduleBookingId through when present (the Phase 14.8 extension
//      point).
//
// Strategy: mounts the REAL production routes/screens via a test-local
// GoRouter mirroring app_router.dart's shape (bookingSlots → nested "time" →
// bookingConfirm), overriding [slotRepositoryProvider] with a hand-written
// fake so no real Dio request is ever made.

import 'package:flutter/rendering.dart';
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_selectors.dart';
import 'package:beautica_mobile/features/booking/application/slot_picker_notifier.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/slot_repository.dart';
import 'package:beautica_mobile/features/booking/domain/booking_confirm_args.dart';
import 'package:beautica_mobile/features/booking/domain/booking_create_seed.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot_picker_args.dart';
import 'package:beautica_mobile/features/booking/domain/create_master_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/working_day.dart';
import 'package:beautica_mobile/features/booking/presentation/slot_picker_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_strip.dart';
import 'package:beautica_mobile/features/master/presentation/master_role_label.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/month_calendar.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/slot_chip.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository_provider.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_summary_bar.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:beautica_mobile/shared/formatters/rating_text.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/dim_probe.dart';
import '../../../../integration_test/support/app_harness.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/back_router.dart';
import '../../../helpers/calendar_columns.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const _kMaster = Master(
  id: 'master-1',
  firstName: 'Олена',
  lastName: 'Ковальчук',
  avgRating: 4.8,
  reviewCount: 12,
  type: MasterType.independentMaster,
);

const _kService = MasterService(
  id: 'svc-1',
  serviceDefId: 'def-1',
  name: 'Манікюр з покриттям',
  durationMinutes: 60,
  priceMin: 500,
  priceDisplay: '500 ₴',
  category: 'MANICURE',
);

/// Phase 262 D1 — two more fixture services purely for the multi-service
/// walk-in availability pin (a walk-in visit is ONE ordered selection, never
/// `services.first`).
const _kService2 = MasterService(
  id: 'svc-2',
  serviceDefId: 'def-2',
  name: 'Педикюр',
  durationMinutes: 60,
  priceMin: 400,
  priceDisplay: '400 ₴',
  category: 'PEDICURE',
);

const _kService3 = MasterService(
  id: 'svc-3',
  serviceDefId: 'def-3',
  name: 'Брови',
  durationMinutes: 30,
  priceMin: 300,
  priceDisplay: '300 ₴',
  category: 'BROWS',
);

BookingSlotPickerArgs _args({
  String? rescheduleBookingId,
  WalkInGuest? guest,
  bool hideMasterIdentity = false,
  bool returnSlotToCaller = false,
  List<DateTimeRange> excludeWindows = const <DateTimeRange>[],
  String? returnRoute,
  DateTime? initialVisibleDate,
}) => BookingSlotPickerArgs(
  masterId: _kMaster.id,
  master: _kMaster,
  services: const <MasterService>[_kService],
  rescheduleBookingId: rescheduleBookingId,
  guest: guest,
  hideMasterIdentity: hideMasterIdentity,
  returnSlotToCaller: returnSlotToCaller,
  excludeWindows: excludeWindows,
  returnRoute: returnRoute,
  initialVisibleDate: initialVisibleDate,
);

const WalkInGuest _kGuest = WalkInGuest(
  name: 'Іван',
  surname: 'Петренко',
  phone: '+380501234567',
);

/// Records every call so the "loads slots on date change" criterion can be
/// asserted directly, and returns whatever [slotsToReturn] is configured —
/// or throws [errorToThrow] when set (mobile-qa M3: every screen's data
/// fetch needs a failure-path test, not just happy-path fixtures).
///
/// [getWorkingDays] defaults to "every requested day is working" (via
/// [workingDaysOverride] returning `null`), so day-tap fixtures written
/// before the Phase 14.14 calendar gate keep behaving exactly as before
/// without every test needing to configure it explicitly. Pass
/// [workingDaysOverride] to test the gate itself, or [workingDaysErrorToThrow]
/// to test its failure path.
class _FakeSlotRepository implements SlotRepository {
  _FakeSlotRepository(
    this.slotsToReturn, {
    this.errorToThrow,
    this.workingDaysOverride,
    this.workingDaysErrorToThrow,
  });

  List<BookingSlot> slotsToReturn;
  Object? errorToThrow;
  int callCount = 0;
  String? lastMasterId;
  String? lastServiceId;
  DateTime? lastDate;

  /// Phase 262 D1 — the FULL ordered `serviceIds` the most recent
  /// [getMasterSlots] call carried, additive alongside [lastServiceId]
  /// (which only ever captured the first). Lets a multi-service walk-in
  /// test assert the whole ordered list reached the wire, not just that
  /// SOME service id did.
  List<String>? lastServiceIds;

  /// Per-date override for [getWorkingDays]; `null` (the default) means
  /// every requested date resolves `working: true`. The callback also receives
  /// the `serviceId` the request carried, so a test can model the backend's
  /// two MODES (Phase 14.20): availability-aware when non-null vs the older
  /// schedule-shape signal when null — the exact discriminator the
  /// calendar-vs-slots regression pivots on.
  bool? Function(DateTime day, String? serviceId)? workingDaysOverride;
  Object? workingDaysErrorToThrow;
  int workingDaysCallCount = 0;
  String? lastWorkingDaysMasterId;
  DateTime? lastWorkingDaysFrom;
  DateTime? lastWorkingDaysTo;

  /// The `serviceId` the MOST RECENT [getWorkingDays] call carried. Phase
  /// 14.20 fix pins that the booking calendar threads
  /// `args.services.first.id` into the working-days query (so its `working`
  /// flags become availability-aware); `null` here would mean the calendar
  /// silently fell back to the duration-blind schedule-shape mode — the
  /// pre-fix bug.
  String? lastWorkingDaysServiceId;

  /// When set, [getWorkingDays] awaits this [Completer]'s future before
  /// resolving — lets a test hold a fetch "in flight" to assert the
  /// loading/reload UX (full-screen spinner on genuine first load; stale
  /// grid + thin top progress line on a month-step reload) instead of only
  /// ever observing the settled end state. Consumed once per call (the test
  /// re-assigns a fresh [Completer] before triggering the next gated fetch).
  Completer<void>? workingDaysGate;

  /// Dates to silently DROP from the [getWorkingDays] response (the
  /// requested `[from, to]` window still nominally covers them). Exercises
  /// `_availabilityFrom`'s "a day absent from the resolved set defaults to
  /// non-working" conservative fallback — distinct from
  /// [workingDaysOverride], which always returns an entry (explicitly
  /// `working: false`) for every requested day.
  Set<DateTime> omitFromWorkingDaysResponse = <DateTime>{};

  @override
  Future<List<BookingSlot>> getMasterSlots({
    required String masterId,
    required List<String> serviceIds,
    required DateTime date,
    CancelToken? cancelToken,
  }) async {
    callCount++;
    lastMasterId = masterId;
    // MO-2: these widget tests drive the single-service path (N=1), so the
    // first (only) id is captured into the existing single-String? field —
    // every assertion (`expect(fake.lastServiceId, _kService.id)`) is unchanged.
    lastServiceId = serviceIds.isEmpty ? null : serviceIds.first;
    lastServiceIds = List<String>.of(serviceIds);
    lastDate = date;
    final Object? err = errorToThrow;
    if (err != null) throw err;
    return slotsToReturn;
  }

  @override
  Future<List<WorkingDay>> getWorkingDays({
    required String masterId,
    required DateTime from,
    required DateTime to,
    List<String>? serviceIds,
    CancelToken? cancelToken,
  }) async {
    workingDaysCallCount++;
    lastWorkingDaysMasterId = masterId;
    lastWorkingDaysFrom = from;
    lastWorkingDaysTo = to;
    // MO-2: single-service path — collapse the one-element list back to the
    // String? discriminator these tests key the two working-days modes on.
    final String? serviceId = serviceIds == null || serviceIds.isEmpty
        ? null
        : serviceIds.first;
    lastWorkingDaysServiceId = serviceId;
    final Completer<void>? gate = workingDaysGate;
    if (gate != null) await gate.future;
    final Object? err = workingDaysErrorToThrow;
    if (err != null) throw err;
    final List<WorkingDay> days = <WorkingDay>[];
    for (
      DateTime d = from;
      !d.isAfter(to);
      d = d.add(const Duration(days: 1))
    ) {
      if (omitFromWorkingDaysResponse.contains(d)) continue;
      days.add(
        WorkingDay(
          date: d,
          working: workingDaysOverride?.call(d, serviceId) ?? true,
        ),
      );
    }
    return days;
  }
}

/// [_FakeSlotRepository] whose slot read waits for [gate] when set.
class _GatedSlotRepository extends _FakeSlotRepository {
  _GatedSlotRepository(super.slotsToReturn);

  Completer<void>? gate;
  CancelToken? lastToken;

  @override
  Future<List<BookingSlot>> getMasterSlots({
    required String masterId,
    required List<String> serviceIds,
    required DateTime date,
    CancelToken? cancelToken,
  }) async {
    lastToken = cancelToken;
    await gate?.future;
    return super.getMasterSlots(
      masterId: masterId,
      serviceIds: serviceIds,
      date: date,
      cancelToken: cancelToken,
    );
  }
}

/// Builds the test-local router mirroring `app_router.dart`'s bookingSlots /
/// bookingSlots/time / bookingConfirm shape, with the confirm route rendering
/// the received [BookingConfirmArgs] as plain text so tests can assert the
/// exact extras that arrived.
/// MAS-39 — taps [strip] (an inert, non-CLIENT strip) and asserts nothing
/// was pushed: the router location is unchanged and no profile stub mounted.
/// A real tap, not an `onTap == null` field check, so it pins behaviour.
Future<void> _expectStripTapNavigatesNowhere(
  WidgetTester tester,
  Finder strip,
) async {
  final GoRouter router = GoRouter.of(tester.element(strip));
  final String before = AppHarness.location(router);
  await tester.tap(strip, warnIfMissed: false);
  await tester.pumpAndSettle();
  expect(
    AppHarness.location(router),
    before,
    reason: 'a non-CLIENT viewer\'s strip is inert (MAS-39) — no push',
  );
  expect(find.textContaining('profile-stub:'), findsNothing);
}

GoRouter _router({required Widget dateScreen}) => GoRouter(
  initialLocation: RouteNames.bookingSlots,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.bookingSlots,
      builder: (context, state) => dateScreen,
      routes: <RouteBase>[
        GoRoute(
          path: 'time',
          builder: (context, state) =>
              SlotTimeScreen(args: state.extra! as BookingSlotPickerArgs),
        ),
      ],
    ),
    // MAS-39 — the public master profile the CLIENT-reschedule master strip
    // pushes; renders the received location so a test can assert the exact
    // booking-context URI.
    GoRoute(
      path: '/masters/:masterId',
      builder: (context, state) =>
          Scaffold(body: Text('profile-stub:${state.uri}')),
    ),
    GoRoute(
      path: RouteNames.bookingConfirm,
      builder: (context, state) {
        final BookingConfirmArgs args = state.extra! as BookingConfirmArgs;
        return Scaffold(
          body: Text(
            'confirm-stub:${args.masterId}:${args.services.first.id}:'
            '${args.startAt.toIso8601String()}:${args.rescheduleBookingId}:'
            'guest=${args.guest?.phone}:hideMasterIdentity='
            '${args.hideMasterIdentity}:returnRoute=${args.returnRoute}',
          ),
        );
      },
    ),
  ],
);

// One pinned clock for the app and for the day the test taps.
// future-date-ok: fixed instant judged against the pinned clockProvider only.
final DateTime _kPinnedNow = DateTime.utc(2026, 6, 15, 12);
DateTime _pinnedClock() => _kPinnedNow;

void main() {
  group('weekday letters (phase 778 D8)', () {
    for (final double width in <double>[360, 414]) {
      testWidgets('${width.toInt()} dp: each over its day column', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpRoutedApp(
          _router(dateScreen: SlotDateScreen(args: _args())),
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith(
              (_) => _FakeSlotRepository(const <BookingSlot>[]),
            ),
          ],
        );
        await tester.pumpAndSettle();

        expectWeekdayLettersOverColumns(tester);
      });
    }
  });

  testWidgets('a slot of another year: the bar carries it, 320 dp at 1.3 '
      '(778 D1)', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    // future-date-ok: fixed date judged against the pinned clockProvider only.
    final DateTime start = DateTime.utc(2027, 3, 9, 8);
    final BookingSlot slot = BookingSlot(
      startAt: start,
      endAt: start.add(const Duration(minutes: 30)),
      available: true,
    );
    // future-date-ok: fixed date judged against the pinned clockProvider only.
    final DateTime now = DateTime.utc(2026, 6, 15, 12);
    await tester.pumpRoutedApp(
      _router(dateScreen: SlotDateScreen(args: _args())),
      overrides: <Object>[
        clockProvider.overrideWithValue(() => now),
        slotRepositoryProvider.overrideWith(
          (_) => _FakeSlotRepository(<BookingSlot>[slot]),
        ),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tapCalendarDay(15);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('booking-summary-cta')));
    await tester.pumpAndSettle();
    final Finder chip = find.byType(SlotChip);
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();

    final String window = formatBookingWindow(
      start,
      start.add(Duration(minutes: _kService.durationMinutes)),
      now: now,
    );
    // i18n-finder-ok: the date label under test
    expect(window, startsWith('вт, 9 бер 2027 · 10:00'));
    final Finder label = find.text(window);
    expect(label, findsOneWidget);
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: label, matching: find.byType(RichText)),
          )
          .didExceedMaxLines,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  group('SlotPicker.reload (phase 780)', () {
    (ProviderContainer, _FakeSlotRepository) make() {
      final _FakeSlotRepository fake = _FakeSlotRepository(<BookingSlot>[]);
      final ProviderContainer container = ProviderContainer(
        overrides: [slotRepositoryProvider.overrideWith((_) => fake)],
      );
      addTearDown(container.dispose);
      addTearDown(container.listen(slotPickerProvider, (_, _) {}).close);
      return (container, fake);
    }

    test('asks for the same master, services and day; clears the pick', () async {
      final (ProviderContainer container, _FakeSlotRepository fake) = make();
      final SlotPicker picker = container.read(slotPickerProvider.notifier);
      // future-date-ok: a bare day token handed to a fake, never compared to now.
      final DateTime day = DateTime(2027, 3, 9);
      await picker.loadSlots(
        masterId: 'master-9',
        serviceIds: <String>['svc-a', 'svc-b'],
        date: day,
      );
      // future-date-ok: fixture instant handed to a fake, never compared to now.
      final DateTime at = DateTime.utc(2027, 3, 9, 13);
      picker.selectSlot(
        BookingSlot(
          startAt: at,
          endAt: at.add(const Duration(hours: 1)),
          available: true,
        ),
      );

      await picker.reload();

      expect(fake.callCount, 2);
      expect(fake.lastMasterId, 'master-9');
      expect(fake.lastServiceIds, <String>['svc-a', 'svc-b']);
      expect(fake.lastDate, day);
      expect(container.read(slotPickerProvider).selectedSlot, isNull);
    });

    test('page left while the list loads again: cancelled, no error', () async {
      final _GatedSlotRepository fake = _GatedSlotRepository(<BookingSlot>[]);
      final ProviderContainer container = ProviderContainer(
        overrides: [slotRepositoryProvider.overrideWith((_) => fake)],
      );
      container.listen(slotPickerProvider, (_, _) {});
      final SlotPicker picker = container.read(slotPickerProvider.notifier);
      await picker.loadSlots(
        masterId: 'master-9',
        serviceIds: <String>['svc-a'],
        // future-date-ok: a bare day token handed to a fake, never compared to now.
        date: DateTime(2027, 3, 9),
      );
      fake.gate = Completer<void>();
      final Future<void> reload = picker.reload();

      container.dispose();
      fake.gate!.complete();

      await expectLater(reload, completes);
      expect(fake.lastToken!.isCancelled, isTrue);
    });

    test('without a chosen day it sends nothing', () async {
      final (ProviderContainer container, _FakeSlotRepository fake) = make();

      await container.read(slotPickerProvider.notifier).reload();

      expect(fake.callCount, 0);
    });
  });

  group('SlotDateScreen', () {
    testWidgets('tapping an available day loads that day\'s slots', (
      tester,
    ) async {
      final fake = _FakeSlotRepository(const <BookingSlot>[]);
      final router = _router(dateScreen: SlotDateScreen(args: _args()));

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fake),
        ],
      );
      await tester.pumpAndSettle();

      final DateTime today = kyivToday(_pinnedClock);
      final Finder todayCell = find.byKey(
        Key('booking-calendar-day-${today.day}'),
      );
      expect(todayCell, findsOneWidget);

      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();

      expect(fake.callCount, 1);
      expect(fake.lastMasterId, _kMaster.id);
      expect(fake.lastServiceId, _kService.id);
      expect(fake.lastDate, DateTime(today.year, today.month, today.day));
    });

    // Phase 262 D1 — the chained-duration availability the walk-in path
    // (Phase 264's guest/service steps, out of scope here) will feed through
    // THIS exact screen: verified already-correct in source (no code change
    // needed, see the phase doc), pinned here as a behavioural test so a
    // future edit can't silently regress it back to `services.first`.
    testWidgets(
      'should_requestAllThreeServiceIds_when_walkInVisitHasThreeServices',
      (tester) async {
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(
          dateScreen: SlotDateScreen(
            args: BookingSlotPickerArgs(
              masterId: _kMaster.id,
              master: _kMaster,
              services: const <MasterService>[
                _kService,
                _kService2,
                _kService3,
              ],
              guest: _kGuest,
              hideMasterIdentity: true,
            ),
          ),
        );

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        final DateTime today = kyivToday(_pinnedClock);
        await tester.tapCalendarDay(today.day);
        await tester.pumpAndSettle();

        expect(fake.callCount, 1);
        expect(
          fake.lastServiceIds,
          <String>[_kService.id, _kService2.id, _kService3.id],
          reason:
              'the WHOLE ordered selection must reach getMasterSlots, '
              'in tap order — the visit is chained back-to-back from it',
        );
      },
    );

    testWidgets(
      'should_neverRequestOnlyFirstService_when_visitIsMultiService',
      (tester) async {
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(
          dateScreen: SlotDateScreen(
            args: BookingSlotPickerArgs(
              masterId: _kMaster.id,
              master: _kMaster,
              services: const <MasterService>[_kService, _kService2],
              guest: _kGuest,
              hideMasterIdentity: true,
            ),
          ),
        );

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        final DateTime today = kyivToday(_pinnedClock);
        await tester.tapCalendarDay(today.day);
        await tester.pumpAndSettle();

        expect(
          fake.lastServiceIds,
          isNot(equals(<String>[_kService.id])),
          reason:
              'the explicit services.first negative pin — a slot that '
              'fits only the FIRST of several services must never be offered '
              'as if it fit the whole visit',
        );
        expect(fake.lastServiceIds, hasLength(2));
      },
    );

    // Phase 273 D3 — the slot query must carry the MasterServiceAssignment
    // id (`MasterService.id`), never `serviceDefId`. The fixture's
    // `_kService.id` ('svc-1') and `.serviceDefId` ('def-1') are visibly
    // distinct so a regression that swapped one for the other cannot pass
    // vacuously.
    //
    // mutation check (phase-273, do not skip): swapping `s.id` for
    // `s.serviceDefId` in `_SlotDateScreenState._serviceIds`
    // (`slot_picker_screen.dart`) turns this RED — confirmed by hand during
    // this phase's implementation, then reverted; see the phase report.
    testWidgets('should_queryOneAssignmentId_when_openedForASingleService', (
      tester,
    ) async {
      final fake = _FakeSlotRepository(const <BookingSlot>[]);
      final router = _router(dateScreen: SlotDateScreen(args: _args()));

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fake),
        ],
      );
      await tester.pumpAndSettle();

      final DateTime today = kyivToday(_pinnedClock);
      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();

      expect(fake.callCount, 1);
      expect(fake.lastServiceIds, <String>[_kService.id]);
      expect(
        fake.lastServiceIds,
        isNot(contains(_kService.serviceDefId)),
        reason:
            'the slot query must carry the ASSIGNMENT id (svc-1), never '
            'the service-definition id (def-1) — phase-273 D3',
      );
    });

    // Phase 14.14 — real end-to-end wiring test: a day the WORKING-DAYS
    // provider marks non-working must be untappable, distinct from
    // `month_calendar_test.dart`'s isolated widget-level coverage of the
    // same contract.
    testWidgets(
      'a day the working-days fetch marks working:false cannot be selected '
      'and never loads slots',
      (tester) async {
        final DateTime today = kyivToday(_pinnedClock);
        final DateTime todayDateOnly = DateTime(
          today.year,
          today.month,
          today.day,
        );
        final fake = _FakeSlotRepository(
          const <BookingSlot>[],
          workingDaysOverride: (DateTime day, String? serviceId) =>
              day != todayDateOnly,
        );
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        final Finder todayCell = find.byKey(
          Key('booking-calendar-day-${today.day}'),
        );
        expect(todayCell, findsOneWidget);
        expect(
          find.descendant(
            of: todayCell,
            matching: find.byType(GestureDetector),
          ),
          findsNothing,
        );

        await tester.tap(todayCell, warnIfMissed: false);
        await tester.pumpAndSettle();

        // No slots fetch was ever triggered, and «Далі» stays disabled since
        // no date was selected.
        expect(fake.callCount, 0);
        await tester.tap(find.byKey(const Key('booking-summary-cta')));
        await tester.pumpAndSettle();
        expect(find.byType(SlotTimeScreen), findsNothing);
      },
    );

    // Phase 14.20 REGRESSION — the calendar-vs-slots availability bug. Before
    // the fix, `SlotDateScreen` requested working-days in SCHEDULE-SHAPE mode
    // (no serviceId): a day the master had intervals on rendered selectable
    // even when the chosen service's duration left zero bookable slots on it,
    // so tapping it dead-ended on «Немає вільного часу». The fix threads
    // `args.services.first.id` into the query so the `working` flag becomes
    // AVAILABILITY-AWARE.
    //
    // This test discriminates the two modes: the fake returns `working:false`
    // for TODAY ONLY when a serviceId rode along (availability-aware), and
    // `working:true` when it did not (the pre-fix schedule-shape path). So it
    // FAILS against the old behaviour — old code sends no serviceId → today
    // resolves working:true → the cell is tappable → it loads slots and the
    // flow advances to the dead-end — and PASSES now: the fix sends the
    // serviceId → today resolves working:false → the cell is inert.
    testWidgets(
      'a day bookable in schedule-shape mode but with no slot for the chosen '
      'service is disabled once the calendar is service-scoped (Phase 14.20 '
      'availability-aware gate) — never tappable, never loads slots',
      (tester) async {
        final DateTime today = kyivToday(_pinnedClock);
        final DateTime todayDateOnly = DateTime(
          today.year,
          today.month,
          today.day,
        );
        final fake = _FakeSlotRepository(
          const <BookingSlot>[],
          // Availability-aware mode (serviceId present): TODAY has no bookable
          // slot for this service → working:false. Schedule-shape mode
          // (serviceId null — the pre-fix request) is duration-blind and would
          // wrongly report it working:true. Discriminating on serviceId is
          // what makes this test catch the original bug rather than merely
          // re-proving the Phase 14.14 gate.
          workingDaysOverride: (DateTime day, String? serviceId) {
            if (serviceId == null) return true;
            return day != todayDateOnly;
          },
        );
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        // Sanity: the calendar really asked in availability-aware mode.
        expect(
          fake.lastWorkingDaysServiceId,
          _kService.id,
          reason:
              'the booking calendar must thread the primary service id into '
              'the working-days query — this is the Phase 14.20 fix under test',
        );

        final Finder todayCell = find.byKey(
          Key('booking-calendar-day-${today.day}'),
        );
        expect(todayCell, findsOneWidget);
        expect(
          find.descendant(
            of: todayCell,
            matching: find.byType(GestureDetector),
          ),
          findsNothing,
          reason:
              'a day the service-scoped endpoint marks working:false must '
              'render without a tap handler (old, schedule-shape code left it '
              'tappable — that IS the bug)',
        );

        await tester.tap(todayCell, warnIfMissed: false);
        await tester.pumpAndSettle();

        // No slots fetch fired, and «Далі» stays disabled (no date selected),
        // so the client can never reach the «Немає вільного часу» dead-end.
        expect(fake.callCount, 0);
        await tester.tap(find.byKey(const Key('booking-summary-cta')));
        await tester.pumpAndSettle();
        expect(find.byType(SlotTimeScreen), findsNothing);
      },
    );

    // Phase 14.20 positive counterpart — guards against OVER-disabling: a day
    // the availability-aware endpoint marks working:true must stay tappable
    // and still load its slots. Without this, a fix that disabled every day
    // would also make the regression above pass while breaking the app.
    testWidgets(
      'a day the service-scoped working-days query marks working:true stays '
      'enabled and loads its slots on tap',
      (tester) async {
        final DateTime today = kyivToday(_pinnedClock);
        final fake = _FakeSlotRepository(
          const <BookingSlot>[],
          // Availability-aware mode reports EVERY day working:true here.
          workingDaysOverride: (DateTime day, String? serviceId) => true,
        );
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        final Finder todayCell = find.byKey(
          Key('booking-calendar-day-${today.day}'),
        );
        expect(todayCell, findsOneWidget);
        expect(
          find.descendant(
            of: todayCell,
            matching: find.byType(GestureDetector),
          ),
          findsOneWidget,
          reason:
              'a working:true day must keep its tap handler — the gate must '
              'not over-disable available days',
        );

        await tester.tapCalendarDay(today.day);
        await tester.pumpAndSettle();

        expect(fake.callCount, 1);
        expect(fake.lastServiceId, _kService.id);
        expect(fake.lastDate, DateTime(today.year, today.month, today.day));
      },
    );

    // Phase 14.20 wiring pin — the working-days request the calendar issues
    // must carry `serviceId == args.services.first.id`. A future refactor that
    // dropped the serviceId (reverting to schedule-shape) would silently
    // reintroduce the calendar-vs-slots disagreement; this catches it directly
    // at the query boundary, independent of any particular day's verdict.
    testWidgets(
      'the booking calendar issues its working-days query with the primary '
      'service id (services.first.id), never schedule-shape (null)',
      (tester) async {
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        expect(fake.workingDaysCallCount, greaterThanOrEqualTo(1));
        expect(
          fake.lastWorkingDaysServiceId,
          isNotNull,
          reason:
              'the calendar must NOT fall back to schedule-shape mode — a null '
              'serviceId here is the pre-fix (Phase 14.20) bug',
        );
        expect(fake.lastWorkingDaysServiceId, _kService.id);
        expect(fake.lastWorkingDaysMasterId, _kMaster.id);
      },
    );

    // Phase 14.20 — the serviceId must survive a MONTH STEP. `_workingDaysQuery`
    // rebuilds per visible month; a regression that recomputed it without
    // `services.first.id` on the month-nav path would silently revert the
    // stepped-to month to schedule-shape mode (duration-blind) while the first
    // month stayed availability-aware — an inconsistency this pins directly at
    // the query boundary.
    testWidgets(
      'stepping to the next month re-issues the working-days query with the '
      'primary service id still attached (never drops to schedule-shape)',
      (tester) async {
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        expect(fake.workingDaysCallCount, 1);
        expect(fake.lastWorkingDaysServiceId, _kService.id);
        final DateTime firstMonthFrom = fake.lastWorkingDaysFrom!;

        await tester.tap(find.byKey(const Key('booking-calendar-next-month')));
        await tester.pumpAndSettle();

        expect(
          fake.workingDaysCallCount,
          2,
          reason: 'a month step must trigger a fresh working-days fetch',
        );
        expect(
          fake.lastWorkingDaysFrom!.isAfter(firstMonthFrom),
          isTrue,
          reason: 'the second fetch must be for the (later) stepped-to month',
        );
        expect(
          fake.lastWorkingDaysServiceId,
          _kService.id,
          reason:
              'the month-nav reload must keep threading services.first.id — '
              'dropping it here re-introduces the calendar-vs-slots '
              'disagreement for every month past the first',
        );
      },
    );

    // Phase 14.20 — proves the availability gate is NOT a today-only client
    // guard: a genuinely FUTURE day the service-scoped endpoint marks
    // working:false (fully booked / duration doesn't fit) is disabled just the
    // same, while a sibling future working:true day stays tappable.
    testWidgets(
      'a FUTURE day (not today) the service-scoped query marks working:false is '
      'disabled and untappable, while a sibling working:true future day is not',
      (tester) async {
        // Kyiv "today", not the DEVICE's today: `SlotDateScreen` derives its
        // own `_today` via `kyivToday(ref.read(clockProvider))`, so a month
        // computed off a bare `DateTime.now().month` would be the HOST's
        // month and can disagree with the screen's near a month boundary in
        // any non-Kyiv zone.
        final DateTime today = kyivToday(_pinnedClock);
        // The 15th of NEXT month is unconditionally in the future regardless
        // of when this test runs; the 16th is its always-working sibling.
        final DateTime nextMonth = DateTime(today.year, today.month + 1, 1);
        final DateTime disabledDay = DateTime(
          nextMonth.year,
          nextMonth.month,
          15,
        );
        final fake = _FakeSlotRepository(
          const <BookingSlot>[],
          // Availability-aware mode: only the 15th of next month is fully
          // booked for this service; every other day fits.
          workingDaysOverride: (DateTime day, String? serviceId) =>
              day != disabledDay,
        );
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        // Step onto the future month (every day there is > today).
        await tester.tap(find.byKey(const Key('booking-calendar-next-month')));
        await tester.pumpAndSettle();

        final Finder disabledCell = find.byKey(
          const Key('booking-calendar-day-15'),
        );
        expect(disabledCell, findsOneWidget);
        expect(
          find.descendant(
            of: disabledCell,
            matching: find.byType(GestureDetector),
          ),
          findsNothing,
          reason:
              'a future working:false day must be inert — the gate is '
              'availability-driven, not a today-only cutoff',
        );

        await tester.tap(disabledCell, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(fake.callCount, 0);

        // The sibling future day (working:true) keeps its tap handler — the
        // gate does not over-disable the whole future month.
        final Finder enabledCell = find.byKey(
          const Key('booking-calendar-day-16'),
        );
        expect(enabledCell, findsOneWidget);
        expect(
          find.descendant(
            of: enabledCell,
            matching: find.byType(GestureDetector),
          ),
          findsOneWidget,
          reason: 'a working:true future day must stay tappable',
        );
      },
    );

    // Regression guard (chrome-height clipping fix) — `MonthCalendar` sits
    // inside a `SingleChildScrollView`; on the default flutter_test surface
    // the surrounding chrome (top bar + master strip) can leave less
    // viewport than the 5-row grid needs, scrolling the last row or two out
    // of view. `tapCalendarDay` (test/helpers/pump_app.dart) fixes this with
    // `ensureVisible`, mirroring what a real user does by scrolling. This
    // test deliberately targets a day GUARANTEED to land in the grid's LAST
    // (5th) row — unlike "today" (whose row drifts with the calendar date
    // and would make a regression guard silently stop testing anything once
    // "today" happened to land in an earlier row) — so it keeps exercising
    // the scrolled-offscreen path no matter what date the suite runs on.
    testWidgets('a day in the calendar\'s guaranteed LAST row is reachable via '
        'ensureVisible and drives the same navigation as any other tappable '
        'day', (tester) async {
      // Day 29 always falls in the grid's 5th row (0-indexed row 4) for
      // any month with >=29 days: the grid is Monday-first, so the
      // leading-blank count before day 1 ranges 0..6, putting day 29's
      // flat cell index (leadingBlanks + 28) somewhere in 28..34 — and
      // every value in that range floor-divides by 7 to exactly 4. The
      // sole month without a day 29 is February in a non-leap year (28
      // days), so this walks forward from "today" to the first
      // >=29-day month, guaranteeing both a real day-29 cell AND that
      // it's strictly in the future (so the default "not in the past"
      // availability check never disqualifies it).
      // Kyiv "today", not the DEVICE's today — see the note on the
      // working:false future-day case above; the screen's own `_today` is
      // Kyiv-anchored, so this walk must start from the same calendar.
      final DateTime today = kyivToday(_pinnedClock);
      DateTime target = DateTime(today.year, today.month + 1, 1);
      int monthsAhead = 1;
      while (DateTime(target.year, target.month + 1, 0).day < 29) {
        target = DateTime(target.year, target.month + 1, 1);
        monthsAhead++;
      }

      final fake = _FakeSlotRepository(const <BookingSlot>[]);
      final router = _router(dateScreen: SlotDateScreen(args: _args()));

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fake),
        ],
      );
      await tester.pumpAndSettle();

      for (int i = 0; i < monthsAhead; i++) {
        await tester.tap(find.byKey(const Key('booking-calendar-next-month')));
        await tester.pumpAndSettle();
      }

      final Finder day29Cell = find.byKey(const Key('booking-calendar-day-29'));
      expect(day29Cell, findsOneWidget);

      await tester.tapCalendarDay(29);
      await tester.pumpAndSettle();

      expect(fake.callCount, 1);
      expect(fake.lastDate, DateTime(target.year, target.month, 29));

      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();
      expect(find.byType(SlotTimeScreen), findsOneWidget);
    });

    // Phase 14.14 QA gap-fix — the acceptance criterion "a day absent from
    // the resolved set defaults to non-working, never tappable" was
    // previously unverified: every existing fixture (including the test
    // above) always returns an explicit `working` entry for every requested
    // day, so `_availabilityFrom`'s `workingByDay[_dayKey(day)] ?? false`
    // fallback branch was never actually exercised.
    testWidgets(
      'a day silently absent from the working-days response defaults to '
      'non-working (conservative fallback), never tappable',
      (tester) async {
        final DateTime today = kyivToday(_pinnedClock);
        final DateTime todayDateOnly = DateTime(
          today.year,
          today.month,
          today.day,
        );
        final fake = _FakeSlotRepository(const <BookingSlot>[])
          ..omitFromWorkingDaysResponse = <DateTime>{todayDateOnly};
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        final Finder todayCell = find.byKey(
          Key('booking-calendar-day-${today.day}'),
        );
        expect(todayCell, findsOneWidget);
        expect(
          find.descendant(
            of: todayCell,
            matching: find.byType(GestureDetector),
          ),
          findsNothing,
          reason:
              'a day with no entry at all in the response must render as '
              'non-working, the same as an explicit working:false',
        );

        await tester.tap(todayCell, warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(fake.callCount, 0);
      },
    );

    // Phase 14.14 — the working-days fetch itself can fail (distinct from a
    // day resolving working:false): the calendar must show the retry state,
    // never a stuck spinner or a falsely-tappable grid.
    testWidgets(
      'when the working-days fetch fails, the calendar shows a retry state '
      'instead of the grid, and retry re-fetches successfully',
      (tester) async {
        final fake = _FakeSlotRepository(
          const <BookingSlot>[],
          workingDaysErrorToThrow: const NetworkFailure(),
        );
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
          // Disable Riverpod's default retry-on-build-failure: otherwise an
          // automatic retry can fire mid-`pumpAndSettle` (still failing,
          // since `workingDaysErrorToThrow` isn't cleared yet) and inflate
          // the call count asserted below non-deterministically.
          retry: (int _, Object _) => null,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('booking-calendar-retry')), findsOneWidget);
        expect(find.byKey(const Key('booking-month-calendar')), findsNothing);
        expect(fake.workingDaysCallCount, 1);

        // Retry succeeds this time → the grid replaces the retry state.
        fake.workingDaysErrorToThrow = null;
        await tester.tap(find.byKey(const Key('booking-calendar-retry')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('booking-calendar-retry')), findsNothing);
        expect(find.byKey(const Key('booking-month-calendar')), findsOneWidget);
        expect(fake.workingDaysCallCount, 2);
      },
    );

    // The working-days retry state is SCROLLABLE (so it cannot
    // RenderFlex-overflow and hide the retry button on a short viewport) AND
    // vertically CENTRED (so it does not look broken on a roomy one). Those
    // two requirements fight each other, and the naive way to satisfy the
    // first silently breaks the second: this body renders into an `Expanded`,
    // so a bare `SingleChildScrollView(child: Center(…))` hands its child
    // UNBOUNDED height, `Center` collapses to the child's own size, and the
    // content pins to the TOP. The fix is `LayoutBuilder` +
    // `ConstrainedBox(minHeight: constraints.maxHeight)`.
    //
    // Both halves are asserted, because each is invisible to the other's test.
    testWidgets(
      'the working-days retry state is vertically CENTRED in the calendar '
      'area when there is room — not pinned to the top',
      (tester) async {
        final fake = _FakeSlotRepository(
          const <BookingSlot>[],
          workingDaysErrorToThrow: const NetworkFailure(),
        );
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
          retry: (int _, Object _) => null,
        );
        await tester.pumpAndSettle();

        final Finder retry = find.byKey(const Key('booking-calendar-retry'));
        expect(retry, findsOneWidget);

        // The scroll viewport IS the calendar area (`_calendarBody`'s
        // `Expanded` slot), so its centre is what the content must line up on.
        final Rect viewport = tester.getRect(
          find
              .ancestor(of: retry, matching: find.byType(SingleChildScrollView))
              .first,
        );
        final Rect content = tester.getRect(
          find.ancestor(of: retry, matching: find.byType(Column)).first,
        );

        expect(
          viewport.height,
          greaterThan(content.height + 40),
          reason:
              'this assertion is only meaningful with slack to centre INTO — '
              'if the viewport ever shrinks to the content size, top-aligned '
              'and centred become indistinguishable and this test goes '
              'vacuously green',
        );
        expect(
          content.center.dy,
          closeTo(viewport.center.dy, 1.0),
          reason:
              'content top ${content.top} vs viewport top ${viewport.top}: a '
              'top-pinned body (the unbounded-height Center collapse) puts '
              'these two within a pixel of each other instead',
        );
      },
    );

    testWidgets(
      'the working-days retry state still scrolls — and does not overflow — '
      'when the calendar area is too short to fit it',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 460));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fake = _FakeSlotRepository(
          const <BookingSlot>[],
          workingDaysErrorToThrow: const NetworkFailure(),
        );
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
          retry: (int _, Object _) => null,
        );
        await tester.pumpAndSettle();

        // `pumpAndSettle` would already have thrown on a RenderFlex overflow
        // (see `helpers/overflow_guard.dart`); reaching here is half the
        // assertion. The other half is that the retry button — the only way
        // out of this state — is actually reachable rather than clipped
        // outside the viewport.
        final Finder retry = find.byKey(const Key('booking-calendar-retry'));
        expect(retry, findsOneWidget);

        // Non-vacuity guard. At a surface where the content already fits, a
        // top-pinned body and a scrolling one behave identically and this test
        // would prove nothing — so assert the body genuinely has to scroll.
        // (`minHeight: constraints.maxHeight` never CREATES scroll extent; it
        // only stops the content collapsing above the fold.)
        final ScrollPosition position = tester
            .state<ScrollableState>(
              find.ancestor(of: retry, matching: find.byType(Scrollable)).first,
            )
            .position;
        expect(
          position.maxScrollExtent,
          greaterThan(0),
          reason:
              'the calendar slot must be SHORTER than the error body here, or '
              'this test is not exercising the overflow path at all',
        );

        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();

        expect(fake.workingDaysCallCount, 2);
      },
    );

    // Phase 14.14 QA gap-fix — Decisions locked ("Loading/reload UX mirrors
    // MasterScheduleScreen's visual pattern: full-screen spinner on a
    // genuine first load ... cached-stale grid + thin top
    // LinearProgressIndicator on a month-step reload") and its matching
    // acceptance criterion were both previously unverified by any test —
    // only the settled end states (grid / retry state) were ever asserted,
    // never the in-flight loading UX itself.
    testWidgets(
      'the genuine first working-days load shows a full-screen spinner, '
      'not the grid, until the fetch resolves',
      (tester) async {
        final gate = Completer<void>();
        final fake = _FakeSlotRepository(const <BookingSlot>[])
          ..workingDaysGate = gate;
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        // Single pump: the fetch is gated in-flight, nothing settled yet.
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.byKey(const Key('booking-month-calendar')), findsNothing);
        expect(
          find.byType(LinearProgressIndicator),
          findsNothing,
          reason:
              'a genuine first load is a full-screen spinner, never the '
              'thin reload progress line (that is reload-only)',
        );

        gate.complete();
        await tester.pumpAndSettle();

        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byKey(const Key('booking-month-calendar')), findsOneWidget);
      },
    );

    testWidgets(
      'a month-navigation reload keeps the stale grid visible with a thin '
      'top progress line, instead of a jarring full-screen spinner',
      (tester) async {
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('booking-month-calendar')), findsOneWidget);
        expect(fake.workingDaysCallCount, 1);

        // Gate the NEXT fetch (the month-nav reload) and step forward.
        final gate = Completer<void>();
        fake.workingDaysGate = gate;
        await tester.tap(find.byKey(const Key('booking-calendar-next-month')));
        await tester.pump();

        expect(
          find.byKey(const Key('booking-month-calendar')),
          findsOneWidget,
          reason:
              'the (stale, previous-month) grid must stay mounted during a '
              'month-nav reload, not be replaced by a spinner',
        );
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          find.byType(LinearProgressIndicator),
          findsOneWidget,
          reason: 'a mid-flight reload shows the thin top progress line',
        );
        expect(fake.workingDaysCallCount, 2);

        gate.complete();
        await tester.pumpAndSettle();

        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.byKey(const Key('booking-month-calendar')), findsOneWidget);
      },
    );

    // mobile-qa Part 1 — the unified MasterStrip (`showRole: true,
    // showRating: true`) is now live on this screen, but no test asserted the
    // actual role/rating CONTENT ever rendered — only its presence via the
    // master's name (see `SlotTimeScreen`'s sibling test below). Locks in the
    // role label (via the shared `masterRoleLabel` helper, never a hardcoded
    // string — mobile-qa M2) and the "★4.8 (12)" rating readout, both scoped
    // to the MasterStrip descendant so a coincidental match elsewhere on
    // screen can't false-pass this.
    testWidgets(
      'shows the master\'s role label and ★rating(reviewCount) inside '
      'MasterStrip',
      (tester) async {
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
            isClientProvider.overrideWith((ref) => false),
          ],
        );
        await tester.pumpAndSettle();

        final Finder masterStrip = find.byType(MasterStrip);
        expect(masterStrip, findsOneWidget);

        // MAS-39 — a non-CLIENT viewer's strip is inert (the profile route is
        // `clientOnlyGuard`ed); a CLIENT's opens the profile (tests below).
        await _expectStripTapNavigatesNowhere(tester, masterStrip);
        expect(find.byType(SlotDateScreen), findsOneWidget);

        final l10n = AppLocalizations.of(tester.element(masterStrip));
        final String roleLabel = masterRoleLabel(_kMaster.type, l10n);
        expect(
          find.descendant(of: masterStrip, matching: find.text(roleLabel)),
          findsOneWidget,
          reason:
              'showRole:true must render masterRoleLabel(type, l10n) — for '
              'this fixture (independentMaster) that is '
              'l10n.masterRoleIndependent',
        );

        // `!` is deliberate: the fixture defines a non-null rating, and this
        // assertion must stay strict — falling back to the `—` placeholder
        // here would let a regression that drops the rating pass silently.
        final String ratingLabel = ratingText(_kMaster.avgRating!, 'uk');
        expect(
          find.descendant(of: masterStrip, matching: find.text(ratingLabel)),
          findsOneWidget,
          reason: 'showRating:true must render avgRating through ratingText',
        );

        expect(
          find.descendant(
            of: masterStrip,
            matching: find.text('(${_kMaster.reviewCount})'),
          ),
          findsOneWidget,
          reason:
              'reviewCount (12) is > 0 for this fixture, so the parenthetical '
              'review-count suffix must render alongside the rating',
        );
      },
    );

    testWidgets('«Далі» does not advance before a day is selected, and '
        'advances to the time screen once one is', (tester) async {
      final fake = _FakeSlotRepository(const <BookingSlot>[]);
      final router = _router(dateScreen: SlotDateScreen(args: _args()));

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fake),
        ],
      );
      await tester.pumpAndSettle();

      final Finder cta = find.byKey(const Key('booking-summary-cta'));
      expect(cta, findsOneWidget);

      // No day selected yet: tapping "Далі" must not navigate.
      await tester.tap(cta);
      await tester.pumpAndSettle();
      expect(find.byType(SlotTimeScreen), findsNothing);

      // Select today, then advance.
      final DateTime today = kyivToday(_pinnedClock);
      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();
      await tester.tap(cta);
      await tester.pumpAndSettle();

      expect(find.byType(SlotTimeScreen), findsOneWidget);
    });

    // ── Phase 260 — walk-in path hides the master identity card ───────────
    group('hideMasterIdentity (phase-260)', () {
      Future<void> pumpDateScreen(
        WidgetTester tester, {
        required BookingSlotPickerArgs args,
        bool? isClient,
      }) async {
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(dateScreen: SlotDateScreen(args: args));
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
            if (isClient != null)
              isClientProvider.overrideWith((ref) => isClient),
          ],
        );
        await tester.pumpAndSettle();
      }

      testWidgets('should_renderMasterStrip_when_hideMasterIdentityIsFalse', (
        tester,
      ) async {
        await pumpDateScreen(tester, args: _args());

        expect(find.byType(MasterStrip), findsOneWidget);
      });

      testWidgets('should_hideMasterStrip_when_hideMasterIdentityIsTrue', (
        tester,
      ) async {
        await pumpDateScreen(
          tester,
          args: _args(guest: _kGuest, hideMasterIdentity: true),
        );

        expect(find.byType(MasterStrip), findsNothing);
        expect(
          find.byWidgetPredicate(
            (Widget w) => w is Hero && w.tag == 'master-strip-${_kMaster.id}',
          ),
          findsNothing,
        );
      });

      testWidgets('should_removeTheGapAbove_when_hidden', (tester) async {
        await pumpDateScreen(tester, args: _args());
        final double shownDy = tester
            .getTopLeft(find.byType(CalendarWeekdayBar))
            .dy;

        await tester.pumpWidget(const SizedBox.shrink());
        await pumpDateScreen(
          tester,
          args: _args(guest: _kGuest, hideMasterIdentity: true),
        );
        final double hiddenDy = tester
            .getTopLeft(find.byType(CalendarWeekdayBar))
            .dy;

        expect(
          hiddenDy,
          lessThan(shownDy),
          reason:
              'hiding MasterStrip must also remove the SizedBox gap it '
              'sat above, or the walk-in date screen opens with dead space',
        );
      });

      testWidgets('should_keepMasterStrip_when_seedIsReschedule', (
        tester,
      ) async {
        await pumpDateScreen(
          tester,
          args: _args(rescheduleBookingId: 'booking-99'),
        );

        expect(find.byType(MasterStrip), findsOneWidget);
      });

      // ── MAS-39 — CLIENT reschedule: the strip opens the master profile ──
      testWidgets('should_pushBookingContextProfile_when_clientReschedule', (
        tester,
      ) async {
        await pumpDateScreen(
          tester,
          args: _args(rescheduleBookingId: 'booking-99'),
          isClient: true,
        );

        await tester.tap(find.byType(MasterStrip));
        await tester.pumpAndSettle();

        expect(
          find.text('profile-stub:/masters/master-1?fromBooking=1'),
          findsOneWidget,
        );
      });

      // MAS-39 (widened 2026-11-16) — a NEW booking's date step opens the
      // profile too; back returns to the date step with its pick intact
      // («Далі» still advances to «Час» without re-picking the day).
      testWidgets('should_pushBookingContextProfile_when_clientNewBooking', (
        tester,
      ) async {
        await pumpDateScreen(tester, args: _args(), isClient: true);

        await tester.tapCalendarDay(kyivToday(_pinnedClock).day);
        await tester.pumpAndSettle();

        await tester.tap(find.byType(MasterStrip));
        await tester.pumpAndSettle();
        final Finder stub = find.text(
          'profile-stub:/masters/master-1?fromBooking=1',
        );
        expect(stub, findsOneWidget);

        GoRouter.of(tester.element(stub)).pop();
        await tester.pumpAndSettle();
        expect(stub, findsNothing);
        expect(find.byType(SlotDateScreen), findsOneWidget);

        await tester.tap(find.byKey(const Key('booking-summary-cta')));
        await tester.pumpAndSettle();
        expect(
          find.byType(SlotTimeScreen),
          findsOneWidget,
          reason: 'the picked day survives the profile round-trip',
        );
      });

      testWidgets('should_keepMasterStripInert_when_nonClientReschedule', (
        tester,
      ) async {
        await pumpDateScreen(
          tester,
          args: _args(rescheduleBookingId: 'booking-99'),
          isClient: false,
        );

        // Staff/owner views: the profile route is `clientOnlyGuard`ed.
        await _expectStripTapNavigatesNowhere(tester, find.byType(MasterStrip));
        expect(find.byType(SlotDateScreen), findsOneWidget);
      });
    });
  });

  // ── mobile-qa (2026-08-02, backlog :226) — Kyiv-anchored `_today` ──────────
  //
  // `SlotDateScreen.initState` derives `_today` via `kyivToday(ref.read
  // (clockProvider))` (`slot_picker_screen.dart:102`), which gates both the
  // "past day, untappable" rule (`day.isBefore(_today)`) and the calendar's
  // "today" ring. Every OTHER test in this file (no `clockProvider`
  // override, so the widget reads the REAL device clock) computes its own
  // "today" via `kyivToday(_pinnedClock)` too — mobile-qa fix, 2026-08:
  // these used to read a bare `DateTime.now()`, which disagrees with the
  // widget's Kyiv-anchored `_today` for roughly a third of every 24h window
  // (UTC ~21:00–24:00, when Kyiv has already rolled to the next calendar
  // day) and deterministically taps an already-PAST, disabled "today" cell —
  // `tapCalendarDay` then silently no-ops and every downstream assertion in
  // the same test fails. This fixture (the dedicated Kyiv-vs-UTC group
  // below) still pins the derivation itself with an explicit fixed
  // `clockProvider` override, mirroring `booked_days_notifier_test.dart`'s
  // identical pattern for the "reaches the wire" notifier.
  group('SlotDateScreen — Kyiv-anchored "today" (mobile-qa, 2026-08-02, '
      'backlog :226)', () {
    testWidgets(
      'the day before Kyiv "today" renders PAST (untappable, no fetch) even '
      'though it is still the SAME calendar day in UTC — a UTC/device-day '
      '_today would wrongly leave it selectable',
      (tester) async {
        // 2026-08-01T22:30Z: UTC calendar day = Aug 1; Kyiv calendar day
        // (EEST, +3) = Aug 2 (01:30 local, already rolled over) — the same
        // fixture `kyiv_day_test.dart` uses for `kyivDayOf` itself.
        // future-date-ok: this IS the fake clockProvider "now" — a fixed instant straddling the Kyiv/UTC day boundary is the whole point; a now-relative offset cannot express "an instant that crosses the Kyiv day boundary".
        final DateTime clockInstant = DateTime.utc(2026, 8, 1, 22, 30);
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            slotRepositoryProvider.overrideWith((_) => fake),
            clockProvider.overrideWithValue(() => clockInstant),
          ],
        );
        await tester.pumpAndSettle();

        // Aug 1 is YESTERDAY once "today" correctly resolves to Aug 2 in
        // Kyiv — no GestureDetector (the same "disabled cell" shape the
        // working-days gate above uses), and tapping it triggers no fetch.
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
        expect(fake.callCount, 0);

        // Aug 2 — the correct Kyiv "today" — is tappable and loads slots.
        final Finder aug2Cell = find.byKey(const Key('booking-calendar-day-2'));
        expect(aug2Cell, findsOneWidget);
        await tester.tapCalendarDay(2);
        await tester.pumpAndSettle();
        expect(fake.callCount, 1);
        expect(fake.lastDate, DateTime(2026, 8, 2));
      },
    );
  });

  group('SlotDateScreen — the booking horizon (phase 762 D3 / 763 D5)', () {
    testWidgets('24 months ahead is reachable, then › is disabled; day 1 is '
        'tappable, day 2 is past the horizon', (tester) async {
      // future-date-ok: this IS the fake clockProvider "now"; Kyiv today is 2 August 2026, so the last bookable day is 1 August 2028.
      final DateTime clockInstant = DateTime.utc(2026, 8, 1, 22, 30);
      // "Working" for every day it is asked about: only the horizon can stop
      // day 2.
      final _FakeSlotRepository fake = _FakeSlotRepository(
        const <BookingSlot>[],
      );
      final router = _router(dateScreen: SlotDateScreen(args: _args()));
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          slotRepositoryProvider.overrideWith((_) => fake),
          clockProvider.overrideWithValue(() => clockInstant),
        ],
      );
      await tester.pumpAndSettle();
      final Finder next = find.byKey(const Key('booking-calendar-next-month'));
      // A disabled chevron has no gesture at all.
      bool enabled() => find
          .descendant(of: next, matching: find.byType(GestureDetector))
          .evaluate()
          .isNotEmpty;
      DateTime month() => tester
          .widget<MonthCalendar>(
            find.byKey(const Key('booking-month-calendar')),
          )
          .visibleMonth;
      Finder handler(int d) => find.descendant(
        of: find.byKey(Key('booking-calendar-day-$d')),
        matching: find.byType(GestureDetector),
      );

      for (int i = 0; i < 24; i++) {
        expect(enabled(), isTrue, reason: 'step $i');
        // A month before the last is asked for whole.
        expect(
          fake.lastWorkingDaysTo,
          DateTime(month().year, month().month + 1, 0),
        );
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
      expect(month(), DateTime(2028, 8));
      expect(enabled(), isFalse);
      await tester.tap(next, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(month(), DateTime(2028, 8));

      expect(fake.lastWorkingDaysFrom, DateTime(2028, 8, 1));
      expect(fake.lastWorkingDaysTo, DateTime(2028, 8, 1));
      expect(handler(1), findsOneWidget);
      expect(handler(2), findsNothing);
    });
  });

  group('SlotDateScreen — opens on the searched month (phase 763)', () {
    // future-date-ok: fake clockProvider "now"; Kyiv today is 10 August 2026.
    final DateTime clockInstant = DateTime.utc(2026, 8, 10, 9);

    for (final (String name, DateTime? searched, DateTime expected)
        in <(String, DateTime?, DateTime)>[
          // future-date-ok: all relative to the pinned clock above.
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
        final router = _router(
          dateScreen: SlotDateScreen(args: _args(initialVisibleDate: searched)),
        );
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            slotRepositoryProvider.overrideWith(
              (_) => _FakeSlotRepository(const <BookingSlot>[]),
            ),
            clockProvider.overrideWithValue(() => clockInstant),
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

  group('SlotTimeScreen', () {
    // `.utc` (mobile-qa 2026-08-03): these are genuine instants — a slot's
    // start/end — read only via `.hour` (bucketing) and `formatSlotTime`
    // (display), never compared against a Kyiv-derived date token, so `.utc`
    // is the correct anchor, not merely a gate-suppression. Previously bare
    // `DateTime(...)` — harmless while this file had no `clockProvider`
    // reference (Rule 1's zone-critical Stage-1 filter never looked at it),
    // but the "SlotDateScreen — Kyiv-anchored ..." group above now imports
    // `clockProvider`, so the WHOLE file is zone-critical and Rule 1 rightly
    // flags any bare arity>=4 `DateTime(` in it, this pair included.
    final BookingSlot available = BookingSlot(
      // future-date-ok: fixed instant read only via `.hour`/formatSlotTime (bucketing/display), never compared against isPast — see the group comment above.
      startAt: DateTime.utc(2026, 7, 20, 10),
      // future-date-ok: same as startAt above — bucketing/display only.
      endAt: DateTime.utc(2026, 7, 20, 11),
      available: true,
    );
    final BookingSlot unavailable = BookingSlot(
      // future-date-ok: fixed instant read only via `.hour`/formatSlotTime (bucketing/display), never compared against isPast — see the group comment above.
      startAt: DateTime.utc(2026, 7, 20, 12),
      // future-date-ok: same as startAt above — bucketing/display only.
      endAt: DateTime.utc(2026, 7, 20, 13),
      available: false,
    );

    /// Pumps the date screen (so its notifier stays mounted underneath), then
    /// pushes straight to the time screen with a FIXED [SlotPickerState] —
    /// avoids re-deriving the fixture through a real `loadSlots` round-trip.
    Future<GoRouter> pumpTimeScreen(
      WidgetTester tester, {
      required BookingSlotPickerArgs args,
      bool? isClient,
      _FakeSlotRepository? slots,
    }) async {
      final fake =
          slots ?? _FakeSlotRepository(<BookingSlot>[available, unavailable]);
      final router = _router(dateScreen: SlotDateScreen(args: args));

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fake),
          if (isClient != null)
            isClientProvider.overrideWith((ref) => isClient),
        ],
      );
      await tester.pumpAndSettle();

      // Tap "today" — always available regardless of which real-world date
      // the test runs on. The fake repository returns the SAME pre-seeded
      // fixture list ([available], [unavailable]) no matter which date is
      // requested, so the exact tapped day-of-month is irrelevant to the
      // fixture that ends up in `slotPickerProvider.slots`.
      final DateTime today = kyivToday(_pinnedClock);
      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      return router;
    }

    // Phase 780 — what the time page shows behind a refused time.
    for (final String outcome in <String>['offline', 'no time left']) {
      testWidgets('reload: a ring and no old list while it loads, then '
          '$outcome; the button stays off', (tester) async {
        final _GatedSlotRepository slots = _GatedSlotRepository(<BookingSlot>[
          available,
        ]);
        await pumpTimeScreen(tester, args: _args(), slots: slots);
        final Finder chip = find.byType(SlotChip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        bool enabled() => tester
            .widget<BookingSummaryBar>(find.byType(BookingSummaryBar))
            .enabled;
        expect(enabled(), isTrue);
        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(SlotTimeScreen)),
        );

        slots.gate = Completer<void>();
        unawaited(container.read(slotPickerProvider.notifier).reload());
        await tester.pump();

        expect(chip, findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(enabled(), isFalse);

        if (outcome == 'offline') {
          slots.errorToThrow = const NetworkFailure();
        } else {
          slots.slotsToReturn = <BookingSlot>[];
        }
        slots.gate!.complete();
        await tester.pumpAndSettle();

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(SlotTimeScreen)),
        );
        expect(
          find.text(
            outcome == 'offline'
                ? l10n.bookingDayUnavailableState
                : l10n.bookingNoSlotsTitle,
          ),
          findsOneWidget,
        );
        expect(chip, findsNothing);
        expect(enabled(), isFalse);
      });
    }

    // Regression test (feature addition, updated for the Phase 14.1
    // follow-up that deleted `_DayHeaderChip` — see `slot_picker_screen.dart`
    // `SlotTimeScreen.build`'s comment): `MasterStrip` now renders at the
    // top of `SlotTimeScreen` too, mirroring `SlotDateScreen`'s and
    // `master_schedule_page.dart`'s persistent-strip pattern — before this
    // change, the "who you're booking with" card was visible on the date
    // step but disappeared once the client advanced to the time step.
    // `SlotTimeScreen` used to ALSO render a `_DayHeaderChip` directly below
    // `MasterStrip`; that chip was later deleted outright because its
    // master-identity subtitle duplicated `MasterStrip`'s own content, so
    // this test now locks in BOTH halves of the current contract: MasterStrip
    // present and topmost, day-header text gone for good (not just
    // accidentally missing).
    // MAS-39 — the time step's strip opens the booking-context profile for a
    // CLIENT (new booking and reschedule alike); the non-CLIENT inert half is
    // pinned by the test below.
    testWidgets(
      'SlotTimeScreen master strip opens the booking-context profile on a '
      'CLIENT new booking (MAS-39)',
      (tester) async {
        await pumpTimeScreen(tester, args: _args(), isClient: true);

        final Finder strip = find.descendant(
          of: find.byType(SlotTimeScreen),
          matching: find.byType(MasterStrip),
        );
        await tester.tap(strip);
        await tester.pumpAndSettle();

        expect(
          find.text('profile-stub:/masters/master-1?fromBooking=1'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'shows MasterStrip as the sole top-of-screen card on SlotTimeScreen — '
      'the day header chip was intentionally removed, not merely absent',
      (tester) async {
        await pumpTimeScreen(tester, args: _args(), isClient: false);

        final Finder timeScreen = find.byType(SlotTimeScreen);
        expect(timeScreen, findsOneWidget);

        final Finder masterStrip = find.descendant(
          of: timeScreen,
          matching: find.byType(MasterStrip),
        );
        expect(
          masterStrip,
          findsOneWidget,
          reason:
              'MasterStrip was NOT rendered on SlotTimeScreen before this '
              'change — it must appear exactly once now',
        );

        // ── Phase 240 tappability policy (LOCKED) — the INERT half ────────
        //
        // MAS-39 (2026-11-16): the strip opens the master profile for a
        // CLIENT on every step (tests above); a non-CLIENT viewer (the
        // profile route is `clientOnlyGuard`ed) keeps it inert.
        await _expectStripTapNavigatesNowhere(tester, masterStrip);
        expect(timeScreen, findsOneWidget);

        // The master's name must render INSIDE MasterStrip itself, not just
        // somewhere on screen.
        final String masterName = '${_kMaster.firstName} ${_kMaster.lastName}'
            .trim();
        expect(
          find.descendant(of: masterStrip, matching: find.text(masterName)),
          findsOneWidget,
        );

        // `_DayHeaderChip` is gone: its day-label text must be ABSENT, not
        // just unlocated. Using the real formatter (not a hardcoded string)
        // keeps this assertion locale-agnostic per mobile-qa M2.
        final DateTime today = kyivToday(_pinnedClock);
        final DateTime todayDateOnly = DateTime(
          today.year,
          today.month,
          today.day,
        );
        expect(
          find.descendant(
            of: timeScreen,
            matching: find.text(formatBookingDayHeader(todayDateOnly)),
          ),
          findsNothing,
          reason:
              '_DayHeaderChip was intentionally deleted — its day-label '
              'text reappearing would mean it (or a duplicate) crept back',
        );

        // MasterStrip is the topmost card in the scrollable body: it must
        // render above the free-time section heading that now follows it
        // directly (no second card in between since the chip's removal).
        final l10n = AppLocalizations.of(tester.element(timeScreen));
        final Finder freeTimeHeading = find.descendant(
          of: timeScreen,
          matching: find.text(l10n.bookingFreeTimeHeading),
        );
        expect(freeTimeHeading, findsOneWidget);
        expect(
          tester.getTopLeft(masterStrip).dy,
          lessThan(tester.getTopLeft(freeTimeHeading).dy),
          reason:
              'MasterStrip must be the first thing rendered in the body, '
              'above the "Вільний час" heading',
        );
      },
    );

    // mobile-qa Part 1 — mirrors the SlotDateScreen test above: the same
    // MasterStrip flags (`showRole: true, showRating: true`) are also live on
    // this screen, so its rendered role/rating content needs its own
    // assertion rather than assuming it matches SlotDateScreen's coverage.
    testWidgets(
      'shows the master\'s role label and ★rating(reviewCount) inside '
      'MasterStrip on SlotTimeScreen',
      (tester) async {
        await pumpTimeScreen(tester, args: _args());

        final Finder timeScreen = find.byType(SlotTimeScreen);
        final Finder masterStrip = find.descendant(
          of: timeScreen,
          matching: find.byType(MasterStrip),
        );
        expect(masterStrip, findsOneWidget);

        final l10n = AppLocalizations.of(tester.element(timeScreen));
        final String roleLabel = masterRoleLabel(_kMaster.type, l10n);
        expect(
          find.descendant(of: masterStrip, matching: find.text(roleLabel)),
          findsOneWidget,
        );

        // `!` is deliberate: the fixture defines a non-null rating, and this
        // assertion must stay strict — falling back to the `—` placeholder
        // here would let a regression that drops the rating pass silently.
        final String ratingLabel = ratingText(_kMaster.avgRating!, 'uk');
        expect(
          find.descendant(of: masterStrip, matching: find.text(ratingLabel)),
          findsOneWidget,
        );

        expect(
          find.descendant(
            of: masterStrip,
            matching: find.text('(${_kMaster.reviewCount})'),
          ),
          findsOneWidget,
        );
      },
    );

    // Jump-fix regression test (debugger-recommended): `SlotDateScreen` and
    // `SlotTimeScreen` are nested `go_router` routes co-mounted on the SAME
    // Navigator during a real `CupertinoPageTransitionsBuilder` push (see
    // `slot_picker_screen.dart`'s file header + the `Hero` comments on both
    // `MasterStrip` usages). A prior 8dp top-padding mismatch between the two
    // screens' `MasterStrip` wrappers made the shared-`Hero` card visibly
    // "jump" the instant the push transition settled, even though the `Hero`
    // itself was wired correctly. This pins the padding half of that fix:
    // `MasterStrip` must land at the IDENTICAL vertical offset on both
    // screens, independent of navigation, so nothing hops when the `Hero`
    // flight ends.
    //
    // mobile-qa Part 2 re-verification (unified-card follow-up): both
    // `SlotDateScreen` and `SlotTimeScreen` now pass the SAME
    // `showRole: true, showRating: true` flags (they did not when this test
    // was first written), so `MasterStrip`'s intrinsic height grew on BOTH
    // sides by the same amount — the top-left `dy` this test reads is
    // unaffected by the card growing TALLER (that only pushes content below
    // it down, never the card's own top edge), so the offset-parity
    // assertion below is still measuring exactly what it always measured and
    // still holds. Confirmed by re-running this test after the flags were
    // enabled — not just assumed from the reasoning above.
    testWidgets(
      'MasterStrip renders at the identical vertical offset on SlotDateScreen '
      'and SlotTimeScreen, so the shared Hero never visibly jumps once the '
      'push transition settles',
      (tester) async {
        // SlotDateScreen — freshly pumped, no navigation involved yet.
        final fakeDate = _FakeSlotRepository(const <BookingSlot>[]);
        final dateRouter = _router(dateScreen: SlotDateScreen(args: _args()));
        await tester.pumpRoutedApp(
          dateRouter,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fakeDate),
          ],
        );
        await tester.pumpAndSettle();

        final Finder dateScreen = find.byType(SlotDateScreen);
        expect(dateScreen, findsOneWidget);
        final double dateScreenMasterStripTop = tester
            .getTopLeft(
              find.descendant(
                of: dateScreen,
                matching: find.byType(MasterStrip),
              ),
            )
            .dy;

        // SlotTimeScreen — reached via the SAME push navigation production
        // code takes, using the existing harness so the real transition
        // settles exactly as it does in the app.
        await pumpTimeScreen(tester, args: _args());

        final Finder timeScreen = find.byType(SlotTimeScreen);
        expect(timeScreen, findsOneWidget);
        final double timeScreenMasterStripTop = tester
            .getTopLeft(
              find.descendant(
                of: timeScreen,
                matching: find.byType(MasterStrip),
              ),
            )
            .dy;

        expect(
          timeScreenMasterStripTop,
          closeTo(dateScreenMasterStripTop, 0.5),
          reason:
              'SlotDateScreen and SlotTimeScreen must pad MasterStrip to the '
              'exact same vertical offset below the shared _BookingTopBar — '
              'a mismatch here IS the 8dp jump this test guards against '
              '(regression would be SlotTimeScreen using VelvetSpacing.sm '
              'instead of VelvetSpacing.md for its scroll-view top inset)',
        );
      },
    );

    // mobile-qa M3 / coverage gap closed 2026-07-02: neither this file nor
    // any prior QA pass exercised `SlotRepository.getMasterSlots` FAILING —
    // only empty/available/unavailable happy-path fixtures. `_SlotsSection`
    // renders the generic "no slots" copy for a genuine FETCH ERROR (no
    // scary error banner — see `slot_picker_screen.dart`'s
    // `_SlotsSection.build`), so this pins that a failure never crashes the
    // screen or leaves a stuck spinner, and that «Підтвердити» stays disabled
    // (no slot can ever be selected). Phase 14.15 note: a SUCCESSFUL fetch
    // that resolves to an empty list is a DIFFERENT, dedicated empty state
    // (`_NoSlotsEmptyState` — the fully-booked-day case) — see the separate
    // test below.
    testWidgets(
      'when the slots fetch fails, the day-unavailable message renders '
      'instead of crashing or leaving a spinner, and «Підтвердити» stays '
      'disabled',
      (tester) async {
        final fake = _FakeSlotRepository(
          const <BookingSlot>[],
          errorToThrow: const NetworkFailure(),
        );
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        final DateTime today = kyivToday(_pinnedClock);
        await tester.tapCalendarDay(today.day);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('booking-summary-cta')));
        await tester.pumpAndSettle();

        expect(find.byType(SlotTimeScreen), findsOneWidget);
        expect(fake.callCount, 1);

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SlotTimeScreen)),
        );
        expect(find.text(l10n.bookingDayUnavailableState), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(SlotChip), findsNothing);

        // No slot can be selected from an empty/failed render — the CTA
        // must never fire a navigation.
        await tester.tap(find.byKey(const Key('booking-summary-cta')));
        await tester.pumpAndSettle();
        expect(find.textContaining('confirm-stub:'), findsNothing);
      },
    );

    // Phase 14.15 — a WORKING day (it passed the Phase 14.14 calendar gate)
    // that resolves to zero bookable slots is fully booked, not errored.
    // Distinct dedicated empty state from the fetch-error test above.
    testWidgets(
      'a working day with zero slots renders the fully-booked empty state, '
      'and its CTA returns to the date screen',
      (tester) async {
        final fake = _FakeSlotRepository(const <BookingSlot>[]);
        final router = _router(dateScreen: SlotDateScreen(args: _args()));

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith((_) => fake),
          ],
        );
        await tester.pumpAndSettle();

        final DateTime today = kyivToday(_pinnedClock);
        await tester.tapCalendarDay(today.day);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('booking-summary-cta')));
        await tester.pumpAndSettle();

        expect(find.byType(SlotTimeScreen), findsOneWidget);
        expect(fake.callCount, 1);

        expect(
          find.byKey(const Key('booking-no-slots-empty-state')),
          findsOneWidget,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(SlotTimeScreen)),
        );
        expect(find.text(l10n.bookingNoSlotsTitle), findsOneWidget);
        expect(find.text(l10n.bookingNoSlotsMessage), findsOneWidget);
        // The generic fetch-error copy must NOT also render here — the two
        // empty states are mutually exclusive.
        expect(find.text(l10n.bookingDayUnavailableState), findsNothing);
        expect(find.byType(SlotChip), findsNothing);

        // The empty state's own CTA pops back to the date screen (mirrors
        // `_DayHeaderChip`'s «Змінити» affordance). `ensureVisible` first —
        // the empty-state block can render below the fold inside the
        // scrollable body.
        final Finder changeDateCta = find.byKey(
          const Key('booking-no-slots-change-date'),
        );
        await tester.ensureVisible(changeDateCta);
        await tester.pumpAndSettle();
        await tester.tap(changeDateCta);
        await tester.pumpAndSettle();
        expect(find.byType(SlotTimeScreen), findsNothing);
        expect(find.byType(SlotDateScreen), findsOneWidget);
      },
    );

    testWidgets('unavailable slot chips are not tappable — selecting one '
        'does not enable «Підтвердити»', (tester) async {
      await pumpTimeScreen(tester, args: _args());

      expect(find.byType(SlotTimeScreen), findsOneWidget);

      final Finder unavailableChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && !w.available,
      );
      expect(unavailableChip, findsOneWidget);

      await tester.tap(unavailableChip, warnIfMissed: false);
      await tester.pumpAndSettle();

      // Still on the time screen: the disabled CTA never fired a push.
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();
      expect(find.textContaining('confirm-stub:'), findsNothing);
    });

    testWidgets('selecting an available slot enables «Підтвердити» and '
        'navigates to /booking/confirm with the correct extras', (
      tester,
    ) async {
      await pumpTimeScreen(
        tester,
        args: _args(rescheduleBookingId: 'booking-99'),
      );

      final Finder availableChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && w.available,
      );
      expect(availableChip, findsOneWidget);

      await tester.tap(availableChip);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('confirm-stub:${_kMaster.id}:${_kService.id}:'),
        findsOneWidget,
      );
      expect(find.textContaining(':booking-99'), findsOneWidget);
    });

    // ── 2026-10-15 re-entrancy sweep (HIGH) — «Підтвердити» is single-flight.
    // Each push mints a NEW idempotency key, so stacked confirm screens meant
    // a duplicate booking after "back". Taps fired with NO pump between them
    // (a pump lets the pushed route cover the CTA and hides the bug).
    // Anti-vacuity: `pushOnce` -> `push` in `SlotTimeScreen._confirm` gives 3
    // confirm screens (verified when written).
    testWidgets('«Підтвердити» x3 with no pump between -> exactly 1 confirm '
        'route', (tester) async {
      await pumpTimeScreen(tester, args: _args());

      await tester.tap(
        find.byWidgetPredicate((Widget w) => w is SlotChip && w.available),
      );
      await tester.pumpAndSettle();

      final Finder cta = find.byKey(const Key('booking-summary-cta'));
      await tester.tap(cta);
      await tester.tap(cta);
      await tester.tap(cta);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('confirm-stub:', skipOffstage: false),
        findsOneWidget,
      );
    });

    // ── Phase 258 — the confirm args forward the guest seed verbatim ──────
    testWidgets('should_forwardGuestAndHideFlag_when_slotTimeScreenConfirms', (
      tester,
    ) async {
      await pumpTimeScreen(
        tester,
        args: _args(guest: _kGuest, hideMasterIdentity: true),
      );

      final Finder availableChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && w.available,
      );
      await tester.tap(availableChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      expect(find.textContaining('guest=${_kGuest.phone}'), findsOneWidget);
      expect(find.textContaining('hideMasterIdentity=true'), findsOneWidget);
      expect(find.textContaining('returnRoute=null'), findsOneWidget);
    });

    // Phase 383 (24.1f) — the owner walk-in chain's «Готово» landing is
    // forwarded verbatim onto the confirm args.
    testWidgets('should_forwardReturnRoute_when_ownerWalkInConfirms', (
      tester,
    ) async {
      await pumpTimeScreen(
        tester,
        args: _args(
          guest: _kGuest,
          hideMasterIdentity: true,
          returnRoute: RouteNames.ownerMasterBookings,
        ),
      );

      final Finder availableChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && w.available,
      );
      await tester.tap(availableChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('returnRoute=${RouteNames.ownerMasterBookings}'),
        findsOneWidget,
      );
    });

    testWidgets('should_forwardNulls_when_clientPathConfirms', (tester) async {
      await pumpTimeScreen(tester, args: _args());

      final Finder availableChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && w.available,
      );
      await tester.tap(availableChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      expect(find.textContaining('guest=null'), findsOneWidget);
      expect(find.textContaining('hideMasterIdentity=false'), findsOneWidget);
    });

    // ── Phase 260 — walk-in path hides the master identity card ───────────
    testWidgets(
      'should_renderMasterStrip_when_hideMasterIdentityIsFalse_onTimeScreen',
      (tester) async {
        await pumpTimeScreen(tester, args: _args());

        final Finder timeScreen = find.byType(SlotTimeScreen);
        expect(
          find.descendant(of: timeScreen, matching: find.byType(MasterStrip)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'should_hideMasterStrip_when_hideMasterIdentityIsTrue_onTimeScreen',
      (tester) async {
        await pumpTimeScreen(
          tester,
          args: _args(guest: _kGuest, hideMasterIdentity: true),
        );

        expect(find.byType(MasterStrip), findsNothing);
        expect(
          find.byWidgetPredicate(
            (Widget w) => w is Hero && w.tag == 'master-strip-${_kMaster.id}',
          ),
          findsNothing,
        );
      },
    );

    testWidgets('should_keepHeroPairSymmetric_when_hidden', (tester) async {
      // Pump the date screen hidden, push to the time screen hidden — both
      // ends of the shared 'master-strip-<id>' Hero tag must be absent
      // together, never just one (phase-260 D2's one-endpoint-flight
      // hazard).
      await pumpTimeScreen(
        tester,
        args: _args(guest: _kGuest, hideMasterIdentity: true),
      );

      expect(find.byType(MasterStrip), findsNothing);
      expect(
        find.byWidgetPredicate(
          (Widget w) => w is Hero && w.tag == 'master-strip-${_kMaster.id}',
        ),
        findsNothing,
      );
      // No exception was thrown reaching here — a stranded Hero flight
      // would have thrown during the push transition's settle above.
    });
  });

  // ── Phase 273 — returnSlotToCaller (D2) ──────────────────────────────────
  //
  // The salon schedule hub (Phase 275) opens the picker with
  // `await context.push<DateTime?>(RouteNames.bookingSlots, extra: args)`
  // instead of navigating in from `ServiceSelectorSheet`. This harness
  // mirrors exactly that: a stand-in "hub" screen with a button that pushes
  // the picker via `context.push` (never `router.go` — a pushed leaf
  // collapses to the parent path under `go` and a pop-value assertion would
  // pass vacuously) and records whatever value the awaited push resolves
  // with. Deliberately has NO `bookingConfirm` route registered — the whole
  // point of return mode is that the picker never reaches for it.
  // M684 (C13, R26) — the defensive self-pop on the nested time route.
  testWidgets('time step with no selected date pops back to the date step', (
    tester,
  ) async {
    final GoRouter router = _router(dateScreen: SlotDateScreen(args: _args()));
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        clockProvider.overrideWithValue(_pinnedClock),
        slotRepositoryProvider.overrideWith(
          (_) => _FakeSlotRepository(const <BookingSlot>[]),
        ),
      ],
    );
    await tester.pumpAndSettle();

    router
        .push<void>('${RouteNames.bookingSlots}/time', extra: _args())
        .ignore();
    await tester.pumpAndSettle();

    expect(AppHarness.location(router), RouteNames.bookingSlots);
    expect(find.byType(SlotDateScreen), findsOneWidget);
    expect(find.byType(SlotTimeScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('Phase 273 — returnSlotToCaller (D2)', () {
    Future<void> pumpHubHarness(
      WidgetTester tester, {
      required SlotRepository fake,
      required BookingSlotPickerArgs args,
      required void Function(DateTime?) onPopped,
    }) async {
      final router = GoRouter(
        initialLocation: '/hub',
        routes: <RouteBase>[
          GoRoute(
            path: '/hub',
            builder: (context, state) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const Key('open-picker'),
                  onPressed: () async {
                    final DateTime? result = await context.push<DateTime?>(
                      RouteNames.bookingSlots,
                      extra: args,
                    );
                    onPopped(result);
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: RouteNames.bookingSlots,
            builder: (context, state) =>
                SlotDateScreen(args: state.extra! as BookingSlotPickerArgs),
            routes: <RouteBase>[
              GoRoute(
                path: 'time',
                builder: (context, state) =>
                    SlotTimeScreen(args: state.extra! as BookingSlotPickerArgs),
              ),
            ],
          ),
        ],
      );
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fake),
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets('should_popWithTheChosenStart_when_returnSlotToCallerIsTrue', (
      tester,
    ) async {
      // Used only as the slot's own start/end (bucketing/display/
      // return-value equality) — never compared to isPast.
      // future-date-ok: fixed instant, see above.
      final DateTime start = DateTime.utc(2026, 7, 20, 10);
      final BookingSlot slot = BookingSlot(
        startAt: start,
        endAt: start.add(const Duration(hours: 1)),
        available: true,
      );
      final fake = _FakeSlotRepository(<BookingSlot>[slot]);
      DateTime? popped;
      bool resolved = false;

      await pumpHubHarness(
        tester,
        fake: fake,
        args: _args(returnSlotToCaller: true),
        onPopped: (DateTime? v) {
          resolved = true;
          popped = v;
        },
      );

      await tester.tap(find.byKey(const Key('open-picker')));
      await tester.pumpAndSettle();

      final DateTime today = kyivToday(_pinnedClock);
      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      final Finder availableChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && w.available,
      );
      expect(availableChip, findsOneWidget);
      await tester.tap(availableChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      expect(resolved, isTrue);
      expect(
        popped,
        start,
        reason: 'the popped value must be the TAPPED slot\'s start instant',
      );
      expect(
        find.byType(SlotTimeScreen),
        findsNothing,
        reason: 'the picker popped back to the hub, not pushed forward',
      );
      expect(find.byType(SlotDateScreen), findsNothing);
      expect(
        find.textContaining('confirm-stub:'),
        findsNothing,
        reason:
            'return mode must never build a BookingConfirmArgs / push '
            '/booking/confirm — there is no such route registered here',
      );
    });

    testWidgets('should_popWithNull_when_theClientBacksOutOfTheTimeScreen', (
      tester,
    ) async {
      final fake = _FakeSlotRepository(const <BookingSlot>[]);
      DateTime? popped = DateTime.utc(1999);
      bool resolved = false;

      await pumpHubHarness(
        tester,
        fake: fake,
        args: _args(returnSlotToCaller: true),
        onPopped: (DateTime? v) {
          resolved = true;
          popped = v;
        },
      );

      await tester.tap(find.byKey(const Key('open-picker')));
      await tester.pumpAndSettle();

      final DateTime today = kyivToday(_pinnedClock);
      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();
      expect(find.byType(SlotTimeScreen), findsOneWidget);

      // Back out of the time screen first — the hub's await must still be
      // PENDING (this only pops the nested 'time' route back to the date
      // screen, not the pushed root).
      await tester.tap(
        find.descendant(
          of: find.byType(SlotTimeScreen),
          matching: find.byKey(const Key('slot-picker-back')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SlotTimeScreen), findsNothing);
      expect(find.byType(SlotDateScreen), findsOneWidget);
      expect(
        resolved,
        isFalse,
        reason:
            'the hub push only resolves once the PUSHED ROOT (the date '
            'screen) is popped, not an inner nested route',
      );

      // Now back out of the date screen — the pushed root — resolving the
      // hub's await with null.
      await tester.tap(
        find.descendant(
          of: find.byType(SlotDateScreen),
          matching: find.byKey(const Key('slot-picker-back')),
        ),
      );
      await tester.pumpAndSettle();

      expect(resolved, isTrue);
      expect(popped, isNull);
    });
  });

  // ── mobile-perf MEDIUM finding — relay pop frame timing ──────────────────
  //
  // `_goToTime`'s `context.pop(result)` (slot_picker_screen.dart:269-277)
  // relays `SlotTimeScreen._confirm`'s own `context.pop(slot.startAt)` one
  // level further up, in the SAME async continuation that resumes the
  // instant the first pop's `Completer` drains as a microtask — before the
  // framework schedules the first pop's own reverse-transition frame. The
  // worry: does `SlotDateScreen` ever actually PAINT, fully revealed and
  // un-occluded, as the settled top route in between the two pops, or do
  // both pops resolve within the same frame-scheduling window with nothing
  // ever composited in between?
  //
  // `pumpAndSettle()` fast-forwards every animation to completion in one
  // call, so it is structurally incapable of observing a single intermediate
  // frame — this group steps frames by hand (`tester.pump(fixed 16ms)`,
  // never `pumpAndSettle`) across exactly the relay window and counts how
  // many frames show `SlotDateScreen` alone (i.e. `SlotTimeScreen` already
  // fully unmounted — its own reverse transition complete — but the hub's
  // `await context.push(...)` not yet resolved, so the picker hasn't handed
  // control back). That is the direct, on-screen definition of "the date
  // screen painted as a settled intermediate route": if the count is zero,
  // nothing ever occupied that state for a renderable frame; the framework
  // pipelines routes and elements from the widget tree, but by the time
  // rendering the second pop is issued in the same microtask drain that
  // resolves the first, both un-frame; a nonzero count means a real user
  // would see it.
  group('Phase 273 — relay pop frame timing (mobile-perf MEDIUM)', () {
    testWidgets('should_neverPaintSlotDateScreenAsASettledIntermediateFrame_'
        'when_relayingThePopBackToTheCaller', (tester) async {
      // Used only as the slot's own start/end (bucketing/display/return
      // equality) — never compared to isPast.
      // future-date-ok: fixed instant, mirrors the pop-relay group above.
      final DateTime start = DateTime.utc(2026, 7, 20, 10);
      final BookingSlot slot = BookingSlot(
        startAt: start,
        endAt: start.add(const Duration(hours: 1)),
        available: true,
      );
      final fake = _FakeSlotRepository(<BookingSlot>[slot]);
      DateTime? popped;
      bool resolved = false;

      final router = GoRouter(
        initialLocation: '/hub',
        routes: <RouteBase>[
          GoRoute(
            path: '/hub',
            builder: (context, state) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const Key('open-picker'),
                  onPressed: () async {
                    final DateTime? result = await context.push<DateTime?>(
                      RouteNames.bookingSlots,
                      extra: _args(returnSlotToCaller: true),
                    );
                    resolved = true;
                    popped = result;
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: RouteNames.bookingSlots,
            builder: (context, state) =>
                SlotDateScreen(args: state.extra! as BookingSlotPickerArgs),
            routes: <RouteBase>[
              GoRoute(
                path: 'time',
                builder: (context, state) =>
                    SlotTimeScreen(args: state.extra! as BookingSlotPickerArgs),
              ),
            ],
          ),
        ],
      );

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fake),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open-picker')));
      await tester.pumpAndSettle();

      final DateTime today = kyivToday(_pinnedClock);
      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      final Finder availableChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && w.available,
      );
      expect(availableChip, findsOneWidget);
      await tester.tap(availableChip);
      await tester.pumpAndSettle();
      expect(find.byType(SlotTimeScreen), findsOneWidget);

      // Fire the confirm tap that starts the relay, then step frames by
      // hand from here — the whole measurement window.
      await tester.tap(find.byKey(const Key('booking-summary-cta')));

      int settledDateScreenFrames = 0;
      for (int i = 0; i < 60 && !resolved; i++) {
        // fixed-wait-ok: sampling composited frames at a fixed ~16ms cadence
        // to directly OBSERVE the relay, not waiting on a condition — the
        // entire point of this test is per-frame inspection across a window
        // pumpUntilFound's poll-and-stop cannot provide (it would just stop
        // at the first match and never survey what came before/after).
        await tester.pump(const Duration(milliseconds: 16));
        final bool timeGone = find.byType(SlotTimeScreen).evaluate().isEmpty;
        final bool datePresent = find
            .byType(SlotDateScreen)
            .evaluate()
            .isNotEmpty;
        if (timeGone && datePresent && !resolved) {
          settledDateScreenFrames++;
        }
      }
      await tester.pumpAndSettle();

      expect(resolved, isTrue, reason: 'the hub push must eventually resolve');
      expect(popped, start);

      // THE MEASUREMENT. See slot_picker_screen.dart:269 for the recorded
      // result and the decision it drove.
      expect(
        settledDateScreenFrames,
        0,
        reason:
            'SlotDateScreen must never paint, fully unoccluded, as the '
            'settled top route during the relay — that would be a real, '
            'user-visible intermediate flash between SlotTimeScreen and '
            'the hub. A nonzero count here means _goToTime\'s relay pop '
            'needs to be deferred a frame (SchedulerBinding '
            'postFrameCallback), not merely called synchronously.',
      );
    });
  });

  // ── Phase 274 — excludeWindows client-side conflict exclusion ───────────
  group('Phase 274 — excludeWindows (D2/D3/D4/D5)', () {
    // Fixed instants (mirrors the SlotTimeScreen group's own fixtures
    // above) — read only via direct DateTime overlap arithmetic and
    // `.hour`/`formatSlotTime` (bucketing/display), never `isPast`.
    // future-date-ok: see the comment above.
    final DateTime slotAStart = DateTime.utc(2026, 7, 20, 10);
    // future-date-ok: see the comment above.
    final DateTime slotAEnd = DateTime.utc(2026, 7, 20, 11);
    final BookingSlot slotA = BookingSlot(
      startAt: slotAStart,
      endAt: slotAEnd,
      available: true,
    );

    // Back-to-back with slotA: starts exactly when slotA ends.
    final DateTime slotBStart = slotAEnd;
    // future-date-ok: see the comment above.
    final DateTime slotBEnd = DateTime.utc(2026, 7, 20, 12);
    final BookingSlot slotB = BookingSlot(
      startAt: slotBStart,
      endAt: slotBEnd,
      available: true,
    );

    // future-date-ok: see the comment above.
    final DateTime slotCStart = DateTime.utc(2026, 7, 20, 13);
    // future-date-ok: see the comment above.
    final DateTime slotCEnd = DateTime.utc(2026, 7, 20, 14);
    final BookingSlot slotC = BookingSlot(
      startAt: slotCStart,
      endAt: slotCEnd,
      available: true,
    );

    Finder chipFor(BookingSlot s) => find.byWidgetPredicate(
      (Widget w) =>
          w is SlotChip &&
          w.key == Key('slot-chip-${s.startAt.toIso8601String()}'),
    );

    Future<void> pumpTimeScreenWithSlots(
      WidgetTester tester, {
      required List<BookingSlot> slots,
      required BookingSlotPickerArgs args,
    }) async {
      final fake = _FakeSlotRepository(slots);
      final router = _router(dateScreen: SlotDateScreen(args: args));
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fake),
        ],
      );
      await tester.pumpAndSettle();
      final DateTime today = kyivToday(_pinnedClock);
      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();
    }

    testWidgets('should_showEverySlot_when_excludeWindowsIsEmpty', (
      tester,
    ) async {
      await pumpTimeScreenWithSlots(
        tester,
        slots: <BookingSlot>[slotA, slotB, slotC],
        args: _args(),
      );

      expect(find.byType(SlotChip), findsNWidgets(3));
    });

    testWidgets(
      'should_hideTheOverlappingSlot_when_anotherServiceOccupiesThatWindow',
      (tester) async {
        // Squarely inside slotA's [10:00, 11:00) window. Fixed, arbitrary —
        // compared only via direct DateTime arithmetic, never isPast.
        final DateTimeRange window = DateTimeRange(
          // future-date-ok: fixed, arbitrary — see above.
          start: DateTime.utc(2026, 7, 20, 10, 15),
          // future-date-ok: fixed, arbitrary — see above.
          end: DateTime.utc(2026, 7, 20, 10, 45),
        );
        await pumpTimeScreenWithSlots(
          tester,
          slots: <BookingSlot>[slotA, slotC],
          args: _args(excludeWindows: <DateTimeRange>[window]),
        );

        expect(chipFor(slotA), findsNothing);
        expect(chipFor(slotC), findsOneWidget);
      },
    );

    // D3 — the boundary case that matters most: a slot STARTING exactly
    // when an excluded window ENDS must stay bookable.
    testWidgets(
      'should_KEEP_theSlotStartingExactlyAtAnExcludedWindowEnd_when_backToBack',
      (tester) async {
        final DateTimeRange window = DateTimeRange(
          // Compared only via direct DateTime arithmetic, never isPast.
          // future-date-ok: fixed, arbitrary — see above.
          start: DateTime.utc(2026, 7, 20, 9),
          end: slotBStart, // 11:00 — exactly when slotB starts.
        );
        await pumpTimeScreenWithSlots(
          tester,
          slots: <BookingSlot>[slotB],
          args: _args(excludeWindows: <DateTimeRange>[window]),
        );

        expect(
          chipFor(slotB),
          findsOneWidget,
          reason:
              'the excluded window ends exactly when slotB starts — '
              'back-to-back, not a conflict (phase-274 D3)',
        );
      },
    );

    // D3's other boundary — a slot ENDING exactly when an excluded window
    // STARTS must also stay bookable.
    testWidgets(
      'should_KEEP_theSlotEndingExactlyAtAnExcludedWindowStart_when_backToBack',
      (tester) async {
        final DateTimeRange window = DateTimeRange(
          start: slotAEnd, // 11:00 — exactly when slotA ends.
          // Compared only via direct DateTime arithmetic, never isPast.
          // future-date-ok: fixed, arbitrary — see above.
          end: DateTime.utc(2026, 7, 20, 13),
        );
        await pumpTimeScreenWithSlots(
          tester,
          slots: <BookingSlot>[slotA],
          args: _args(excludeWindows: <DateTimeRange>[window]),
        );

        expect(
          chipFor(slotA),
          findsOneWidget,
          reason:
              'slotA ends exactly when the excluded window starts — '
              'back-to-back, not a conflict (phase-274 D3)',
        );
      },
    );

    // D2 — the picker's exclusion is a uniform, master-agnostic rule: the
    // filter takes only (start, end) windows, with no master parameter to
    // special-case on, so a "same master" window and a "cross master"
    // window are excluded identically. Two independent excluded windows,
    // covering two different slots, must hide BOTH.
    testWidgets('should_hideSameMasterOverlap_and_crossMasterOverlap_alike', (
      tester,
    ) async {
      final DateTimeRange windowOverA = DateTimeRange(
        start: slotAStart,
        end: slotAEnd,
      );
      final DateTimeRange windowOverC = DateTimeRange(
        start: slotCStart.add(const Duration(minutes: 15)),
        end: slotCEnd.subtract(const Duration(minutes: 15)),
      );
      await pumpTimeScreenWithSlots(
        tester,
        slots: <BookingSlot>[slotA, slotB, slotC],
        args: _args(excludeWindows: <DateTimeRange>[windowOverA, windowOverC]),
      );

      expect(chipFor(slotA), findsNothing);
      expect(chipFor(slotC), findsNothing);
      expect(
        chipFor(slotB),
        findsOneWidget,
        reason: 'slotB overlaps neither excluded window',
      );
    });

    // D5 — a fully-excluded day must explain WHY, naming the service this
    // picker instance is scheduling (the only name available to it —
    // `args.services.first.name`), not the generic fully-booked copy.
    testWidgets('should_explainTheConflict_when_everySlotOnTheDayIsExcluded', (
      tester,
    ) async {
      final DateTimeRange window = DateTimeRange(
        start: slotAStart,
        end: slotAEnd,
      );
      await pumpTimeScreenWithSlots(
        tester,
        slots: <BookingSlot>[slotA],
        args: _args(excludeWindows: <DateTimeRange>[window]),
      );

      expect(
        find.byKey(const Key('booking-all-slots-excluded-empty-state')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('booking-no-slots-empty-state')),
        findsNothing,
        reason:
            'the master DOES have a free slot here (slotA) — this must '
            'never render as the generic fully-booked state',
      );
      expect(find.byType(SlotChip), findsNothing);

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SlotTimeScreen)),
      );
      expect(find.text(l10n.bookingSlotsConflictTitle), findsOneWidget);
      expect(
        find.textContaining(_kService.name),
        findsWidgets,
        reason:
            'the empty state must name the conflicting service, not just '
            'say "no free slots" — phase-274 D5',
      );
    });
  });
  // SlotChip's unavailable face is `Opacity(0.7)` over a faint-label inset well.
  // That dim is the ONLY signal that a slot is not bookable beyond the label's
  // colour, and CI goldens discard layer opacity (Phase 299) — so it is probed
  // here through the real compositor (Phase 301).
  //
  // The two states cannot be one widget in two pumps (available:false changes
  // the face), so the control is an UNDIMMED replica of the unavailable face
  // built from the same public pieces (`NeumorphicInset`, `VelvetText.
  // bookSlotChip`, `BrandColors.faint`). The ratio chip : replica is the dim.
  group('Phase 301 — unavailable SlotChip dim (pixel probe)', () {
    const Key keyDim = Key('slot-dim-probe-dim');
    const Key keyFull = Key('slot-dim-probe-full');

    Widget cell(Key key, Widget child) => RepaintBoundary(
      key: key,
      child: ColoredBox(
        color: BrandColors.base,
        child: Padding(
          padding: const EdgeInsets.all(VelvetSpacing.md),
          child: SizedBox(width: 74, child: child),
        ),
      ),
    );

    testWidgets('unavailable chip composites to 0.7 of its undimmed face', (
      tester,
    ) async {
      await tester.pumpApp(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            cell(
              keyDim,
              SlotChip(
                time: '12:00',
                selected: false,
                available: false,
                onTap: () {},
              ),
            ),
            cell(
              keyFull,
              SizedBox(
                height: 40,
                child: NeumorphicInset(
                  radius: VelvetRadii.pill,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: VelvetSpacing.sm + 2,
                      ),
                      child: Text(
                        '12:00',
                        style: VelvetText.bookSlotChip.copyWith(
                          color: BrandColors.faint,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pump();

      await expectDimRatio(
        tester: tester,
        dimmed: find.byKey(keyDim),
        full: find.byKey(keyFull),
        ground: BrandColors.base,
        expected: 0.7,
        reason:
            'if the real face was restyled, update the replica in test/helpers/dim_probe_replicas.dart',
      );
    });
  });

  // -------------------------------------------------------------------------
  // Phase 487 — the empty week-grid tap's create seed (D2–D4).
  //
  // ONE pinned clock for the whole group (pattern M — both pinned): Monday
  // 2025-11-10 10:00 Kyiv. The seed day is Wednesday 2025-11-12 (EET, +2, so
  // Kyiv HH:mm = UTC (HH-2):mm). Every instant is in the past on purpose: the
  // picker compares days against the INJECTED clock only, never the host's.
  // -------------------------------------------------------------------------
  group('Phase 487 — create seed', () {
    final DateTime clockInstant = DateTime.utc(2025, 11, 10, 8);
    final DateTime wednesday = DateTime(2025, 11, 12);

    BookingSlot kyivSlot(int day, int hour, int minute) {
      final DateTime start = DateTime.utc(2025, 11, day, hour - 2, minute);
      return BookingSlot(
        startAt: start,
        endAt: start.add(const Duration(minutes: 60)),
        available: true,
      );
    }

    BookingSlot wed(int hour, int minute) => kyivSlot(12, hour, minute);

    Key chipKey(BookingSlot s) =>
        Key('slot-chip-${s.startAt.toIso8601String()}');

    BookingSlotPickerArgs seededArgs(BookingCreateSeed? seed) =>
        BookingSlotPickerArgs(
          masterId: _kMaster.id,
          master: _kMaster,
          services: const <MasterService>[_kService],
          guest: _kGuest,
          hideMasterIdentity: true,
          seed: seed,
        );

    Future<_FakeSlotRepository> pumpSeeded(
      WidgetTester tester, {
      required BookingCreateSeed? seed,
      required List<BookingSlot> slots,
      bool? Function(DateTime day, String? serviceId)? working,
    }) async {
      final fake = _FakeSlotRepository(slots, workingDaysOverride: working);
      final router = _router(
        dateScreen: SlotDateScreen(args: seededArgs(seed)),
      );
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          slotRepositoryProvider.overrideWith((_) => fake),
          clockProvider.overrideWithValue(() => clockInstant),
        ],
      );
      await tester.pumpAndSettle();
      return fake;
    }

    SlotPickerState pickerState(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(SlotDateScreen)),
        ).read(slotPickerProvider);

    Future<void> openTimeScreen(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();
      expect(find.byType(SlotTimeScreen), findsOneWidget);
    }

    bool chipSelected(WidgetTester tester, BookingSlot s) =>
        tester.widget<SlotChip>(find.byKey(chipKey(s))).selected;

    // MUTATION: skipped `_applySeed` in `_onSeedWorkingDays` → no day was
    // selected and this test failed. Restored.
    testWidgets('the seed day is selected and the exact chip is selected', (
      tester,
    ) async {
      final BookingSlot exact = wed(14, 30);
      final fake = await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: wednesday, minute: 14 * 60 + 30),
        slots: <BookingSlot>[wed(10, 0), exact, wed(16, 0)],
      );

      expect(fake.callCount, 1, reason: 'one slots read for the seed day');
      expect(fake.lastDate, wednesday);
      expect(
        tester
            .widget<MonthCalendar>(
              find.byKey(const Key('booking-month-calendar')),
            )
            .selected,
        wednesday,
      );
      expect(pickerState(tester).selectedSlot, exact);

      await openTimeScreen(tester);
      expect(chipSelected(tester, exact), isTrue);
      expect(chipSelected(tester, wed(16, 0)), isFalse);
    });

    testWidgets('INTERVAL fixture: a 14:30 tap that is not offered (tail) '
        'selects the next LATER chip', (tester) async {
      final BookingSlot next = wed(15, 0);
      await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: wednesday, minute: 14 * 60 + 30),
        slots: <BookingSlot>[wed(10, 0), wed(13, 0), next, wed(15, 30)],
      );
      await openTimeScreen(tester);
      expect(chipSelected(tester, next), isTrue);
    });

    testWidgets('EXPLICIT_TIMES fixture (10:00, 13:15) + seed 13:00 → 13:15', (
      tester,
    ) async {
      final BookingSlot declared = wed(13, 15);
      await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: wednesday, minute: 13 * 60),
        slots: <BookingSlot>[wed(10, 0), declared],
      );
      await openTimeScreen(tester);
      expect(chipSelected(tester, declared), isTrue);
      expect(chipSelected(tester, wed(10, 0)), isFalse);
    });

    testWidgets('nothing later → the last EARLIER chip', (tester) async {
      final BookingSlot lastEarlier = wed(12, 30);
      await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: wednesday, minute: 14 * 60 + 30),
        slots: <BookingSlot>[wed(9, 0), wed(11, 0), lastEarlier],
      );
      await openTimeScreen(tester);
      expect(chipSelected(tester, lastEarlier), isTrue);
    });

    testWidgets('no slots at all → the day is selected, no chip (the '
        'existing empty state)', (tester) async {
      await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: wednesday, minute: 14 * 60 + 30),
        slots: const <BookingSlot>[],
      );
      expect(pickerState(tester).selectedDate, wednesday);
      expect(pickerState(tester).selectedSlot, isNull);
    });

    testWidgets('seed day unavailable → no day selected, the seed MONTH is '
        'visible', (tester) async {
      final DateTime december = DateTime(2025, 12, 3);
      final fake = await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: december, minute: 14 * 60 + 30),
        slots: <BookingSlot>[kyivSlot(12, 14, 30)],
        working: (DateTime d, String? _) => d != december,
      );

      expect(fake.callCount, 0);
      expect(pickerState(tester).selectedDate, isNull);
      expect(
        tester
            .widget<MonthCalendar>(
              find.byKey(const Key('booking-month-calendar')),
            )
            .visibleMonth,
        DateTime(2025, 12, 1),
      );
    });

    // D4 — the seed is consumed once; a later day load never snaps to it.
    testWidgets('a user day change after the seed never re-snaps', (
      tester,
    ) async {
      final fake = await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: wednesday, minute: 14 * 60 + 30),
        slots: <BookingSlot>[wed(14, 30)],
      );
      expect(pickerState(tester).selectedSlot, wed(14, 30));

      // Thursday offers its own 14:30 — a re-applied seed would pick it.
      fake.slotsToReturn = <BookingSlot>[kyivSlot(13, 14, 30)];
      await tester.tapCalendarDay(13);
      await tester.pumpAndSettle();

      expect(pickerState(tester).selectedDate, DateTime(2025, 11, 13));
      expect(pickerState(tester).selectedSlot, isNull);
      await openTimeScreen(tester);
      expect(chipSelected(tester, kyivSlot(13, 14, 30)), isFalse);
    });

    testWidgets('a late seeded chip is scrolled into view on the time screen', (
      tester,
    ) async {
      // A phone-sized viewport and a dense day, so 21:00 starts BELOW the
      // fold (falsified: with the scroll disabled this test fails).
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final List<BookingSlot> day = <BookingSlot>[
        for (int m = 8 * 60; m <= 21 * 60; m += 15) wed(m ~/ 60, m % 60),
      ];
      final BookingSlot late = wed(21, 0);
      await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: wednesday, minute: 21 * 60),
        slots: day,
      );
      await openTimeScreen(tester);

      expect(chipSelected(tester, late), isTrue);
      final Rect chip = tester.getRect(find.byKey(chipKey(late)));
      final Size screen =
          tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(chip.top, greaterThanOrEqualTo(0));
      expect(chip.bottom, lessThanOrEqualTo(screen.height));
    });

    // Audit-fix (mobile-security LOW): an `at=` past the booking horizon
    // must not open (or select in) a month beyond it.
    testWidgets('seed ~28 months out → the last horizon month, no day or '
        'slot selected', (tester) async {
      // future-date-ok: past the pinned horizon (10 November 2027).
      final DateTime farDay = DateTime(2028, 3, 13);
      final fake = await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: farDay, minute: 14 * 60 + 30),
        slots: <BookingSlot>[kyivSlot(12, 14, 30)],
      );

      expect(fake.callCount, 0, reason: 'no slots read past the horizon');
      expect(pickerState(tester).selectedDate, isNull);
      expect(pickerState(tester).selectedSlot, isNull);
      expect(
        tester
            .widget<MonthCalendar>(
              find.byKey(const Key('booking-month-calendar')),
            )
            .visibleMonth,
        DateTime(2027, 11, 1),
      );
    });

    // Audit-fix (mobile-perf LOW): the one-time scroll anchor must not
    // reparent the selected chip, so a selection change keeps every chip's
    // State (no remount, animations uncut).
    testWidgets('a selection change on a seeded picker never remounts a chip', (
      tester,
    ) async {
      final BookingSlot seeded = wed(14, 30);
      final BookingSlot other = wed(16, 0);
      await pumpSeeded(
        tester,
        seed: BookingCreateSeed(day: wednesday, minute: 14 * 60 + 30),
        slots: <BookingSlot>[wed(10, 0), seeded, other],
      );
      await openTimeScreen(tester);
      expect(chipSelected(tester, seeded), isTrue);

      final State<SlotChip> seededBefore = tester.state(
        find.byKey(chipKey(seeded)),
      );
      final State<SlotChip> otherBefore = tester.state(
        find.byKey(chipKey(other)),
      );

      await tester.tap(find.byKey(chipKey(other)));
      await tester.pumpAndSettle();

      expect(chipSelected(tester, other), isTrue);
      expect(chipSelected(tester, seeded), isFalse);
      expect(
        identical(tester.state(find.byKey(chipKey(seeded))), seededBefore),
        isTrue,
        reason: 'previously selected chip kept its State',
      );
      expect(
        identical(tester.state(find.byKey(chipKey(other))), otherBefore),
        isTrue,
        reason: 'newly selected chip kept its State',
      );
    });

    testWidgets('seed == null: nothing is preselected (unchanged picker)', (
      tester,
    ) async {
      final fake = await pumpSeeded(
        tester,
        seed: null,
        slots: <BookingSlot>[wed(14, 30)],
      );
      expect(fake.callCount, 0);
      expect(pickerState(tester).selectedDate, isNull);
      expect(
        tester
            .widget<MonthCalendar>(
              find.byKey(const Key('booking-month-calendar')),
            )
            .visibleMonth,
        DateTime(2025, 11, 1),
      );
    });
  });

  // M559 — provider walk-in: a day off stays faint but tappable and opens the
  // add-hours popup; the client picker (allowAddHours=false) is unchanged.
  group('SlotDateScreen — M559 add-hours day-off popup', () {
    // Fixed fake clock instant (Kyiv Aug 10 2026), not a now-relative offset.
    // future-date-ok: clockProvider is pinned to this instant
    final DateTime clockInstant = DateTime.utc(2026, 8, 10, 9);

    BookingSlotPickerArgs walkInArgs({required bool allowAddHours}) =>
        BookingSlotPickerArgs(
          masterId: _kMaster.id,
          master: _kMaster,
          services: const <MasterService>[_kService],
          guest: _kGuest,
          hideMasterIdentity: true,
          allowAddHours: allowAddHours,
        );

    Future<ProviderContainer> pumpPicker(
      WidgetTester tester, {
      required bool allowAddHours,
      EffectiveSource source = EffectiveSource.overrideDayOff,
    }) async {
      final fake = _FakeSlotRepository(const <BookingSlot>[])
        ..workingDaysOverride = (DateTime day, String? _) => day.day != 12;
      final router = _router(
        dateScreen: SlotDateScreen(
          args: walkInArgs(allowAddHours: allowAddHours),
        ),
      );
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          slotRepositoryProvider.overrideWith((_) => fake),
          clockProvider.overrideWithValue(() => clockInstant),
          scheduleRepositoryProvider.overrideWith(
            (ref, scope) => _EffectiveOnlyScheduleRepo(<EffectiveDay>[
              for (int d = 1; d <= 31; d++)
                EffectiveDay(
                  date: DateTime(2026, 8, d),
                  source: d == 12 ? source : EffectiveSource.template,
                  intervals: d == 12
                      ? <WorkInterval>[]
                      : <WorkInterval>[
                          WorkInterval(
                            start: const TimeOfDay(hour: 9, minute: 0),
                            end: const TimeOfDay(hour: 18, minute: 0),
                          ),
                        ],
                ),
            ]),
          ),
        ],
      );
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(
        tester.element(find.byType(SlotDateScreen)),
      );
    }

    testWidgets('walk-in: a day off opens the popup; «Скасувати» keeps the '
        'selection', (tester) async {
      final ProviderContainer container = await pumpPicker(
        tester,
        allowAddHours: true,
      );
      await tester.tapCalendarDay(12);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('day-popup-add-hours')), findsOneWidget);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(SlotDateScreen)),
      );
      expect(find.text(l10n.bookingDayOffPopupTitle), findsOneWidget);
      expect(find.text(l10n.bookingAddHoursPopupBody), findsOneWidget);

      await tester.tap(find.byKey(const Key('day-popup-cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('day-popup-add-hours')), findsNothing);
      expect(
        container.read(slotPickerProvider).selectedDate,
        DateTime(2026, 8, 12),
      );
    });

    testWidgets('walk-in: a no-schedule day uses the no-schedule title', (
      tester,
    ) async {
      await pumpPicker(
        tester,
        allowAddHours: true,
        source: EffectiveSource.noSchedule,
      );
      await tester.tapCalendarDay(12);
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(SlotDateScreen)),
      );
      expect(find.text(l10n.bookingNoSchedulePopupTitle), findsOneWidget);
    });

    testWidgets('walk-in: a past day stays inert', (tester) async {
      await pumpPicker(tester, allowAddHours: true);
      // Inert cell: the tap deliberately hits a non-hit-testable day.
      await tester.tap(
        find.byKey(const Key('booking-calendar-day-5')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('day-popup-add-hours')), findsNothing);
    });

    testWidgets(
      'client picker (allowAddHours=false): same data, tap is inert',
      (tester) async {
        final ProviderContainer container = await pumpPicker(
          tester,
          allowAddHours: false,
        );
        // Inert cell: the tap deliberately hits a non-hit-testable day.
        await tester.tap(
          find.byKey(const Key('booking-calendar-day-12')),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('day-popup-add-hours')), findsNothing);
        expect(container.read(slotPickerProvider).selectedDate, isNull);
      },
    );
  });

  // M684 (C12).
  group('lone page back (M684)', () {
    lonePageBackCases(
      backKey: const Key('slot-picker-back'),
      fallback: RouteNames.clientHome,
      pump: (tester, lone) async {
        final GoRouter router = backRouter(
          location: RouteNames.bookingSlots,
          path: RouteNames.bookingSlots,
          lone: lone,
          fallbacks: <String>[RouteNames.clientHome],
          builder: (_, _) => SlotDateScreen(args: _args()),
        );
        await tester.pumpWithRouter(
          router,
          push: lone ? null : RouteNames.bookingSlots,
          overrides: <Object>[
            clockProvider.overrideWithValue(_pinnedClock),
            slotRepositoryProvider.overrideWith(
              (_) => _FakeSlotRepository(const <BookingSlot>[]),
            ),
          ],
        );
        return router;
      },
    );
  });
}

class _EffectiveOnlyScheduleRepo extends Fake implements ScheduleRepository {
  _EffectiveOnlyScheduleRepo(this.days);

  final List<EffectiveDay> days;

  @override
  Future<List<ScheduleOverride>> listOverrides(
    DateTime from,
    DateTime to,
  ) async => const <ScheduleOverride>[];

  @override
  Future<List<EffectiveDay>> effectiveSchedule(
    DateTime from,
    DateTime to,
  ) async => days;
}
