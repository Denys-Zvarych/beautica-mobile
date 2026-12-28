// Phase 485 — the provider «Записи» as a Mon–Sun week (`layout: week` on the
// shared `BookingsDiscoveryView`), across all three `MasterBookingsScreen`
// mounts: independent master, read-only salon master (`/staff/bookings`
// shape), owner master mode (`asOwnerMaster: true`).
//
// Pinned here:
//   * «3 дні» is the default on every mount — three columns on screen;
//   * the «День» toggle keeps the left-most visible day;
//   * a column-header tap in «3 дні» opens «День» on THAT day;
//   * the filter sheet feeds the WEEK query (one request, the week's range);
//   * empty-grid tap opens the create flow — and is absent for a viewer who
//     may not create (read-only staff);
//   * phase 487: the tap SEEDS the flow — `masterBookingNew?at=<day>T<half
//     hour>` (independent), `onCreateBookingSeeded` (owner mount); the (+)
//     push carries no `at`.

import '../../../helpers/velvet_snack_matchers.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_bookings_states.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/features/booking/application/time_blocks_week_notifier.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart'
    show VelvetSpacing;
import 'package:beautica_mobile/shared/widgets/velvet_bottom_nav_bar.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/booking/application/booked_days_notifier.dart';
import 'package:beautica_mobile/features/booking/application/bookings_capability.dart';
import 'package:beautica_mobile/features/booking/application/master_bookings_view_mode.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/data/time_block_providers.dart';
import 'package:beautica_mobile/features/booking/data/time_block_repository.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_add_chooser.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/time_block_sheet.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_create_seed.dart';
import 'package:beautica_mobile/features/booking/domain/booking_sort.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/presentation/master_bookings_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_nav_bar.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_strip.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/services/data/master_service_catalog_provider.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../integration_test/support/week_grid_driver.dart';
import '../../../helpers/bottom_bar_surface.dart';
import '../../../helpers/pump_app.dart';

class _MockBookingRepository extends Mock implements BookingRepository {}

/// Phase 612 — serves one fixed note and records nothing else.
class _NotesRepo implements TimeBlockRepository {
  _NotesRepo(this.notes);
  final List<TimeBlock> notes;

  /// SCH-80 — how many times the notes window was read.
  int lists = 0;

  /// Phase 694 — a read started while set waits for it.
  Completer<void>? gate;

  /// Phase 694 — a read fails with it.
  Object? error;

  @override
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) async {
    lists++;
    await gate?.future;
    if (error != null) throw error!;
    return List<TimeBlock>.of(notes);
  }

  @override
  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) => throw UnimplementedError();

  @override
  Future<TimeBlock> update({
    required String masterId,
    required String id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) => throw UnimplementedError();

  @override
  Future<void> delete({required String masterId, required String id}) =>
      throw UnimplementedError();
}

/// No working hours on any day.
class _NoHoursFake extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async => <EffectiveDay>[
    for (DateTime d = range.from; !d.isAfter(range.to); d = kyivAddDays(d, 1))
      EffectiveDay(
        date: d,
        source: EffectiveSource.template,
        intervals: const <WorkInterval>[],
      ),
  ];
}

class _NoOpScreenProtection extends ScreenProtectionManager {
  @override
  void acquire() {}
  @override
  void release() {}
}

/// 09:00–18:00 on every day of whatever range is asked for.
class _WeekHoursFake extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async => <EffectiveDay>[
    for (DateTime d = range.from; !d.isAfter(range.to); d = kyivAddDays(d, 1))
      EffectiveDay(
        date: d,
        source: EffectiveSource.template,
        intervals: <WorkInterval>[
          WorkInterval(
            start: const TimeOfDay(hour: 9, minute: 0),
            end: const TimeOfDay(hour: 18, minute: 0),
          ),
        ],
      ),
  ];
}

DateTime get _kyivToday => kyivToday(DateTime.now);
DateTime get _weekMonday => kyivWeekStart(_kyivToday);

/// The left-most visible day on a fresh «3 дні» open: today centred,
/// clamped into the week.
int get _openingLeftDay =>
    (kyivDaysBetween(_weekMonday, _kyivToday) - 1).clamp(0, 4);

Booking _booking(String id, {int hourUtc = 10}) {
  final DateTime d = _kyivToday;
  final DateTime start = DateTime.utc(d.year, d.month, d.day, hourUtc);
  return Booking(
    id: id,
    masterId: 'm1',
    masterFirstName: 'Марія',
    masterLastName: 'Іванюк',
    masterType: 'INDEPENDENT_MASTER',
    clientId: 'c-$id',
    clientFirstName: 'Олена',
    clientLastName: 'Ковальчук',
    serviceId: 's1',
    serviceName: 'Манікюр',
    durationMinutes: 60,
    price: 500,
    startAt: start,
    endAt: start.add(const Duration(minutes: 60)),
    status: BookingStatus.confirmed,
    canReview: false,
  );
}

const Key _createMarker = Key('stub-create-booking');
const Key _detailMarker = Key('stub-booking-detail');

enum _Mount { independent, staff, ownerMaster }

/// Hours only on the CURRENT Kyiv week; every other week = all days off.
class _OnlyThisWeekFake extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async {
    final bool thisWeek = range.from == _weekMonday;
    return <EffectiveDay>[
      for (DateTime d = range.from; !d.isAfter(range.to); d = kyivAddDays(d, 1))
        EffectiveDay(
          date: d,
          source: EffectiveSource.template,
          intervals: thisWeek
              ? <WorkInterval>[
                  WorkInterval(
                    start: const TimeOfDay(hour: 9, minute: 0),
                    end: const TimeOfDay(hour: 18, minute: 0),
                  ),
                ]
              : const <WorkInterval>[],
        ),
    ];
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(BookingStatus.confirmed);
    registerFallbackValue(BookingSort.oldest);
    registerFallbackValue(<BookingStatus>[]);
  });

  late _MockBookingRepository repo;
  late List<Invocation> calls;

  /// Phase 487 — every `at` query value the create stub was opened with
  /// (`null` = opened without one).
  late List<String?> createAts;

  setUp(() {
    repo = _MockBookingRepository();
    calls = <Invocation>[];
    createAts = <String?>[];
    when(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        page: any(named: 'page'),
        size: any(named: 'size'),
        cancelToken: any(named: 'cancelToken'),
        sort: any(named: 'sort'),
        serviceIds: any(named: 'serviceIds'),
        from: any(named: 'from'),
        to: any(named: 'to'),
        partition: any(named: 'partition'),
        asMaster: any(named: 'asMaster'),
      ),
    ).thenAnswer((Invocation i) async {
      calls.add(i);
      return PageResponse<Booking>(
        items: <Booking>[_booking('b1')],
        page: 0,
        totalPages: 1,
        totalElements: 1,
      );
    });
  });

  Future<GoRouter> pump(
    WidgetTester tester, {
    _Mount mount = _Mount.independent,
    bool canCreate = true,
    DateTime Function()? clock,
    void Function(BookingCreateSeed seed)? onSeeded,
    List<Object> extraOverrides = const <Object>[],
    // Phase 752 — the loading skeleton shimmers forever.
    bool settle = true,
    Duration? Function(int, Object)? retry = beauticaProviderRetry,
    EffectiveScheduleNotifier Function() schedule = _WeekHoursFake.new,
  }) async {
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (BuildContext context, GoRouterState state) =>
              switch (mount) {
                _Mount.independent => const MasterBookingsScreen(),
                _Mount.staff => const MasterBookingsScreen(
                  detailRouteBuilder: RouteNames.salonMasterBookingDetail,
                  archiveRoute: RouteNames.salonMasterBookingsArchive,
                  navServicesRoute: RouteNames.salonMasterServices,
                  navScheduleRoute: RouteNames.salonMasterSchedule,
                  navProfileRoute: RouteNames.salonMasterProfile,
                  navBookingsRoute: RouteNames.salonMasterBookings,
                  canAddWorkingHours: false,
                ),
                _Mount.ownerMaster => MasterBookingsScreen(
                  asOwnerMaster: true,
                  onCreateBookingSeeded: onSeeded,
                ),
              },
        ),
        GoRoute(
          path: RouteNames.masterBookingNew,
          builder: (BuildContext context, GoRouterState state) {
            createAts.add(state.uri.queryParameters['at']);
            return const Scaffold(body: SizedBox.shrink(key: _createMarker));
          },
        ),
        // AFTER the literal `new` — a dynamic segment first would shadow it.
        GoRoute(
          path: '${RouteNames.masterBookings}/:bookingId',
          builder: (BuildContext context, GoRouterState state) =>
              const Scaffold(body: SizedBox.shrink(key: _detailMarker)),
        ),
      ],
    );
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        masterNavSetupHintsProvider.overrideWithValue(
          BookingLinkSetupHints.none,
        ),
        screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
        bookingRepositoryProvider.overrideWithValue(repo),
        bookedDaysProvider.overrideWith((ref) async => <DateTime>{}),
        ownerMasterBookedDaysProvider.overrideWith((ref) async => <DateTime>{}),
        bookingCreationEnabledProvider.overrideWithValue(canCreate),
        masterServiceCatalogProvider.overrideWith(
          (ref) async => const <MasterService>[],
        ),
        effectiveScheduleProvider.overrideWith2((_) => schedule()),
        if (clock != null) clockProvider.overrideWithValue(clock),
        ...extraOverrides,
      ],
      retry: retry,
    );
    if (settle) await tester.pumpAndSettle();
    return router;
  }

  WeekTimeGrid grid(WidgetTester tester) =>
      tester.widget<WeekTimeGrid>(find.byType(WeekTimeGrid));

  int leftDay(WidgetTester tester) {
    final PageController c = grid(tester).pageController;
    return (c.page ?? c.initialPage.toDouble()).round();
  }

  // Phase 752 — the three states without a grid, under the screen's own bar.
  double barTop(WidgetTester tester) =>
      tester.getRect(find.byType(VelvetBottomNavBar)).top;

  /// The list's end padding holds the whole bar slot.
  void expectListClearsBar(WidgetTester tester, Finder list) {
    final double screen =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      listBottomPadding(tester, list),
      closeTo(VelvetSpacing.xxl + screen - barTop(tester), 0.01),
    );
  }

  testWidgets('phase 752: the week loading skeleton scrolls clear of the bar', (
    tester,
  ) async {
    when(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        page: any(named: 'page'),
        size: any(named: 'size'),
        cancelToken: any(named: 'cancelToken'),
        sort: any(named: 'sort'),
        serviceIds: any(named: 'serviceIds'),
        from: any(named: 'from'),
        to: any(named: 'to'),
        partition: any(named: 'partition'),
        asMaster: any(named: 'asMaster'),
      ),
    ).thenAnswer((_) => Completer<PageResponse<Booking>>().future);
    await pump(tester, settle: false);
    // Two frames: the session, then the pending week read.
    await tester.pump();
    await tester.pump();
    final Finder skeleton = find.byKey(const Key('master-bookings-skeleton'));
    expect(skeleton, findsOneWidget);

    expectListClearsBar(tester, skeleton);
  });

  testWidgets('phase 752: the week error state scrolls clear of the bar', (
    tester,
  ) async {
    when(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        page: any(named: 'page'),
        size: any(named: 'size'),
        cancelToken: any(named: 'cancelToken'),
        sort: any(named: 'sort'),
        serviceIds: any(named: 'serviceIds'),
        from: any(named: 'from'),
        to: any(named: 'to'),
        partition: any(named: 'partition'),
        asMaster: any(named: 'asMaster'),
      ),
    ).thenAnswer((_) async => throw const NetworkFailure());
    await pump(tester, retry: (_, _) => null);
    final Finder list = find.ancestor(
      of: find.byKey(const Key('my_bookings_error')),
      matching: find.byType(ListView),
    );
    expect(list, findsOneWidget);

    expectListClearsBar(tester, list);
  });

  testWidgets('phase 752: the no-hours week state sits above the bar', (
    tester,
  ) async {
    when(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        page: any(named: 'page'),
        size: any(named: 'size'),
        cancelToken: any(named: 'cancelToken'),
        sort: any(named: 'sort'),
        serviceIds: any(named: 'serviceIds'),
        from: any(named: 'from'),
        to: any(named: 'to'),
        partition: any(named: 'partition'),
        asMaster: any(named: 'asMaster'),
      ),
    ).thenAnswer(
      (_) async => const PageResponse<Booking>(
        items: <Booking>[],
        page: 0,
        totalPages: 0,
        totalElements: 0,
      ),
    );
    await pump(tester, schedule: _NoHoursFake.new);
    final Finder state = find.byType(MasterBookingsNoWorkingHoursState);
    expect(state, findsOneWidget);

    expect(tester.getRect(state).bottom, barTop(tester));
  });

  for (final _Mount mount in _Mount.values) {
    testWidgets('${mount.name}: opens in «3 дні» on the current week — three '
        'columns, one week request', (WidgetTester tester) async {
      await pump(tester, mount: mount);

      expect(grid(tester).visibleColumns, 3);
      expect(
        grid(tester).pageController.viewportFraction,
        closeTo(1 / 3, 1e-9),
      );
      expect(grid(tester).weekStart, _weekMonday);
      expect(leftDay(tester), _openingLeftDay);
      expect(calls, hasLength(1), reason: 'ONE range read for the week (D3)');
      expect(calls.single.namedArguments[#from], _weekMonday);
      expect(calls.single.namedArguments[#to], kyivAddDays(_weekMonday, 6));
      expect(
        calls.single.namedArguments[#asMaster],
        mount == _Mount.ownerMaster,
      );
    });
  }

  // MUTATION: made `_ensureWeekPager` reset to day 0 on a mode change → the
  // left day moved and this test failed. Restored.
  testWidgets('the «День» toggle shows ONE column on the same left day, and '
      '«3 дні» brings three back — no second fetch path', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    final int left = leftDay(tester);
    calls.clear();

    await tester.tap(find.byKey(ViewModeToggle.dayKey));
    await tester.pumpAndSettle();
    expect(grid(tester).visibleColumns, 1);
    expect(leftDay(tester), left);

    await tester.tap(find.byKey(ViewModeToggle.threeDaysKey));
    await tester.pumpAndSettle();
    expect(grid(tester).visibleColumns, 3);
    expect(leftDay(tester), left.clamp(0, 4));
    expect(calls, isEmpty, reason: 'D3 — «День» reads the same week data');
  });

  testWidgets('the choice is session-remembered: a remount keeps «День»', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(ViewModeToggle.dayKey));
    await tester.pumpAndSettle();
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(MasterBookingsScreen)),
    );
    expect(
      container.read(masterBookingsViewModeProvider),
      BookingsWeekViewMode.day,
    );
  });

  // MUTATION: made `_onWeekHeaderTap` keep three columns → this test failed.
  testWidgets('a column-header tap in «3 дні» opens «День» on THAT day', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    final int tapped = leftDay(tester) + 2;

    await tester.tap(find.byKey(WeekTimeGrid.headerKey(tapped)));
    await tester.pumpAndSettle();

    expect(grid(tester).visibleColumns, 1);
    expect(leftDay(tester), tapped);
  });

  // MUTATION: dropped `_rebuildQuery()` from `_applyFilters`'s setState → no
  // second request and this test failed. Restored.
  testWidgets('a status filter feeds the WEEK query — one request, the '
      'same week range', (WidgetTester tester) async {
    await pump(tester);
    calls.clear();

    await tester.tap(find.byKey(const Key('master-bookings-filter-button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('master-bookings-filter-status-cancelled')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('master-bookings-filter-apply')));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    final Invocation call = calls.single;
    expect(call.namedArguments[#from], _weekMonday);
    expect(call.namedArguments[#to], kyivAddDays(_weekMonday, 6));
    expect(
      (call.namedArguments[#statuses] as List<BookingStatus>)
          .map((BookingStatus s) => s.wireValue)
          .toSet(),
      <String>{'CANCELLED', 'DECLINED'},
    );
  });

  // MUTATION: removed `_keepWeekPosition()` from `_applyFilters` → the grid
  // came back on its opening page after the refetch and this test failed.
  testWidgets('a filter refetch keeps the day the master was looking at', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    // Move away from the opening page: Monday on the left.
    await tester.tap(find.byKey(ViewModeToggle.dayKey));
    await tester.pumpAndSettle();
    final int target = leftDay(tester) == 0 ? 6 : 0;
    grid(tester).pageController.jumpToPage(target);
    await tester.pumpAndSettle();
    expect(leftDay(tester), target);

    await tester.tap(find.byKey(const Key('master-bookings-filter-button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('master-bookings-filter-status-cancelled')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('master-bookings-filter-apply')));
    await tester.pumpAndSettle();

    expect(leftDay(tester), target);
  });

  testWidgets('an empty-grid tap opens the create flow for a master who may '
      'create', (WidgetTester tester) async {
    final GoRouter router = await pump(tester);
    // A visible column with no booking on it (b1 is today's).
    final int todayIndex = kyivDaysBetween(_weekMonday, _kyivToday);
    final int day = leftDay(tester) == todayIndex
        ? todayIndex + 1
        : leftDay(tester);

    expect(find.byKey(WeekTimeGrid.emptyTapKey(day)), findsOne);
    final Rect column = tester.getRect(find.byKey(WeekTimeGrid.columnKey(day)));
    final Rect viewport = tester.getRect(
      find.byKey(WeekTimeGrid.verticalScrollKey),
    );
    await tester.tapAt(Offset(column.center.dx, viewport.center.dy));
    await tester.pumpAndSettle();

    expect(find.byKey(_createMarker), findsOne);
    expect(router.canPop(), isTrue);
  });

  /// Phase 487 — taps Wednesday's (index 2) empty column at Kyiv
  /// [hour]:[minute] through the ONE shared grid driver.
  Future<void> tapWednesdayAt(
    WidgetTester tester, {
    required int hour,
    required int minute,
  }) => tapEmptyGridAt(tester, dayIndex: 2, hour: hour, minute: minute);

  testWidgets('phase 487: an empty Wed 14:40 tap pushes masterBookingNew '
      '?at=<Wed>T14:30', (WidgetTester tester) async {
    await pump(tester);
    await tapWednesdayAt(tester, hour: 14, minute: 40);

    expect(find.byKey(_createMarker), findsOne);
    final DateTime wednesday = kyivAddDays(_weekMonday, 2);
    expect(createAts, <String?>[
      BookingCreateSeed(day: wednesday, minute: 14 * 60 + 30).toQuery(),
    ]);
    expect(createAts.single, endsWith('T14:30'));
  });

  testWidgets('phase 487: owner mount — the tap calls onCreateBookingSeeded '
      'with the Wed 14:30 seed and pushes nothing itself', (
    WidgetTester tester,
  ) async {
    final List<BookingCreateSeed> seeds = <BookingCreateSeed>[];
    await pump(tester, mount: _Mount.ownerMaster, onSeeded: seeds.add);
    await tapWednesdayAt(tester, hour: 14, minute: 40);

    expect(seeds, <BookingCreateSeed>[
      BookingCreateSeed(day: kyivAddDays(_weekMonday, 2), minute: 14 * 60 + 30),
    ]);
    expect(find.byKey(_createMarker), findsNothing);
  });

  testWidgets('phase 487: the header (+) push carries no `at`', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('master-bookings-add')));
    await tester.pumpAndSettle();

    expect(find.byKey(_createMarker), findsOne);
    expect(createAts, <String?>[null]);
  });

  group('phase 612 — calendar notes', () {
    List<Object> notesOverrides({
      required bool write,
      List<TimeBlock> notes = const <TimeBlock>[],
      _NotesRepo? repo,
    }) => <Object>[
      ownScheduleScopeProvider.overrideWithValue(
        const ScheduleScope.own(masterId: 'm1'),
      ),
      timeBlockWriteEnabledProvider.overrideWithValue(write),
      timeBlockReadEnabledProvider.overrideWithValue(true),
      timeBlockRepositoryProvider.overrideWithValue(repo ?? _NotesRepo(notes)),
    ];

    TimeBlock todayNote() => TimeBlock(
      id: 'n1',
      startsAt: kyivInstant(_kyivToday, 10, 0),
      endsAt: kyivInstant(_kyivToday, 11, 0),
      description: 'Лікар',
    );

    testWidgets('(+) for a note writer opens the chooser; «Запис» creates', (
      WidgetTester tester,
    ) async {
      await pump(tester, extraOverrides: notesOverrides(write: true));
      await tester.tap(find.byKey(const Key('master-bookings-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(bookingAddChooserNoteKey), findsOneWidget);
      await tester.tap(find.byKey(bookingAddChooserBookingKey));
      await tester.pumpAndSettle();
      expect(find.byKey(_createMarker), findsOne);
      expect(createAts, <String?>[null]);
    });

    testWidgets('(+) → «Нотатка» opens the note sheet', (
      WidgetTester tester,
    ) async {
      await pump(tester, extraOverrides: notesOverrides(write: true));
      await tester.tap(find.byKey(const Key('master-bookings-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(bookingAddChooserNoteKey));
      await tester.pumpAndSettle();
      expect(find.byKey(TimeBlockSheet.descriptionKey), findsOneWidget);
      expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget);
      expect(find.byKey(_createMarker), findsNothing);
    });

    testWidgets('SCH-74 writer: an empty Wed 14:40 tap opens the chooser, '
        'and «Запис» pushes create seeded with the tapped slot', (
      WidgetTester tester,
    ) async {
      await pump(tester, extraOverrides: notesOverrides(write: true));
      await tapEmptyGridAt(
        tester,
        dayIndex: 2,
        hour: 14,
        minute: 40,
        pickBooking: false,
      );
      expect(find.byKey(bookingAddChooserNoteKey), findsOneWidget);
      expect(find.byKey(_createMarker), findsNothing);
      await tester.tap(find.byKey(bookingAddChooserBookingKey));
      await tester.pumpAndSettle();
      expect(find.byKey(_createMarker), findsOne);
      expect(createAts.single, endsWith('T14:30'));
    });

    // MUTATION: dropped the `timeBlockWriteEnabledProvider` guard in
    // `_openAddChooser` -> the chooser opened with the flag off. Restored.
    testWidgets('SCH-74 flag off / non-writer: an empty-slot tap goes straight '
        'to booking create, no chooser', (WidgetTester tester) async {
      await pump(tester, extraOverrides: notesOverrides(write: false));
      await tapEmptyGridAt(
        tester,
        dayIndex: 2,
        hour: 14,
        minute: 40,
        pickBooking: false,
      );
      expect(find.byKey(bookingAddChooserBookingKey), findsNothing);
      expect(find.byKey(bookingAddChooserNoteKey), findsNothing);
      expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
      expect(find.byKey(_createMarker), findsOne);
      expect(createAts.single, endsWith('T14:30'));
    });

    testWidgets('a note draws a band; tapping it opens the edit sheet', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        extraOverrides: notesOverrides(
          write: true,
          notes: <TimeBlock>[todayNote()],
        ),
      );
      final int today = kyivDaysBetween(_weekMonday, _kyivToday);
      final Finder band = find.byKey(WeekTimeGrid.noteKey(today, 'n1'));
      await tester.ensureVisible(band);
      await tester.pumpAndSettle();
      await tester.tap(band);
      await tester.pumpAndSettle();
      expect(find.byKey(TimeBlockSheet.deleteKey), findsOneWidget);
      // i18n-finder-ok: the note description is user data, not UI copy.
      expect(find.text('Лікар'), findsWidgets);
    });

    // ── SCH-80 — resume + pull-to-refresh re-read bookings and notes ──────
    void sendResume(WidgetTester tester) {
      for (final AppLifecycleState s in <AppLifecycleState>[
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
    }

    testWidgets('SCH-80 resume past 30 s refetches the week bookings and the '
        'notes week; a second resume inside 30 s does not', (
      WidgetTester tester,
    ) async {
      // Pinned to Wednesday 12:00 Kyiv of the fixtures' week (`_weekMonday`).
      DateTime now = kyivMidnight(
        kyivAddDays(_weekMonday, 2),
      ).add(const Duration(hours: 12)).toUtc();
      final _NotesRepo notes = _NotesRepo(const <TimeBlock>[]);
      await pump(
        tester,
        clock: () => now,
        extraOverrides: notesOverrides(write: true, repo: notes),
      );
      final int bookings0 = calls.length;
      final int notes0 = notes.lists;
      expect(bookings0, greaterThan(0));
      expect(notes0, greaterThan(0));

      sendResume(tester);
      await tester.pumpAndSettle();
      final int bookings1 = calls.length;
      final int notes1 = notes.lists;
      expect(bookings1, greaterThan(bookings0), reason: 'bookings re-read');
      expect(notes1, greaterThan(notes0), reason: 'notes re-read');

      now = now.add(const Duration(seconds: 10));
      sendResume(tester);
      await tester.pumpAndSettle();
      expect(calls.length, bookings1, reason: 'throttled: inside 30 s');
      expect(notes.lists, notes1, reason: 'throttled: inside 30 s');

      now = now.add(const Duration(seconds: 31));
      sendResume(tester);
      await tester.pumpAndSettle();
      expect(calls.length, greaterThan(bookings1), reason: 'past the throttle');
      expect(notes.lists, greaterThan(notes1));
    });

    testWidgets('SCH-80 no refetch while another route covers «Записи»', (
      WidgetTester tester,
    ) async {
      final _NotesRepo notes = _NotesRepo(const <TimeBlock>[]);
      final GoRouter router = await pump(
        tester,
        extraOverrides: notesOverrides(write: true, repo: notes),
      );
      unawaited(router.push(RouteNames.masterBookingNew));
      await tester.pumpAndSettle();
      expect(find.byKey(_createMarker), findsOne);
      final int bookings0 = calls.length;
      final int notes0 = notes.lists;

      sendResume(tester);
      await tester.pumpAndSettle();

      expect(calls.length, bookings0);
      expect(notes.lists, notes0);
    });

    testWidgets('SCH-80 week pull-to-refresh also re-reads the notes week', (
      WidgetTester tester,
    ) async {
      final _NotesRepo notes = _NotesRepo(const <TimeBlock>[]);
      await pump(
        tester,
        extraOverrides: notesOverrides(write: true, repo: notes),
      );
      final int bookings0 = calls.length;
      final int notes0 = notes.lists;

      // `show()` runs the indicator's own `onRefresh` deterministically (a
      // drag over the time grid is a scroll, not a reliable overscroll).
      unawaited(
        tester
            .state<RefreshIndicatorState>(
              find.byKey(const Key('master-bookings-week-refresh')),
            )
            .show(),
      );
      await tester.pumpAndSettle();

      expect(calls.length, greaterThan(bookings0));
      expect(notes.lists, greaterThan(notes0));
    });

    testWidgets('read-only viewer: no (+), band opens a sheet with no save', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        mount: _Mount.staff,
        canCreate: false,
        extraOverrides: notesOverrides(
          write: false,
          notes: <TimeBlock>[todayNote()],
        ),
      );
      expect(find.byKey(const Key('master-bookings-add')), findsNothing);
      final int today = kyivDaysBetween(_weekMonday, _kyivToday);
      final Finder band = find.byKey(WeekTimeGrid.noteKey(today, 'n1'));
      await tester.ensureVisible(band);
      await tester.pumpAndSettle();
      await tester.tap(band);
      await tester.pumpAndSettle();
      expect(find.byKey(TimeBlockSheet.descriptionKey), findsOneWidget);
      expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
      expect(find.byKey(TimeBlockSheet.deleteKey), findsNothing);
    });

    group('694 — a tapped note is read fresh before editing', () {
      late _NotesRepo notes;
      late GoRouter router;

      TimeBlock fresh() => TimeBlock(
        id: 'n1',
        startsAt: todayNote().startsAt,
        endsAt: todayNote().endsAt,
        description: 'Стоматолог',
      );

      Finder band() => find.byKey(
        WeekTimeGrid.noteKey(kyivDaysBetween(_weekMonday, _kyivToday), 'n1'),
      );
      final Finder sheet = find.byKey(TimeBlockSheet.descriptionKey);
      String sheetText(WidgetTester tester) => tester
          .widget<EditableText>(
            find.descendant(of: sheet, matching: find.byType(EditableText)),
          )
          .controller
          .text;

      Future<void> open(WidgetTester tester, {bool write = true}) async {
        notes = _NotesRepo(<TimeBlock>[todayNote()]);
        router = await pump(
          tester,
          extraOverrides: notesOverrides(write: write, repo: notes),
        );
        await tester.ensureVisible(band());
        await tester.pumpAndSettle();
      }

      /// The note changes on the server and the week reloads, held.
      Future<Completer<void>> holdReload(WidgetTester tester) async {
        notes.notes
          ..clear()
          ..add(fresh());
        final Completer<void> gate = notes.gate = Completer<void>();
        ProviderScope.containerOf(
          tester.element(find.byType(WeekTimeGrid)),
        ).invalidate(timeBlocksWeekProvider);
        await tester.pump();
        return gate;
      }

      testWidgets('a tap during a reload opens the fresh text; a second tap is '
          'ignored', (WidgetTester tester) async {
        await open(tester);
        final Completer<void> gate = await holdReload(tester);
        await tester.tap(band());
        await tester.pump();
        await tester.tap(band());
        await tester.pump();
        expect(sheet, findsNothing);

        gate.complete();
        await tester.pumpAndSettle();
        expect(sheet, findsOneWidget);
        expect(sheetText(tester), 'Стоматолог');
      });

      testWidgets('a note deleted elsewhere opens nothing', (
        WidgetTester tester,
      ) async {
        await open(tester);
        final Completer<void> gate = await holdReload(tester);
        notes.notes.clear();
        await tester.tap(band());
        gate.complete();
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a failed read: a snack, no sheet; the next tap reads again '
          'and opens', (WidgetTester tester) async {
        await open(tester);
        notes.error = const NotFoundFailure();
        final Completer<void> gate = await holdReload(tester);
        await tester.tap(band());
        gate.complete();
        notes.gate = null;
        await pumpVelvetSnackIn(tester);
        expect(sheet, findsNothing);
        expect(find.byType(VelvetSnack), findsOneWidget);
        await pumpPastVelvetSnack(tester);

        // The week is now settled with that error and keeps the old band.
        notes.error = null;
        final int before = notes.lists;
        await tester.tap(band());
        await tester.pumpAndSettle();
        expect(notes.lists, before + 1);
        expect(sheetText(tester), 'Стоматолог');
      });

      testWidgets('leaving the page while waiting: no sheet, no snack', (
        WidgetTester tester,
      ) async {
        await open(tester);
        final Completer<void> gate = await holdReload(tester);
        await tester.tap(band());
        await tester.pump();
        unawaited(router.push(RouteNames.masterBookingNew));
        await tester.pumpAndSettle();
        gate.complete();
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        router.pop();
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
      });

      testWidgets('changing week while waiting: no sheet, no snack', (
        WidgetTester tester,
      ) async {
        await open(tester);
        notes.error = const NotFoundFailure();
        final Completer<void> gate = await holdReload(tester);
        await tester.tap(band());
        await tester.pump();
        await tester.tap(find.byKey(const Key('week-next')));
        await tester.pump();
        gate.complete();
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(find.byType(VelvetSnack), findsNothing);
      });

      testWidgets('changing week while waiting: a read that succeeds opens '
          'no sheet either', (WidgetTester tester) async {
        await open(tester);
        final Completer<void> gate = await holdReload(tester);
        await tester.tap(band());
        await tester.pump();
        await tester.tap(find.byKey(const Key('week-next')));
        await tester.pump();
        gate.complete();
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
      });

      testWidgets('a read-only viewer opens at once', (
        WidgetTester tester,
      ) async {
        await open(tester, write: false);
        final Completer<void> gate = await holdReload(tester);
        await tester.tap(band());
        await tester.pump();
        await tester.pumpAndSettle();
        expect(sheet, findsOneWidget);
        expect(sheetText(tester), 'Лікар');
        gate.complete();
        await tester.pumpAndSettle();
      });
    });
  });

  // MUTATION: passed `onTapEmpty` regardless of `canCreateBooking` → the tap
  // layer rendered for read-only staff and this test failed. Restored.
  testWidgets('read-only staff: no empty-grid create layer at all', (
    WidgetTester tester,
  ) async {
    await pump(tester, mount: _Mount.staff, canCreate: false);

    for (int i = 0; i < 7; i++) {
      expect(find.byKey(WeekTimeGrid.emptyTapKey(i)), findsNothing);
    }
    expect(find.byKey(const Key('master-bookings-add')), findsNothing);
    expect(find.byKey(WeekTimeGrid.cardKey('b1')), findsOne);
  });

  testWidgets('a booking tap still pushes the detail route', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    await tester.ensureVisible(find.byKey(WeekTimeGrid.cardKey('b1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(WeekTimeGrid.cardKey('b1')));
    await tester.pumpAndSettle();
    expect(find.byKey(_detailMarker), findsOne);
  });

  testWidgets('the week title opens the month grid under the header', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(WeekNavBar.titleKey));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bookings-month-calendar-grid')), findsOne);
  });

  // MUTATION: wrapped `_MinuteNow`'s tick in `setState` (the pre-fix
  // rebuild) → a new WeekTimeGrid instance per tick and the identity
  // expectation failed. Restored.
  testWidgets('a minute tick moves the now-line and the now pill without '
      'rebuilding the week grid', (WidgetTester tester) async {
    // Pinned to 12:00 Kyiv on the SAME Kyiv day the fixtures use
    // (`_kyivToday`, host clock) — the clock the grid reads and the day the
    // bookings sit on stay one day (pattern M), and noon is inside the
    // 09:00–18:00 window so the line is drawn.
    DateTime current = kyivMidnight(
      _kyivToday,
    ).add(const Duration(hours: 12)).toUtc();
    await pump(tester, clock: () => current);

    final WeekTimeGrid before = grid(tester);
    final double lineTop = tester
        .getTopLeft(find.byKey(WeekTimeGrid.nowLineKey))
        .dy;
    expect(
      find.descendant(
        of: find.byKey(WeekTimeGrid.nowPillKey),
        matching: find.text('12:00'),
      ),
      findsOne,
    );

    current = current.add(const Duration(minutes: 1));
    // fixed-wait-ok: crossing the minute ticker's on-the-minute Timer (fake
    // async) — the subject under test is exactly that one tick.
    await tester.pump(const Duration(minutes: 1));

    expect(
      identical(grid(tester), before),
      isTrue,
      reason: 'the tick must not rebuild the grid — only its now listeners',
    );
    expect(
      tester.getTopLeft(find.byKey(WeekTimeGrid.nowLineKey)).dy,
      closeTo(lineTop + WeekTimeGrid.threeDayHourHeight / 60, 0.01),
      reason: 'one minute = 1/60 of an hour row lower',
    );
    expect(
      find.descendant(
        of: find.byKey(WeekTimeGrid.nowPillKey),
        matching: find.text('12:01'),
      ),
      findsOne,
    );
  });

  group('week view fixes', () {
    late bool neverLoad;

    setUp(() {
      neverLoad = false;
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          page: any(named: 'page'),
          size: any(named: 'size'),
          cancelToken: any(named: 'cancelToken'),
          sort: any(named: 'sort'),
          serviceIds: any(named: 'serviceIds'),
          from: any(named: 'from'),
          to: any(named: 'to'),
          partition: any(named: 'partition'),
          asMaster: any(named: 'asMaster'),
        ),
      ).thenAnswer((Invocation i) {
        if (neverLoad) return Completer<PageResponse<Booking>>().future;
        return Future<PageResponse<Booking>>.value(
          const PageResponse<Booking>(
            items: <Booking>[],
            page: 0,
            totalPages: 0,
            totalElements: 0,
          ),
        );
      });
    });

    Future<void> pumpWeek(
      WidgetTester tester, {
      DateTime Function()? clock,
    }) async {
      final GoRouter router = GoRouter(
        initialLocation: '/',
        routes: <RouteBase>[
          GoRoute(path: '/', builder: (_, _) => const MasterBookingsScreen()),
        ],
      );
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          masterNavSetupHintsProvider.overrideWithValue(
            BookingLinkSetupHints.none,
          ),
          screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
          bookingRepositoryProvider.overrideWithValue(repo),
          bookedDaysProvider.overrideWith((ref) async => <DateTime>{}),
          ownerMasterBookedDaysProvider.overrideWith(
            (ref) async => <DateTime>{},
          ),
          bookingCreationEnabledProvider.overrideWithValue(true),
          masterServiceCatalogProvider.overrideWith(
            (ref) async => const <MasterService>[],
          ),
          effectiveScheduleProvider.overrideWith2((_) => _OnlyThisWeekFake()),
          if (clock != null) clockProvider.overrideWithValue(clock),
        ],
      );
    }

    WeekStrip strip(WidgetTester tester) =>
        tester.widget<WeekStrip>(find.byType(WeekStrip));

    testWidgets('a strip tap on a no-hours week moves the strip window', (
      WidgetTester tester,
    ) async {
      // Pinned to Wednesday 12:00 Kyiv of the fixtures' week (`_weekMonday`,
      // host clock) so the kept focus weekday — and so the window position —
      // never depends on the real date: Wednesday focus → «3 дні» window
      // Tue–Thu, and a Saturday tap must move it right (pattern M15).
      final DateTime wednesdayNoon = kyivMidnight(
        kyivAddDays(_weekMonday, 2),
      ).add(const Duration(hours: 12)).toUtc();
      await pumpWeek(tester, clock: () => wednesdayNoon);
      await tester.pumpAndSettle();
      expect(find.byType(WeekTimeGrid), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(WeekStrip),
          matching: find.byKey(WeekStepButton.nextKey),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('master-bookings-no-schedule')),
        findsOneWidget,
        reason: 'next week has no hours -> the no-hours state, no grid',
      );
      expect(find.byType(WeekTimeGrid), findsNothing);

      final DateTime monday = strip(tester).weekStart;
      final double before = tester
          .getTopLeft(find.byKey(WeekStrip.windowKey))
          .dx;
      await tester.tap(find.byKey(weekStripDayKey(kyivAddDays(monday, 5))));
      await tester.pumpAndSettle();
      final double after = tester
          .getTopLeft(find.byKey(WeekStrip.windowKey))
          .dx;

      expect(
        after,
        greaterThan(before),
        reason: 'the window follows the tapped Saturday off Tue–Thu',
      );
      expect(tester.takeException(), isNull);
    });

    for (final Size size in const <Size>[
      Size(360, 800),
      Size(393, 851),
      Size(412, 915),
    ]) {
      testWidgets('the slow-load notice sits above the skeleton '
          '(${size.width.toInt()}x${size.height.toInt()})', (
        WidgetTester tester,
      ) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        neverLoad = true;
        await pumpWeek(tester);
        expect(find.byKey(const Key('my_bookings_slow_load')), findsNothing);

        // fixed-wait-ok: pumpAndSettle fires no Timer — advancing past the
        // 8 s MyBookingsSlowLoadNotice threshold needs a real clock step.
        await tester.pump(const Duration(seconds: 9));
        // fixed-wait-ok: lets the notice's 300 ms fade-in finish before layout
        // is measured.
        await tester.pump(const Duration(milliseconds: 300));

        final Finder notice = find.byKey(const Key('my_bookings_slow_load'));
        expect(notice, findsOneWidget);
        final Rect retry = tester.getRect(
          find.byKey(const Key('my_bookings_slow_load_retry')),
        );
        expect(
          tester.getRect(notice).top,
          lessThan(
            tester
                .getRect(
                  find.byKey(
                    const ValueKey<String>('my_bookings_loading_skeleton'),
                  ),
                )
                .top,
          ),
        );
        expect(retry.bottom, lessThanOrEqualTo(size.height));
      });
    }
  });
}
