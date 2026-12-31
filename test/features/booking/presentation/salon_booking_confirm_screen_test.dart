// Phase 14.18 (submit coverage reworked Phase 271; per-master card + comment
// restored 2026-08-22) — Widget tests for SalonBookingConfirmScreen (salon
// booking flow step 4: review + submit).
//
// Phase 271 deleted the restored per-master `SalonBookingSubmit` notifier and
// its bespoke `SalonAppointmentCard` — see that phase's doc for the full
// narrative. This screen still submits each appointment via the SHARED
// `AppointmentSubmit.submitVisit` (no per-master status, no retry-only-the-
// failed-ones), so every case that exercised the deleted notifier's submit/
// retry/partial-failure/back-guard behaviour through this screen was removed
// here — that UI behaviour is re-harvested when a later phase rebuilds this
// surface per service (see Phase 271 D3/D4). The 2026-08-22 pass restored the
// dedicated `SalonAppointmentCard` (WITHOUT the deleted notifier coupling)
// and gave each card its OWN comment field — see below.
//
// What remains covers the parts of the confirm-screen contract that are
// independent of submission:
//   1. Lists exactly ONE `SalonAppointmentCard` per assigned master
//      (`ValueKey('salon-confirm-appt-<masterId>')`).
//   2. The shared salon address card + «Салон» identity row + grand-total
//      card render correctly and never block on the secondary
//      `publicSalonProfileProvider` read.
//   3. Each master's OWN comment field's counter is isolated from every
//      OTHER field and from the card list — see the "comment field
//      isolation" group.
//   4. `ScreenProtectionManager` acquire/release lifecycle (SEC).
//
// Submit-path coverage (client-self-overlap dialog, per-master comment
// reaching its OWN `CreateAppointmentRequest`, generic-409 fallback) lives in
// its own group below, against `appointmentRepositoryProvider` (the provider
// this screen's `AppointmentSubmit` notifier actually calls) — NOT
// `bookingRepositoryProvider`, which `_baseOverrides` only stubs so the
// secondary salon-address read never needs a live Dio call.
//
// Strategy: real `SalonBookingConfirmScreen` mounted under a test-local
// GoRouter, overriding `bookingRepositoryProvider` with a hand-written
// recording fake (unused by the surviving cases, kept so `_baseOverrides`
// never needs a live Dio call) — mirrors `booking_confirm_test.dart`.

import '../../../helpers/back_router.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot.dart';
import 'package:beautica_mobile/features/booking/application/salon_booking_schedule_notifier.dart';
import 'package:beautica_mobile/features/booking/domain/pending_actions_scope.dart';
import 'dart:async';

import 'package:dio/dio.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_selectors.dart';
import 'package:beautica_mobile/features/booking/data/appointment_repository.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/application/my_bookings_notifier.dart';
import 'package:beautica_mobile/features/booking/data/slot_repository.dart';
import 'package:beautica_mobile/features/booking/domain/booking_tab.dart';
import 'package:beautica_mobile/features/booking/domain/salon_master_day_slots_query.dart';
import 'package:beautica_mobile/features/booking/domain/working_day.dart';
import 'package:beautica_mobile/features/home/application/home_hub_notifier.dart';
import 'package:beautica_mobile/features/booking/domain/appointment.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_partition.dart';
import 'package:beautica_mobile/features/booking/domain/booking_sort.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/create_appointment_request.dart';
import 'package:beautica_mobile/features/booking/domain/create_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/create_master_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/salon_booking_confirm_args.dart';
import 'package:beautica_mobile/features/booking/domain/salon_master_schedule.dart';
import 'package:beautica_mobile/features/booking/presentation/salon_booking_confirm_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_strip.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/salon/application/public_salon_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_master_summary.dart';
import 'package:beautica_mobile/features/salon/domain/salon_service_catalog.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/pump_app.dart';

// ---------------------------------------------------------------------------
// Tall surface so both appointment cards + the comment field lay out without
// vertical overflow (mirrors salon_time_screen_test's _pumpTall).
// ---------------------------------------------------------------------------
Future<void> _pumpTall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

// ---------------------------------------------------------------------------
// Recording fake — fails each configured master exactly ONCE (so a retry
// pass succeeds), otherwise returns a fixture Booking.
// ---------------------------------------------------------------------------
class _FakeBookingRepository implements BookingRepository {
  @override
  Future<int> getPendingActionsCount(
    PendingActionsScope scope, {
    CancelToken? cancelToken,
  }) => throw UnimplementedError();

  _FakeBookingRepository({Set<String> failOnce = const <String>{}})
    : _failOnce = <String>{...failOnce};

  final Set<String> _failOnce;
  final List<CreateBookingRequest> requests = <CreateBookingRequest>[];

  int callsFor(String masterId) =>
      requests.where((CreateBookingRequest r) => r.masterId == masterId).length;

  @override
  Future<Booking> createBooking(CreateBookingRequest req) async {
    requests.add(req);
    if (_failOnce.remove(req.masterId)) throw const ConflictFailure();
    return _bookingFor(req);
  }

  @override
  Future<Appointment> createMasterBooking(
    String masterId,
    CreateMasterBookingRequest request,
  ) => throw UnimplementedError();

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

  @override
  Future<void> createReview({
    required String bookingId,
    required int rating,
    String? comment,
  }) => throw UnimplementedError();

  @override
  Future<void> cancelBooking(String id, {String? reason}) =>
      throw UnimplementedError();

  @override
  Future<Booking> rescheduleBooking(
    String id,
    DateTime newStartAt, {
    bool allowClientOverlap = false,
  }) => throw UnimplementedError();

  @override
  Future<void> declineBooking(String id, {String? comment}) =>
      throw UnimplementedError();

  @override
  Future<void> completeBooking(String id) => throw UnimplementedError();
}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------
final DateTime _kStart = DateTime(2026, 7, 20, 14);
const String _kSalonId = 'salon-1';

const Salon _kSalon = Salon(
  id: _kSalonId,
  name: 'Салон «Вельвет»',
  street: 'вул. Хрещатик',
  buildingNo: '22',
  city: 'Київ',
);

/// Overrides shared by every test in this file — the confirm screen's
/// secondary salon-address read must never hit a real Dio network call.
List<Object> _baseOverrides(BookingRepository repo) => <Object>[
  bookingRepositoryProvider.overrideWithValue(repo),
  publicSalonProfileProvider(
    _kSalonId,
  ).overrideWith((ref) => (_kSalon, const <SalonMasterSummary>[])),
];

Booking _bookingFor(CreateBookingRequest req) => Booking(
  id: 'booking-${req.masterId}',
  masterId: req.masterId,
  masterFirstName: 'Олена',
  masterLastName: 'Ковальчук',
  masterType: 'INDEPENDENT_MASTER',
  serviceId: req.serviceId,
  serviceName: 'Манікюр',
  durationMinutes: 60,
  price: 500,
  startAt: req.startAt,
  endAt: req.startAt.add(const Duration(minutes: 60)),
  status: BookingStatus.confirmed,
  canReview: false,
);

SalonMasterSchedule _schedule(String masterId, String firstName) =>
    SalonMasterSchedule(
      masterId: masterId,
      firstName: firstName,
      lastName: 'Ковальчук',
      type: MasterType.independentMaster,
      services: <SalonCatalogService>[
        SalonCatalogService(
          id: 'svc-$masterId',
          name: 'Манікюр',
          durationLabel: '1 год',
          priceDisplay: '500 ₴',
          durationMinutes: 60,
          priceType: ServicePriceType.fixed,
          priceMin: 500,
        ),
      ],
      orderedMasterServiceIds: <String>['assign-$masterId'],
    );

SalonBookingAppointment _appt(String masterId, String firstName) =>
    SalonBookingAppointment(
      schedule: _schedule(masterId, firstName),
      startAt: _kStart,
      idempotencyKey: 'key-$masterId',
    );

SalonBookingConfirmArgs _args() => SalonBookingConfirmArgs(
  salonId: _kSalonId,
  appointments: <SalonBookingAppointment>[
    _appt('m1', 'Олена'),
    _appt('m2', 'Софія'),
  ],
);

/// A SINGLE-appointment args fixture — for pinning that the grand-total card
/// is SUPPRESSED at N == 1 (it would just repeat that one card's own
/// subtotal).
SalonBookingConfirmArgs _singleAppointmentArgs() => SalonBookingConfirmArgs(
  salonId: _kSalonId,
  appointments: <SalonBookingAppointment>[_appt('m1', 'Олена')],
);

/// mobile-qa gap fixture: [_schedule] above carries NO rating (avgRating
/// defaults null, reviewCount defaults 0) — never exercised the shared
/// `MasterStrip`'s rating readout on THIS screen. Local to the rating/
/// per-master-recap tests below; deliberately kept separate from [_schedule]
/// so no existing assertion in this file is touched.
SalonMasterSchedule _ratedSchedule(
  String masterId,
  String firstName, {
  required double avgRating,
  required int reviewCount,
}) => SalonMasterSchedule(
  masterId: masterId,
  firstName: firstName,
  lastName: 'Ковальчук',
  type: MasterType.independentMaster,
  avgRating: avgRating,
  reviewCount: reviewCount,
  services: <SalonCatalogService>[
    SalonCatalogService(
      id: 'svc-$masterId',
      name: 'Манікюр',
      durationLabel: '1 год',
      priceDisplay: '500 ₴',
      durationMinutes: 60,
      priceType: ServicePriceType.fixed,
      priceMin: 500,
    ),
  ],
  orderedMasterServiceIds: <String>['assign-$masterId'],
);

SalonBookingAppointment _ratedAppt(
  String masterId,
  String firstName, {
  required double avgRating,
  required int reviewCount,
}) => SalonBookingAppointment(
  schedule: _ratedSchedule(
    masterId,
    firstName,
    avgRating: avgRating,
    reviewCount: reviewCount,
  ),
  startAt: _kStart,
  idempotencyKey: 'key-$masterId',
);

SalonBookingConfirmArgs _ratedArgsTwoMasters() => SalonBookingConfirmArgs(
  salonId: _kSalonId,
  appointments: <SalonBookingAppointment>[
    _ratedAppt('m1', 'Олена', avgRating: 4.6, reviewCount: 9),
    _ratedAppt('m2', 'Софія', avgRating: 4.8, reviewCount: 15),
  ],
);

/// Counts acquire()/release() calls — mirrors
/// `home_hub_supplemental_test.dart`'s identical `_CountingScreenProtection`
/// (the established pattern for pinning a PII screen's FLAG_SECURE
/// lifecycle).
class _CountingScreenProtection extends ScreenProtectionManager {
  int acquireCount = 0;
  int releaseCount = 0;

  @override
  void acquire() => acquireCount++;

  @override
  void release() => releaseCount++;

  @override
  void reset() {}
}

/// Test-local router: `/root` → (pushed) confirm → (pushReplacement) success
/// stub. The success stub captures its args as the navigation sentinel.
// Phase 780 (D2) — one list request per master is countable.
class _CountingSlots implements SlotRepository {
  final Map<String, int> calls = <String, int>{};

  @override
  Future<List<BookingSlot>> getMasterSlots({
    required String masterId,
    required List<String> serviceIds,
    required DateTime date,
    CancelToken? cancelToken,
  }) async {
    calls[masterId] = (calls[masterId] ?? 0) + 1;
    return const <BookingSlot>[];
  }

  @override
  Future<List<WorkingDay>> getWorkingDays({
    required String masterId,
    required DateTime from,
    required DateTime to,
    List<String>? serviceIds,
    CancelToken? cancelToken,
  }) async => const <WorkingDay>[];
}

// Phase 780 (D8) — counts the upcoming-list reads behind a refresh.
class _ListingBookingRepository extends _FakeBookingRepository {
  int listCalls = 0;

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
  }) async {
    listCalls++;
    return const PageResponse<Booking>(
      items: <Booking>[],
      page: 0,
      totalPages: 0,
      totalElements: 0,
    );
  }
}

/// The confirm page over a time page that holds a day and a time per master,
/// with both booking lists watched.
class _Run {
  _Run(this.container, this.slots, this.bookings);

  final ProviderContainer container;
  final _CountingSlots slots;
  final _ListingBookingRepository bookings;
  int nextCalls = 0;

  SalonBookingScheduleState get schedule =>
      container.read(salonBookingScheduleProvider);
}

final BookingSlot _kSlot = BookingSlot(
  startAt: _kStart,
  endAt: _kStart.add(const Duration(hours: 1)),
  available: true,
);

Future<_Run> _pumpRun(
  WidgetTester tester, {
  required _RecordingAppointmentRepository appointments,
  required GoRouter router,
  SalonBookingConfirmArgs? args,
}) async {
  await _pumpTall(tester);
  final _CountingSlots slots = _CountingSlots();
  final _ListingBookingRepository bookings = _ListingBookingRepository();
  late _Run run;
  await tester.pumpRoutedApp(
    router,
    overrides: <Object>[
      ..._baseOverrides(bookings),
      slotRepositoryProvider.overrideWith((_) => slots),
      appointmentRepositoryProvider.overrideWithValue(appointments),
      nextAppointmentProvider.overrideWith((ref) async {
        run.nextCalls++;
        return null;
      }),
    ],
  );
  unawaited(
    router.push(RouteNames.salonBookingConfirm, extra: args ?? _args()),
  );
  await tester.pumpAndSettle();
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(SalonBookingConfirmScreen)),
  );
  run = _Run(container, slots, bookings);
  addTearDown(container.listen(salonBookingScheduleProvider, (_, _) {}).close);
  addTearDown(
    container.listen(myBookingsProvider(BookingTab.upcoming), (_, _) {}).close,
  );
  addTearDown(container.listen(nextAppointmentProvider, (_, _) {}).close);
  final SalonBookingSchedule schedule = container.read(
    salonBookingScheduleProvider.notifier,
  );
  for (final String id in <String>['m1', 'm2']) {
    schedule.selectDate(id, _kStart);
    schedule.enterTimePhase(id);
    schedule.selectSlot(id, _kSlot);
    addTearDown(
      container
          .listen(
            salonMasterDaySlotsProvider(
              SalonMasterDaySlotsQuery(
                masterId: id,
                serviceIds: <String>['assign-$id'],
                date: _kStart,
              ),
            ),
            (_, _) {},
          )
          .close,
    );
  }
  await tester.pumpAndSettle();
  return run;
}

Future<void> _submitRun(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
  await tester.pumpAndSettle();
}

_RecordingAppointmentRepository _refusing(String masterId, Failure failure) =>
    _RecordingAppointmentRepository(
      responder: (CreateAppointmentRequest req) =>
          req.masterId == masterId ? throw failure : _apptFixtureFor(req),
    );

/// Phase 780 (D5) — like the server: a key answers with its booking only
/// while that booking is confirmed; a cancelled one is made anew.
class _ServerKeys {
  _ServerKeys(this.failM2);

  /// Thrown for every `m2` request with an index below [failM2].length.
  final List<Failure> failM2;
  final Set<String> confirmed = <String>{};
  final Map<String, int> created = <String, int>{};
  int _m2Calls = 0;

  late final _RecordingAppointmentRepository repository =
      _RecordingAppointmentRepository(
        responder: (CreateAppointmentRequest req) {
          if (req.masterId == 'm2' && _m2Calls < failM2.length) {
            throw failM2[_m2Calls++];
          }
          if (confirmed.add(req.idempotencyKey)) {
            created[req.masterId] = (created[req.masterId] ?? 0) + 1;
          }
          return _apptFixtureFor(req);
        },
      );

  void cancel(String masterId) => confirmed.remove('key-$masterId');
}

GoRouter _router({ValueChanged<SalonBookingSuccessArgs>? onReachedSuccess}) =>
    GoRouter(
      initialLocation: '/root',
      routes: <RouteBase>[
        GoRoute(
          path: '/root',
          builder: (context, state) => const SizedBox.shrink(),
        ),
        GoRoute(
          path: RouteNames.salonBookingConfirm,
          builder: (context, state) => SalonBookingConfirmScreen(
            args: state.extra! as SalonBookingConfirmArgs,
          ),
        ),
        GoRoute(
          path: RouteNames.salonBookingSuccess,
          builder: (context, state) {
            onReachedSuccess?.call(state.extra! as SalonBookingSuccessArgs);
            return const Scaffold(body: Text('salon-success-reached'));
          },
        ),
        // MAS-39 — stub profile that prints the URI it received, so the
        // booking-context query is pinned as an exact string.
        GoRoute(
          path: '/masters/:masterId',
          builder: (context, state) =>
              Scaffold(body: Text('profile-stub:${state.uri}')),
        ),
      ],
    );

// ---------------------------------------------------------------------------
// Submit-path fixtures — the confirm screen submits via
// `appointmentSubmitProvider` -> `AppointmentRepository.createAppointment`,
// NOT `bookingRepositoryProvider` (that one is only stubbed above so the
// secondary salon-address read never needs a live Dio call). This recording
// fake lets each test script exactly what `createAppointment` does per call,
// via [responder] — defaults to a fixture success so a test that doesn't
// care about the return value doesn't have to build one.
// ---------------------------------------------------------------------------
Appointment _apptFixtureFor(CreateAppointmentRequest req) => Appointment(
  id: 'appt-${req.masterId}',
  status: BookingStatus.confirmed,
  masterId: req.masterId,
  masterFirstName: 'Олена',
  masterLastName: 'Ковальчук',
  masterType: 'INDEPENDENT_MASTER',
  startAt: req.startAt,
  endAt: req.startAt.add(const Duration(minutes: 60)),
  totalDurationMinutes: 60,
  totalPrice: 500,
  items: <AppointmentItem>[
    AppointmentItem(
      bookingId: 'booking-${req.masterId}',
      masterServiceId: req.masterServiceIds.first,
      serviceName: 'Манікюр',
      startAt: req.startAt,
      endAt: req.startAt.add(const Duration(minutes: 60)),
      durationMinutes: 60,
      price: 500,
    ),
  ],
);

class _RecordingAppointmentRepository implements AppointmentRepository {
  _RecordingAppointmentRepository({this.responder});

  /// Called for every `createAppointment` — returns the [Appointment] to
  /// resolve with, or throws to simulate a typed [Failure]. `null` (default)
  /// always succeeds via [_apptFixtureFor].
  final FutureOr<Appointment> Function(CreateAppointmentRequest req)? responder;

  final List<CreateAppointmentRequest> requests = <CreateAppointmentRequest>[];

  List<CreateAppointmentRequest> requestsFor(String masterId) => requests
      .where((CreateAppointmentRequest r) => r.masterId == masterId)
      .toList();

  @override
  Future<Appointment> createAppointment(CreateAppointmentRequest req) async {
    requests.add(req);
    final FutureOr<Appointment> Function(CreateAppointmentRequest)? fn =
        responder;
    if (fn != null) return fn(req);
    return _apptFixtureFor(req);
  }

  @override
  Future<Appointment> getAppointment(String id) => throw UnimplementedError();

  @override
  Future<void> completeAppointmentService(
    String appointmentId,
    String bookingId,
  ) => throw UnimplementedError();

  @override
  Future<Appointment> rescheduleAppointmentItem(
    String appointmentId,
    String bookingId,
    DateTime newStartAt, {
    bool allowClientOverlap = false,
  }) => throw UnimplementedError();

  @override
  Future<void> declineAppointmentService(
    String appointmentId,
    String bookingId, {
    String? comment,
  }) => throw UnimplementedError();
}

void main() {
  // ===========================================================================
  // Counter isolation, per master (2026-08-22 — "one field per master card"):
  // each `SalonAppointmentCard` owns its OWN comment controller/field, so
  // typing in one master's field must NOT move any other master's counter.
  //
  // SUPERSEDED: this file previously pinned a SINGLE shared comment field
  // (`Key('salon-confirm-comment-field')`) whose text was sent as
  // `clientComment` for EVERY appointment, and asserted
  //   `expect(find.text('0 / 500'), findsOneWidget);` /
  //   `expect(find.byKey(const Key('salon-confirm-comment-field')), …)`.
  // That assertion is now WRONG on purpose — there is no longer a single
  // shared field to find by that key, there are TWO
  // (`salon-confirm-comment-field-m1` / `-m2`), and the whole point of this
  // rework is that they must be independent, not shared. The new assertions
  // below pin exactly that: TWO isolated `0 / 500` counters, typing in ONE
  // moves ONLY that one, and both appointment cards stay put throughout
  // (still true — the counter lives in `BookingCommentField`'s own
  // `ValueListenableBuilder`, no screen-level `setState`).
  // ===========================================================================

  testWidgets(
    "typing in one master's comment field updates ONLY that field's x / 500 "
    "counter — the two masters' fields are isolated from each other, and "
    "paging away and back preserves BOTH masters' text — the comment "
    'controllers live at the SCREEN level, outside the pager, so an offstage '
    'page being un-built by AppointmentPager never loses what was typed',
    (tester) async {
      await _pumpTall(tester);
      final _FakeBookingRepository repo = _FakeBookingRepository();
      final GoRouter router = _router();

      await tester.pumpRoutedApp(router, overrides: _baseOverrides(repo));
      unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
      await tester.pumpAndSettle();

      // Page 0 (m1) is showing — its counter starts at zero, in its own
      // listenable builder (the isolation boundary). m2's card is not built
      // at all while its page is offstage.
      expect(find.text('0 / 500'), findsOneWidget);
      expect(
        find.byType(ValueListenableBuilder<TextEditingValue>),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('salon-confirm-appt-m1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('salon-confirm-appt-m2')),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('salon-confirm-comment-field-m1')),
        'Дякую', // 5 characters
      );
      await tester.pump();

      // m1's counter reflects the input …
      expect(find.text('5 / 500'), findsOneWidget);

      // Page to m2 — its counter is untouched, still zero, never overwritten
      // by m1's text.
      await tester.tap(find.byKey(const Key('appointment-pager-next')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('salon-confirm-appt-m2')),
        findsOneWidget,
      );
      expect(find.text('0 / 500'), findsOneWidget);

      // Page back to m1 — its text SURVIVED paging away and back (the
      // controller lives at the screen level, not inside the page).
      await tester.tap(find.byKey(const Key('appointment-pager-prev')));
      await tester.pumpAndSettle();
      expect(find.text('5 / 500'), findsOneWidget);
      expect(
        // i18n-finder-ok: this is the test's OWN typed input (via
        // tester.enterText above), not app-rendered translated UI copy — it
        // reads back identically regardless of device locale.
        find.text('Дякую'),
        findsOneWidget,
        reason: "m1's typed text must survive paging away and back",
      );

      // No booking was triggered by typing.
      expect(repo.requests, isEmpty);
    },
  );

  // ===========================================================================
  // mobile-qa gap (salon confirm/success rework, KNOWN COVERAGE GAPS):
  //   - the shared salon-address card's real value + its loading/error
  //     fallback (must never block the appointment list rendering);
  //   - the grand-total card (renders with N > 1, suppressed at N == 1);
  //   - the shared MasterStrip's ★rating on THIS screen;
  //   - per-master services/price/subtotal actually rendering.
  // ===========================================================================

  group('salon address card', () {
    testWidgets(
      'renders the REAL resolved salon address (street/buildingNo/city) '
      'once publicSalonProfileProvider resolves',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository repo = _FakeBookingRepository();
        final GoRouter router = _router();

        await tester.pumpRoutedApp(router, overrides: _baseOverrides(repo));
        unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
        await tester.pumpAndSettle();

        final Finder addressCard = find.byKey(
          const Key('salon-confirm-address-card'),
        );
        expect(addressCard, findsOneWidget);
        expect(
          find.descendant(
            of: addressCard,
            // i18n-finder-ok: address is fixture data (_kSalon), not translated UI copy.
            matching: find.text('вул. Хрещатик, 22, Київ'),
          ),
          findsOneWidget,
          reason:
              'must render the resolved Salon.street/buildingNo/city, not '
              'the l10n fallback, once the secondary read succeeds',
        );
      },
    );

    // QA LOW (2026-09-24) — the confirm card now uses the SAME short
    // settlement label as every salon address line (prefix, no oblast), so a
    // village salon reads «…, с. Іванівка», not a bare «Іванівка».
    testWidgets('a village salon renders the prefixed settlement, no oblast', (
      tester,
    ) async {
      await _pumpTall(tester);
      final _FakeBookingRepository repo = _FakeBookingRepository();
      final GoRouter router = _router();

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          bookingRepositoryProvider.overrideWithValue(repo),
          publicSalonProfileProvider(_kSalonId).overrideWith(
            (ref) => (
              _kSalon.copyWith(
                city: 'Іванівка',
                region: 'Полтавська',
                cityHromadaName: 'Шишацька',
                citySettlementType: 'VILLAGE',
              ),
              const <SalonMasterSummary>[],
            ),
          ),
        ],
      );
      unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
      await tester.pumpAndSettle();

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(SalonBookingConfirmScreen)),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('salon-confirm-address-card')),
          // i18n-finder-ok: the only UI word (the «с.» prefix) comes from
          // AppLocalizations; the Cyrillic left is fixture data.
          matching: find.text(
            'вул. Хрещатик, 22, ${l10n.settlementVillagePrefix} Іванівка',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('falls back to l10n.bookingAddressUnknown WHILE '
        'publicSalonProfileProvider is still loading, and the appointment '
        'cards render anyway — the address read is secondary and must never '
        'block the screen', (tester) async {
      await _pumpTall(tester);
      final _FakeBookingRepository repo = _FakeBookingRepository();
      final GoRouter router = _router();

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          bookingRepositoryProvider.overrideWithValue(repo),
          // Never resolves -> the family instance stays in AsyncLoading.
          publicSalonProfileProvider(
            _kSalonId,
          ).overrideWith((ref) => Completer<PublicSalonProfileData>().future),
        ],
      );
      unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
      await tester.pump();
      await tester.pump();

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(SalonBookingConfirmScreen)),
      );
      final Finder addressCard = find.byKey(
        const Key('salon-confirm-address-card'),
      );
      expect(addressCard, findsOneWidget);
      expect(
        find.descendant(
          of: addressCard,
          matching: find.text(l10n.bookingAddressUnknown),
        ),
        findsOneWidget,
      );
      // The appointments themselves are unaffected by the secondary read —
      // page 0 (m1) still renders (m2's card is simply on an un-built page,
      // per the pager rework — not a secondary-read side effect).
      expect(
        find.byKey(const ValueKey<String>('salon-confirm-appt-m1')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('falls back to l10n.bookingAddressUnknown when '
        'publicSalonProfileProvider ERRORS, and the appointment cards still '
        'render', (tester) async {
      await _pumpTall(tester);
      final _FakeBookingRepository repo = _FakeBookingRepository();
      final GoRouter router = _router();

      await tester.pumpRoutedApp(
        router,
        // Disables Riverpod's default retry so the error stays put through
        // pumpAndSettle and leaves no pending backoff Timer at test end.
        retry: (_, _) => null,
        overrides: <Object>[
          bookingRepositoryProvider.overrideWithValue(repo),
          publicSalonProfileProvider(
            _kSalonId,
          ).overrideWith((ref) async => throw Exception('boom')),
        ],
      );
      unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
      await tester.pumpAndSettle();

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(SalonBookingConfirmScreen)),
      );
      final Finder addressCard = find.byKey(
        const Key('salon-confirm-address-card'),
      );
      expect(addressCard, findsOneWidget);
      expect(
        find.descendant(
          of: addressCard,
          matching: find.text(l10n.bookingAddressUnknown),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('salon-confirm-appt-m1')),
        findsOneWidget,
      );
    });
  });

  // ===========================================================================
  // FEATURE A — the «Салон» identity row (l10n key `bookingSalonLabel`) renders
  // the resolved salon.name ABOVE the address, INSIDE the shared address card;
  // and when the secondary salon profile read is still loading / absent the
  // row is suppressed and the screen still renders address-only (graceful
  // fallback, no crash). Sourced from
  // `publicSalonProfileProvider(salonId).select((v) => v.value?.$1)`.
  // ===========================================================================
  group('salon name row (Feature A)', () {
    testWidgets(
      'renders the «Салон» label + resolved salon.name INSIDE the address '
      'card, positioned ABOVE the address, once the profile resolves',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository repo = _FakeBookingRepository();
        final GoRouter router = _router();

        await tester.pumpRoutedApp(router, overrides: _baseOverrides(repo));
        unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
        await tester.pumpAndSettle();

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(SalonBookingConfirmScreen)),
        );
        final Finder addressCard = find.byKey(
          const Key('salon-confirm-address-card'),
        );
        final Finder salonNameRow = find.byKey(
          const Key('salon-confirm-salon-name'),
        );

        // The row lives INSIDE the shared address card.
        expect(
          find.descendant(of: addressCard, matching: salonNameRow),
          findsOneWidget,
          reason: 'the «Салон» row must render inside the address card',
        );
        // Its label is the l10n key, its value the resolved fixture name.
        expect(
          find.descendant(
            of: salonNameRow,
            matching: find.text(l10n.bookingSalonLabel),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: salonNameRow,
            // i18n-finder-ok: salon name is fixture data (_kSalon), not translated UI copy.
            matching: find.text('Салон «Вельвет»'),
          ),
          findsOneWidget,
          reason: 'the row must bind salon.name, not a placeholder',
        );

        // Positioned ABOVE the address: the salon-name row's top is higher
        // (smaller dy) than the address label's top, within the same card.
        final double salonNameTop = tester.getTopLeft(salonNameRow).dy;
        final double addressLabelTop = tester
            .getTopLeft(
              find.descendant(
                of: addressCard,
                matching: find.text(l10n.bookingAddressLabel),
              ),
            )
            .dy;
        expect(
          salonNameTop,
          lessThan(addressLabelTop),
          reason: 'the «Салон» row must sit ABOVE the address inside the card',
        );
      },
    );

    testWidgets(
      'is SUPPRESSED while the salon profile is still loading, and the screen '
      'renders address-only (fallback) with the appointment cards — no crash',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository repo = _FakeBookingRepository();
        final GoRouter router = _router();

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWithValue(repo),
            // Never resolves -> the family instance stays in AsyncLoading, so
            // salon (and thus salonName) is null.
            publicSalonProfileProvider(
              _kSalonId,
            ).overrideWith((ref) => Completer<PublicSalonProfileData>().future),
          ],
        );
        unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
        await tester.pump();
        await tester.pump();

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(SalonBookingConfirmScreen)),
        );

        // The salon-name row is absent (no name yet) — graceful, address-only.
        expect(
          find.byKey(const Key('salon-confirm-salon-name')),
          findsNothing,
          reason:
              'while the secondary salon read is loading the «Салон» row must '
              'be suppressed rather than showing an empty/placeholder value',
        );
        // The address card still renders (with its own fallback) …
        final Finder addressCard = find.byKey(
          const Key('salon-confirm-address-card'),
        );
        expect(addressCard, findsOneWidget);
        expect(
          find.descendant(
            of: addressCard,
            matching: find.text(l10n.bookingAddressUnknown),
          ),
          findsOneWidget,
        );
        // … and page 0's (m1's) card is unaffected by the secondary read.
        expect(
          find.byKey(const ValueKey<String>('salon-confirm-appt-m1')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'is SUPPRESSED when the salon profile ERRORS — screen still renders '
      'address-only with the appointment cards (no crash)',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository repo = _FakeBookingRepository();
        final GoRouter router = _router();

        await tester.pumpRoutedApp(
          router,
          retry: (_, _) => null,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWithValue(repo),
            publicSalonProfileProvider(
              _kSalonId,
            ).overrideWith((ref) async => throw Exception('boom')),
          ],
        );
        unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-confirm-salon-name')),
          findsNothing,
          reason:
              'a failed salon read must suppress the «Салон» row, not crash',
        );
        expect(
          find.byKey(const ValueKey<String>('salon-confirm-appt-m1')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  // ===========================================================================
  // The visit-wide grand total («Разом за візит») was REMOVED (owner
  // decision, 2026-08-23) — see `salon_booking_confirm_screen.dart`'s file
  // header. This is a regression guard, not the removed feature's coverage:
  // it pins that the key never renders again, on N == 1 AND N > 1, and that
  // each master's own «Разом» subtotal (inside `SalonAppointmentCard`) is
  // still there.
  // ===========================================================================
  group('grand-total card (removed)', () {
    testWidgets(
      'never renders — N > 1 shows only each master\'s own «Разом» subtotal, '
      'paged one master at a time',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository repo = _FakeBookingRepository();
        final GoRouter router = _router();

        await tester.pumpRoutedApp(router, overrides: _baseOverrides(repo));
        unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-confirm-grand-total-card')),
          findsNothing,
        );
        // m1's own subtotal — one 500 ₴ / 60 min service. Not the 1000 ₴/2
        // год the removed grand total would have summed across both masters.
        // i18n-finder-ok: subtotal is fixture-derived data, not translated UI copy.
        expect(find.text('500 ₴'), findsNWidgets(2)); // service row + Разом
        expect(find.text('1000 ₴'), findsNothing);

        await tester.tap(find.byKey(const Key('appointment-pager-next')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-confirm-grand-total-card')),
          findsNothing,
        );
        // m2's own subtotal, same shape.
        expect(find.text('500 ₴'), findsNWidgets(2));
      },
    );

    testWidgets('never renders at N == 1 either', (tester) async {
      await _pumpTall(tester);
      final _FakeBookingRepository repo = _FakeBookingRepository();
      final GoRouter router = _router();

      await tester.pumpRoutedApp(router, overrides: _baseOverrides(repo));
      unawaited(
        router.push(
          RouteNames.salonBookingConfirm,
          extra: _singleAppointmentArgs(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('salon-confirm-appt-m1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-confirm-grand-total-card')),
        findsNothing,
      );
    });
  });

  testWidgets(
    "each appointment card's shared MasterStrip renders that master's OWN "
    '★rating(reviewCount), and the card lists its own service name/price '
    'with a matching subtotal (card-unification + information-parity gap)',
    (tester) async {
      await _pumpTall(tester);
      final _FakeBookingRepository repo = _FakeBookingRepository();
      final GoRouter router = _router();

      await tester.pumpRoutedApp(router, overrides: _baseOverrides(repo));
      unawaited(
        router.push(
          RouteNames.salonBookingConfirm,
          extra: _ratedArgsTwoMasters(),
        ),
      );
      await tester.pumpAndSettle();

      // Page 0 (m1).
      final Finder m1Card = find.byKey(
        const ValueKey<String>('salon-confirm-appt-m1'),
      );

      // ★rating(reviewCount) — the whole point of the card-unification
      // change: the salon confirm screen's identity card now shows it too.
      expect(
        find.descendant(of: m1Card, matching: find.text('4.6')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: m1Card, matching: find.text('(9)')),
        findsOneWidget,
      );

      // Per-master service name + price, each with a matching subtotal —
      // one service each, so its own price ("500 ₴") renders TWICE inside
      // the card: once on the service row, once on the "Разом" subtotal.
      expect(
        // i18n-finder-ok: service name is fixture data (_ratedSchedule), not translated UI copy.
        find.descendant(of: m1Card, matching: find.text('Манікюр')),
        findsOneWidget,
      );
      expect(
        // i18n-finder-ok: price is fixture-derived data, not translated UI copy.
        find.descendant(of: m1Card, matching: find.text('500 ₴')),
        findsNWidgets(2),
      );

      // Page to m2 — same assertions, its own card.
      await tester.tap(find.byKey(const Key('appointment-pager-next')));
      await tester.pumpAndSettle();

      final Finder m2Card = find.byKey(
        const ValueKey<String>('salon-confirm-appt-m2'),
      );
      expect(
        find.descendant(of: m2Card, matching: find.text('4.8')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: m2Card, matching: find.text('(15)')),
        findsOneWidget,
      );
      expect(
        // i18n-finder-ok: service name is fixture data (_ratedSchedule), not translated UI copy.
        find.descendant(of: m2Card, matching: find.text('Манікюр')),
        findsOneWidget,
      );
      expect(
        // i18n-finder-ok: price is fixture-derived data, not translated UI copy.
        find.descendant(of: m2Card, matching: find.text('500 ₴')),
        findsNWidgets(2),
      );
    },
  );

  // ===========================================================================
  // ScreenProtectionManager lifecycle (SEC — this screen renders the salon's
  // address, PII). Mirrors `home_hub_supplemental_test.dart`'s established
  // acquire/release pattern; standing backlog row notes 11 auth screens lack
  // exactly this test — this pass must not extend that debt onto the two
  // NEW salon booking screens.
  // ===========================================================================
  group('ScreenProtectionManager lifecycle', () {
    testWidgets(
      'acquire() is called exactly once when the confirm screen mounts',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository repo = _FakeBookingRepository();
        final GoRouter router = _router();
        final _CountingScreenProtection counting = _CountingScreenProtection();

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._baseOverrides(repo),
            screenProtectionProvider.overrideWithValue(counting),
          ],
        );
        unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
        await tester.pumpAndSettle();

        expect(
          counting.acquireCount,
          1,
          reason:
              'initState must call acquire() exactly once to enable '
              'FLAG_SECURE for the PII-bearing salon confirm screen',
        );
      },
    );

    testWidgets(
      'release() is called exactly once when the confirm screen is popped '
      '(disposed) — acquire/release stay symmetric',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository repo = _FakeBookingRepository();
        final GoRouter router = _router();
        final _CountingScreenProtection counting = _CountingScreenProtection();

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._baseOverrides(repo),
            screenProtectionProvider.overrideWithValue(counting),
          ],
        );
        unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
        await tester.pumpAndSettle();

        // Nothing submitted yet -> back is free (see the back-guard group
        // above) -> tapping it pops and disposes the screen.
        await tester.tap(find.byKey(const Key('salon-confirm-back')));
        await tester.pumpAndSettle();

        expect(
          counting.releaseCount,
          1,
          reason:
              'dispose() must call release() exactly once so FLAG_SECURE '
              'is cleared once the confirm screen is popped',
        );
        expect(counting.acquireCount, counting.releaseCount);
      },
    );
  });

  // ===========================================================================
  // SUBMIT PATH (2026-08-22): per-master comment isolation (Change B), the
  // client-self-overlap dialog (Change C), and the generic-409 fallback that
  // proves the dialog's catch is not over-broad. Against
  // `appointmentRepositoryProvider` — the provider `AppointmentSubmit
  // .submitVisit` actually calls (NOT `bookingRepositoryProvider`).
  // ===========================================================================
  group('submit path', () {
    testWidgets(
      "each master's card sends its OWN comment on submit — two masters, "
      'two distinct comment texts, each '
      "CreateAppointmentRequest.clientComment matches its OWN card's text, "
      "never the other master's",
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository bookingRepo = _FakeBookingRepository();
        final _RecordingAppointmentRepository appointmentRepo =
            _RecordingAppointmentRepository();
        final GoRouter router = _router();

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._baseOverrides(bookingRepo),
            appointmentRepositoryProvider.overrideWithValue(appointmentRepo),
          ],
        );
        unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('salon-confirm-comment-field-m1')),
          'Для Олени',
        );
        await tester.pump();

        // m2's field only exists once its page is on screen — the comment
        // CONTROLLER lives at the screen level regardless, so paging away
        // from m1 loses nothing already typed (see the isolation test above).
        await tester.tap(find.byKey(const Key('appointment-pager-next')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('salon-confirm-comment-field-m2')),
          'Для Софії',
        );
        await tester.pump();

        // The submit CTA is reachable from any page — submitting from m2's
        // page must still send BOTH appointments.
        await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(
          appointmentRepo.requestsFor('m1').single.clientComment,
          'Для Олени',
        );
        expect(
          appointmentRepo.requestsFor('m2').single.clientComment,
          'Для Софії',
        );
      },
    );

    testWidgets(
      'a client-conflict 409 (ClientBookingConflictFailure) opens the '
      'confirmation dialog and does NOT render the bottom error banner',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository bookingRepo = _FakeBookingRepository();
        final ClientBookingConflictFailure conflict =
            ClientBookingConflictFailure(
              conflictingBookingId: 'booking-existing',
              serviceName: 'Стрижка',
              masterName: 'Ірина Бондар',
              startsAt: _kStart,
              endsAt: _kStart.add(const Duration(minutes: 45)),
            );
        final _RecordingAppointmentRepository appointmentRepo =
            _RecordingAppointmentRepository(
              responder: (CreateAppointmentRequest req) => throw conflict,
            );
        final GoRouter router = _router();

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._baseOverrides(bookingRepo),
            appointmentRepositoryProvider.overrideWithValue(appointmentRepo),
          ],
        );
        unawaited(
          router.push(
            RouteNames.salonBookingConfirm,
            extra: _singleAppointmentArgs(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('client-booking-conflict-dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('salon-confirm-submit-error')),
          findsNothing,
          reason:
              'a client-conflict 409 must open the dialog INSTEAD of the '
              'bottom error banner, per the 2026-08-22 owner decision',
        );
      },
    );

    testWidgets('dialog "proceed" resubmits THAT SAME appointment with '
        'allowClientOverlap: true, and the flow reaches success', (
      tester,
    ) async {
      await _pumpTall(tester);
      final _FakeBookingRepository bookingRepo = _FakeBookingRepository();
      final ClientBookingConflictFailure conflict =
          ClientBookingConflictFailure(
            conflictingBookingId: 'booking-existing',
            serviceName: 'Стрижка',
            masterName: 'Ірина Бондар',
            startsAt: _kStart,
            endsAt: _kStart.add(const Duration(minutes: 45)),
          );
      bool thrown = false;
      final _RecordingAppointmentRepository appointmentRepo =
          _RecordingAppointmentRepository(
            responder: (CreateAppointmentRequest req) {
              if (!thrown) {
                thrown = true;
                throw conflict;
              }
              return _apptFixtureFor(req);
            },
          );
      final GoRouter router = _router();

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ..._baseOverrides(bookingRepo),
          appointmentRepositoryProvider.overrideWithValue(appointmentRepo),
        ],
      );
      unawaited(
        router.push(
          RouteNames.salonBookingConfirm,
          extra: _singleAppointmentArgs(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('client-booking-conflict-dialog')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('client-booking-conflict-proceed')),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('salon-success-reached'),
        findsOneWidget,
        reason: 'confirming the dialog must reach the success screen',
      );
      final List<CreateAppointmentRequest> m1Requests = appointmentRepo
          .requestsFor('m1');
      expect(
        m1Requests,
        hasLength(2),
        reason:
            'the first (rejected) attempt PLUS the confirmed resubmit — '
            'never a third call',
      );
      expect(
        m1Requests[0].allowClientOverlap,
        isFalse,
        reason: 'the FIRST attempt must never set the flag',
      );
      expect(
        m1Requests[1].allowClientOverlap,
        isTrue,
        reason:
            'the resubmit triggered by "Все одно записатись" must carry '
            'allowClientOverlap: true',
      );
    });

    testWidgets(
      'dialog dismiss leaves the confirm screen unchanged and submits '
      'nothing further',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository bookingRepo = _FakeBookingRepository();
        final ClientBookingConflictFailure conflict =
            ClientBookingConflictFailure(
              conflictingBookingId: 'booking-existing',
              serviceName: 'Стрижка',
              masterName: 'Ірина Бондар',
              startsAt: _kStart,
              endsAt: _kStart.add(const Duration(minutes: 45)),
            );
        final _RecordingAppointmentRepository appointmentRepo =
            _RecordingAppointmentRepository(
              responder: (CreateAppointmentRequest req) => throw conflict,
            );
        final GoRouter router = _router();

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._baseOverrides(bookingRepo),
            appointmentRepositoryProvider.overrideWithValue(appointmentRepo),
          ],
        );
        unawaited(
          router.push(
            RouteNames.salonBookingConfirm,
            extra: _singleAppointmentArgs(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('client-booking-conflict-dismiss')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SalonBookingConfirmScreen), findsOneWidget);
        expect(find.text('salon-success-reached'), findsNothing);
        expect(
          find.byKey(const Key('salon-confirm-submit-error')),
          findsNothing,
          reason: 'a dismissed conflict dialog must show no error banner',
        );
        expect(
          appointmentRepo.requestsFor('m1'),
          hasLength(1),
          reason: 'a dismiss must not trigger any resubmit',
        );
      },
    );

    testWidgets(
      'a GENERIC "slot not available" 409 (ConflictFailure) still shows the '
      'normal error banner and does NOT open the client-conflict dialog — '
      'proves the dialog catch is scoped to ClientBookingConflictFailure only',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository bookingRepo = _FakeBookingRepository();
        final _RecordingAppointmentRepository appointmentRepo =
            _RecordingAppointmentRepository(
              responder: (CreateAppointmentRequest req) =>
                  throw const ConflictFailure(),
            );
        final GoRouter router = _router();

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._baseOverrides(bookingRepo),
            appointmentRepositoryProvider.overrideWithValue(appointmentRepo),
          ],
        );
        unawaited(
          router.push(
            RouteNames.salonBookingConfirm,
            extra: _singleAppointmentArgs(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-confirm-submit-error')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('client-booking-conflict-dialog')),
          findsNothing,
        );
      },
    );

    testWidgets('the second of two refused: only its time is cleared, the '
        'first list is not asked again, the first is recorded (phase 780)', (
      tester,
    ) async {
      final _Run run = await _pumpRun(
        tester,
        appointments: _refusing('m2', const ConflictFailure()),
        router: _router(),
      );
      expect(run.slots.calls, <String, int>{'m1': 1, 'm2': 1});

      await _submitRun(tester);

      expect(run.schedule.entryFor('m1').slot, _kSlot);
      expect(run.schedule.entryFor('m2').slot, isNull);
      expect(run.schedule.entryFor('m2').date, isNotNull);
      expect(run.slots.calls, <String, int>{'m1': 1, 'm2': 2});
      expect(run.schedule.booked.keys, <String>['m1']);
    });

    testWidgets('after a stop the booked note is read-only, the refused one '
        'editable (phase 780)', (tester) async {
      await _pumpRun(
        tester,
        appointments: _refusing('m2', const ConflictFailure()),
        router: _router(),
      );
      bool readOnly(String id) => tester
          .widget<TextField>(find.byKey(Key('salon-confirm-comment-field-$id')))
          .readOnly;
      expect(readOnly('m1'), isFalse);

      await _submitRun(tester);

      expect(readOnly('m1'), isTrue);
      await tester.tap(find.byKey(const Key('appointment-pager-next')));
      await tester.pumpAndSettle();
      expect(readOnly('m2'), isFalse);
    });

    testWidgets('both booking lists load again after a refusal behind a '
        'booking (phase 780)', (tester) async {
      final _Run run = await _pumpRun(
        tester,
        appointments: _refusing('m2', const NetworkFailure()),
        router: _router(),
      );
      expect((run.bookings.listCalls, run.nextCalls), (1, 1));

      await _submitRun(tester);

      expect((run.bookings.listCalls, run.nextCalls), (2, 2));
      expect(run.schedule.booked.keys, <String>['m1']);
      // A network error clears nothing.
      expect(run.schedule.entryFor('m2').slot, _kSlot);
    });

    testWidgets('a closed overlap dialog behind a booking records it and '
        'loads both lists again (phase 780)', (tester) async {
      final _Run run = await _pumpRun(
        tester,
        appointments: _refusing(
          'm2',
          ClientBookingConflictFailure(startsAt: _kStart, endsAt: _kStart),
        ),
        router: _router(),
      );

      await _submitRun(tester);
      await tester.tap(
        find.byKey(const Key('client-booking-conflict-dismiss')),
      );
      await tester.pumpAndSettle();

      expect((run.bookings.listCalls, run.nextCalls), (2, 2));
      expect(run.schedule.booked.keys, <String>['m1']);
      expect(run.schedule.entryFor('m2').slot, _kSlot);
    });

    testWidgets('nothing booked: no list loads again, nothing recorded (phase '
        '780)', (tester) async {
      final _Run run = await _pumpRun(
        tester,
        appointments: _refusing('m1', const ConflictFailure()),
        router: _router(),
      );

      await _submitRun(tester);

      expect((run.bookings.listCalls, run.nextCalls), (1, 1));
      expect(run.schedule.booked, isEmpty);
    });

    testWidgets('full success records nothing and lists the earlier booking '
        'first (phase 780)', (tester) async {
      SalonBookingSuccessArgs? success;
      final _Run run = await _pumpRun(
        tester,
        appointments: _RecordingAppointmentRepository(),
        router: _router(onReachedSuccess: (a) => success = a),
        args: SalonBookingConfirmArgs(
          salonId: _kSalonId,
          appointments: <SalonBookingAppointment>[_appt('m2', 'Софія')],
          alreadyBooked: <SalonBookingAppointment>[_appt('m1', 'Олена')],
        ),
      );

      await _submitRun(tester);

      expect(run.schedule.booked, isEmpty);
      expect(success!.appointments.map((a) => a.schedule.masterId), <String>[
        'm1',
        'm2',
      ]);
    });

    // Phase 780 (D5) — the second press on the same page.
    for (final bool dialog in <bool>[false, true]) {
      testWidgets(
        'second press after ${dialog ? 'a closed overlap dialog' : 'a failure'}: '
        'a master booked and then cancelled is not sent again',
        (tester) async {
          final _ServerKeys server = _ServerKeys(<Failure>[
            dialog
                ? ClientBookingConflictFailure(
                    startsAt: _kStart,
                    endsAt: _kStart,
                  )
                : const NetworkFailure(),
          ]);
          SalonBookingSuccessArgs? success;
          await _pumpRun(
            tester,
            appointments: server.repository,
            router: _router(onReachedSuccess: (a) => success = a),
          );

          await _submitRun(tester);
          if (dialog) {
            await tester.tap(
              find.byKey(const Key('client-booking-conflict-dismiss')),
            );
            await tester.pumpAndSettle();
          }
          server.cancel('m1');
          await _submitRun(tester);

          expect(server.repository.requestsFor('m1'), hasLength(1));
          expect(server.created['m1'], 1);
          expect(
            server.repository.requestsFor('m2').map((r) => r.idempotencyKey),
            <String>['key-m2', 'key-m2'],
          );
          expect(
            success!.appointments.map((a) => a.schedule.masterId),
            <String>['m1', 'm2'],
          );
        },
      );
    }

    testWidgets('second press, the second refused again: only he loses the '
        'time (phase 780)', (tester) async {
      final _ServerKeys server = _ServerKeys(const <Failure>[
        NetworkFailure(),
        ConflictFailure(),
      ]);
      final _Run run = await _pumpRun(
        tester,
        appointments: server.repository,
        router: _router(),
      );

      await _submitRun(tester);
      await _submitRun(tester);

      expect(server.repository.requestsFor('m1'), hasLength(1));
      expect(server.repository.requestsFor('m2'), hasLength(2));
      expect(run.schedule.entryFor('m1').slot, _kSlot);
      expect(run.schedule.entryFor('m2').slot, isNull);
      expect(run.schedule.booked.keys, <String>['m1']);
    });

    // Phase 780 — a push or sign-out replaces the page mid-request.
    for (final bool refused in <bool>[true, false]) {
      testWidgets('page closed during the request, then '
          '${refused ? '409' : '201'}: no unhandled exception, nothing more '
          'sent or refreshed', (tester) async {
        final Completer<void> gate = Completer<void>();
        final GoRouter router = _router();
        final _RecordingAppointmentRepository repository =
            _RecordingAppointmentRepository(
              responder: (CreateAppointmentRequest req) async {
                await gate.future;
                if (refused) throw const ConflictFailure();
                return _apptFixtureFor(req);
              },
            );
        final _Run run = await _pumpRun(
          tester,
          appointments: repository,
          router: router,
        );
        await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
        await tester.pump();
        router.go('/root');
        await tester.pumpAndSettle();
        expect(find.byType(SalonBookingConfirmScreen), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(repository.requests, hasLength(1));
        expect((run.bookings.listCalls, run.nextCalls), (1, 1));
      });
    }

    // Phase 780 (D7) — back waits for the answer.
    for (final bool system in <bool>[false, true]) {
      for (final bool refused in <bool>[true, false]) {
        testWidgets('${system ? 'system' : 'arrow'} back waits while the '
            'request runs, then ${refused ? '409' : 'success'}', (
          tester,
        ) async {
          final Completer<void> gate = Completer<void>();
          final GoRouter router = _router();
          final _Run run = await _pumpRun(
            tester,
            appointments: _RecordingAppointmentRepository(
              responder: (CreateAppointmentRequest req) async {
                await gate.future;
                if (refused) throw const ConflictFailure();
                return _apptFixtureFor(req);
              },
            ),
            router: router,
          );
          Future<void> back() async {
            if (system) {
              await tester.binding.handlePopRoute();
            } else {
              await tester.tap(find.byKey(const Key('salon-confirm-back')));
            }
            await tester.pump();
            // fixed-wait-ok: page transition while the spinner never settles
            await tester.pump(const Duration(seconds: 1));
          }

          await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
          await tester.pump();
          await back();
          await back();
          expect(find.byType(SalonBookingConfirmScreen), findsOneWidget);

          gate.complete();
          await tester.pumpAndSettle();
          if (refused) {
            expect(run.schedule.entryFor('m1').slot, isNull);
            await back();
            await tester.pumpAndSettle();
            expect(find.byType(SalonBookingConfirmScreen), findsNothing);
          } else {
            expect(find.text('salon-success-reached'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets(
      'phase 425 — a 409 BOOKING_UNAVAILABLE shows the neutral VelvetBanner, '
      'not the generic error card',
      (tester) async {
        await _pumpTall(tester);
        final _FakeBookingRepository bookingRepo = _FakeBookingRepository();
        final _RecordingAppointmentRepository appointmentRepo =
            _RecordingAppointmentRepository(
              responder: (CreateAppointmentRequest req) =>
                  throw const BookingUnavailableFailure(
                    serverMessage: 'Запис до цього салону зараз недоступний',
                  ),
            );
        final GoRouter router = _router();

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._baseOverrides(bookingRepo),
            appointmentRepositoryProvider.overrideWithValue(appointmentRepo),
          ],
        );
        unawaited(
          router.push(
            RouteNames.salonBookingConfirm,
            extra: _singleAppointmentArgs(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('booking-unavailable-banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('salon-confirm-submit-error')),
          findsNothing,
        );
        // i18n-finder-ok: backend message rendered verbatim.
        expect(
          // i18n-finder-ok: fixture / verbatim approved copy or server passthrough, asserted literally on purpose
          find.text('Запис до цього салону зараз недоступний'),
          findsOneWidget,
        );
      },
    );
  });

  // ===========================================================================
  // MAS-39 (2026-11-16) — each appointment card's master strip opens THAT
  // master's public profile in booking context (`?fromBooking=1`, no book
  // CTA) for a CLIENT; `push`, so back returns with the typed comment
  // intact. A non-CLIENT viewer's strip is inert.
  // ===========================================================================
  group('MAS-39 master card → public profile', () {
    Future<GoRouter> pumpConfirm(
      WidgetTester tester, {
      required bool isClient,
    }) async {
      await _pumpTall(tester);
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ..._baseOverrides(_FakeBookingRepository()),
          isClientProvider.overrideWith((ref) => isClient),
        ],
      );
      unawaited(router.push(RouteNames.salonBookingConfirm, extra: _args()));
      await tester.pumpAndSettle();
      return router;
    }

    Finder stripOf(String masterId) => find.descendant(
      of: find.byKey(ValueKey<String>('salon-confirm-appt-$masterId')),
      matching: find.byType(MasterStrip),
    );

    testWidgets('CLIENT: tapping a card\'s master strip pushes '
        '/masters/<id>?fromBooking=1 for THAT master, and back keeps the '
        'typed comment', (tester) async {
      final GoRouter router = await pumpConfirm(tester, isClient: true);
      final Finder m1Field = find.byKey(
        const Key('salon-confirm-comment-field-m1'),
      );
      await tester.enterText(m1Field, 'без поспіху');
      await tester.pumpAndSettle();

      await tester.tap(stripOf('m1'));
      await tester.pumpAndSettle();
      expect(
        find.text('profile-stub:/masters/m1?fromBooking=1'),
        findsOneWidget,
      );

      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(SalonBookingConfirmScreen), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: m1Field, matching: find.byType(EditableText)),
            )
            .controller
            .text,
        'без поспіху',
        reason: 'push, not go — the typed comment survives the round-trip',
      );

      // Page 1 — the strip is bound per appointment, not to page 0's master.
      await tester.tap(find.byKey(const Key('appointment-pager-next')));
      await tester.pumpAndSettle();
      await tester.tap(stripOf('m2'));
      await tester.pumpAndSettle();
      expect(
        find.text('profile-stub:/masters/m2?fromBooking=1'),
        findsOneWidget,
      );
    });

    testWidgets('non-CLIENT: tapping the master strip navigates nowhere', (
      tester,
    ) async {
      await pumpConfirm(tester, isClient: false);

      await tester.tap(stripOf('m1'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.textContaining('profile-stub:'), findsNothing);
      expect(find.byType(SalonBookingConfirmScreen), findsOneWidget);
    });
  });

  // M684 (C18, R2).
  group('lone page back (M684)', () {
    Future<GoRouter> pumpBack(
      WidgetTester tester, {
      required bool lone,
      AppointmentRepository? appointments,
    }) async {
      await _pumpTall(tester);
      final GoRouter router = backRouter(
        location: '/confirm',
        path: '/confirm',
        lone: lone,
        fallbacks: const <String>[RouteNames.clientHome],
        builder: (_, _) =>
            SalonBookingConfirmScreen(args: _singleAppointmentArgs()),
      );
      await tester.pumpWithRouter(
        router,
        push: lone ? null : '/confirm',
        overrides: <Object>[
          ..._baseOverrides(_FakeBookingRepository()),
          if (appointments != null)
            appointmentRepositoryProvider.overrideWithValue(appointments),
        ],
      );
      return router;
    }

    for (final bool system in <bool>[false, true]) {
      for (final bool lone in <bool>[true, false]) {
        testWidgets(
          '${lone ? 'lone' : 'pushed'} ${system ? 'system' : 'tap'} back',
          (tester) async {
            final GoRouter router = await pumpBack(tester, lone: lone);
            if (system) {
              await tester.binding.handlePopRoute();
            } else {
              await tester.tap(find.byKey(const Key('salon-confirm-back')));
            }
            await tester.pumpAndSettle();
            expect(
              locationOf(router),
              lone ? RouteNames.clientHome : kBackStub,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    // Phase 780 (D7) replaces "back leaves while the submit is in flight".
    testWidgets('lone, submit in flight + back waits, then leaves', (
      tester,
    ) async {
      final Completer<Appointment> gate = Completer<Appointment>();
      final _RecordingAppointmentRepository repo =
          _RecordingAppointmentRepository(responder: (_) => gate.future);
      final GoRouter router = await pumpBack(
        tester,
        lone: true,
        appointments: repo,
      );
      await tester.tap(find.byKey(const Key('salon-confirm-submit-cta')));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      // fixed-wait-ok: page transition while the submit spinner never settles
      await tester.pump(const Duration(seconds: 1));
      expect(locationOf(router), '/confirm');
      gate.completeError(const ConflictFailure());
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(locationOf(router), RouteNames.clientHome);
      expect(tester.takeException(), isNull);
    });
  });
}
