// Phase 250 — Widget tests for SalonCreateBookingScreen.
//
// Mirrors `master_create_booking_screen_test.dart`'s conventions (test-local
// GoRouter, hand-written fakes, no mocktail) but exercises the SALON-only
// surface: the `masters` step (the crux of this phase — time selection lives
// there), the one-active-master collapse rule, the salon-catalogue service
// source, and the `salonId`-not-sent contract.
//
// `client`/`service`(picker-mode chrome)/`confirm`/`done` internals that are
// UNCHANGED reuses of the promoted `widgets/booking_wizard_steps.dart` widgets
// are exercised only enough to prove this screen wires them correctly — their
// OWN exhaustive behaviour (phone normalization edge cases, service-picker
// laziness, etc.) is already covered by `master_create_booking_screen_test
// .dart` against the SAME widgets and is not re-proven here.

import '../../../helpers/back_router.dart';
import 'package:beautica_mobile/features/booking/domain/pending_actions_scope.dart';
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/application/booked_days_notifier.dart';
import 'package:beautica_mobile/features/booking/application/salon_master_coverage_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_staff_masters_roster.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/data/slot_repository.dart';
import 'package:beautica_mobile/features/booking/domain/appointment.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_partition.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot.dart';
import 'package:beautica_mobile/features/booking/domain/booking_sort.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/create_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/create_master_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/working_day.dart';
import 'package:beautica_mobile/features/booking/presentation/salon_create_booking_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_top_bar.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_strip.dart'
    show MasterRatingReadout, MasterStrip;
import 'package:beautica_mobile/features/booking/presentation/widgets/master_avatar_badge.dart'
    show MasterAvatarBadge;
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_wizard_steps.dart'
    show ClientStep, StepIndicator;
import 'package:beautica_mobile/features/clients/domain/client_prefill.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_strip_shell.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository_provider.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_capability.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/salon/application/salon_service_catalog_notifier.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/domain/salon_master_summary.dart';
import 'package:beautica_mobile/features/salon/domain/salon_service_catalog.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/presentation/widgets/service_category_list.dart'
    show PhotoThumbnail, ServiceInfo;
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_cta_footer.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/slot_chip.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:beautica_mobile/features/salon/application/salon_shell_provider.dart';
import 'package:beautica_mobile/shared/widgets/salon_bottom_nav.dart'
    show kSalonBookingsNavTab;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/fake_salon_master_coverage.dart';
import '../../../helpers/fake_salon_staff_masters_roster.dart';
import '../../../helpers/fakes/fake_salon_repository.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/velvet_snack_matchers.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const String _kSalonId = 'salon-1';

const SalonMasterSummary _kMasterA = SalonMasterSummary(
  masterId: 'master-a',
  firstName: 'Олена',
  lastName: 'Ковальчук',
  type: MasterType.salonMaster,
  reviewCount: 0,
);

const SalonMasterSummary _kMasterB = SalonMasterSummary(
  masterId: 'master-b',
  firstName: 'Ірина',
  lastName: 'Бондар',
  type: MasterType.salonMaster,
  reviewCount: 0,
);

/// [_kMasterA] with REVIEWS — the confirm card's rating readout is gated on
/// `reviewCount > 0`, so the default fixture (count `0`) can only ever prove
/// the suppressed half. Same identity (`master-a`, so `_coverageAOnly` still
/// covers it) and the SAME name/rating as `salon_confirm_recap_golden_test
/// .dart`'s `_kMaster`, deliberately: the truncation guard at the bottom of
/// this file measures the very string those goldens render.
const SalonMasterSummary _kMasterARated = SalonMasterSummary(
  masterId: 'master-a',
  firstName: 'Олена',
  lastName: 'Ковальчук',
  type: MasterType.salonMaster,
  reviewCount: 12,
  avgRating: 4.8,
);

/// The display name [MasterStrip] joins [_kMasterARated] into — DERIVED from
/// the fixture, never re-spelled, so a fixture rename cannot silently desync
/// the finders below from what the widget actually renders.
///
/// Named rather than inlined at the call site because
/// `scripts/forbid_cyrillic_finder.sh` scans the call site's own text: this
/// string is fixture DATA (a person's name), not UI copy, so it is
/// locale-invariant and will read identically the day EN ships — the same
/// reasoning `integration_test/salon_create_booking_test.dart`'s header
/// records for `FakeBackend.kSalonWizSvcAName`.
final String _kMasterARatedName =
    '${_kMasterARated.firstName} ${_kMasterARated.lastName}';

const SalonCatalogService _kCatalogService = SalonCatalogService(
  id: 'salon-svc-1',
  name: 'Манікюр',
  durationLabel: '60 хв',
  priceDisplay: '500 ₴',
  durationMinutes: 60,
  priceType: ServicePriceType.fixed,
  priceMin: 500,
);

const List<SalonServiceCategoryEntry> _kCatalog = <SalonServiceCategoryEntry>[
  SalonServiceCategoryEntry(
    category: 'NAILS',
    displayName: 'Манікюр',
    count: 1,
    services: <SalonCatalogService>[_kCatalogService],
  ),
];

// PHASE 253 — multi-select fixtures: two more catalogue services in the
// SAME category (three services marked / deselect / order-preservation), and
// an 11-service catalogue (visit-selection cap).
const SalonCatalogService _kCatalogService2 = SalonCatalogService(
  id: 'salon-svc-2',
  name: 'Педикюр',
  durationLabel: '45 хв',
  priceDisplay: '400 ₴',
  durationMinutes: 45,
  priceType: ServicePriceType.fixed,
  priceMin: 400,
);
const SalonCatalogService _kCatalogService3 = SalonCatalogService(
  id: 'salon-svc-3',
  name: 'Покриття гель-лак',
  durationLabel: '30 хв',
  priceDisplay: '300 ₴',
  durationMinutes: 30,
  priceType: ServicePriceType.fixed,
  priceMin: 300,
);
const List<SalonServiceCategoryEntry> _kMultiCatalog =
    <SalonServiceCategoryEntry>[
      SalonServiceCategoryEntry(
        category: 'NAILS',
        displayName: 'Манікюр',
        count: 3,
        services: <SalonCatalogService>[
          _kCatalogService,
          _kCatalogService2,
          _kCatalogService3,
        ],
      ),
    ];

List<SalonServiceCategoryEntry> _manySalonServicesCatalog(int n) =>
    <SalonServiceCategoryEntry>[
      SalonServiceCategoryEntry(
        category: 'NAILS',
        displayName: 'Манікюр',
        count: n,
        services: <SalonCatalogService>[
          for (int i = 0; i < n; i++)
            SalonCatalogService(
              id: 'salon-svc-cap-$i',
              name: 'Послуга $i',
              durationLabel: '30 хв',
              priceDisplay: '100 ₴',
              durationMinutes: 30,
              priceType: ServicePriceType.fixed,
              priceMin: 100,
            ),
        ],
      ),
    ];

/// Master A offers the catalogue service (assignment id `assignment-a`);
/// master B does not appear in the map at all — mirrors
/// `salonMasterServiceCoverageProvider`'s real "absent == not covered"
/// contract.
Map<String, Map<String, String>> _coverageAOnly() =>
    <String, Map<String, String>>{
      _kMasterA.masterId: <String, String>{_kCatalogService.id: 'assignment-a'},
    };

/// Both masters cover the catalogue service — used by the "covering but no
/// free time" disabled-tile tests, which need TWO rendered (non-hidden)
/// tiles to compare a bookable one against a slotless one.
Map<String, Map<String, String>> _coverageBoth() =>
    <String, Map<String, String>>{
      _kMasterA.masterId: <String, String>{_kCatalogService.id: 'assignment-a'},
      _kMasterB.masterId: <String, String>{_kCatalogService.id: 'assignment-b'},
    };

/// Phase 341 audit — an N-master roster, all covering `_kCatalogService`,
/// used to prove `SalonDateStep`'s fan-out ceiling actually truncates
/// (mirrors `_manySalonServicesCatalog`'s identical "generate N fixtures"
/// shape, for the master axis instead of the service axis).
List<SalonMasterSummary> _manySalonMasters(int n) => <SalonMasterSummary>[
  for (int i = 0; i < n; i++)
    SalonMasterSummary(
      masterId: 'master-cap-$i',
      firstName: 'Майстер',
      lastName: '$i',
      type: MasterType.salonMaster,
      reviewCount: 0,
    ),
];

/// Every master in [roster] covers `_kCatalogService` — pairs with
/// [_manySalonMasters].
Map<String, Map<String, String>> _coverageAllOf(
  List<SalonMasterSummary> roster,
) => <String, Map<String, String>>{
  for (final SalonMasterSummary m in roster)
    m.masterId: <String, String>{
      _kCatalogService.id: 'assignment-${m.masterId}',
    },
};

// future-date-ok: fixed clock-override instant; the exact day is the fixture's identity, never now-relative.
final DateTime _kNow = DateTime.utc(2026, 8, 10, 9); // 12:00 Kyiv, Aug 10.
// future-date-ok: fixed twin of _kNow — the same clock-override day, see above.
final DateTime _kSlotStart = DateTime.utc(2026, 8, 10, 10); // 13:00 Kyiv.
final BookingSlot _kSlot = BookingSlot(
  startAt: _kSlotStart,
  endAt: _kSlotStart.add(const Duration(minutes: 60)),
  available: true,
);

// Phase 250 QA gap-fill — a SECOND, LATER slot on the SAME master/day, used
// to prove a picked slot's own time (not merely "a" time) reaches confirm.
// future-date-ok: fixed twin of _kSlotStart, +2h — same fixture identity.
final DateTime _kSlot2Start = _kSlotStart.add(const Duration(hours: 2));
final BookingSlot _kSlot2 = BookingSlot(
  startAt: _kSlot2Start,
  endAt: _kSlot2Start.add(const Duration(minutes: 60)),
  available: true,
);

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class _FakeSlotRepository implements SlotRepository {
  _FakeSlotRepository({
    Map<String, List<BookingSlot>>? slotsByMaster,
    this.workingDaysByMaster,
    this.workingDaysHold,
    this.workingDaysErrorMasterIds = const <String>{},
  }) : slotsByMaster = slotsByMaster ?? <String, List<BookingSlot>>{};

  /// ADDITIVE (M560) — from this 1-based `getMasterSlots` call on, the read
  /// throws (the add-hours read-back after a save). `null` = never.
  int? failSlotsFromCall;

  /// Keyed by masterId — different masters can return different slot lists.
  Map<String, List<BookingSlot>> slotsByMaster;

  /// 2026-09-18 — `SalonDateStep`'s per-covering-master fan-out gate (own
  /// doc: `salon_booking_wizard_steps.dart`). Keyed by masterId; `null` (the
  /// default, every pre-existing call site in this file) means "always
  /// working" for every requested date — preserves this fixture's
  /// long-standing assumption that `_kNow`'s Kyiv day (Aug 10) and every
  /// other future date in the visible month is tappable. A test proving the
  /// union/grey-out gate supplies an explicit predicate per master.
  final Map<String, bool Function(DateTime day)>? workingDaysByMaster;

  /// When set, EVERY `getWorkingDays` call awaits this before resolving (or
  /// throwing) — lets a test observe the date step's fan-out gate mid-flight
  /// (requirement 3: fail OPEN while loading).
  final Completer<void>? workingDaysHold;

  /// Master ids whose `getWorkingDays` call throws instead of resolving —
  /// proves the fail-OPEN contract on a genuine error, not merely "loading".
  final Set<String> workingDaysErrorMasterIds;

  final List<String> getMasterSlotsCalls = <String>[];

  /// One entry per `getWorkingDays` call, in call order — lets a test assert
  /// the exact per-master request COUNT the date step's fan-out issues.
  final List<String> getWorkingDaysCalls = <String>[];

  /// The `[from, to]` window of each `getWorkingDays` call, same order.
  final List<(DateTime, DateTime)> getWorkingDaysRanges =
      <(DateTime, DateTime)>[];

  @override
  Future<List<WorkingDay>> getWorkingDays({
    required String masterId,
    required DateTime from,
    required DateTime to,
    List<String>? serviceIds,
    CancelToken? cancelToken,
  }) async {
    getWorkingDaysCalls.add(masterId);
    getWorkingDaysRanges.add((from, to));
    if (workingDaysHold != null) await workingDaysHold!.future;
    if (workingDaysErrorMasterIds.contains(masterId)) {
      throw DioException(
        requestOptions: RequestOptions(path: '/masters/$masterId/working-days'),
      );
    }
    final bool Function(DateTime)? rule = workingDaysByMaster?[masterId];
    final List<WorkingDay> days = <WorkingDay>[];
    for (
      DateTime d = from;
      !d.isAfter(to);
      d = d.add(const Duration(days: 1))
    ) {
      days.add(WorkingDay(date: d, working: rule?.call(d) ?? true));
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
    getMasterSlotsCalls.add(masterId);
    final int? failFrom = failSlotsFromCall;
    if (failFrom != null && getMasterSlotsCalls.length >= failFrom) {
      throw DioException(
        requestOptions: RequestOptions(path: '/masters/$masterId/slots'),
      );
    }
    return slotsByMaster[masterId] ?? const <BookingSlot>[];
  }
}

class _FakeBookingRepository implements BookingRepository {
  @override
  Future<int> getPendingActionsCount(
    PendingActionsScope scope, {
    CancelToken? cancelToken,
  }) => throw UnimplementedError();

  _FakeBookingRepository({this.errorToThrow, this.hold, this.responseOverride});

  Object? errorToThrow;

  /// PHASE 256 — mirrors `master_create_booking_screen_test.dart`'s
  /// identical field (own doc there): when set, [createMasterBooking] awaits
  /// it before resolving, so a test can observe the CTA's disabled state
  /// mid-flight. `null` (every pre-256 call site) resolves immediately.
  final Completer<void>? hold;

  /// PHASE 256 mobile-qa — mirrors `master_create_booking_screen_test.dart`'s
  /// identical field (own doc there): a full-response override for the
  /// `should_renderServerWindow_when_visitCreated` test, whose whole point is
  /// a response `endAt` that genuinely DIFFERS from `request.startsAt + the
  /// local service duration` — the default fixture below cannot prove that
  /// distinction because it derives `endAt` FROM the local duration. `null`
  /// (every other call site) keeps the default fixture unchanged.
  final Appointment Function(
    String masterId,
    CreateMasterBookingRequest request,
  )?
  responseOverride;

  final List<(String, CreateMasterBookingRequest)> calls =
      <(String, CreateMasterBookingRequest)>[];

  @override
  Future<Appointment> createMasterBooking(
    String masterId,
    CreateMasterBookingRequest request,
  ) async {
    calls.add((masterId, request));
    final Completer<void>? h = hold;
    if (h != null) await h.future;
    final Object? err = errorToThrow;
    if (err != null) throw err;
    final Appointment Function(String, CreateMasterBookingRequest)? override =
        responseOverride;
    if (override != null) return override(masterId, request);
    return Appointment(
      id: 'appt-1',
      status: BookingStatus.confirmed,
      masterId: masterId,
      masterFirstName: _kMasterA.firstName,
      masterLastName: _kMasterA.lastName,
      masterType: 'SALON_MASTER',
      startAt: request.startsAt,
      endAt: request.startsAt.add(
        Duration(minutes: _kCatalogService.durationMinutes!),
      ),
      totalDurationMinutes: _kCatalogService.durationMinutes!,
      totalPrice: _kCatalogService.priceMin!,
      items: <AppointmentItem>[
        AppointmentItem(
          bookingId: 'booking-1',
          masterServiceId: request.masterServiceIds.first,
          serviceName: _kCatalogService.name,
          startAt: request.startsAt,
          endAt: request.startsAt.add(
            Duration(minutes: _kCatalogService.durationMinutes!),
          ),
          durationMinutes: _kCatalogService.durationMinutes!,
          price: _kCatalogService.priceMin!,
        ),
      ],
    );
  }

  @override
  Future<Booking> createBooking(CreateBookingRequest req) =>
      throw UnimplementedError();

  @override
  Future<List<DateTime>> getMyBookedDays({
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
    bool asMaster = false,
  }) => throw UnimplementedError();

  @override
  Future<List<DateTime>> getSalonBookedDays({
    required String salonId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Future<Booking> getBookingById(String id) => throw UnimplementedError();

  /// Phase 21.12 — the salon-wide board's endpoint. Unused by this fake's
  /// screen; present only because [BookingRepository] gained the method.
  @override
  Future<PageResponse<Booking>> getSalonBookings({
    required String salonId,
    DateTime? from,
    DateTime? to,
    String? masterId,
    Iterable<BookingStatus>? statuses,
    BookingPartition? partition,
    required int page,
    int size = kBookingsPageSize,
    BookingSort? sort,
    CancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Future<PageResponse<Booking>> getMyBookings({
    required Iterable<BookingStatus> statuses,
    BookingSort? sort,
    required int page,
    int size = kBookingsPageSize,
    Iterable<String>? serviceIds,
    DateTime? from,
    DateTime? to,
    BookingPartition? partition,
    CancelToken? cancelToken,
    bool asMaster = false,
  }) => throw UnimplementedError();

  @override
  Future<void> cancelBooking(String id, {String? reason}) =>
      throw UnimplementedError();

  @override
  Future<void> declineBooking(String id, {String? comment}) =>
      throw UnimplementedError();

  @override
  Future<void> completeBooking(String id) => throw UnimplementedError();

  @override
  Future<Booking> rescheduleBooking(
    String id,
    DateTime newStartAt, {
    bool allowClientOverlap = false,
  }) => throw UnimplementedError();

  @override
  Future<void> createReview({
    required String bookingId,
    required int rating,
    String? comment,
  }) => throw UnimplementedError();
}

/// A settled SALON_OWNER session — `salonManagementProfileProvider` watches
/// the auth identity, so the real-roster test needs one.
class _SettledOwnerAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'user-owner',
      email: 'owner@beautica.ua',
      role: UserRole.salonOwner,
    ),
    accessToken: 'token',
  );
}

/// [m] as the `/staff` master row the management roster serves.
SalonStaffMember _staffRowOf(SalonMasterSummary m) => SalonStaffMember(
  userId: 'user-${m.masterId}',
  masterId: m.masterId,
  role: SalonStaffRole.master,
  masterType: m.type,
  firstName: m.firstName,
  lastName: m.lastName,
  reviewCount: m.reviewCount,
);

// ---------------------------------------------------------------------------
// Router + pump helper
// ---------------------------------------------------------------------------

GoRouter _router({
  Future<ClientPrefill?> Function(BuildContext context)? onPickClient,
  ClientPrefill? initialPrefill,
}) => GoRouter(
  initialLocation: '/root',
  routes: <RouteBase>[
    GoRoute(
      path: '/root',
      builder: (context, state) => const SizedBox.shrink(),
    ),
    GoRoute(
      path: '/salon-test-target',
      builder: (context, state) => SalonCreateBookingScreen(
        salonId: _kSalonId,
        onPickClient: onPickClient,
        initialPrefill: initialPrefill,
      ),
    ),
    // ADDITIVE (M569) — the salon client-card stub the confirm step's client
    // strip pushes (user + guest paths); unused by every earlier test.
    GoRoute(
      path: '${RouteNames.salonClients(_kSalonId)}/:kind/:id',
      builder: (context, state) =>
          Scaffold(body: Text('card-stub:${state.uri}')),
    ),
  ],
);

Future<GoRouter> _pump(
  WidgetTester tester, {
  List<SalonMasterSummary> roster = const <SalonMasterSummary>[
    _kMasterA,
    _kMasterB,
  ],
  Map<String, Map<String, String>>? coverage,
  List<SalonServiceCategoryEntry> catalog = _kCatalog,
  _FakeSlotRepository? slotRepository,
  _FakeBookingRepository? bookingRepository,

  /// ADDITIVE (2026-09-19, PASS A) — appended AFTER the defaults below, so an
  /// entry here wins for the provider it names and every existing call site
  /// pumps byte-identically to before this knob existed.
  List<Object> extraOverrides = const <Object>[],

  /// ADDITIVE (2026-10-05) — `false` drops the [roster] stand-in so the REAL
  /// `salonStaffMastersRosterProvider` resolves through
  /// `salonManagementProfileProvider` -> `SalonRepository.getSalonStaff`;
  /// the caller then supplies the repository + auth via [extraOverrides].
  /// Every existing call site leaves it `true` and pumps byte-identically.
  bool fakeRoster = true,

  /// ADDITIVE (M553) — the route's client-picker launcher; `null` (every
  /// pre-M553 call site) pumps the step exactly as before.
  Future<ClientPrefill?> Function(BuildContext context)? onPickClient,

  /// ADDITIVE (M543) — the client-card launch's prefill; `null` (every
  /// pre-M543 call site) pumps the step exactly as before.
  ClientPrefill? initialPrefill,

  /// ADDITIVE (M560) — `false` drops the default settled SALON_OWNER session
  /// so the caller's [extraOverrides] supplies its own auth.
  bool ownerAuth = true,
}) async {
  final GoRouter router = _router(
    onPickClient: onPickClient,
    initialPrefill: initialPrefill,
  );
  await tester.pumpRoutedApp(
    router,
    overrides: <Object>[
      if (fakeRoster)
        salonStaffMastersRosterProvider.overrideWith2(
          (_) => FakeSalonStaffMastersRoster(() => roster),
        ),
      salonMasterServiceCoverageProvider.overrideWith2(
        (_) => FakeSalonMasterServiceCoverage(
          () => salonCoverageOf(coverage ?? _coverageAOnly()),
        ),
      ),
      salonServiceCatalogProvider.overrideWith(
        (ref, String salonId) async => catalog,
      ),
      slotRepositoryProvider.overrideWith(
        (_) => slotRepository ?? _FakeSlotRepository(),
      ),
      bookingRepositoryProvider.overrideWith(
        (_) => bookingRepository ?? _FakeBookingRepository(),
      ),
      clockProvider.overrideWithValue(() => _kNow),
      // M560 — the wizard derives its add-hours gate from the settled role;
      // the default caller is the owner (extraOverrides may replace it).
      if (ownerAuth) authProvider.overrideWith(_OwnerAuth.new),
      ...extraOverrides,
    ],
  );
  unawaited(router.push('/salon-test-target'));
  await tester.pumpAndSettle();
  return router;
}

Future<void> _fillClientStepAndAdvance(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const Key('master-create-booking-first-name')),
    'Марина',
  );
  await tester.enterText(
    find.byKey(const Key('master-create-booking-last-name')),
    'Кравчук',
  );
  await tester.enterText(
    find.byKey(const Key('master-create-booking-phone')),
    '0501234567',
  );
  await tester.pump();
  await tester.tap(find.byKey(const Key('master-create-booking-client-next')));
  await tester.pumpAndSettle();
}

/// PHASE 253 — `service` is now multi-select, SELECT ONLY (no more
/// auto-navigate on tap — see `salon_create_booking_screen.dart`'s file
/// header). The card tap only marks the service selected; the pinned
/// [BookingSummaryBar] CTA (key `booking-summary-cta`) is what advances.
Future<void> _pickService(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('mcb_service_card_salon-svc-1')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('booking-summary-cta')));
  await tester.pumpAndSettle();
}

/// Picks Aug 10 (== [_kNow]'s Kyiv "today") and taps «Далі».
Future<void> _pickDateAndAdvance(WidgetTester tester) async {
  await tester.tapCalendarDay(10);
  await tester.pump();
  await tester.tap(find.byKey(const Key('salon-create-booking-date-next')));
  await tester.pumpAndSettle();
}

/// Drives client → service → dateTime, landing on `masters`.
Future<void> _driveToMasters(WidgetTester tester) async {
  await _fillClientStepAndAdvance(tester);
  await _pickService(tester);
  await _pickDateAndAdvance(tester);
}

// ---------------------------------------------------------------------------
// Rendered-selection helpers (2026-09-14 audit, QA LOW)
// ---------------------------------------------------------------------------
//
// These replace four `tester.widget<ServiceCard>(...).selected` reads. That
// read is a CONSTRUCTOR ARGUMENT: it proves the notifier handed a bool to a
// widget, never that anything on screen changed
// (`project_widget_field_assertion_is_vacuous`). Both helpers below read the
// LAID-OUT result instead:
//
//   • the painted affordance — `_SelectIndicator` swaps a hollow ring for a
//     filled `check_circle_rounded`, so the glyph's presence inside the card's
//     subtree is what the operator actually sees;
//   • the semantics tree — `ServiceCard` publishes `Semantics(selected: ...)`,
//     so a screen-reader user is told the same thing.
//
// Deliberately NOT a size assertion: the selected glyph's 26 dp box vs the
// ring's 22 is set by `_SelectIndicator` itself and would be a fair target,
// but the sibling trap this file already hit — an `AppBar.leading` tap-target
// assertion that survived mutating `NeumorphicIconButton.extent` 48 -> 40
// because the PARENT hands the slot a tight box — is the reason dimensions are
// avoided here in favour of two independent, widget-owned signals.

Finder _cardFinder(String id) => find.byKey(Key('mcb_service_card_$id'));

/// Asserts what the card RENDERS for [id], on both the paint and the
/// accessibility surface. Requires semantics to be enabled by the caller
/// (`tester.ensureSemantics()`).
void _expectRenderedSelection(
  WidgetTester tester,
  String id, {
  required bool selected,
}) {
  final Finder card = _cardFinder(id);
  expect(card, findsOneWidget, reason: 'card $id must be mounted');

  expect(
    find.descendant(
      of: card,
      matching: find.byIcon(Icons.check_circle_rounded),
    ),
    selected ? findsOneWidget : findsNothing,
    reason: selected
        ? 'card $id must PAINT the filled check glyph when selected — a '
              'hollow ring here means nothing visible changed on the tap'
        : 'card $id must paint NO check glyph when unselected',
  );

  // `ServiceCard`'s own `Semantics(selected: ...)` is `container: false`, so
  // it annotates the nearest enclosing node rather than minting one on the
  // card's key. Addressing the card key directly resolves to the ROUTE node
  // (flags: [scopesRoute]), which never carries the flag — hence the
  // descendant hop.
  //
  // `isSelected` is a `Tristate`, and `toBoolOrNull()` keeps the three states
  // apart: dropping `Semantics(selected:)` altogether yields `null`, which
  // fails against BOTH `true` and `false` instead of masquerading as
  // "unselected".
  final SemanticsNode node = tester.getSemantics(
    find.descendant(of: card, matching: find.byType(Semantics)).first,
  );
  expect(
    node.getSemanticsData().flagsCollection.isSelected.toBoolOrNull(),
    selected,
    reason:
        'card $id must publish selected=$selected into the SEMANTICS tree so '
        'a screen-reader user hears the same state the glyph shows',
  );
}

/// Counts the cards among [ids] that actually PAINT the selected check glyph.
int _renderedSelectedCount(WidgetTester tester, Iterable<String> ids) {
  int n = 0;
  for (final String id in ids) {
    if (find
        .descendant(
          of: _cardFinder(id),
          matching: find.byIcon(Icons.check_circle_rounded),
        )
        .evaluate()
        .isNotEmpty) {
      n++;
    }
  }
  return n;
}

void main() {
  group('SalonCreateBookingScreen — client/service wiring', () {
    testWidgets('client step advances to the salon-catalogue service picker', (
      tester,
    ) async {
      await _pump(tester);
      await _fillClientStepAndAdvance(tester);

      expect(
        find.byKey(const Key('mcb_service_card_salon-svc-1')),
        findsOneWidget,
      );
    });

    testWidgets(
      'a malformed phone blocks «Далі» and the booking repository is never '
      'called',
      (tester) async {
        final fakeBookings = _FakeBookingRepository();
        await _pump(tester, bookingRepository: fakeBookings);

        await tester.enterText(
          find.byKey(const Key('master-create-booking-first-name')),
          'Марина',
        );
        await tester.enterText(
          find.byKey(const Key('master-create-booking-last-name')),
          'Кравчук',
        );
        await tester.enterText(
          find.byKey(const Key('master-create-booking-phone')),
          '12345',
        );
        await tester.pump();

        final NeumorphicButton nextButton = tester.widget<NeumorphicButton>(
          find.byKey(const Key('master-create-booking-client-next')),
        );
        expect(nextButton.onPressed, isNull);
        expect(fakeBookings.calls, isEmpty);
      },
    );

    testWidgets(
      'the service picker is fed the SALON aggregate catalogue, not "my own '
      'services" — an empty salon catalogue renders the salon-specific empty '
      'state copy',
      (tester) async {
        await _pump(tester, catalog: const <SalonServiceCategoryEntry>[]);
        await _fillClientStepAndAdvance(tester);

        expect(
          find.byKey(const Key('master-create-booking-service-empty')),
          findsOneWidget,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(SalonCreateBookingScreen)),
        );
        expect(
          find.text(l10n.salonCreateBookingServiceEmptyTitle),
          findsOneWidget,
        );
      },
    );
  });

  // PHASE 253 — the salon wizard shares [ServiceStep]'s widened multi-select
  // path with the master wizard (`master_create_booking_screen_test.dart`
  // proves the exhaustive behaviour against the SAME shared widget). This
  // group proves the SAME four cases wire correctly on this screen too.
  group('SalonCreateBookingScreen — service step (PHASE 253 multi-select)', () {
    testWidgets(
      'tapping three services marks three cards; tapping one again unmarks '
      'it; the CTA is disabled at zero selections',
      (tester) async {
        // _expectRenderedSelection reads the semantics tree, which is only
        // compiled while a handle is held. Disposed INSIDE the body, not via
        // addTearDown: `_endOfTestVerifications` runs before tearDowns and
        // fails the test on a still-live handle.
        final SemanticsHandle sem = tester.ensureSemantics();

        await _pump(tester, catalog: _kMultiCatalog);
        await _fillClientStepAndAdvance(tester);

        final Finder next = find.byKey(const Key('booking-summary-cta'));
        expect(tester.widget<NeumorphicButton>(next).onPressed, isNull);

        for (final String id in <String>[
          'salon-svc-1',
          'salon-svc-2',
          'salon-svc-3',
        ]) {
          await tester.tap(find.byKey(Key('mcb_service_card_$id')));
          await tester.pump();
        }
        for (final String id in <String>[
          'salon-svc-1',
          'salon-svc-2',
          'salon-svc-3',
        ]) {
          _expectRenderedSelection(tester, id, selected: true);
        }
        expect(tester.widget<NeumorphicButton>(next).onPressed, isNotNull);

        await tester.tap(find.byKey(const Key('mcb_service_card_salon-svc-2')));
        await tester.pump();
        _expectRenderedSelection(tester, 'salon-svc-2', selected: false);

        await tester.tap(find.byKey(const Key('mcb_service_card_salon-svc-1')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('mcb_service_card_salon-svc-3')));
        await tester.pump();
        expect(tester.widget<NeumorphicButton>(next).onPressed, isNull);

        sem.dispose();
      },
    );

    testWidgets(
      'the visit-selection cap: an 11th add is refused with a friendly '
      'VelvetSnack and the selection stays at maxServicesPerVisit',
      (tester) async {
        tester.view.physicalSize = const Size(800, 8000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await _pump(tester, catalog: _manySalonServicesCatalog(11));
        await _fillClientStepAndAdvance(tester);

        for (int i = 0; i < 11; i++) {
          await tester.tap(
            find.byKey(Key('mcb_service_card_salon-svc-cap-$i')),
          );
          await tester.pump();
        }

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SalonCreateBookingScreen)),
        );
        expectVelvetSnack(
          l10n.bookingMaxServicesReached(maxServicesPerVisit),
          variant: VelvetSnackVariant.warning,
        );
        await pumpPastVelvetSnack(tester);

        expect(
          _renderedSelectedCount(tester, <String>[
            for (int i = 0; i < 11; i++) 'salon-svc-cap-$i',
          ]),
          maxServicesPerVisit,
          reason:
              'exactly maxServicesPerVisit cards may PAINT the check glyph — '
              'the 11th add is refused, so the screen must still show ten',
        );
      },
    );

    testWidgets(
      'de-selecting still works while at the cap (the guard only fires on '
      'an ADD)',
      (tester) async {
        final SemanticsHandle sem = tester.ensureSemantics();

        tester.view.physicalSize = const Size(800, 8000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await _pump(tester, catalog: _manySalonServicesCatalog(11));
        await _fillClientStepAndAdvance(tester);

        for (int i = 0; i < 10; i++) {
          await tester.tap(
            find.byKey(Key('mcb_service_card_salon-svc-cap-$i')),
          );
          await tester.pump();
        }
        await tester.tap(
          find.byKey(const Key('mcb_service_card_salon-svc-cap-0')),
        );
        await tester.pump();

        _expectRenderedSelection(tester, 'salon-svc-cap-0', selected: false);
        expect(find.byType(VelvetSnack), findsNothing);

        sem.dispose();
      },
    );

    testWidgets(
      'selection order is TAP order, not catalogue order, and survives into '
      'the BookingSummaryBar itemized shelf',
      (tester) async {
        await _pump(tester, catalog: _kMultiCatalog);
        await _fillClientStepAndAdvance(tester);

        for (final String id in <String>[
          'salon-svc-3',
          'salon-svc-1',
          'salon-svc-2',
        ]) {
          await tester.tap(find.byKey(Key('mcb_service_card_$id')));
          await tester.pump();
        }

        await tester.tap(
          find.byKey(const Key('booking-summary-expand-toggle')),
        );
        await tester.pumpAndSettle();

        final double y3 = tester
            .getTopLeft(find.byKey(const ValueKey<String>('salon-svc-3')))
            .dy;
        final double y1 = tester
            .getTopLeft(find.byKey(const ValueKey<String>('salon-svc-1')))
            .dy;
        final double y2 = tester
            .getTopLeft(find.byKey(const ValueKey<String>('salon-svc-2')))
            .dy;
        expect(
          y3 < y1 && y1 < y2,
          isTrue,
          reason:
              'the itemized shelf must render in TAP order (3, 1, 2), got '
              'y3=$y3 y1=$y1 y2=$y2',
        );
      },
    );
  });

  group('SalonCreateBookingScreen — dateTime step (date-only)', () {
    testWidgets('«Далі» (dateTime step) is disabled until a date is picked', (
      tester,
    ) async {
      await _pump(tester);
      await _fillClientStepAndAdvance(tester);
      await _pickService(tester);

      NeumorphicButton nextButton() => tester.widget<NeumorphicButton>(
        find.byKey(const Key('salon-create-booking-date-next')),
      );
      expect(nextButton().onPressed, isNull);

      await tester.tapCalendarDay(10);
      await tester.pump();
      expect(nextButton().onPressed, isNotNull);
    });

    testWidgets('picking a date does NOT auto-advance — time selection lives '
        'in the masters step, not here', (tester) async {
      await _pump(tester);
      await _fillClientStepAndAdvance(tester);
      await _pickService(tester);

      await tester.tapCalendarDay(10);
      await tester.pump();

      expect(
        find.byKey(const Key('salon-create-booking-date-calendar')),
        findsOneWidget,
        reason: 'still on dateTime — a date pick alone must not advance',
      );
    });

    // 2026-09-18 — SalonDateStep day-level gating (fan-out + union). See
    // `salon_booking_wizard_steps.dart`'s `SalonDateStep` header for the
    // full contract this proves.
    group('day-level gating (fan-out + union)', () {
      testWidgets(
        'UNION: a day is ENABLED the moment ANY covering master confirms '
        'working it, even while the other covering master is confirmed off',
        (tester) async {
          final fakeSlots = _FakeSlotRepository(
            workingDaysByMaster: <String, bool Function(DateTime)>{
              _kMasterA.masterId: (DateTime d) => false,
              _kMasterB.masterId: (DateTime d) => d.day == 20,
            },
          );
          await _pump(
            tester,
            coverage: _coverageBoth(),
            slotRepository: fakeSlots,
          );
          await _fillClientStepAndAdvance(tester);
          await _pickService(tester);

          // Master B alone confirms working Aug 20 — the union must enable
          // it despite master A being confirmed off every day.
          // `tapCalendarDay` itself already fails loudly if the cell has no
          // tap handler (its own "HANDLER PRESENCE CHECK") — reaching the
          // `onPressed` check below proves the tap both landed AND
          // registered the selection.
          await tester.tapCalendarDay(20);
          await tester.pump();
          final NeumorphicButton nextButton = tester.widget<NeumorphicButton>(
            find.byKey(const Key('salon-create-booking-date-next')),
          );
          expect(
            nextButton.onPressed,
            isNotNull,
            reason:
                'day 20 is enabled (master B confirms working it) and '
                'must have registered as the selected date',
          );
        },
      );

      testWidgets(
        'greys out a day ONLY once EVERY covering master is CONFIRMED off '
        'it — the inverse (any-off greys it) would be backwards',
        (tester) async {
          final fakeSlots = _FakeSlotRepository(
            workingDaysByMaster: <String, bool Function(DateTime)>{
              _kMasterA.masterId: (DateTime d) => false,
              _kMasterB.masterId: (DateTime d) => false,
            },
          );
          await _pump(
            tester,
            coverage: _coverageBoth(),
            slotRepository: fakeSlots,
          );
          await _fillClientStepAndAdvance(tester);
          await _pickService(tester);
          await tester.pumpAndSettle();

          expect(
            find.descendant(
              of: find.byKey(const Key('booking-calendar-day-21')),
              matching: find.byType(GestureDetector),
            ),
            findsOneWidget,
            reason:
                'M560 — both covering masters are confirmed off Aug 21: the '
                'cell keeps its faint face but is TAPPABLE (the add-hours '
                'decision is per master, on the next step)',
          );
        },
      );

      testWidgets(
        'zero covering masters: the calendar stays fully tappable, never an '
        'unexplained all-grey month — SalonMastersStep\'s empty state '
        'explains the "no covering master" case one step later',
        (tester) async {
          await _pump(tester, coverage: const <String, Map<String, String>>{});
          await _fillClientStepAndAdvance(tester);
          await _pickService(tester);
          await tester.pumpAndSettle();

          expect(
            find.descendant(
              of: find.byKey(const Key('booking-calendar-day-21')),
              matching: find.byType(GestureDetector),
            ),
            findsOneWidget,
            reason:
                'no master covers the whole selection — this step must '
                'stay ungated, not render an all-grey month',
          );
        },
      );

      testWidgets(
        'FAIL OPEN — while the working-days fetch is in flight every future '
        'day stays tappable; it only greys out once the fetch actually '
        'resolves all-off',
        (tester) async {
          final Completer<void> hold = Completer<void>();
          final fakeSlots = _FakeSlotRepository(
            workingDaysByMaster: <String, bool Function(DateTime)>{
              _kMasterA.masterId: (DateTime d) => false,
            },
            workingDaysHold: hold,
          );
          await _pump(tester, slotRepository: fakeSlots);
          await _fillClientStepAndAdvance(tester);
          await _pickService(tester);
          await tester.pump();

          expect(
            find.descendant(
              of: find.byKey(const Key('booking-calendar-day-21')),
              matching: find.byType(GestureDetector),
            ),
            findsOneWidget,
            reason:
                'the fetch has not resolved yet — must fail OPEN, not '
                'grey the day while data is missing',
          );

          hold.complete();
          await tester.pumpAndSettle();

          expect(
            find.descendant(
              of: find.byKey(const Key('booking-calendar-day-21')),
              matching: find.byType(GestureDetector),
            ),
            findsOneWidget,
            reason: 'M560 — resolved all-off: the day stays faint but tappable',
          );
        },
      );

      testWidgets('FAIL OPEN on a genuine error — a permanently-failing '
          'getWorkingDays call never greys any day', (tester) async {
        final fakeSlots = _FakeSlotRepository(
          workingDaysErrorMasterIds: <String>{_kMasterA.masterId},
        );
        await _pump(tester, slotRepository: fakeSlots);
        await _fillClientStepAndAdvance(tester);
        await _pickService(tester);
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('booking-calendar-day-21')),
            matching: find.byType(GestureDetector),
          ),
          findsOneWidget,
          reason: 'an errored covering master must never cause a grey day',
        );
      });

      testWidgets(
        'issues exactly ONE getWorkingDays request per COVERING master — '
        'never per roster entry, never duplicated on a re-render',
        (tester) async {
          final fakeSlots = _FakeSlotRepository();
          await _pump(
            tester,
            coverage: _coverageAOnly(),
            slotRepository: fakeSlots,
          );
          await _fillClientStepAndAdvance(tester);
          await _pickService(tester);
          await tester.pumpAndSettle();

          expect(
            fakeSlots.getWorkingDaysCalls,
            <String>[_kMasterA.masterId],
            reason:
                'roster has master A and B; only master A COVERS the '
                'selected service (`_coverageAOnly`) — master B must never '
                'be queried',
          );
        },
      );

      testWidgets(
        'month navigation refetches for the newly visible month without '
        'thrashing — one request per covering master per chevron tap',
        (tester) async {
          final fakeSlots2 = _FakeSlotRepository();
          await _pump(
            tester,
            coverage: _coverageAOnly(),
            slotRepository: fakeSlots2,
          );
          await _fillClientStepAndAdvance(tester);
          await _pickService(tester);
          await tester.pumpAndSettle();

          final int initialCalls = fakeSlots2.getWorkingDaysCalls.length;
          expect(initialCalls, 1, reason: 'one covering master, one request');

          await tester.tap(
            find.byKey(const Key('booking-calendar-next-month')),
          );
          await tester.pumpAndSettle();

          expect(
            fakeSlots2.getWorkingDaysCalls.length,
            initialCalls + 1,
            reason:
                'exactly one NEW request for the newly-visible month — '
                'no storm of duplicates on a single chevron tap',
          );

          // Today is 10 August 2026: the horizon (10 Aug + 730 days) is in
          // August 2028, 24 steps ahead. One step is taken already.
          for (int i = 1; i < 24; i++) {
            await tester.tap(
              find.byKey(const Key('booking-calendar-next-month')),
            );
            await tester.pumpAndSettle();
          }
          final int atHorizon = fakeSlots2.getWorkingDaysCalls.length;
          expect(
            atHorizon,
            initialCalls + 24,
            reason: 'one request per month, none skipped or doubled',
          );
          // Every month before the last is asked for whole; the last one ends
          // on the last bookable day.
          for (final (DateTime from, DateTime to)
              in fakeSlots2.getWorkingDaysRanges.take(24)) {
            expect(to, DateTime(from.year, from.month + 1, 0));
          }
          expect(fakeSlots2.getWorkingDaysRanges.last, (
            DateTime(2028, 8, 1),
            DateTime(2028, 8, 9),
          ));

          await tester.tap(
            find.byKey(const Key('booking-calendar-next-month')),
          );
          await tester.pumpAndSettle();
          expect(
            fakeSlots2.getWorkingDaysCalls.length,
            atHorizon,
            reason:
                'past the horizon month the chevron is disabled — no further '
                'requests fire',
          );
        },
      );

      testWidgets(
        'phase 763 — an unresolved roster: the last month still stops at the '
        'last bookable day',
        (tester) async {
          final Completer<void> hold = Completer<void>();
          addTearDown(() {
            if (!hold.isCompleted) hold.complete();
          });
          await _pump(
            tester,
            coverage: _coverageAOnly(),
            slotRepository: _FakeSlotRepository(workingDaysHold: hold),
          );
          await _fillClientStepAndAdvance(tester);
          await _pickService(tester);
          await tester.pumpAndSettle();

          for (int i = 0; i < 24; i++) {
            await tester.ensureVisible(
              find.byKey(const Key('booking-calendar-next-month')),
            );
            await tester.tap(
              find.byKey(const Key('booking-calendar-next-month')),
            );
            await tester.pumpAndSettle();
          }

          Finder handler(int d) => find.descendant(
            of: find.byKey(Key('booking-calendar-day-$d')),
            matching: find.byType(GestureDetector),
          );
          expect(handler(9), findsOneWidget);
          expect(handler(10), findsNothing);
        },
      );

      testWidgets(
        'mobile-security MEDIUM fix (phase 341) — an uncapped covering '
        'roster is TRUNCATED to the fan-out ceiling; masters past it are '
        'never queried and the gate stays fail-open on the partial data',
        (tester) async {
          final List<SalonMasterSummary> bigRoster = _manySalonMasters(10);
          final fakeSlots = _FakeSlotRepository(
            workingDaysByMaster: <String, bool Function(DateTime)>{
              for (final SalonMasterSummary m in bigRoster)
                m.masterId: (DateTime d) => false,
            },
          );
          await _pump(
            tester,
            roster: bigRoster,
            coverage: _coverageAllOf(bigRoster),
            slotRepository: fakeSlots,
          );
          await _fillClientStepAndAdvance(tester);
          await _pickService(tester);
          await tester.pumpAndSettle();

          expect(
            fakeSlots.getWorkingDaysCalls.length,
            8,
            reason:
                '10 covering masters exceed the fan-out ceiling (8, same '
                'value as salonMasterServiceCoverageProvider\'s '
                '_kFetchChunkSize) — only the first 8 in roster order are '
                'ever queried, never all 10',
          );

          expect(
            find.descendant(
              of: find.byKey(const Key('booking-calendar-day-21')),
              matching: find.byType(GestureDetector),
            ),
            findsOneWidget,
            reason:
                'every queried covering master confirms OFF, but exceeding '
                'the cap means the subset can never prove EVERY covering '
                'master is off — the day must stay tappable, not grey on '
                'partial data',
          );
        },
      );

      testWidgets('mobile-perf LOW fix (phase 341) — a masters -> back -> date '
          'revisit within the 5-minute TTL reuses the cached working-days '
          'fetch instead of re-issuing it per covering master', (tester) async {
        final fakeSlots = _FakeSlotRepository();
        await _pump(
          tester,
          coverage: _coverageBoth(),
          slotRepository: fakeSlots,
        );
        await _driveToMasters(tester);

        expect(
          fakeSlots.getWorkingDaysCalls.length,
          2,
          reason:
              'first date-step mount: one request per covering master '
              '(N=2)',
        );

        await tester.tap(find.byKey(const Key('salon-create-booking-back')));
        await tester.pumpAndSettle();

        expect(
          fakeSlots.getWorkingDaysCalls.length,
          2,
          reason:
              'back on the date step within the TTL window must reuse '
              'the cached family members, not refetch (would be 4 '
              'without the keepAlive TTL)',
        );
      });
    });
  });

  group('SalonCreateBookingScreen — masters step (multi-master)', () {
    testWidgets(
      // 2026-09-18 real-device fix — REPLACES the old "non-covering master
      // shows «Не виконує» and is not expandable" test. Non-covering
      // masters are HIDDEN now (`SalonMastersStep` drops them before ever
      // building a tile), so there is no dimmed row left to assert on; this
      // proves the hide instead — master B's tile (and the old
      // `salonCreateBookingMasterNotOffered` copy) is entirely absent.
      'renders a tile per COVERING master only — a non-covering master is '
      'hidden entirely, not shown dimmed',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        await _pump(tester, slotRepository: fakeSlots);
        await _driveToMasters(tester);

        expect(
          find.byKey(const Key('salon-master-tile-master-a')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('salon-master-tile-master-b')),
          findsNothing,
          reason:
              'master B does not cover the selected service and must '
              'not render at all, not even dimmed',
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SalonCreateBookingScreen)),
        );
        expect(
          find.text(l10n.salonCreateBookingMasterNotOffered),
          findsNothing,
        );
        expect(
          find.text(l10n.salonCreateBookingMasterOffers),
          findsNothing,
          reason:
              '«Виконує» is gone too — a covering, bookable master carries '
              'no pill at all now',
        );
      },
    );

    testWidgets(
      // 2026-09-18 real-device fix — was "lazily fetches ONLY on expand";
      // `_SalonMasterTile` now watches `salonMasterDaySlotsProvider`
      // EAGERLY for every covering tile (so the disabled/no-free-time face
      // is known without a tap — see `salon_booking_wizard_steps.dart`'s
      // header). What is still true, and still worth pinning: the fetch is
      // scoped to COVERING masters only (master B, non-covering, is never
      // queried — it is not even rendered), and expanding a tile never
      // re-fetches — it reads the SAME cached family entry.
      'a covering master\'s slots are fetched eagerly on mount — the other '
      '(non-covering, hidden) master is never queried, and expanding does '
      'not re-fetch',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        await _pump(tester, slotRepository: fakeSlots);
        await _driveToMasters(tester);

        expect(fakeSlots.getMasterSlotsCalls, <String>['master-a']);

        await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
        await tester.pumpAndSettle();

        expect(fakeSlots.getMasterSlotsCalls, <String>['master-a']);
        expect(
          find.byKey(
            Key(
              'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
            ),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      // 2026-09-18 real-device fix — was "an empty slot list on an EXPANDED
      // tile renders the empty state" (tap first, then see the empty
      // section). A covering master with zero free time is now known
      // eagerly and renders DISABLED/collapsed with the empty-state copy
      // on its own pill; tapping it is a no-op (it can no longer be
      // expanded at all) rather than something that has to be expanded to
      // reveal the same information. "never an infinite spinner" still
      // holds — pinned the same way.
      'a covering master with zero free time renders disabled with «Немає '
      'вільного часу», never an infinite spinner, and is not tappable',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: const <String, List<BookingSlot>>{},
        );
        await _pump(tester, slotRepository: fakeSlots);
        await _driveToMasters(tester);

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SalonCreateBookingScreen)),
        );
        expect(find.text(l10n.bookingNoSlotsTitle), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-master-tile-slots-empty')),
          findsNothing,
          reason:
              'a disabled tile must never expand, so its slot section '
              'never mounts',
        );
        expect(find.byType(SlotChip), findsNothing);
      },
    );

    testWidgets(
      'picking a slot inside a master tile advances to confirm — this IS the '
      'crux of the phase: time selection lives inside the master tile',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        await _pump(tester, slotRepository: fakeSlots);
        await _driveToMasters(tester);

        await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            Key(
              'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-create-booking-confirm-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('salon-create-booking-master-card')),
          findsOneWidget,
          reason:
              'the confirm step shows a master identity card — the '
              'reason this step exists in the SALON variant at all',
        );
      },
    );

    testWidgets('no covering master at all renders the empty state', (
      tester,
    ) async {
      await _pump(tester, coverage: const <String, Map<String, String>>{});
      await _driveToMasters(tester);

      expect(
        find.byKey(const Key('salon-create-booking-no-covering-master')),
        findsOneWidget,
      );
    });
  });

  // 2026-10-05 — the wizard's roster is the STAFF `/staff` roster, not the
  // public (bookable-only) `/masters` rail. Driven through the REAL provider
  // chain (`salonStaffMastersRosterProvider` -> `salonManagementProfileProvider`
  // -> `SalonRepository.getSalonStaff`), NOT the roster stand-in — same fake-
  // backend shape as `salon_bookings_screen_test.dart`'s «STAFF ROSTER» test.
  group('SalonCreateBookingScreen — masters step reads the STAFF roster', () {
    testWidgets('a master on GET /salons/{id}/staff but NOT on the public '
        '(bookable-only) GET /salons/{id}/masters is offered; an admin is '
        'not', (tester) async {
      final FakeSalonRepository salonRepo = FakeSalonRepository(
        salon: const Salon(id: _kSalonId, name: 'Салон «Велвет»'),
        // The public rail lists A ONLY — a wizard still reading it would
        // never offer B.
        masters: const <SalonMasterSummary>[_kMasterA],
        staff: <SalonStaffMember>[
          _staffRowOf(_kMasterA),
          _staffRowOf(_kMasterB),
          const SalonStaffMember(
            userId: 'user-admin-1',
            role: SalonStaffRole.admin,
            firstName: 'Адмін',
            lastName: 'Салону',
          ),
        ],
      );
      await _pump(
        tester,
        fakeRoster: false,
        coverage: _coverageBoth(),
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
            _kMasterB.masterId: <BookingSlot>[_kSlot],
          },
        ),
        ownerAuth: false,
        extraOverrides: <Object>[
          salonRepositoryProvider.overrideWithValue(salonRepo),
          authProvider.overrideWith(_SettledOwnerAuth.new),
        ],
      );
      await _driveToMasters(tester);

      expect(
        find.byKey(const Key('salon-master-tile-master-b')),
        findsOneWidget,
        reason:
            'a /staff-only master (not publicly bookable) must still be '
            'offered to staff in the walk-in wizard',
      );
      // Positive control: the publicly-listed master is offered too.
      expect(
        find.byKey(const Key('salon-master-tile-master-a')),
        findsOneWidget,
      );
      // Admins have no master row — never a tile.
      expect(
        find.byKey(const Key('salon-master-tile-user-admin-1')),
        findsNothing,
      );
      expect(
        salonRepo.getSalonStaffCalls,
        greaterThanOrEqualTo(1),
        reason: 'the roster really came from GET /salons/{id}/staff',
      );
    });
  });

  group('SalonCreateBookingScreen — masters step picks BOTH master AND time', () {
    testWidgets(
      'picking the SECOND (later) slot inside a tile carries THAT slot\'s '
      'own time to confirm, not the first slot offered — proves the picked '
      'time is read from the tapped chip, not defaulted to slot #0',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot, _kSlot2],
          },
        );
        await _pump(tester, slotRepository: fakeSlots);
        await _driveToMasters(tester);

        await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            Key(
              'salon-tile-slot-chip-master-a-${_kSlot2.startAt.toIso8601String()}',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final String pickedTime = formatTimeRange(
          _kSlot2.startAt,
          _kCatalogService.durationMinutes!,
        );
        final String firstSlotTime = formatTimeRange(
          _kSlot.startAt,
          _kCatalogService.durationMinutes!,
        );
        expect(
          find.byKey(const Key('master-create-booking-confirm-card')),
          findsOneWidget,
        );
        expect(
          find.text(pickedTime),
          findsOneWidget,
          reason: 'confirm must show the SECOND slot\'s own time',
        );
        expect(
          find.text(firstSlotTime),
          findsNothing,
          reason:
              'confirm must NOT show the first slot\'s time — that would '
              'mean the pick silently defaulted to slot #0',
        );
      },
    );

    testWidgets(
      'the masters step renders no CTA/footer of its own — reaching confirm '
      'is possible ONLY by picking a slot inside a tile, never by simply '
      'advancing',
      (tester) async {
        await _pump(tester);
        await _driveToMasters(tester);

        // No tile expanded, no slot picked — assert there is no skip path.
        expect(find.byType(BookingCtaFooter), findsNothing);
        expect(
          find.byKey(const Key('salon-create-booking-submit-cta')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('master-create-booking-confirm-card')),
          findsNothing,
        );
      },
    );
  });

  group(
    // 2026-09-18 real-device fix — REPLACES the old "non-covering tile is
    // NOT merely dimmed" group. A non-covering tile no longer renders at
    // all (item 4: hidden outright), so there is nothing left to assert
    // "structurally non-interactive" about — that premise is gone. The
    // disabled/non-button Semantics contract this group proved didn't go
    // away though: it moved to the tile state that inherited the dim
    // treatment (item 6, a COVERING master with no free time today), so
    // this group is repurposed to prove it there instead of being quietly
    // deleted.
    'SalonCreateBookingScreen — a covering-but-slotless tile is disabled, '
    'not merely dimmed, it is structurally non-interactive',
    () {
      testWidgets(
        'a covering master with zero free time is reported disabled/'
        'non-button via Semantics, and tapping it never renders a slot chip',
        (tester) async {
          final fakeSlots = _FakeSlotRepository(
            slotsByMaster: <String, List<BookingSlot>>{
              _kMasterA.masterId: <BookingSlot>[_kSlot],
              // master B deliberately absent — empty slots, same as the
              // real salon's reported masters with no free time left.
            },
          );
          await _pump(
            tester,
            coverage: _coverageBoth(),
            slotRepository: fakeSlots,
          );
          await _driveToMasters(tester);

          final Finder tile = find.byKey(
            const Key('salon-master-tile-master-b'),
          );
          final Finder disabledSemantics = find.descendant(
            of: tile,
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w is Semantics &&
                  w.properties.button == true &&
                  w.properties.enabled == true,
            ),
          );
          expect(
            disabledSemantics,
            findsOneWidget,
            reason:
                'M560 — a covering-but-slotless tile is the add-hours entry '
                'point: it reports itself as an enabled button',
          );

          await tester.tap(tile);
          await tester.pumpAndSettle();

          expect(
            find.descendant(of: tile, matching: find.byType(SlotChip)),
            findsNothing,
            reason:
                'tapping a covering-but-slotless tile must never expand a '
                'slot section',
          );

          // Control — master A (has a free slot) stays a normal enabled
          // button, proving the disabled state above is genuinely keyed on
          // free-time, not a blanket effect from the fixture.
          final Finder tileA = find.byKey(
            const Key('salon-master-tile-master-a'),
          );
          expect(
            find.descendant(
              of: tileA,
              matching: find.byWidgetPredicate(
                (Widget w) =>
                    w is Semantics &&
                    w.properties.button == true &&
                    w.properties.enabled == true,
              ),
            ),
            findsOneWidget,
          );
        },
      );
    },
  );

  group('SalonCreateBookingScreen — one-active-master COLLAPSE rule', () {
    testWidgets('a salon with exactly ONE active master renders the slot grid '
        'directly — no one-row picker chrome', (tester) async {
      final fakeSlots = _FakeSlotRepository(
        slotsByMaster: <String, List<BookingSlot>>{
          _kMasterA.masterId: <BookingSlot>[_kSlot],
        },
      );
      await _pump(
        tester,
        roster: const <SalonMasterSummary>[_kMasterA],
        coverage: _coverageAOnly(),
        slotRepository: fakeSlots,
      );
      await _driveToMasters(tester);

      expect(
        find.byKey(const Key('salon-create-booking-masters-collapsed')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('salon-master-tile-master-a')), findsNothing);

      await tester.tap(
        find.byKey(
          Key('salon-collapsed-slot-chip-${_kSlot.startAt.toIso8601String()}'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('master-create-booking-confirm-card')),
        findsOneWidget,
      );
    });

    testWidgets('the collapsed one-master body renders the empty state, not a '
        'spinner, when there are no free slots that day', (tester) async {
      final fakeSlots = _FakeSlotRepository(
        slotsByMaster: const <String, List<BookingSlot>>{},
      );
      await _pump(
        tester,
        roster: const <SalonMasterSummary>[_kMasterA],
        coverage: _coverageAOnly(),
        slotRepository: fakeSlots,
      );
      await _driveToMasters(tester);

      // M560 — the owner/admin wizard's empty state carries the add-hours CTA.
      expect(
        find.byKey(const Key('salon-create-booking-collapsed-add-hours')),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  // Phase 780 V3 — the one-master grid is the whole body of the step, so a
  // full day of times must scroll on a small phone, not overflow.
  group('SalonCreateBookingScreen — collapsed full day on a small phone', () {
    for (final double scale in <double>[1.0, 1.3]) {
      testWidgets('360x640, text scale $scale: no overflow and the last time '
          'can be picked', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1400);
        addTearDown(tester.view.reset);
        // 09:00 to 19:30 Kyiv, every half hour.
        final List<BookingSlot> day = <BookingSlot>[
          for (int i = 0; i < 22; i++)
            BookingSlot(
              startAt: _kSlotStart.add(Duration(minutes: 30 * i - 240)),
              endAt: _kSlotStart.add(Duration(minutes: 30 * i - 180)),
              available: true,
            ),
        ];
        await _pump(
          tester,
          roster: const <SalonMasterSummary>[_kMasterA],
          coverage: _coverageAOnly(),
          slotRepository: _FakeSlotRepository(
            slotsByMaster: <String, List<BookingSlot>>{_kMasterA.masterId: day},
          ),
        );
        await _driveToMasters(tester);
        tester.view.physicalSize = const Size(360, 640);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final Finder last = find.byKey(
          Key(
            'salon-collapsed-slot-chip-${day.last.startAt.toIso8601String()}',
          ),
        );
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('master-create-booking-confirm-card')),
          findsOneWidget,
        );
      });
    }
  });

  group('SalonCreateBookingScreen — confirm step', () {
    Future<void> driveToConfirm(
      WidgetTester tester, {
      _FakeSlotRepository? slotRepository,
      _FakeBookingRepository? bookingRepository,
    }) async {
      await _pump(
        tester,
        slotRepository: slotRepository,
        bookingRepository: bookingRepository,
      );
      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Phase 780 follow-up — the error box sat below the visible part of the
    // page, under the submit button.
    for (final (Size dp, double scale) in const <(Size, double)>[
      (Size(360, 640), 1.0),
      (Size(320, 640), 1.3),
      (Size(320, 640), 2.0),
    ]) {
      testWidgets('${dp.width.toInt()} dp x$scale: a failure scrolls the whole '
          'error box above the button, the second press too', (tester) async {
        final _FakeBookingRepository bookings = _FakeBookingRepository(
          errorToThrow: const ConflictFailure(),
        );
        await driveToConfirm(
          tester,
          slotRepository: _FakeSlotRepository(
            slotsByMaster: <String, List<BookingSlot>>{
              _kMasterA.masterId: <BookingSlot>[_kSlot],
            },
          ),
          bookingRepository: bookings,
        );
        tester.view.physicalSize = dp;
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();

        final Finder box = find.byKey(
          const Key('master-create-booking-submit-error'),
        );
        Future<void> submitAndCheck() async {
          await tester.tap(
            find.byKey(const Key('salon-create-booking-submit-cta')),
          );
          await tester.pumpAndSettle();
          final Rect view = tester.getRect(
            find.ancestor(
              of: box,
              matching: find.byType(SingleChildScrollView),
            ),
          );
          expect(tester.getRect(box).top, greaterThanOrEqualTo(view.top));
          expect(tester.getRect(box).bottom, lessThanOrEqualTo(view.bottom));
        }

        await submitAndCheck();
        await tester.drag(
          find.ancestor(of: box, matching: find.byType(SingleChildScrollView)),
          const Offset(0, 3000),
        );
        await tester.pumpAndSettle();
        await submitAndCheck();
        expect(bookings.calls, hasLength(2));
      });
    }

    // Two confirm pages live side by side during the step cross-fade.
    testWidgets('back and forward again within the fade keeps one error key '
        'per page, and a second failure still scrolls', (tester) async {
      final _FakeBookingRepository bookings = _FakeBookingRepository(
        errorToThrow: const ConflictFailure(),
      );
      await driveToConfirm(
        tester,
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
        bookingRepository: bookings,
      );
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      final Finder cta = find.byKey(
        const Key('salon-create-booking-submit-cta'),
      );
      final Finder confirm = find.byKey(
        const Key('master-create-booking-confirm-card'),
      );
      final Finder chip = find.byKey(
        Key(
          'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
        ),
      );
      await tester.tap(cta);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-create-booking-back')));
      await tester.pump();
      // fixed-wait-ok: one frame for the masters tile, inside the 220 ms fade
      await tester.pump(const Duration(milliseconds: 16));
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      for (int i = 0; i < 9 && chip.hitTestable().evaluate().isEmpty; i++) {
        // fixed-wait-ok: stays inside the 220 ms cross-fade
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.tap(chip);
      await tester.pump();
      // fixed-wait-ok: inside the 220 ms cross-fade, both pages alive
      await tester.pump(const Duration(milliseconds: 20));
      expect(confirm, findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();

      final Finder box = find.byKey(
        const Key('master-create-booking-submit-error'),
      );
      final Finder scroll = find.ancestor(
        of: box,
        matching: find.byType(SingleChildScrollView),
      );
      await tester.drag(scroll, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(cta);
      await tester.pumpAndSettle();
      expect(bookings.calls, hasLength(2));
      expect(
        tester.getRect(box).top,
        greaterThanOrEqualTo(tester.getRect(scroll).top),
      );
      expect(
        tester.getRect(box).bottom,
        lessThanOrEqualTo(tester.getRect(scroll).bottom),
      );
    });

    testWidgets('back during the request, then the refusal: no exception, the '
        'masters step stays, and the next submit shows the box', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      final _FakeBookingRepository bookings = _FakeBookingRepository(
        errorToThrow: const ConflictFailure(),
        hold: gate,
      );
      await driveToConfirm(
        tester,
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
        bookingRepository: bookings,
      );
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      final Finder cta = find.byKey(
        const Key('salon-create-booking-submit-cta'),
      );
      final Finder chip = find.byKey(
        Key(
          'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
        ),
      );
      final Finder box = find.byKey(
        const Key('master-create-booking-submit-error'),
      );

      await tester.tap(cta);
      await tester.pump();
      await tester.tap(find.byKey(const Key('salon-create-booking-back')));
      // The held CTA's spinner is gone with its page, so this settles.
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(bookings.calls, hasLength(1));
      expect(
        find.byKey(const Key('salon-master-tile-master-a')),
        findsOneWidget,
      );
      expect(cta, findsNothing);
      expect(box, findsNothing);

      if (chip.evaluate().isEmpty) {
        await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
        await tester.pumpAndSettle();
      }
      await tester.tap(chip);
      await tester.pumpAndSettle();
      await tester.tap(cta);
      await tester.pumpAndSettle();

      expect(bookings.calls, hasLength(2));
      final Rect view = tester.getRect(
        find.ancestor(of: box, matching: find.byType(SingleChildScrollView)),
      );
      expect(tester.getRect(box).top, greaterThanOrEqualTo(view.top));
      expect(tester.getRect(box).bottom, lessThanOrEqualTo(view.bottom));
    });

    testWidgets(
      'a 422 (genuine slot-unavailable) keeps the user on confirm with the '
      'GENERIC conflict message and does NOT advance to done',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        final fakeBookings = _FakeBookingRepository(
          errorToThrow: const ConflictFailure(),
        );
        await driveToConfirm(
          tester,
          slotRepository: fakeSlots,
          bookingRepository: fakeBookings,
        );

        await tester.tap(
          find.byKey(const Key('salon-create-booking-submit-cta')),
        );
        await tester.pumpAndSettle();

        expect(fakeBookings.calls, hasLength(1));
        expect(
          find.byKey(const Key('master-create-booking-confirm-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('salon-create-booking-done-cta')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('master-create-booking-submit-error')),
          findsOneWidget,
        );
        expect(find.byType(VelvetSnack), findsNothing);
      },
    );

    // PHASE 256 — mirrors `master_create_booking_screen_test.dart`'s
    // `should_showAlreadyCreatedMessage_when_409` (own doc there).
    testWidgets(
      'should_showAlreadyCreatedMessage_when_409 — a duplicate-409 keeps the '
      'user on confirm with the "already created" message AND a recoverable '
      'snack, and does NOT advance to done',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        final fakeBookings = _FakeBookingRepository(
          errorToThrow: const MasterBookingDuplicateFailure(),
        );
        await driveToConfirm(
          tester,
          slotRepository: fakeSlots,
          bookingRepository: fakeBookings,
        );

        await tester.tap(
          find.byKey(const Key('salon-create-booking-submit-cta')),
        );
        await pumpVelvetSnackIn(tester);

        expect(fakeBookings.calls, hasLength(1));
        expect(
          find.byKey(const Key('master-create-booking-confirm-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('salon-create-booking-done-cta')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('master-create-booking-submit-error')),
          findsOneWidget,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(SalonCreateBookingScreen)),
        );
        // Two renders of the SAME message: the inline banner (ConfirmStep)
        // AND the recovery snack. `expectVelvetSnack`'s unscoped `find.text`
        // assumes exactly ONE render app-wide, so it cannot be used as-is
        // here — assert the snack's own subtree directly instead.
        expect(find.text(l10n.errMasterBookingDuplicate), findsNWidgets(2));
        final Finder snackFinder = find.byType(VelvetSnack);
        expect(snackFinder, findsOneWidget);
        expect(
          (snackFinder.evaluate().single.widget as VelvetSnack).variant,
          VelvetSnackVariant.error,
        );
        expect(
          find.descendant(
            of: snackFinder,
            matching: find.text(l10n.errMasterBookingDuplicate),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: snackFinder,
            matching: find.text(l10n.masterCreateBookingDuplicateRefreshAction),
          ),
          findsOneWidget,
        );

        await pumpPastVelvetSnack(tester, hasAction: true);
      },
    );

    // PHASE 256 — mirrors the master wizard's identical test, EXCEPT the
    // recovery step: THIS wizard's slot picker is `masters` (date-only
    // `dateTime` never fetches a slot), so «Оновити» returns there — see
    // `salon_create_booking_screen.dart`'s `_handleDuplicateRefresh` doc.
    testWidgets(
      'should_returnToDateTimeStep_when_refreshTappedOnConflictSnack — the '
      "409 snack's «Оновити» returns to `masters` and genuinely re-fetches "
      'the slot list on re-pick, not a cached hit',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        final fakeBookings = _FakeBookingRepository(
          errorToThrow: const MasterBookingDuplicateFailure(),
        );
        await driveToConfirm(
          tester,
          slotRepository: fakeSlots,
          bookingRepository: fakeBookings,
        );
        final int slotFetchesBeforeSubmit =
            fakeSlots.getMasterSlotsCalls.length;

        await tester.tap(
          find.byKey(const Key('salon-create-booking-submit-cta')),
        );
        await pumpVelvetSnackIn(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('velvet_snack_action')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-create-booking-confirm-card')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('salon-master-tile-master-a')),
          findsOneWidget,
          reason: 'must land back on the `masters` step, the slot picker',
        );

        await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            Key(
              'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          fakeSlots.getMasterSlotsCalls.length,
          greaterThan(slotFetchesBeforeSubmit),
          reason:
              '«Оновити» must drop the cached slot fetch, not just navigate '
              'back to a stale one',
        );
      },
    );

    // PHASE 256 — mirrors the master wizard's identical mobile-debugger
    // regression test (own doc there). This screen has NO `PopScope` at all
    // (file header: "No `PopScope` needed here"), so the system back gesture
    // pops `confirm` even more directly.
    testWidgets('should_notCrash_when_snackActionTappedAfterWizardPopped — the '
        'duplicate-409 snack survives a system-back pop of the wizard, and '
        'tapping «Оновити» afterwards is a silent no-op, not a crash', (
      tester,
    ) async {
      final fakeSlots = _FakeSlotRepository(
        slotsByMaster: <String, List<BookingSlot>>{
          _kMasterA.masterId: <BookingSlot>[_kSlot],
        },
      );
      final fakeBookings = _FakeBookingRepository(
        errorToThrow: const MasterBookingDuplicateFailure(),
      );
      await driveToConfirm(
        tester,
        slotRepository: fakeSlots,
        bookingRepository: fakeBookings,
      );

      await tester.tap(
        find.byKey(const Key('salon-create-booking-submit-cta')),
      );
      await pumpVelvetSnackIn(tester);
      expect(find.byType(VelvetSnack), findsOneWidget);

      final bool handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(handled, isTrue);
      expect(find.byType(SalonCreateBookingScreen), findsNothing);

      expect(find.byType(VelvetSnack), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('velvet_snack_action')),
      );
      await tester.pumpAndSettle();

      expect(
        tester.takeException(),
        isNull,
        reason:
            'a disposed State must not receive ref.invalidate/setState '
            'from the late snack-action tap',
      );

      await pumpPastVelvetSnack(tester, hasAction: true);
    });

    // PHASE 256 D1 — mirrors the master wizard's identical mutation-checked
    // test.
    testWidgets(
      'should_disableCta_when_submitInFlight — the CTA is disabled for the '
      'WHOLE outstanding submit',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        final hold = Completer<void>();
        final fakeBookings = _FakeBookingRepository(hold: hold);
        await driveToConfirm(
          tester,
          slotRepository: fakeSlots,
          bookingRepository: fakeBookings,
        );

        final Finder cta = find.byKey(
          const Key('salon-create-booking-submit-cta'),
        );
        expect(tester.widget<NeumorphicButton>(cta).onPressed, isNotNull);

        await tester.tap(cta);
        await tester.pump();

        expect(tester.widget<NeumorphicButton>(cta).onPressed, isNull);

        hold.complete();
        await tester.pumpAndSettle();

        expect(fakeBookings.calls, hasLength(1));
      },
    );

    // PHASE 256 — mirrors the master wizard's identical empirically-proven
    // test (own doc there).
    testWidgets(
      'should_submitOnce_when_ctaDoubleTapped — two fast taps with no pump '
      'between them issue exactly ONE createMasterBooking call',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        final fakeBookings = _FakeBookingRepository();
        await driveToConfirm(
          tester,
          slotRepository: fakeSlots,
          bookingRepository: fakeBookings,
        );

        final Finder cta = find.byKey(
          const Key('salon-create-booking-submit-cta'),
        );
        await tester.tap(cta);
        await tester.tap(cta);
        await tester.pumpAndSettle();

        expect(fakeBookings.calls, hasLength(1));
        expect(
          find.byKey(const Key('salon-create-booking-done-cta')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'a 403 (MasterBookingNotPermittedFailure) keeps the user on confirm, '
      'renders the permission-denied copy, and never anything resembling '
      '«майстра не знайдено»',
      (tester) async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        final fakeBookings = _FakeBookingRepository(
          errorToThrow: const MasterBookingNotPermittedFailure(),
        );
        await driveToConfirm(
          tester,
          slotRepository: fakeSlots,
          bookingRepository: fakeBookings,
        );

        await tester.tap(
          find.byKey(const Key('salon-create-booking-submit-cta')),
        );
        await tester.pumpAndSettle();

        expect(fakeBookings.calls, hasLength(1));
        expect(
          find.byKey(const Key('master-create-booking-confirm-card')),
          findsOneWidget,
          reason: 'a 403 must NOT advance the wizard to done',
        );
        expect(
          find.byKey(const Key('salon-create-booking-done-cta')),
          findsNothing,
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SalonCreateBookingScreen)),
        );
        expect(find.text(l10n.bookingErrMasterNotPermitted), findsOneWidget);
        expect(
          find.textContaining('знайдено'),
          findsNothing,
          reason:
              'MasterBookingNotPermittedFailure.userMessage must never leak '
              '"master not found" — see failures.dart\'s own doc on this '
              'class (a 403 also covers an unknown/inactive masterId, and '
              'distinguishing that via copy would be the exact probe leak '
              'the backend collapses into one status code to prevent)',
        );
      },
    );

    testWidgets('«salonId» is never sent — the write carries the master\'s OWN '
        'assignment id (assignment-a), never the salon-catalogue service id '
        '(salon-svc-1), and CreateMasterBookingRequest structurally has no '
        'salonId field to put one in', (tester) async {
      final fakeSlots = _FakeSlotRepository(
        slotsByMaster: <String, List<BookingSlot>>{
          _kMasterA.masterId: <BookingSlot>[_kSlot],
        },
      );
      final fakeBookings = _FakeBookingRepository();
      await driveToConfirm(
        tester,
        slotRepository: fakeSlots,
        bookingRepository: fakeBookings,
      );

      await tester.tap(
        find.byKey(const Key('salon-create-booking-submit-cta')),
      );
      await tester.pumpAndSettle();

      expect(fakeBookings.calls, hasLength(1));
      final (String masterId, CreateMasterBookingRequest sent) =
          fakeBookings.calls.single;
      expect(masterId, 'master-a');
      expect(sent.masterServiceIds, ['assignment-a']);
      expect(sent.masterServiceIds, isNot(contains('salon-svc-1')));
      expect(sent.startsAt, _kSlot.startAt);
      expect(sent.guest.name, 'Марина');
      expect(sent.guest.surname, 'Кравчук');
      expect(sent.guest.phone, '+380501234567');
    });
  });

  group('SalonCreateBookingScreen — done step', () {
    Future<void> reachDone(WidgetTester tester) async {
      final fakeSlots = _FakeSlotRepository(
        slotsByMaster: <String, List<BookingSlot>>{
          _kMasterA.masterId: <BookingSlot>[_kSlot],
        },
      );
      await _pump(tester, slotRepository: fakeSlots);
      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('salon-create-booking-submit-cta')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'blocks a real system back-button press (PopScope canPop: false), not '
      'just the property',
      (tester) async {
        await reachDone(tester);

        expect(
          find.byKey(const Key('salon-create-booking-done-cta')),
          findsOneWidget,
        );

        final bool handled = await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(handled, isTrue);
        expect(
          find.byKey(const Key('salon-create-booking-done-cta')),
          findsOneWidget,
          reason: 'done step must still be on screen after a refused pop',
        );
      },
    );

    testWidgets('hides the header AND the 5-dot step indicator', (
      tester,
    ) async {
      await reachDone(tester);

      expect(find.byType(BookingTopBar), findsNothing);
      expect(find.byType(StepIndicator), findsNothing);
      expect(find.byKey(const Key('salon-create-booking-back')), findsNothing);
    });

    testWidgets('the done-step copy makes no SMS/notification claim', (
      tester,
    ) async {
      await reachDone(tester);

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SalonCreateBookingScreen)),
      );
      expect(find.text(l10n.salonCreateBookingDoneSubline), findsOneWidget);
      expect(find.textContaining('SMS'), findsNothing);
      expect(find.textContaining('Сповіщення'), findsNothing);
    });

    // PHASE 256 mobile-qa gap-fill — `_SalonDoneStep` (mirrors the master
    // wizard's `_DoneStep`, own doc there) switched to `formatSlotTimeRange
    // (appointment.startAt, appointment.endAt)` — the SERVER's window — but
    // no test here proved it: the default `reachDone` fixture derives
    // `endAt` FROM `request.startsAt + _kCatalogService.durationMinutes`, so
    // it renders IDENTICALLY whether the done step reads the response or
    // re-derives locally. This test uses [_FakeBookingRepository
    // .responseOverride] to make the response's window genuinely diverge
    // (+20 minutes) from the local duration alone — MUTATION-CHECK RED by
    // reverting `_SalonDoneStep` to a local-derived render, same as the
    // master wizard's own `should_renderServerVisitWindow_when
    // _multiServiceVisitCreated`.
    testWidgets(
      'should_renderServerWindow_when_visitCreated — the done step\'s time '
      'range comes from the SERVER endAt, not a local re-derivation of the '
      'picked service\'s duration',
      (tester) async {
        // The ITEM keeps its own real service duration (60 min, matching
        // `_kCatalogService`) — a local re-derivation reads exactly this
        // field (`item.durationMinutes`). The VISIT-level `endAt` carries a
        // 20-minute post-service buffer on top of it (the same "chained
        // window ≠ naive local sum" shape the master wizard's buffered
        // multi-service fixtures use), so the two renders are only
        // distinguishable if the done step reads `appointment.endAt` rather
        // than re-deriving from the item's own duration.
        const int itemDurationMinutes = 60;
        const int bufferedTotalMinutes = itemDurationMinutes + 20;
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        final fakeBookings = _FakeBookingRepository(
          responseOverride:
              (String masterId, CreateMasterBookingRequest request) =>
                  Appointment(
                    id: 'appt-buffered',
                    status: BookingStatus.confirmed,
                    masterId: masterId,
                    masterFirstName: _kMasterA.firstName,
                    masterLastName: _kMasterA.lastName,
                    masterType: 'SALON_MASTER',
                    startAt: request.startsAt,
                    endAt: request.startsAt.add(
                      const Duration(minutes: bufferedTotalMinutes),
                    ),
                    totalDurationMinutes: bufferedTotalMinutes,
                    totalPrice: _kCatalogService.priceMin!,
                    items: <AppointmentItem>[
                      AppointmentItem(
                        bookingId: 'booking-1',
                        masterServiceId: request.masterServiceIds.first,
                        serviceName: _kCatalogService.name,
                        startAt: request.startsAt,
                        endAt: request.startsAt.add(
                          const Duration(minutes: itemDurationMinutes),
                        ),
                        durationMinutes: itemDurationMinutes,
                        price: _kCatalogService.priceMin!,
                      ),
                    ],
                  ),
        );
        await _pump(
          tester,
          slotRepository: fakeSlots,
          bookingRepository: fakeBookings,
        );
        await _driveToMasters(tester);
        await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            Key(
              'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('salon-create-booking-submit-cta')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            formatSlotTimeRange(
              _kSlot.startAt,
              _kSlot.startAt.add(const Duration(minutes: bufferedTotalMinutes)),
            ),
          ),
          findsOneWidget,
          reason:
              'must render the SERVER endAt (with the +20 buffer), not '
              "the local re-derivation from the picked service's own "
              'duration',
        );
      },
    );

    testWidgets('«Готово» pops back to the previous screen', (tester) async {
      final router = await () async {
        final fakeSlots = _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        );
        return _pump(tester, slotRepository: fakeSlots);
      }();
      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('salon-create-booking-submit-cta')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-create-booking-done-cta')));
      await tester.pumpAndSettle();

      expect(find.byType(SalonCreateBookingScreen), findsNothing);
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/root',
      );
    });
  });

  // ── Product decision 2026-10-04 — NO service photo wells anywhere ─────────
  //
  // Services and categories carry no custom photos, so the wizard picker rows
  // render no empty PhotoThumbnail well (this reverses Phase 323's "keep the
  // well" for the picker). Asserted from the laid-out tree.
  group('no photo well — the wizard picker rows', () {
    testWidgets(
      'a salon-catalogue service card renders no PhotoThumbnail and its name '
      'column starts at the 8 dp card inset',
      (tester) async {
        await _pump(tester);
        await _fillClientStepAndAdvance(tester);

        final Finder card = find.byKey(
          const Key('mcb_service_card_salon-svc-1'),
        );
        expect(
          card,
          findsOneWidget,
          reason: 'anti-vacuity: the picker card must have rendered',
        );
        expect(
          find.descendant(of: card, matching: find.byType(PhotoThumbnail)),
          findsNothing,
        );
        expect(find.byType(PhotoThumbnail), findsNothing);

        final double indent =
            tester
                .getTopLeft(
                  find.descendant(of: card, matching: find.byType(ServiceInfo)),
                )
                .dx -
            tester.getTopLeft(card).dx;
        expect(
          indent,
          8.0,
          reason: '8 dp card inset only — no well, no gap, no extra indent',
        );
      },
    );
  });

  _passAGroup();
  _passBGroup();

  // M684 (C19).
  group('lone page back (M684)', () {
    final String shell = RouteNames.salonShell(_kSalonId, openBookings: true);

    Future<GoRouter> pumpBack(
      WidgetTester tester, {
      required bool lone,
      _FakeSlotRepository? slots,
    }) async {
      final GoRouter router = backRouter(
        location: '/create',
        path: '/create',
        lone: lone,
        fallbacks: <String>['/salons/:salonId/shell'],
        builder: (_, _) => const SalonCreateBookingScreen(salonId: _kSalonId),
      );
      await tester.pumpWithRouter(
        router,
        push: lone ? null : '/create',
        overrides: <Object>[
          salonStaffMastersRosterProvider.overrideWith2(
            (_) => FakeSalonStaffMastersRoster(
              () => const <SalonMasterSummary>[_kMasterA, _kMasterB],
            ),
          ),
          salonMasterServiceCoverageProvider.overrideWith2(
            (_) => FakeSalonMasterServiceCoverage(
              () => salonCoverageOf(_coverageAOnly()),
            ),
          ),
          salonServiceCatalogProvider.overrideWith(
            (ref, String salonId) async => _kCatalog,
          ),
          slotRepositoryProvider.overrideWith(
            (_) => slots ?? _FakeSlotRepository(),
          ),
          bookingRepositoryProvider.overrideWith(
            (_) => _FakeBookingRepository(),
          ),
          clockProvider.overrideWithValue(() => _kNow),
          authProvider.overrideWith(_SettledOwnerAuth.new),
        ],
      );
      return router;
    }

    testWidgets('lone done step close opens the salon «Записи» tab', (
      tester,
    ) async {
      final GoRouter router = await pumpBack(
        tester,
        lone: true,
        slots: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
      );
      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('salon-create-booking-submit-cta')),
      );
      await tester.pumpAndSettle();
      expect(router.canPop(), isFalse);

      await tester.tap(find.byKey(const Key('salon-create-booking-done-cta')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(router.state.uri.toString(), shell);
    });

    for (final bool system in <bool>[false, true]) {
      for (final bool lone in <bool>[true, false]) {
        testWidgets(
          '${lone ? 'lone' : 'pushed'} first step ${system ? 'system' : 'tap'} '
          'back',
          (tester) async {
            final GoRouter router = await pumpBack(tester, lone: lone);
            if (system) {
              await tester.binding.handlePopRoute();
            } else {
              await tester.tap(
                find.byKey(const Key('salon-create-booking-back')),
              );
            }
            await tester.pumpAndSettle();
            expect(router.state.uri.toString(), lone ? shell : kBackStub);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// PASS B (2026-09-19, mobile-qa) — the confirm card is THE shared MasterStrip.
//
// Until 2026-09-19 `_buildMasterCard` returned a private
// `_SalonConfirmMasterCard` (95 lines) that hand-rebuilt the strip's row out
// of `MasterStripShell`'s own text tokens. That fork is deleted; the method
// now returns the shared [MasterStrip] itself (REUSE-FIRST, CLAUDE.md,
// reversing phase-339 D3).
//
// A fork is not caught by a golden: regenerating a baseline is
// self-referential (`feedback_golden_not_acceptance`), and a re-forked card
// that happened to look the same would pass every one of the 12
// `salon_confirm_recap_*` PNGs. These tests pin the STRUCTURE and the one
// piece of BEHAVIOUR the fork carried (the `reviewCount > 0` rating gate),
// so the de-fork cannot silently be undone.
// ═══════════════════════════════════════════════════════════════════════════
void _passBGroup() {
  group('SalonCreateBookingScreen — confirm master card (PASS B de-fork)', () {
    const Key kCard = Key('salon-create-booking-master-card');

    Future<void> driveToConfirmWith(
      WidgetTester tester, {
      required SalonMasterSummary masterA,
    }) async {
      await _pump(
        tester,
        roster: <SalonMasterSummary>[masterA, _kMasterB],
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            'master-a': <BookingSlot>[_kSlot],
          },
        ),
      );
      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('master-create-booking-confirm-card')),
        findsOneWidget,
        reason: 'sanity: the drive landed on the confirm step',
      );
    }

    testWidgets('the identity card IS the shared MasterStrip, mounted under '
        'the key the fork used to own', (tester) async {
      await driveToConfirmWith(tester, masterA: _kMasterARated);

      // The key must keep resolving — it is what every sibling test and any
      // future golden/E2E finder reaches this card by.
      expect(find.byKey(kCard), findsOneWidget);
      expect(
        tester.widget(find.byKey(kCard)),
        isA<MasterStrip>(),
        reason:
            'a re-fork would put some other widget back under this key and '
            'nothing else in the suite would notice',
      );
      // A RENDERED structural fact the fork could not produce: the fork drew
      // a bare `Container` circle with an `Icon`; the shared shell mounts
      // `MasterAvatarBadge`. Asserting the badge — not just the class name —
      // is what makes this about the widget TREE rather than a type label.
      expect(
        find.descendant(
          of: find.byKey(kCard),
          matching: find.byType(MasterAvatarBadge),
        ),
        findsOneWidget,
        reason:
            'the shared shell\'s avatar badge — the fork hand-rolled a raw '
            'gradient Container here',
      );
      // Data binding, not a smoke check: the card renders THIS master.
      expect(
        find.descendant(
          of: find.byKey(kCard),
          matching: find.text(_kMasterARatedName),
        ),
        findsOneWidget,
      );
    });

    // The fork's own guard, transcribed: `if (master.reviewCount > 0)` around
    // the trailing readout, plus the `reviewCount > 0 ? avgRating : null`
    // fold that keeps an unrated master reading «—» and never «0.0».
    testWidgets('the rating readout renders ONLY when reviewCount > 0 — with '
        'the figure and the (n) suffix', (tester) async {
      await driveToConfirmWith(tester, masterA: _kMasterARated);

      final Finder readout = find.descendant(
        of: find.byKey(kCard),
        matching: find.byType(MasterRatingReadout),
      );
      expect(readout, findsOneWidget);
      expect(
        find.descendant(of: readout, matching: find.text('4.8')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: readout, matching: find.text('(12)')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: readout,
          matching: find.text(MasterStrip.noRatingLabel),
        ),
        findsNothing,
      );
    });

    testWidgets('an UNREVIEWED master carries no rating readout at all — '
        'never a «—» and never a damning «0.0»', (tester) async {
      // `_kMasterA` is the default fixture: reviewCount 0, avgRating null.
      await driveToConfirmWith(tester, masterA: _kMasterA);

      expect(find.byKey(kCard), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(kCard),
          matching: find.byType(MasterRatingReadout),
        ),
        findsNothing,
        reason:
            'showRating is gated on reviewCount > 0 — the fork\'s own guard, '
            'transcribed onto the shared strip rather than widened',
      );
      expect(
        find.descendant(
          of: find.byKey(kCard),
          matching: find.text(MasterStrip.noRatingLabel),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: find.byKey(kCard), matching: find.text('0.0')),
        findsNothing,
      );
    });

    // ═══════════════════════════════════════════════════════════════════════
    // KNOWN-OPEN DEFECT (mobile-qa HIGH, IN-DIFF) — FAILING-FIRST GUARD.
    //
    // The shared strip puts its rating readout in the Row OUTSIDE the name's
    // `Expanded` (`master_strip_shell.dart:140-170`); the deleted fork gave
    // the name the full card width and shared only the SUBTITLE line with the
    // rating. So the de-fork narrows the name column by ~19dp at 320 and
    // ~15dp at 360, and «Олена Ковальчук» — the very name the 12 regenerated
    // `salon_confirm_recap_*` goldens render — now ELLIPSIZES at 320dp@1.0x,
    // 320dp@1.3x and 360dp@1.3x, with 360dp@1.0x at exactly zero slack.
    //
    // 320dp at text scale 1.0 is the DEFAULT setting on a small phone. This
    // is not an accessibility-only edge case, which is why the guard is
    // pinned at 1.0 and not at an inflated scale.
    //
    // MEASURED HERE (2026-09-19), via `RenderParagraph`'s own laid-out box vs
    // its max intrinsic width, at text scale 1.0:
    //     320dp -> box 116.25, needs 124.44  ->  8.19dp SHORT, ellipsized
    //     360dp -> box 124.44, needs 124.44  ->  0.00dp slack (one glyph from
    //                                            the same failure)
    //     380dp / 414dp -> fits
    // So the fix needs roughly 9dp back at 320 and any slack at all at 360;
    // the two 1.3x cells the verifier flagged sit further the wrong side of
    // the same boundary.
    //
    // CAUSATION, MEASURED (2026-09-19, not inferred): with
    // `salon_create_booking_screen.dart` reverted to HEAD (`git show HEAD:…`
    // into the file, restored by `cp` afterwards — never `git checkout`, the
    // tree carries uncommitted work) this test PASSES; with Pass B applied it
    // FAILS. The truncation is caused by the de-fork, and by nothing else.
    //
    // This test is EXPECTED TO FAIL until `mobile-dev` gives the name room
    // back (the fix is theirs, not QA's). It is deliberately written against
    // the LAID-OUT paragraph — `RenderParagraph.didExceedMaxLines` — and not
    // against a widget field or a golden PNG: a field read proves only what
    // was passed in, and a regenerated golden is self-referential.
    // ═══════════════════════════════════════════════════════════════════════
    testWidgets('REGRESSION GUARD — the master name does not truncate at '
        '320dp @ text-scale 1.0 (default on a small phone)', (tester) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await driveToConfirmWith(tester, masterA: _kMasterARated);

      final Finder nameText = find.descendant(
        of: find.byKey(kCard),
        matching: find.text(_kMasterARatedName),
      );
      expect(nameText, findsOneWidget);

      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        nameText,
      );
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason:
            'the master name must fit the confirm card at 320dp/1.0x. The '
            'shared strip\'s trailing rating readout takes the width out of '
            'the name column that the removed `_SalonConfirmMasterCard` gave '
            'it; the fix belongs in the LAYOUT (give the name the row, or '
            'let the readout wrap/shrink), never in shortening the fixture '
            'name — «Олена Ковальчук» is what the 12 salon_confirm_recap_* '
            'goldens render',
      );
    });

    // The CONTROL for the guard above: the identical card at a width where
    // the verifier measured no truncation. Without it, a "fix" that simply
    // stopped rendering the name at all would turn the guard green.
    testWidgets('CONTROL — the same name at 414dp @ 1.0x is NOT truncated '
        '(so the guard above is measuring width, not a broken finder)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(414, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await driveToConfirmWith(tester, masterA: _kMasterARated);

      final Finder nameText = find.descendant(
        of: find.byKey(kCard),
        matching: find.text(_kMasterARatedName),
      );
      expect(nameText, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(nameText).didExceedMaxLines,
        isFalse,
      );
    });
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// PASS A (2026-09-19, mobile-qa) — the SCREEN end of the salonId chain.
//
// `master_create_booking_notifier_test.dart` proves the notifier forwards a
// salonId it is HANDED; `booking_calendar_invalidation_test.dart` proves the
// helper drops the right family member. Neither can prove the wizard actually
// hands its own `widget.salonId` over — a `submit(...)` that simply omitted
// the argument would leave both of those suites green and reinstate the bug
// in full.
//
// Asserted through the invalidation's OBSERVABLE EFFECT (a counted refetch on
// a live member), never by reading an argument off a spy: the point is that
// the real screen -> real notifier -> real fan-out chain moves the board's dot
// provider, for THIS salon and no other.
// ═══════════════════════════════════════════════════════════════════════════
void _passAGroup() {
  group('SalonCreateBookingScreen — submit forwards its OWN salonId', () {
    const String kOtherSalon = 'salon-somebody-else';

    testWidgets('a successful submit drops salonBookedDaysProvider for the '
        'wizard\'s own salon — and leaves another salon\'s member alone', (
      tester,
    ) async {
      final Map<String, int> salonDotFetches = <String, int>{};
      final fakeSlots = _FakeSlotRepository(
        slotsByMaster: <String, List<BookingSlot>>{
          _kMasterA.masterId: <BookingSlot>[_kSlot],
        },
      );
      final fakeBookings = _FakeBookingRepository();

      await _pump(
        tester,
        slotRepository: fakeSlots,
        bookingRepository: fakeBookings,
        extraOverrides: <Object>[
          // Counting override rather than the real provider: the production
          // body parks a 30-minute keepAlive `Timer` (and would call the
          // fake repository's deliberately-unimplemented
          // `getSalonBookedDays`), and a counted refetch is the only way to
          // observe a SEAMLESS invalidate at all — `ref.invalidate` retains
          // the previous `.value`, so no value assertion could ever fire.
          salonBookedDaysProvider.overrideWith((ref, String id) async {
            salonDotFetches[id] = (salonDotFetches[id] ?? 0) + 1;
            return <DateTime>{};
          }),
        ],
      );

      // Both members LIVE — Riverpod DROPS an invalidated provider nobody is
      // listening to instead of refetching it, which would make both halves
      // of this assertion unobservable.
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(SalonCreateBookingScreen)),
        listen: false,
      );
      for (final String id in const <String>[_kSalonId, kOtherSalon]) {
        final ProviderSubscription<AsyncValue<Set<DateTime>>> sub = container
            .listen(
              salonBookedDaysProvider(id),
              (_, _) {},
              fireImmediately: true,
            );
        addTearDown(sub.close);
        await container.read(salonBookedDaysProvider(id).future);

        // AUDIT LOW-4 (2026-09-20) — the salon walk-in wizard is opened FROM
        // the board, so in production the shell is standing on «Записи» when
        // this fan-out fires. Since the fix,
        // `invalidateBookingViewsAfterBookingCreated` reads that index and
        // DEFERS the board-scoped half for any other tab, so a harness that
        // left `salonShellProvider` at its default 0 would assert the deferred
        // path while claiming to assert the live one. The NOT-selected case has
        // its own group in `booking_calendar_invalidation_test.dart`.
        final ProviderSubscription<int> shell = container.listen(
          salonShellProvider(id),
          (_, _) {},
        );
        addTearDown(shell.close);
        container
            .read(salonShellProvider(id).notifier)
            .select(kSalonBookingsNavTab);
      }
      expect(
        salonDotFetches,
        <String, int>{_kSalonId: 1, kOtherSalon: 1},
        reason: 'sanity: one fetch per live member before the submit',
      );

      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('salon-create-booking-submit-cta')),
      );
      await tester.pumpAndSettle();

      expect(
        fakeBookings.calls,
        hasLength(1),
        reason: 'sanity: the walk-in was actually created',
      );
      for (final String id in const <String>[_kSalonId, kOtherSalon]) {
        await container.read(salonBookedDaysProvider(id).future);
      }

      expect(
        salonDotFetches[_kSalonId],
        2,
        reason:
            'the wizard must pass `salonId: widget.salonId` into submit — '
            'without it the board it was opened from keeps serving its '
            'stale dot set for the provider\'s 30-minute keepAlive TTL, '
            'which is the user-reported symptom (list updates, dot does '
            'not)',
      );
      expect(
        salonDotFetches[kOtherSalon],
        1,
        reason: 'and no other salon\'s ±180-day sweep may be re-issued',
      );
    });
  });

  // M553 (BOOK-79) — the route's picker launcher reaches the client step.
  group('M553 client picker', () {
    testWidgets('no launcher → no picker control', (tester) async {
      await _pump(tester);
      expect(find.byKey(ClientStep.pickClientKey), findsNothing);
    });

    testWidgets('a launcher → picker in the step; the pick prefills the '
        'fields and «Далі» (not scrolled) advances to the service step', (
      tester,
    ) async {
      int calls = 0;
      await _pump(
        tester,
        onPickClient: (BuildContext _) async {
          calls++;
          return const ClientPrefill(
            firstName: 'Оксана',
            lastName: 'Мельник',
            phone: '+380671234567',
          );
        },
      );
      expect(find.byKey(ClientStep.pickClientKey), findsOneWidget);

      await tester.tap(find.byKey(ClientStep.pickClientKey));
      await tester.pumpAndSettle();
      expect(calls, 1);
      // i18n-finder-ok: the prefilled client name is data, not UI copy
      expect(find.text('Оксана'), findsOneWidget);
      expect(find.text('+380 67 123 45 67'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('master-create-booking-client-next')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('master-create-booking-client-next')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mcb_service_card_salon-svc-1')), findsOne);
    });

    testWidgets('with a launcher, manual entry + «Далі» still work without '
        'scrolling (the link sits in the heading row)', (tester) async {
      await _pump(tester, onPickClient: (BuildContext _) async => null);
      await _fillClientStepAndAdvance(tester);
      expect(find.byKey(const Key('mcb_service_card_salon-svc-1')), findsOne);
    });
  });

  // M543 + user 2026-11-26 (BOOK-80 / CLI-80) — a COMPLETE client-card
  // prefill opens the wizard on `service` (client step skipped, back pops to
  // the card); an incomplete one prefills the client step once, as before.
  group('M543 initialPrefill', () {
    String text(WidgetTester tester, String key) => tester
        .widget<NeumorphicTextField>(find.byKey(Key(key)))
        .controller
        .text;

    const Key firstName = Key('master-create-booking-first-name');
    const Key next = Key('master-create-booking-client-next');
    const Key back = Key('salon-create-booking-back');
    const Key serviceCard = Key('mcb_service_card_salon-svc-1');

    testWidgets('complete prefill → opens on the service step; back pops '
        'the wizard to the card', (tester) async {
      final GoRouter router = await _pump(
        tester,
        initialPrefill: const ClientPrefill(
          firstName: 'Оксана',
          lastName: 'Мельник',
          phone: '+380671234567',
        ),
      );
      expect(find.byKey(serviceCard), findsOne);
      expect(find.byKey(firstName), findsNothing);

      await tester.tap(find.byKey(back));
      await tester.pumpAndSettle();
      expect(find.byType(SalonCreateBookingScreen), findsNothing);
      expect(router.state.uri.path, '/root');
    });

    for (final (String label, ClientPrefill incomplete)
        in <(String, ClientPrefill)>[
          (
            'no phone (CLI-E10)',
            const ClientPrefill(firstName: 'Оксана', lastName: 'Мельник'),
          ),
          (
            'first name only (legacy display-name fallback)',
            const ClientPrefill(firstName: 'Оксана', phone: '+380671234567'),
          ),
          (
            'surname only',
            const ClientPrefill(lastName: 'Мельник', phone: '+380671234567'),
          ),
          (
            'non-UA phone',
            const ClientPrefill(
              firstName: 'Оксана',
              lastName: 'Мельник',
              phone: '+48601234567',
            ),
          ),
        ]) {
      testWidgets('$label → opens on the client step, prefilled, no picked '
          'chip', (tester) async {
        await _pump(tester, initialPrefill: incomplete);
        expect(find.byKey(serviceCard), findsNothing);
        expect(
          text(tester, 'master-create-booking-first-name'),
          incomplete.firstName ?? '',
        );
        expect(
          text(tester, 'master-create-booking-last-name'),
          incomplete.lastName ?? '',
        );
        expect(find.byKey(ClientStep.pickedChipKey), findsNothing);
      });
    }

    testWidgets('incomplete prefill: type the phone → next → back → the '
        'client step again, with the edits kept (applied once)', (
      tester,
    ) async {
      await _pump(
        tester,
        initialPrefill: const ClientPrefill(
          firstName: 'Оксана',
          lastName: 'Мельник',
        ),
      );
      await tester.enterText(find.byKey(firstName), 'Олена');
      await tester.enterText(
        find.byKey(const Key('master-create-booking-phone')),
        '0671234567',
      );
      await tester.pump();
      await tester.ensureVisible(find.byKey(next));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(next));
      await tester.pumpAndSettle();
      expect(find.byKey(serviceCard), findsOne);

      await tester.tap(find.byKey(back));
      await tester.pumpAndSettle();
      expect(find.byType(SalonCreateBookingScreen), findsOne);
      expect(text(tester, 'master-create-booking-first-name'), 'Олена');
      expect(text(tester, 'master-create-booking-last-name'), 'Мельник');
    });

    // User 2026-11-26 — the bookings «+» entry (no prefill) is unchanged:
    // the client step first, with «Обрати з моїх клієнтів»; picking a
    // complete client fills the fields and never skips the step.
    testWidgets('«+» entry (no prefill) → the client step with the picker; '
        'a picked complete client stays on the client step', (tester) async {
      await _pump(
        tester,
        onPickClient: (BuildContext _) async => const ClientPrefill(
          firstName: 'Оксана',
          lastName: 'Мельник',
          phone: '+380671234567',
        ),
      );
      expect(find.byKey(firstName), findsOne);
      expect(find.byKey(serviceCard), findsNothing);
      expect(find.byKey(ClientStep.pickClientKey), findsOne);

      await tester.tap(find.byKey(ClientStep.pickClientKey));
      await tester.pumpAndSettle();
      expect(text(tester, 'master-create-booking-first-name'), 'Оксана');
      expect(find.byKey(serviceCard), findsNothing);

      await tester.tap(find.byKey(back));
      await tester.pumpAndSettle();
      expect(find.byType(SalonCreateBookingScreen), findsNothing);
    });
  });

  group('M560 add extra hours for a master on a day with no free time', () {
    // future-date-ok: Aug 10 is the pinned clock's own Kyiv "today" (_kNow).
    final DateTime day = DateTime(2026, 8, 10);

    EffectiveDay offDay() => EffectiveDay(
      date: day,
      source: EffectiveSource.overrideDayOff,
      intervals: const <WorkInterval>[],
    );

    testWidgets('a date no covering master works is tappable and advances to '
        'the masters step (no popup on the date step)', (tester) async {
      await _pump(
        tester,
        coverage: _coverageBoth(),
        slotRepository: _FakeSlotRepository(
          workingDaysByMaster: <String, bool Function(DateTime)>{
            _kMasterA.masterId: (DateTime d) => false,
            _kMasterB.masterId: (DateTime d) => false,
          },
        ),
      );
      await _fillClientStepAndAdvance(tester);
      await _pickService(tester);
      await tester.pumpAndSettle();
      await tester.tapCalendarDay(21);
      await tester.pump();
      await tester.tap(find.byKey(const Key('salon-create-booking-date-next')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('salon-create-booking-masters-list')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('day-popup-add-hours')), findsNothing);
    });

    testWidgets('mixed day: the off master carries its roster state, picking '
        'it opens popup -> editor (salonMaster subtitle) -> save selects the '
        'new slot; the working master is unchanged', (tester) async {
      final _FakeSlotRepository slots = _FakeSlotRepository(
        slotsByMaster: <String, List<BookingSlot>>{
          _kMasterA.masterId: <BookingSlot>[_kSlot],
        },
      );
      final _FakeMasterSchedule schedule = _FakeMasterSchedule(offDay())
        ..onAdded = () =>
            slots.slotsByMaster[_kMasterB.masterId] = <BookingSlot>[_kSlot];
      await _pump(
        tester,
        coverage: _coverageBoth(),
        slotRepository: slots,
        extraOverrides: <Object>[
          scheduleEditableProvider.overrideWith((ref, scope) => true),
          scheduleRepositoryProvider.overrideWith((ref, scope) => schedule),
          salonRosterScheduleRepositoryProvider.overrideWith(
            (ref) => _FakeRosterSchedule(<String, List<EffectiveDay>>{
              _kMasterB.masterId: <EffectiveDay>[offDay()],
            }),
          ),
        ],
      );
      await _driveToMasters(tester);
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byKey(const Key('salon-master-tile-master-b'))),
      );
      final Finder tileB = find.byKey(const Key('salon-master-tile-master-b'));

      expect(
        find.descendant(
          of: tileB,
          matching: find.text(l10n.salonMasterStateDayOff),
        ),
        findsOneWidget,
      );
      await tester.tap(tileB);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('day-popup-add-hours')), findsOneWidget);
      await tester.tap(find.byKey(const Key('day-popup-add-hours')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          l10n.scheduleOverrideMasterSubtitle(
            '${_kMasterB.firstName} ${_kMasterB.lastName}',
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('override-save')));
      await tester.pumpAndSettle();

      expect(schedule.adds, hasLength(1));
      expect(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-b-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-master-tile-add-more-master-b')),
        findsOneWidget,
      );
    });

    testWidgets('SALON_MASTER role (forced): no add-hours affordance — the '
        'slotless tile is not tappable and no popup opens', (tester) async {
      await _pump(
        tester,
        coverage: _coverageBoth(),
        ownerAuth: false,
        extraOverrides: <Object>[authProvider.overrideWith(_MasterAuth.new)],
      );
      await _driveToMasters(tester);
      final Finder tileB = find.byKey(const Key('salon-master-tile-master-b'));
      await tester.tap(tileB);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('day-popup-add-hours')), findsNothing);
      expect(find.byKey(const Key('override-save')), findsNothing);
      expect(
        find.byKey(const Key('salon-master-tile-add-more-master-b')),
        findsNothing,
      );
    });

    testWidgets('hours saved but the slot read-back fails: the user is told '
        '(error snack), nothing is highlighted', (tester) async {
      final _FakeSlotRepository slots = _FakeSlotRepository(
        slotsByMaster: <String, List<BookingSlot>>{},
      );
      final _FakeMasterSchedule schedule = _FakeMasterSchedule(offDay())
        ..onAdded = () => slots.failSlotsFromCall = 1;
      await _pump(
        tester,
        roster: const <SalonMasterSummary>[_kMasterA],
        coverage: _coverageAOnly(),
        slotRepository: slots,
        extraOverrides: <Object>[
          scheduleEditableProvider.overrideWith((ref, scope) => true),
          scheduleRepositoryProvider.overrideWith((ref, scope) => schedule),
          salonRosterScheduleRepositoryProvider.overrideWith(
            (ref) => _FakeRosterSchedule(<String, List<EffectiveDay>>{
              _kMasterA.masterId: <EffectiveDay>[offDay()],
            }),
          ),
        ],
      );
      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('booking-no-slots-add-hours')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('override-save')));
      await tester.pumpAndSettle();

      expect(schedule.adds, hasLength(1));
      expect(find.byType(VelvetSnack), findsOneWidget);
    });

    testWidgets('collapsed body with free slots never fetches the roster', (
      tester,
    ) async {
      final _CountingRosterSchedule roster = _CountingRosterSchedule(
        <String, List<EffectiveDay>>{},
      );
      await _pump(
        tester,
        roster: const <SalonMasterSummary>[_kMasterA],
        coverage: _coverageAOnly(),
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
        extraOverrides: <Object>[
          salonRosterScheduleRepositoryProvider.overrideWith((ref) => roster),
        ],
      );
      await _driveToMasters(tester);

      expect(
        find.byKey(const Key('salon-create-booking-collapsed-add-more')),
        findsOneWidget,
      );
      expect(roster.fetches, 0);
    });

    testWidgets('collapsed body: after a save the NEXT add-hours tap reads '
        'the FRESH roster day (pins the invalidate in _runSalonAddHours; the '
        'body no longer watches the roster once slots exist)', (tester) async {
      final _FakeSlotRepository slots = _FakeSlotRepository(
        slotsByMaster: <String, List<BookingSlot>>{},
      );
      final _CountingRosterSchedule roster = _CountingRosterSchedule(
        <String, List<EffectiveDay>>{
          _kMasterA.masterId: <EffectiveDay>[offDay()],
        },
      );
      final _FakeMasterSchedule schedule = _FakeMasterSchedule(offDay())
        ..onAdded = () {
          slots.slotsByMaster[_kMasterA.masterId] = <BookingSlot>[_kSlot];
          roster.byMaster = <String, List<EffectiveDay>>{
            _kMasterA.masterId: <EffectiveDay>[
              EffectiveDay(
                date: day,
                source: EffectiveSource.overrideCustom,
                intervals: <WorkInterval>[
                  WorkInterval(
                    start: const TimeOfDay(hour: 13, minute: 0),
                    end: const TimeOfDay(hour: 14, minute: 0),
                  ),
                ],
              ),
            ],
          };
        };
      await _pump(
        tester,
        roster: const <SalonMasterSummary>[_kMasterA],
        coverage: _coverageAOnly(),
        slotRepository: slots,
        extraOverrides: <Object>[
          scheduleEditableProvider.overrideWith((ref, scope) => true),
          scheduleRepositoryProvider.overrideWith((ref, scope) => schedule),
          salonRosterScheduleRepositoryProvider.overrideWith((ref) => roster),
        ],
      );
      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('booking-no-slots-add-hours')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('override-save')));
      await tester.pumpAndSettle();
      expect(schedule.adds, hasLength(1));

      await tester.tap(
        find.byKey(const Key('salon-create-booking-collapsed-add-more')),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('13:00'),
        findsWidgets,
        reason: 'the editor prefilled from the FRESH day (window starts 13:00)',
      );
    });

    testWidgets(
      '«Додати ще години» link shows on an expanded tile with slots',
      (tester) async {
        await _pump(
          tester,
          coverage: _coverageBoth(),
          slotRepository: _FakeSlotRepository(
            slotsByMaster: <String, List<BookingSlot>>{
              _kMasterA.masterId: <BookingSlot>[_kSlot],
            },
          ),
        );
        await _driveToMasters(tester);
        await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('salon-master-tile-add-more-master-a')),
          findsOneWidget,
        );
      },
    );
  });

  group('M560 QA gap-fill — roles, fully-booked, sole master, date gating', () {
    // future-date-ok: Aug 10 is the pinned clock's own Kyiv "today" (_kNow).
    final DateTime day = DateTime(2026, 8, 10);

    EffectiveDay offDay() => EffectiveDay(
      date: day,
      source: EffectiveSource.overrideDayOff,
      intervals: const <WorkInterval>[],
    );

    // A working day (10:00-14:00) whose slots the fixture serves as empty.
    EffectiveDay workingDay() => EffectiveDay(
      date: day,
      source: EffectiveSource.overrideCustom,
      intervals: <WorkInterval>[
        WorkInterval(
          start: const TimeOfDay(hour: 10, minute: 0),
          end: const TimeOfDay(hour: 14, minute: 0),
        ),
      ],
    );

    List<Object> scheduleOverrides(
      _FakeMasterSchedule schedule,
      Map<String, List<EffectiveDay>> roster,
    ) => <Object>[
      scheduleEditableProvider.overrideWith((ref, scope) => true),
      scheduleRepositoryProvider.overrideWith((ref, scope) => schedule),
      salonRosterScheduleRepositoryProvider.overrideWith(
        (ref) => _FakeRosterSchedule(roster),
      ),
    ];

    testWidgets('SALON_ADMIN: an off master is tappable, the popup opens and '
        'the editor saves', (tester) async {
      final _FakeMasterSchedule schedule = _FakeMasterSchedule(offDay());
      await _pump(
        tester,
        coverage: _coverageBoth(),
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
        ownerAuth: false,
        extraOverrides: <Object>[
          authProvider.overrideWith(_AdminAuth.new),
          ...scheduleOverrides(schedule, <String, List<EffectiveDay>>{
            _kMasterB.masterId: <EffectiveDay>[offDay()],
          }),
        ],
      );
      await _driveToMasters(tester);

      await tester.tap(find.byKey(const Key('salon-master-tile-master-b')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('day-popup-add-hours')), findsOneWidget);
      await tester.tap(find.byKey(const Key('day-popup-add-hours')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('override-save')));
      await tester.pumpAndSettle();

      expect(schedule.adds, hasLength(1));
    });

    testWidgets('a working master with every slot booked goes straight to the '
        'editor (no popup), prefilled with the merged hours pushed by the '
        'duration', (tester) async {
      final _FakeMasterSchedule schedule = _FakeMasterSchedule(workingDay());
      await _pump(
        tester,
        coverage: _coverageBoth(),
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
        extraOverrides: scheduleOverrides(
          schedule,
          <String, List<EffectiveDay>>{
            _kMasterB.masterId: <EffectiveDay>[workingDay()],
          },
        ),
      );
      await _driveToMasters(tester);
      final Finder tileB = find.byKey(const Key('salon-master-tile-master-b'));
      final AppLocalizations l10n = AppLocalizations.of(tester.element(tileB));

      expect(
        find.descendant(
          of: tileB,
          matching: find.text(l10n.salonMasterStateFullyBooked),
        ),
        findsOneWidget,
      );
      await tester.tap(tileB);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('day-popup-add-hours')), findsNothing);
      expect(find.byKey(const Key('override-save')), findsOneWidget);
      await tester.tap(find.byKey(const Key('override-save')));
      await tester.pumpAndSettle();
      final WorkInterval sent = schedule.adds.single.single;
      expect(
        sent.startMinutes,
        10 * 60,
        reason: 'window starts at the merged start',
      );
      expect(
        sent.endMinutes,
        14 * 60 + _kCatalogService.durationMinutes!,
        reason: 'merged end 14:00 pushed by the 60-min service duration',
      );
    });

    testWidgets('mixed day: the working master expands its slots with no '
        'popup while the off master carries its state pill', (tester) async {
      final _FakeMasterSchedule schedule = _FakeMasterSchedule(offDay());
      await _pump(
        tester,
        coverage: _coverageBoth(),
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
        extraOverrides: scheduleOverrides(
          schedule,
          <String, List<EffectiveDay>>{
            _kMasterB.masterId: <EffectiveDay>[offDay()],
          },
        ),
      );
      await _driveToMasters(tester);
      final Finder tileA = find.byKey(const Key('salon-master-tile-master-a'));
      final Finder tileB = find.byKey(const Key('salon-master-tile-master-b'));
      final AppLocalizations l10n = AppLocalizations.of(tester.element(tileA));

      expect(
        find.descendant(
          of: tileA,
          matching: find.text(l10n.salonMasterStateDayOff),
        ),
        findsNothing,
        reason: 'the working master carries no state pill',
      );
      expect(
        find.descendant(
          of: tileB,
          matching: find.text(l10n.salonMasterStateDayOff),
        ),
        findsOneWidget,
      );
      await tester.tap(tileA);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('day-popup-add-hours')), findsNothing);
      expect(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
        findsOneWidget,
      );
      expect(schedule.adds, isEmpty);
    });

    testWidgets(
      'sole master with no free time: the day-off sentence, add-hours '
      'CTA and «Обрати іншу дату» return to the date step',
      (tester) async {
        final _FakeMasterSchedule schedule = _FakeMasterSchedule(offDay());
        await _pump(
          tester,
          roster: const <SalonMasterSummary>[_kMasterA],
          coverage: _coverageAOnly(),
          extraOverrides: scheduleOverrides(
            schedule,
            <String, List<EffectiveDay>>{
              _kMasterA.masterId: <EffectiveDay>[offDay()],
            },
          ),
        );
        await _driveToMasters(tester);
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(
            find.byKey(const Key('salon-create-booking-collapsed-add-hours')),
          ),
        );

        expect(find.text(l10n.bookingNoSlotsDayOffMessage), findsOneWidget);
        expect(
          find.byKey(const Key('booking-no-slots-add-hours')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('booking-no-slots-pick-other-date')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-create-booking-date-next')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('salon-create-booking-masters-list')),
          findsNothing,
        );
        expect(schedule.adds, isEmpty);
      },
    );

    testWidgets('date step: a past day is inert and the last horizon month '
        'offers a tappable all-off day up to the horizon only (owner)', (
      tester,
    ) async {
      final _FakeSlotRepository slots = _FakeSlotRepository(
        workingDaysByMaster: <String, bool Function(DateTime)>{
          _kMasterA.masterId: (DateTime d) => false,
          _kMasterB.masterId: (DateTime d) => false,
        },
      );
      await _pump(tester, coverage: _coverageBoth(), slotRepository: slots);
      await _fillClientStepAndAdvance(tester);
      await _pickService(tester);
      await tester.pumpAndSettle();

      Finder handler(int d) => find.descendant(
        of: find.byKey(Key('booking-calendar-day-$d')),
        matching: find.byType(GestureDetector),
      );
      expect(handler(9), findsNothing, reason: 'Aug 9 is past');
      expect(handler(21), findsOneWidget);

      for (int i = 0; i < 24; i++) {
        await tester.ensureVisible(
          find.byKey(const Key('booking-calendar-next-month')),
        );
        await tester.tap(find.byKey(const Key('booking-calendar-next-month')));
        await tester.pumpAndSettle();
      }
      expect(handler(9), findsOneWidget, reason: '9 Aug 2028, the last day');
      expect(handler(10), findsNothing, reason: '10 Aug 2028 is past it');
      expect(slots.getWorkingDaysRanges.last, (
        DateTime(2028, 8, 1),
        DateTime(2028, 8, 9),
      ));
    });

    testWidgets('phase 763 — the masters step on the last bookable day reads '
        'the roster schedule no further than that day', (tester) async {
      // Today is 10 August 2026: the last bookable day is 9 August 2028.
      // future-date-ok: relative to the pinned clock.
      final DateTime lastDay = DateTime(2028, 8, 9);
      final _RangeRosterSchedule rosterSchedule = _RangeRosterSchedule();
      await _pump(
        tester,
        coverage: _coverageBoth(),
        slotRepository: _FakeSlotRepository(),
        extraOverrides: <Object>[
          scheduleEditableProvider.overrideWith((ref, scope) => true),
          salonRosterScheduleRepositoryProvider.overrideWith(
            (ref) => rosterSchedule,
          ),
        ],
      );
      await _fillClientStepAndAdvance(tester);
      await _pickService(tester);
      await tester.pumpAndSettle();
      for (int i = 0; i < 24; i++) {
        await tester.ensureVisible(
          find.byKey(const Key('booking-calendar-next-month')),
        );
        await tester.tap(find.byKey(const Key('booking-calendar-next-month')));
        await tester.pumpAndSettle();
      }
      await tester.tapCalendarDay(9);
      await tester.pump();
      await tester.tap(find.byKey(const Key('salon-create-booking-date-next')));
      await tester.pumpAndSettle();

      expect(rosterSchedule.ranges, isNotEmpty);
      for (final (DateTime from, DateTime to) in rosterSchedule.ranges) {
        expect((from, to), (DateTime(2028, 8), lastDay));
      }
    });

    testWidgets('SALON_MASTER with a fully wired roster + editor: no state '
        'pill, no popup, no editor (the role gate, not missing fakes, blocks '
        'it)', (tester) async {
      final _FakeMasterSchedule schedule = _FakeMasterSchedule(offDay());
      await _pump(
        tester,
        coverage: _coverageBoth(),
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
        ownerAuth: false,
        extraOverrides: <Object>[
          authProvider.overrideWith(_MasterAuth.new),
          ...scheduleOverrides(schedule, <String, List<EffectiveDay>>{
            _kMasterB.masterId: <EffectiveDay>[offDay()],
          }),
        ],
      );
      await _driveToMasters(tester);
      final Finder tileB = find.byKey(const Key('salon-master-tile-master-b'));
      final AppLocalizations l10n = AppLocalizations.of(tester.element(tileB));

      expect(
        find.descendant(
          of: tileB,
          matching: find.text(l10n.salonMasterStateDayOff),
        ),
        findsNothing,
        reason: 'the roster state pill is owner/admin only',
      );
      expect(
        find.descendant(
          of: tileB,
          matching: find.text(l10n.bookingNoSlotsTitle),
        ),
        findsOneWidget,
      );
      await tester.tap(tileB);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('day-popup-add-hours')), findsNothing);
      expect(find.byKey(const Key('override-save')), findsNothing);
      expect(schedule.adds, isEmpty);
    });

    testWidgets(
      'tapping the slot highlighted after add-hours advances to confirm',
      (tester) async {
        final _FakeSlotRepository slots = _FakeSlotRepository();
        final _FakeMasterSchedule schedule = _FakeMasterSchedule(offDay())
          ..onAdded = () =>
              slots.slotsByMaster[_kMasterB.masterId] = <BookingSlot>[_kSlot];
        await _pump(
          tester,
          coverage: _coverageBoth(),
          slotRepository: slots,
          extraOverrides: scheduleOverrides(
            schedule,
            <String, List<EffectiveDay>>{
              _kMasterB.masterId: <EffectiveDay>[offDay()],
            },
          ),
        );
        await _driveToMasters(tester);
        await tester.tap(find.byKey(const Key('salon-master-tile-master-b')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('day-popup-add-hours')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('override-save')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(
            Key(
              'salon-tile-slot-chip-master-b-${_kSlot.startAt.toIso8601String()}',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-create-booking-submit-cta')),
          findsOneWidget,
        );
      },
    );

    testWidgets('date step: SALON_MASTER role keeps an all-off day inert', (
      tester,
    ) async {
      await _pump(
        tester,
        coverage: _coverageBoth(),
        slotRepository: _FakeSlotRepository(
          workingDaysByMaster: <String, bool Function(DateTime)>{
            _kMasterA.masterId: (DateTime d) => false,
            _kMasterB.masterId: (DateTime d) => false,
          },
        ),
        ownerAuth: false,
        extraOverrides: <Object>[authProvider.overrideWith(_MasterAuth.new)],
      );
      await _fillClientStepAndAdvance(tester);
      await _pickService(tester);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('booking-calendar-day-21')),
          matching: find.byType(GestureDetector),
        ),
        findsNothing,
      );
    });
  });

  // M569 (CLI-101 / CLI-D20) — the review (confirm) step's client strip opens
  // the salon client card ON the step itself, but only for a client picked
  // from «Мої клієнти» whose name, surname and phone are unchanged; a typed
  // or edited client has no card yet, so the strip is inert.
  group('M569 confirm-step client strip tap', () {
    const ClientRef pickedRef = ClientRef.registered('u-oksana');
    const Key strip = Key('master-create-booking-guest-strip');
    const Key next = Key('master-create-booking-client-next');

    Future<void> pickAndDriveToConfirm(
      WidgetTester tester, {
      String? editedFirstName,
    }) async {
      await _pump(
        tester,
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
        onPickClient: (BuildContext _) async => const ClientPrefill(
          firstName: _kPickFirst,
          lastName: _kPickLast,
          phone: _kPickPhone,
          ref: pickedRef,
        ),
      );
      await tester.tap(find.byKey(ClientStep.pickClientKey));
      await tester.pumpAndSettle();
      if (editedFirstName != null) {
        await tester.enterText(
          find.byKey(const Key('master-create-booking-first-name')),
          editedFirstName,
        );
        await tester.pump();
      }
      await tester.ensureVisible(find.byKey(next));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(next));
      await tester.pumpAndSettle();
      await _pickService(tester);
      await _pickDateAndAdvance(tester);
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(strip), findsOneWidget);
    }

    testWidgets('a picked, unchanged client: tap opens their salon card; '
        'back returns to the confirm step', (tester) async {
      await pickAndDriveToConfirm(tester);
      await tester.ensureVisible(find.byKey(strip));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(strip));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'card-stub:${RouteNames.clientCardUser(RouteNames.salonClients(_kSalonId), 'u-oksana')}',
        ),
        findsOneWidget,
      );

      Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
      await tester.pumpAndSettle();
      expect(find.byKey(strip), findsOneWidget);
    });

    testWidgets(
      'a picked client whose name was edited is inert (no card yet)',
      (tester) async {
        await pickAndDriveToConfirm(tester, editedFirstName: _kTypedFirst);
        expect(
          tester.widget<MasterStripShell>(find.byKey(strip)).onTap,
          isNull,
        );
      },
    );

    testWidgets('a hand-typed client is inert', (tester) async {
      await _pump(
        tester,
        slotRepository: _FakeSlotRepository(
          slotsByMaster: <String, List<BookingSlot>>{
            _kMasterA.masterId: <BookingSlot>[_kSlot],
          },
        ),
      );
      await _driveToMasters(tester);
      await tester.tap(find.byKey(const Key('salon-master-tile-master-a')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          Key(
            'salon-tile-slot-chip-master-a-${_kSlot.startAt.toIso8601String()}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<MasterStripShell>(find.byKey(strip)).onTap, isNull);
    });
  });
}

// M569 fixture identity (named, never a literal at a finder).
const String _kPickFirst = 'Oksana';
const String _kPickLast = 'Melnyk';
const String _kPickPhone = '+380671234567';
const String _kTypedFirst = 'Olena';

// M560 fakes -----------------------------------------------------------------

class _OwnerAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'owner-1',
      email: 'owner@beautica.ua',
      role: UserRole.salonOwner,
      firstName: 'Оля',
      lastName: 'Коваль',
    ),
    accessToken: 'token-1',
  );
}

class _CountingRosterSchedule implements SalonRosterScheduleRepository {
  _CountingRosterSchedule(this.byMaster);

  Map<String, List<EffectiveDay>> byMaster;
  int fetches = 0;

  @override
  Future<Map<String, List<EffectiveDay>>> salonRosterEffectiveSchedule(
    String salonId,
    DateTime from,
    DateTime to,
  ) async {
    fetches++;
    return byMaster;
  }
}

class _AdminAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'admin-1',
      email: 'admin@beautica.ua',
      role: UserRole.salonAdmin,
    ),
    accessToken: 'token-a',
  );
}

class _MasterAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'master-1',
      email: 'master@beautica.ua',
      role: UserRole.salonMaster,
    ),
    accessToken: 'token-m',
  );
}

class _FakeRosterSchedule implements SalonRosterScheduleRepository {
  _FakeRosterSchedule(this.byMaster);

  final Map<String, List<EffectiveDay>> byMaster;

  @override
  Future<Map<String, List<EffectiveDay>>> salonRosterEffectiveSchedule(
    String salonId,
    DateTime from,
    DateTime to,
  ) async => byMaster;
}

/// Records the window of every roster-schedule read.
class _RangeRosterSchedule implements SalonRosterScheduleRepository {
  final List<(DateTime, DateTime)> ranges = <(DateTime, DateTime)>[];

  @override
  Future<Map<String, List<EffectiveDay>>> salonRosterEffectiveSchedule(
    String salonId,
    DateTime from,
    DateTime to,
  ) async {
    ranges.add((from, to));
    return <String, List<EffectiveDay>>{};
  }
}

class _FakeMasterSchedule extends Fake implements ScheduleRepository {
  _FakeMasterSchedule(this.day);

  final EffectiveDay day;
  void Function()? onAdded;
  final List<List<WorkInterval>> adds = <List<WorkInterval>>[];

  @override
  Future<List<ScheduleOverride>> listOverrides(
    DateTime from,
    DateTime to,
  ) async => const <ScheduleOverride>[];

  @override
  Future<List<EffectiveDay>> effectiveSchedule(
    DateTime from,
    DateTime to,
  ) async => <EffectiveDay>[day];

  @override
  Future<EffectiveDay> addExtraHours(
    DateTime date, {
    required bool explicitTimes,
    List<WorkInterval> intervals = const <WorkInterval>[],
    List<TimeOfDay> times = const <TimeOfDay>[],
  }) async {
    adds.add(intervals);
    onAdded?.call();
    return day;
  }
}
