// M559 — provider walk-in «add hours» flow, widget tier (the cases the
// day-off popup tests in `slot_picker_test.dart` do not reach):
//
//   * time step: fully booked working day -> `_NoSlotsEmptyState` add-hours
//     variant; «+ Додати ще години» link only with `allowAddHours`;
//   * editor prefill (merged hours + end pushed by the chain duration), mode
//     lock, no «Вихідний» chip, inline EXTRA_MODE_MISMATCH error;
//   * post-save: slots refetched, first slot >= the prefill start selected;
//   * keyed invalidation: the picker's OWN working-days key refetches, a
//     `serviceIds == null` keepAlive member of the same family does not;
//   * client mode (`allowAddHours: false`): same data, nothing new renders.
//
// Clock: `clockProvider` is pinned to Kyiv Mon 2026-08-10 12:00 (the same
// fake-clock era as `slot_picker_test.dart`) and every fixture is a day of that
// month; the app and the add-hours sheet both read the injected clock.
// Expected copy comes from the
// l10n getters, never re-typed literals.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/slot_picker_notifier.dart';
import 'package:beautica_mobile/features/booking/application/working_days_notifier.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/slot_repository.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot_picker_args.dart';
import 'package:beautica_mobile/features/booking/domain/create_master_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/working_day.dart';
import 'package:beautica_mobile/features/booking/domain/working_days_query.dart';
import 'package:beautica_mobile/features/booking/presentation/slot_picker_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/slot_chip.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository_provider.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../helpers/pump_app.dart';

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

const WalkInGuest _kGuest = WalkInGuest(
  name: 'Іван',
  surname: 'Петренко',
  phone: '+380501234567',
);

/// The ONE pinned instant: Kyiv Mon 2026-08-10 ~12:00. The fixtures below are
/// all days of the same month.
// future-date-ok: clockProvider is pinned to this instant (fake clock).
final DateTime _clockInstant = DateTime.utc(2026, 8, 10, 9);

/// The day under test: Wed 2026-08-12 (future relative to the pinned clock).
const int _kDay = 12;

/// A Kyiv wall-clock slot on the day under test, 30 minutes.
BookingSlot _slot(int hour, int minute) {
  // Built through the app's own zone so the instant is a Kyiv wall-clock
  // time whatever the host TZ is.
  // future-date-ok: display/bucketing + selection arithmetic only.
  final DateTime start = tz.TZDateTime(
    beauticaZone,
    2026,
    8,
    _kDay,
    hour,
    minute,
  ).toUtc();
  return BookingSlot(
    startAt: start,
    endAt: start.add(const Duration(minutes: 30)),
    available: true,
  );
}

/// Minimal settled independent-master session (the editor's
/// `scheduleEditableProvider` reads the role).
class _StubAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'master-1',
      email: 'master1@beautica.ua',
      role: UserRole.independentMaster,
      firstName: 'Оля',
      lastName: 'Коваль',
    ),
    accessToken: 'token-1',
  );
}

class _FakeSlots implements SlotRepository {
  _FakeSlots(this.slots);

  List<BookingSlot> slots;

  /// Day-of-month numbers the PUBLIC working-days answer reports non-working
  /// (a fully booked day is non-working there).
  Set<int> publiclyNonWorking = <int>{};

  int slotCalls = 0;

  /// `serviceIds.join(',')` (or `null`) of every getWorkingDays call.
  final List<String?> workingDaysKeys = <String?>[];

  int callsFor(String? key) => workingDaysKeys.where((k) => k == key).length;

  /// The `[from, to]` window of every getWorkingDays call.
  final List<(DateTime, DateTime)> workingDaysRanges = <(DateTime, DateTime)>[];

  @override
  Future<List<BookingSlot>> getMasterSlots({
    required String masterId,
    required List<String> serviceIds,
    required DateTime date,
    CancelToken? cancelToken,
  }) async {
    slotCalls++;
    return slots;
  }

  @override
  Future<List<WorkingDay>> getWorkingDays({
    required String masterId,
    required DateTime from,
    required DateTime to,
    List<String>? serviceIds,
    CancelToken? cancelToken,
  }) async {
    workingDaysKeys.add(serviceIds?.join(','));
    workingDaysRanges.add((from, to));
    return <WorkingDay>[
      for (
        DateTime d = from;
        !d.isAfter(to);
        d = DateTime(d.year, d.month, d.day + 1)
      )
        WorkingDay(date: d, working: !publiclyNonWorking.contains(d.day)),
    ];
  }
}

class _FakeSchedule extends Fake implements ScheduleRepository {
  _FakeSchedule(this.dayUnderTest);

  /// The effective day for its own date; every other day of the asked window
  /// is a 09:00-18:00 template day.
  EffectiveDay dayUnderTest;

  /// Thrown (once per queued entry, in order) by [addExtraHours]; empty = succeed.
  final List<Object> addErrors = <Object>[];

  /// Runs when a save succeeds (swaps the slot fixture, like the server would).
  void Function()? onAdded;

  final List<({bool explicitTimes, List<WorkInterval> intervals})> adds =
      <({bool explicitTimes, List<WorkInterval> intervals})>[];

  @override
  Future<List<ScheduleOverride>> listOverrides(
    DateTime from,
    DateTime to,
  ) async => const <ScheduleOverride>[];

  @override
  Future<List<EffectiveDay>> effectiveSchedule(
    DateTime from,
    DateTime to,
  ) async {
    effectiveRanges.add((from, to));
    return <EffectiveDay>[
      for (
        DateTime d = from;
        !d.isAfter(to);
        d = DateTime(d.year, d.month, d.day + 1)
      )
        if (d == dayUnderTest.date)
          dayUnderTest
        else
          EffectiveDay(
            date: d,
            source: EffectiveSource.template,
            intervals: <WorkInterval>[_iv(9, 0, 18, 0)],
          ),
    ];
  }

  final List<(DateTime, DateTime)> effectiveRanges = <(DateTime, DateTime)>[];

  @override
  Future<EffectiveDay> addExtraHours(
    DateTime date, {
    required bool explicitTimes,
    List<WorkInterval> intervals = const <WorkInterval>[],
    List<TimeOfDay> times = const <TimeOfDay>[],
  }) async {
    adds.add((explicitTimes: explicitTimes, intervals: intervals));
    if (addErrors.isNotEmpty) throw addErrors.removeAt(0);
    onAdded?.call();
    return dayUnderTest;
  }
}

WorkInterval _iv(int sh, int sm, int eh, int em) => WorkInterval(
  start: TimeOfDay(hour: sh, minute: sm),
  end: TimeOfDay(hour: eh, minute: em),
);

// future-date-ok: a fixed August 2026 day inside the pinned clock's month.
EffectiveDay _templateDay(int d, {List<WorkInterval>? intervals}) =>
    EffectiveDay(
      date: DateTime(2026, 8, d),
      source: EffectiveSource.template,
      intervals: intervals ?? <WorkInterval>[_iv(9, 0, 18, 0)],
    );

EffectiveDay _offDay(EffectiveSource source) => EffectiveDay(
  date: DateTime(2026, 8, _kDay), // future-date-ok: see _templateDay
  source: source,
  intervals: const <WorkInterval>[],
);

GoRouter _router(Widget dateScreen) => GoRouter(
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
  ],
);

BookingSlotPickerArgs _args({required bool allowAddHours}) =>
    BookingSlotPickerArgs(
      masterId: _kMaster.id,
      master: _kMaster,
      services: const <MasterService>[_kService],
      guest: _kGuest,
      hideMasterIdentity: true,
      allowAddHours: allowAddHours,
    );

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required bool allowAddHours,
  required _FakeSlots slots,
  required _FakeSchedule schedule,
}) async {
  await tester.pumpRoutedApp(
    _router(SlotDateScreen(args: _args(allowAddHours: allowAddHours))),
    overrides: <Object>[
      slotRepositoryProvider.overrideWith((_) => slots),
      clockProvider.overrideWithValue(() => _clockInstant),
      scheduleRepositoryProvider.overrideWith((ref, scope) => schedule),
      authProvider.overrideWith(_StubAuthNotifier.new),
    ],
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(SlotDateScreen)));
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Navigator).first));

/// Date step -> time step for the day under test.
Future<void> _toTimeStep(WidgetTester tester) async {
  await tester.tapCalendarDay(_kDay);
  // `tapCalendarDay` ends on the tap itself: the notifier state lands
  // synchronously but the CTA rebuilds on the NEXT frame. Same in client mode
  // (the client-mode case fails without this pump), so not walk-in specific.
  await tester.pump();
  await tester.tap(find.byKey(const Key('booking-summary-cta')));
  await tester.pumpAndSettle();
  expect(find.byType(SlotTimeScreen), findsOneWidget);
}

/// Releases the 5-minute keepAlive timers (effective schedule, working days).
Future<void> _drain(WidgetTester tester) async {
  // fixed-wait-ok: TTL crossing — releases the 5-minute keepAlive timers.
  await tester.pump(const Duration(minutes: 6));
  await tester.pumpAndSettle();
}

Future<void> _saveEditor(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('override-save')));
  await tester.pumpAndSettle();
}

void main() {
  group('addHoursTappablePredicate', () {
    // future-date-ok: pure predicate input, anchored to the fake-clock era.
    final DateTime today = DateTime(2026, 8, 10);
    final List<EffectiveDay> loaded = <EffectiveDay>[
      _offDay(EffectiveSource.overrideDayOff),
    ];

    test('client mode returns null even with a loaded day-off map', () {
      expect(
        addHoursTappablePredicate(_args(allowAddHours: false), today, loaded),
        isNull,
      );
    });

    test('walk-in: loaded known future day tappable; others not', () {
      final bool Function(DateTime)? p = addHoursTappablePredicate(
        _args(allowAddHours: true),
        today,
        loaded,
      );
      expect(p, isNotNull);
      expect(p!(DateTime(2026, 8, _kDay)), isTrue);
      expect(p(DateTime(2026, 8, _kDay + 1)), isFalse); // unknown day
      expect(p(DateTime(2026, 8, 9)), isFalse); // past
    });

    test('walk-in: day off at +181 and +730 tappable, +731 not', () {
      EffectiveDay off(int days) => EffectiveDay(
        date: kyivAddDays(today, days),
        source: EffectiveSource.overrideDayOff,
        intervals: const <WorkInterval>[],
      );
      final bool Function(DateTime)? p = addHoursTappablePredicate(
        _args(allowAddHours: true),
        today,
        <EffectiveDay>[off(181), off(730), off(731)],
      );
      expect(p!(kyivAddDays(today, 181)), isTrue);
      expect(p(kyivAddDays(today, 730)), isTrue);
      expect(p(kyivAddDays(today, 731)), isFalse);
    });

    test('walk-in: month still loading (null) is never tappable', () {
      final bool Function(DateTime)? p = addHoursTappablePredicate(
        _args(allowAddHours: true),
        today,
        null,
      );
      expect(p!(DateTime(2026, 8, _kDay)), isFalse);
    });
  });

  group('SlotTimeScreen — M559 fully booked day', () {
    testWidgets('walk-in: empty state offers «add hours» + «pick other date»; '
        'the latter returns to the date step', (tester) async {
      final slots = _FakeSlots(const <BookingSlot>[])
        ..publiclyNonWorking = <int>{_kDay};
      final sched = _FakeSchedule(_templateDay(_kDay));
      await _pump(tester, allowAddHours: true, slots: slots, schedule: sched);
      final l10n = _l10n(tester);

      await _toTimeStep(tester);

      expect(
        find.byKey(const Key('booking-no-slots-empty-state')),
        findsOneWidget,
      );
      expect(find.text(l10n.bookingNoSlotsFullyBookedMessage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('booking-no-slots-add-hours')),
          matching: find.text(l10n.bookingAddHoursToDayCta),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('booking-no-slots-pick-other-date')),
          matching: find.text(l10n.bookingPickOtherDateCta),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('booking-add-more-hours')), findsNothing);

      await tester.tap(
        find.byKey(const Key('booking-no-slots-pick-other-date')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SlotTimeScreen), findsNothing);
      expect(find.byType(SlotDateScreen), findsOneWidget);
      await _drain(tester);
    });

    testWidgets('walk-in: «Додати години на цей день» opens the editor and a '
        'save returns to the time step with the first slot >= the prefill '
        'start selected', (tester) async {
      final slots = _FakeSlots(const <BookingSlot>[])
        ..publiclyNonWorking = <int>{_kDay};
      final sched = _FakeSchedule(_templateDay(_kDay))
        ..onAdded = () =>
            slots.slots = <BookingSlot>[_slot(10, 0), _slot(18, 0)];
      final container = await _pump(
        tester,
        allowAddHours: true,
        slots: slots,
        schedule: sched,
      );
      await _toTimeStep(tester);

      await tester.tap(find.byKey(const Key('booking-no-slots-add-hours')));
      await tester.pumpAndSettle();
      await _saveEditor(tester);

      // Working 09:00-18:00 + 60 min -> editor 09:00-19:00, booking start 18:00.
      expect(sched.adds.single.intervals.single.startMinutes, 9 * 60);
      expect(sched.adds.single.intervals.single.endMinutes, 19 * 60);
      expect(
        find.byKey(const Key('booking-no-slots-empty-state')),
        findsNothing,
      );
      final selected = container.read(slotPickerProvider).selectedSlot;
      expect(selected?.startAt, _slot(18, 0).startAt);
      await _drain(tester);
    });

    testWidgets('client mode: same data keeps the original empty state', (
      tester,
    ) async {
      final slots = _FakeSlots(const <BookingSlot>[]);
      final sched = _FakeSchedule(_templateDay(_kDay));
      await _pump(tester, allowAddHours: false, slots: slots, schedule: sched);

      await _toTimeStep(tester);

      expect(
        find.byKey(const Key('booking-no-slots-empty-state')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('booking-no-slots-add-hours')), findsNothing);
      expect(
        find.byKey(const Key('booking-no-slots-pick-other-date')),
        findsNothing,
      );
      expect(
        find.text(_l10n(tester).bookingNoSlotsFullyBookedMessage),
        findsNothing,
      );
      await _drain(tester);
    });
  });

  group('SlotTimeScreen — M559 «+ Додати ще години» link', () {
    testWidgets('walk-in: link renders under the chips and opens the editor '
        'prefilled with the merged hours, end pushed by the duration, mode '
        'locked, no «Вихідний» chip', (tester) async {
      final slots = _FakeSlots(<BookingSlot>[_slot(10, 0), _slot(11, 0)]);
      final sched = _FakeSchedule(_templateDay(_kDay));
      await _pump(tester, allowAddHours: true, slots: slots, schedule: sched);
      final l10n = _l10n(tester);
      await _toTimeStep(tester);

      expect(find.byType(SlotChip), findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byKey(const Key('booking-add-more-hours')),
          matching: find.text(l10n.bookingAddMoreHoursLink),
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const Key('booking-add-more-hours')),
      );
      await tester.tap(find.byKey(const Key('booking-add-more-hours')));
      await tester.pumpAndSettle();

      // Working INTERVAL day: mode locked, no day-off chip, note shown.
      expect(find.byKey(const Key('override-work-mode-toggle')), findsNothing);
      expect(find.byKey(const Key('override-mode-dayoff')), findsNothing);
      expect(find.byKey(const Key('override-mode-toggle')), findsNothing);
      expect(find.byKey(const Key('override-booking-note')), findsOneWidget);
      expect(find.text(l10n.scheduleOverrideBookingNote), findsOneWidget);

      await _saveEditor(tester);
      final sent = sched.adds.single;
      expect(sent.explicitTimes, isFalse);
      expect(sent.intervals.single.startMinutes, 9 * 60);
      expect(sent.intervals.single.endMinutes, 19 * 60);
      await _drain(tester);
    });

    testWidgets('walk-in: after the save the slots are refetched and the '
        'first slot >= the prefill start (18:00) is selected', (tester) async {
      final slots = _FakeSlots(<BookingSlot>[_slot(10, 0)]);
      final sched = _FakeSchedule(_templateDay(_kDay))
        ..onAdded = () => slots.slots = <BookingSlot>[
          _slot(10, 0),
          _slot(17, 30),
          _slot(18, 0),
          _slot(18, 30),
        ];
      final container = await _pump(
        tester,
        allowAddHours: true,
        slots: slots,
        schedule: sched,
      );
      await _toTimeStep(tester);
      final int callsBefore = slots.slotCalls;

      await tester.ensureVisible(
        find.byKey(const Key('booking-add-more-hours')),
      );
      await tester.tap(find.byKey(const Key('booking-add-more-hours')));
      await tester.pumpAndSettle();
      await _saveEditor(tester);

      expect(slots.slotCalls, greaterThan(callsBefore));
      expect(find.byType(SlotChip), findsNWidgets(4));
      expect(
        container.read(slotPickerProvider).selectedSlot?.startAt,
        _slot(18, 0).startAt,
        reason: '17:30 < 18:00 prefill start; 18:00 is the first slot >= it',
      );
      await _drain(tester);
    });

    testWidgets('client mode: slots render but no link', (tester) async {
      final slots = _FakeSlots(<BookingSlot>[_slot(10, 0)]);
      final sched = _FakeSchedule(_templateDay(_kDay));
      await _pump(tester, allowAddHours: false, slots: slots, schedule: sched);
      await _toTimeStep(tester);

      expect(find.byType(SlotChip), findsOneWidget);
      expect(find.byKey(const Key('booking-add-more-hours')), findsNothing);
      await _drain(tester);
    });
  });

  group('SlotDateScreen — M559 day-off -> editor', () {
    testWidgets('non-working day: editor prefilled 10:00-11:00, «Окремі '
        'години» toggle shown, no «Вихідний» chip; EXTRA_MODE_MISMATCH shows '
        'an inline error, a retry saves and lands on the time step', (
      tester,
    ) async {
      final slots = _FakeSlots(<BookingSlot>[_slot(10, 0)])
        ..publiclyNonWorking = <int>{_kDay};
      final sched = _FakeSchedule(_offDay(EffectiveSource.noSchedule))
        ..addErrors.add(
          const ValidationFailure(
            fieldErrors: <String, String>{
              kExtraModeMismatchField: kExtraModeMismatchCode,
            },
          ),
        );
      await _pump(tester, allowAddHours: true, slots: slots, schedule: sched);
      final l10n = _l10n(tester);

      await tester.tapCalendarDay(_kDay);
      await tester.pumpAndSettle();
      expect(find.text(l10n.bookingNoSchedulePopupTitle), findsOneWidget);
      await tester.tap(find.byKey(const Key('day-popup-add-hours')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('override-work-mode-toggle')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('override-mode-dayoff')), findsNothing);

      await _saveEditor(tester);
      expect(find.byKey(const Key('override-inline-error')), findsOneWidget);
      expect(find.text(l10n.scheduleExtraHoursErrModeMismatch), findsOneWidget);
      expect(find.byType(SlotTimeScreen), findsNothing);

      await _saveEditor(tester);
      expect(sched.adds, hasLength(2));
      expect(sched.adds.last.intervals.single.startMinutes, 10 * 60);
      expect(sched.adds.last.intervals.single.endMinutes, 11 * 60);
      expect(find.byType(SlotTimeScreen), findsOneWidget);
      await _drain(tester);
    });

    testWidgets('a code-less 400 shows the generic inline error, not the '
        'mode-mismatch one', (tester) async {
      final slots = _FakeSlots(const <BookingSlot>[])
        ..publiclyNonWorking = <int>{_kDay};
      final sched = _FakeSchedule(_offDay(EffectiveSource.overrideDayOff))
        ..addErrors.add(
          const ValidationFailure(fieldErrors: <String, String>{}),
        );
      await _pump(tester, allowAddHours: true, slots: slots, schedule: sched);
      final l10n = _l10n(tester);

      await tester.tapCalendarDay(_kDay);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('day-popup-add-hours')));
      await tester.pumpAndSettle();
      await _saveEditor(tester);

      expect(find.text(l10n.scheduleExtraHoursErrGeneric), findsOneWidget);
      expect(find.text(l10n.scheduleExtraHoursErrModeMismatch), findsNothing);
      await _drain(tester);
    });

    testWidgets('client mode: the day-off cell has no tap handler while the '
        'walk-in cell (same data) has one', (tester) async {
      Finder handler() => find.descendant(
        of: find.byKey(const Key('booking-calendar-day-$_kDay')),
        matching: find.byType(GestureDetector),
      );

      final clientSlots = _FakeSlots(const <BookingSlot>[])
        ..publiclyNonWorking = <int>{_kDay};
      await _pump(
        tester,
        allowAddHours: false,
        slots: clientSlots,
        schedule: _FakeSchedule(_offDay(EffectiveSource.overrideDayOff)),
      );
      expect(handler(), findsNothing);
      await _drain(tester);

      await tester.pumpWidget(const SizedBox.shrink());
      final walkInSlots = _FakeSlots(const <BookingSlot>[])
        ..publiclyNonWorking = <int>{_kDay};
      await _pump(
        tester,
        allowAddHours: true,
        slots: walkInSlots,
        schedule: _FakeSchedule(_offDay(EffectiveSource.overrideDayOff)),
      );
      expect(handler(), findsWidgets, reason: 'the walk-in cell is tappable');
      await _drain(tester);
    });
  });

  group('M559 — keyed working-days invalidation after the save', () {
    testWidgets("refetches the picker's own (master, month, serviceIds) key "
        'and leaves a serviceIds == null keepAlive member untouched', (
      tester,
    ) async {
      final slots = _FakeSlots(<BookingSlot>[_slot(10, 0)])
        ..publiclyNonWorking = <int>{_kDay};
      final sched = _FakeSchedule(_offDay(EffectiveSource.overrideDayOff));
      final container = await _pump(
        tester,
        allowAddHours: true,
        slots: slots,
        schedule: sched,
      );
      // The schedule-shape (salon-picker) member: keepAlive for 5 minutes.
      final WorkingDaysQuery nullKeyed = WorkingDaysQuery.month(
        masterId: _kMaster.id,
        // future-date-ok: same pinned August as the picker's visible month.
        anyDayInMonth: DateTime(2026, 8, _kDay),
      );
      await container.read(workingDaysProvider(nullKeyed).future);
      final int ownBefore = slots.callsFor(_kService.id);
      final int nullBefore = slots.callsFor(null);
      expect(ownBefore, greaterThanOrEqualTo(1));
      expect(nullBefore, 1);

      await tester.tapCalendarDay(_kDay);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('day-popup-add-hours')));
      await tester.pumpAndSettle();
      await _saveEditor(tester);

      expect(
        slots.callsFor(_kService.id),
        greaterThan(ownBefore),
        reason: "the picker's own key must refetch (calendar flag changed)",
      );
      // An unwatched keepAlive member refetches lazily — on its next READ —
      // so read it: a bare-family invalidate would make this call refetch.
      await container.read(workingDaysProvider(nullKeyed).future);
      expect(
        slots.callsFor(null),
        nullBefore,
        reason: 'the keepAlive serviceIds==null member must NOT be refetched',
      );
      await _drain(tester);
    });

    testWidgets('phase 763 — the time step of the last bookable day reads the '
        'schedule no further than that day', (tester) async {
      // future-date-ok: relative to the pinned clock (10 August 2026).
      final DateTime lastDay = DateTime(2028, 8, 9);
      final slots = _FakeSlots(<BookingSlot>[_slot(10, 0)]);
      final sched = _FakeSchedule(
        EffectiveDay(
          date: lastDay,
          source: EffectiveSource.template,
          intervals: <WorkInterval>[_iv(9, 0, 18, 0)],
        ),
      );
      await _pump(tester, allowAddHours: true, slots: slots, schedule: sched);
      for (int i = 0; i < 24; i++) {
        final Finder next = find.byKey(
          const Key('booking-calendar-next-month'),
        );
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
      await tester.tapCalendarDay(9);
      await tester.pump();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      expect(find.byType(SlotTimeScreen), findsOneWidget);
      expect(sched.effectiveRanges, contains((DateTime(2028, 8), lastDay)));
      for (final (DateTime _, DateTime to) in sched.effectiveRanges) {
        expect(to.isAfter(lastDay), isFalse);
      }
      await _drain(tester);
    });

    testWidgets('phase 763 — adding hours on the last bookable day refreshes '
        'the picker\'s own key, and no read reaches past that day', (
      tester,
    ) async {
      // Kyiv today is 10 August 2026: the last bookable day is 9 August 2028.
      // future-date-ok: relative to the pinned clock.
      final DateTime lastDay = DateTime(2028, 8, 9);
      final (DateTime, DateTime) lastWindow = (DateTime(2028, 8), lastDay);
      final slots = _FakeSlots(<BookingSlot>[_slot(10, 0)])
        ..publiclyNonWorking = <int>{9};
      final sched = _FakeSchedule(
        EffectiveDay(
          date: lastDay,
          source: EffectiveSource.overrideDayOff,
          intervals: const <WorkInterval>[],
        ),
      );
      await _pump(tester, allowAddHours: true, slots: slots, schedule: sched);

      for (int i = 0; i < 24; i++) {
        final Finder next = find.byKey(
          const Key('booking-calendar-next-month'),
        );
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
      int lastMonthReads() =>
          slots.workingDaysRanges.where((r) => r == lastWindow).length;
      final int before = lastMonthReads();
      expect(before, 1);

      await tester.tapCalendarDay(9);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('day-popup-add-hours')));
      await tester.pumpAndSettle();
      await _saveEditor(tester);

      expect(sched.adds, hasLength(1));
      expect(lastMonthReads(), before + 1);
      for (final (DateTime _, DateTime to) in slots.workingDaysRanges) {
        expect(to.isAfter(lastDay), isFalse);
      }
      for (final (DateTime _, DateTime to) in sched.effectiveRanges) {
        expect(to.isAfter(lastDay), isFalse);
      }
      expect(sched.effectiveRanges, contains(lastWindow));
      await _drain(tester);
    });
  });
}
