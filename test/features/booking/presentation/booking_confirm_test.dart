// MO-3 — Widget tests for BookingConfirmScreen + BookingSuccessScreen
// (single-visit rework).
//
// Both screens are covered in ONE file (the two halves of a single "confirm →
// success" step share the exact same fixtures). Covers the MO-3 acceptance
// criteria:
//   1. The "Записатись" CTA submits ONE `POST /appointments`
//      (`AppointmentRepository.createAppointment`) with the whole ordered
//      service selection + a single stable idempotency key.
//   2. A single 409 failure shows ONE inline error banner, does NOT navigate
//      away, and the confirm screen stays fully interactive.
//   3. A retry after a failure REUSES the same stable idempotency key (never a
//      fresh one — de-dupes an ambiguously-failed create).
//   4. Success navigates (pushReplacement) to /booking/success.
//   5. BookingSuccessScreen blocks back navigation (PopScope(canPop: false)).
//
// Strategy: mounts a test-local GoRouter with `/booking/confirm` and
// `/booking/success`, overriding `publicMasterProfileProvider` (hand-fixture)
// and `appointmentRepositoryProvider` (create path) / `bookingRepositoryProvider`
// (reschedule path) with hand-written fakes — no mocktail.

import 'package:beautica_mobile/features/booking/application/slot_picker_notifier.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/shared/formatters/rating_text.dart';
import 'package:beautica_mobile/shared/widgets/velvet_banner.dart';
import 'package:beautica_mobile/features/booking/domain/pending_actions_scope.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart'
    show debugMediaCacheManager;
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_wizard_steps.dart'
    show walkInGuestFrom;
import 'package:beautica_mobile/features/clients/domain/client_prefill.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/booking_detail_notifier.dart';
import 'package:beautica_mobile/features/booking/application/booked_days_notifier.dart';
import 'package:beautica_mobile/features/booking/application/bookings_day_notifier.dart';
import 'package:beautica_mobile/features/booking/application/my_bookings_notifier.dart';
import 'package:beautica_mobile/features/booking/application/salon_board_refresh_gate.dart';
import 'package:beautica_mobile/features/booking/data/appointment_repository.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/data/slot_repository.dart';
import 'package:beautica_mobile/features/booking/domain/appointment.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_confirm_args.dart';
import 'package:beautica_mobile/features/booking/domain/booking_partition.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot_picker_args.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_query.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_state.dart';
import 'package:beautica_mobile/features/booking/domain/booking_sort.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/booking_success_args.dart';
import 'package:beautica_mobile/features/booking/domain/booking_tab.dart';
import 'package:beautica_mobile/features/booking/domain/create_appointment_request.dart';
import 'package:beautica_mobile/features/booking/domain/create_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/create_master_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/working_day.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_confirm_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_success_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/slot_picker_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_cta_footer.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_summary_cards.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_client_strip.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_strip.dart';
import 'package:beautica_mobile/features/master/presentation/master_role_label.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/slot_chip.dart';
import 'package:beautica_mobile/features/home/application/home_hub_notifier.dart';
import 'package:beautica_mobile/features/master/application/public_master_profile_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_strip_shell.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/street_city_line.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lottie/lottie.dart';

import '../../../helpers/fake_media_cache.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/rendered_image_url.dart';
import '../../../helpers/back_router.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const _kMaster = Master(
  id: 'master-1',
  firstName: 'Олена',
  lastName: 'Ковальчук',
  city: 'Київ',
  street: 'вул. Хрещатик',
  buildingNo: '22',
  avgRating: 4.8,
  reviewCount: 47,
  type: MasterType.independentMaster,
);

const _kService = MasterService(
  id: 'svc-1',
  serviceDefId: 'def-1',
  name: 'Манікюр з покриттям',
  durationMinutes: 90,
  priceMin: 500,
  priceDisplay: '500 ₴',
  category: 'NAILS',
);

const _kService2 = MasterService(
  id: 'svc-2',
  serviceDefId: 'def-2',
  name: 'Педикюр',
  durationMinutes: 60,
  priceMin: 400,
  priceDisplay: '400 ₴',
  category: 'NAILS',
);

/// Phase 262 — a third fixture service purely for the multi-service walk-in
/// submit pin (`should_postAllThreeServiceIds_when_walkInSubmits`).
const _kService3 = MasterService(
  id: 'svc-3',
  serviceDefId: 'def-3',
  name: 'Брови',
  durationMinutes: 30,
  priceMin: 300,
  priceDisplay: '300 ₴',
  category: 'BROWS',
);

// A STABLE idempotency key generated once when the args were built (in
// production by `SlotTimeScreen._confirm`) — reused verbatim on every retry so
// an ambiguously-failed visit create de-duplicates rather than duplicates.
const String _kIdemKey = '11111111-1111-4111-8111-111111111111';

// ---------------------------------------------------------------------------
// Booking-fixture instants — UTC-anchored, shared, named ONCE
// ---------------------------------------------------------------------------
//
// Every fixture below used to spell its own instant as a bare
// `DateTime(2026, 7, 20, 14)`. That resolves its underlying instant through
// the HOST process's own `TZ`, and this file's code under test converts that
// instant through Europe/Kyiv: `booking_confirm_screen.dart:248` keys its
// `bookingsDayProvider` invalidation off
// `dateOnly(toBeauticaTime(widget.args.startAt))`. So the KYIV calendar day
// those fixtures landed on differed per machine — and on 2026-08-04 one of
// them was a live defect, not a hypothetical: under `TZ=Pacific/Honolulu`
// (UTC-10) local 14:00 July 20 is 03:00 July 21 in Kyiv, the invalidation
// targeted a day nobody subscribed to, and the "REGRESSION GUARD — ...
// invalidates bookingsDayProvider" test went red while staying green on the
// dev VM (`TZ=Europe/Kyiv`) and on CI (`TZ=UTC`). Measured across all three
// zones before and after.
//
// `2026-07-20T11:00:00Z` == 14:00 Kyiv (UTC+3, summer DST) — the exact
// wall-clock these fixtures always meant, now a property of the INSTANT
// rather than of whichever zone the test process happens to run under.
//
// Declared as NAMED tokens reused everywhere rather than repeated inline: it
// keeps the `// future-date-ok:` justification to one verified place instead
// of a dozen copies, and it is the style
// `scripts/forbid_host_local_instant_anchor.sh`'s Rule 2 header explicitly
// recommends ("pass a date-token IDENTIFIER rather than an inline literal").
// future-date-ok: fixed booking fixture; the instant it names IS the fixture's identity, never now-relative
final DateTime _kStartAt = DateTime.utc(2026, 7, 20, 11);

/// [_kStartAt] + 90 minutes — 15:30 Kyiv, matching every fixture's
/// `totalDurationMinutes: 90`.
// future-date-ok: fixed twin of _kStartAt, see above
final DateTime _kEndAt = DateTime.utc(2026, 7, 20, 12, 30);

BookingConfirmArgs _confirmArgs({
  List<MasterService> services = const <MasterService>[_kService],
  WalkInGuest? guest,
  bool hideMasterIdentity = false,
  DateTime? startAt,
}) => BookingConfirmArgs(
  masterId: _kMaster.id,
  master: _kMaster,
  services: services,
  startAt: startAt ?? _kStartAt,
  idempotencyKey: _kIdemKey,
  guest: guest,
  hideMasterIdentity: hideMasterIdentity,
);

/// A walk-in-shaped confirm seed — the master's own «Новий запис» entry
/// point (phase-258/261). `guest` selects the SUBMIT branch (phase-262, not
/// this phase); `hideMasterIdentity` selects the RENDERING this phase tests
/// — both are set together by the one call site that mints a walk-in seed.
const WalkInGuest _kGuest = WalkInGuest(
  name: 'Іван',
  surname: 'Петренко',
  phone: '+380501234567',
);

BookingConfirmArgs _walkInConfirmArgs({
  List<MasterService> services = const <MasterService>[_kService],
}) =>
    _confirmArgs(services: services, guest: _kGuest, hideMasterIdentity: true);

Appointment _appointmentFixture() => Appointment(
  id: 'appt-1',
  status: BookingStatus.confirmed,
  masterId: _kMaster.id,
  masterFirstName: _kMaster.firstName,
  masterLastName: _kMaster.lastName,
  masterType: 'INDEPENDENT_MASTER',
  startAt: _kStartAt,
  endAt: _kEndAt,
  totalDurationMinutes: 90,
  totalPrice: 500,
  items: <AppointmentItem>[
    AppointmentItem(
      bookingId: 'booking-1',
      masterServiceId: _kService.id,
      serviceName: _kService.name,
      startAt: _kStartAt,
      endAt: _kEndAt,
      durationMinutes: 90,
      price: 500,
    ),
  ],
);

Booking _bookingFixture() => Booking(
  id: 'booking-1',
  masterId: _kMaster.id,
  masterFirstName: _kMaster.firstName,
  masterLastName: _kMaster.lastName,
  masterType: 'INDEPENDENT_MASTER',
  serviceId: _kService.id,
  serviceName: _kService.name,
  durationMinutes: _kService.durationMinutes,
  price: _kService.priceMin,
  startAt: _kStartAt,
  endAt: _kEndAt,
  status: BookingStatus.confirmed,
  canReview: false,
);

/// Same shape as [_confirmArgs] but on the RESCHEDULE path — carries a non-null
/// `rescheduleBookingId` (matching [_bookingFixture]'s id) so the confirm
/// screen's `_submit` takes the `PATCH /reschedule` branch.
BookingConfirmArgs _rescheduleArgs() => BookingConfirmArgs(
  masterId: _kMaster.id,
  master: _kMaster,
  services: const <MasterService>[_kService],
  startAt: _kStartAt,
  idempotencyKey: _kIdemKey,
  rescheduleBookingId: 'booking-1',
);

/// The WHOLE-BOOKING reschedule arm — `rescheduleBookingId` set,
/// `rescheduleAppointmentId` deliberately ABSENT — optionally carrying the
/// [salonId] the «Записи» board seeds (`reschedule_navigation.dart:276`).
///
/// `Booking.appointmentId` is NULLABLE, so this is the shape a legacy
/// single-service booking takes on EVERY viewer path: client, independent
/// master, and the salon board. It is the arm the calendar fan-out used to
/// skip entirely (mobile-qa re-audit cycle 2, 2026-09-19).
BookingConfirmArgs _wholeBookingRescheduleArgs({String? salonId}) =>
    BookingConfirmArgs(
      masterId: _kMaster.id,
      master: _kMaster,
      services: const <MasterService>[_kService],
      startAt: _kStartAt,
      idempotencyKey: _kIdemKey,
      rescheduleBookingId: 'booking-1',
      rescheduleSalonId: salonId,
    );

/// [_rescheduleArgs] with a (never-produced-in-practice) `guest` ALSO set —
/// the CTA label precedence pin (phase-261 D6/case 7): reschedule copy must
/// win even when a walk-in-shaped `guest` is present.
BookingConfirmArgs _rescheduleArgsWithGuest() => BookingConfirmArgs(
  masterId: _kMaster.id,
  master: _kMaster,
  services: const <MasterService>[_kService],
  startAt: _kStartAt,
  idempotencyKey: _kIdemKey,
  rescheduleBookingId: 'booking-1',
  guest: _kGuest,
);

/// [_rescheduleArgs] with `rescheduleTargetIsWalkIn: true` — the shape
/// `reschedule_navigation.dart` seeds when a master reschedules an existing
/// WALK-IN booking (`Booking.isGuestBooking`). Drives `_submit`'s reschedule
/// branch end to end, unlike `booking_success_walkin_test.dart`'s fixtures
/// (which construct `BookingSuccessArgs` directly and never exercise
/// `_submit`'s `isWalkIn: guest != null || widget.args
/// .rescheduleTargetIsWalkIn` line at all).
/// [_rescheduleArgs] with [rescheduleClientName] (and optionally
/// [rescheduleClientPhone]) ALSO set — the shape `reschedule_navigation
/// .dart` seeds when a PROVIDER reschedules a booking with a registered
/// client. `hideMasterIdentity: true` too — in production
/// `rescheduleClientName` is seeded off the SAME boolean (see
/// `reschedule_navigation.dart`), so the two are never independently
/// toggled; this also keeps the master card (and its OWN name text) off
/// screen, which matters here because the client fixture below
/// deliberately reuses a DIFFERENT name than `_kMaster`'s to avoid a
/// same-text collision even when both cards could theoretically coexist.
/// mobile-qa (client-identity parity, 2026-08-22).
BookingConfirmArgs _rescheduleArgsWithClientName({
  String clientName = 'Марта Дяченко',
  String? phone,
}) => BookingConfirmArgs(
  masterId: _kMaster.id,
  master: _kMaster,
  services: const <MasterService>[_kService],
  startAt: _kStartAt,
  idempotencyKey: _kIdemKey,
  rescheduleBookingId: 'booking-1',
  hideMasterIdentity: true,
  rescheduleClientName: clientName,
  rescheduleClientPhone: phone,
);

/// [_rescheduleArgs] but with `hideMasterIdentity: true` ALSO set — the
/// role-signal-fix regression pin (mobile-qa, 2026-08-26). Production never
/// mints this exact combination for a CLIENT session (`hideMasterIdentity`
/// is only ever `true` on a PROVIDER-initiated walk-in/registered-client
/// reschedule seed — `reschedule_navigation.dart`), which is exactly why it
/// matters: paired with a CLIENT `authProvider` override, this fixture
/// proves `_submit`'s `isProviderReschedule` reads `bookingViewerRoleProvider`
/// and NOT `widget.args.hideMasterIdentity` — see
/// `booking_confirm_screen.dart:274-276`'s own doc for the bug this exists
/// to catch. Under the OLD flag-based derivation this flag being `true`
/// would have suppressed the dialog (rethrown straight to the banner) for a
/// CLIENT who should see it.
BookingConfirmArgs _rescheduleArgsClientHiddenIdentity() => BookingConfirmArgs(
  masterId: _kMaster.id,
  master: _kMaster,
  services: const <MasterService>[_kService],
  startAt: _kStartAt,
  idempotencyKey: _kIdemKey,
  rescheduleBookingId: 'booking-1',
  hideMasterIdentity: true,
);

BookingConfirmArgs _rescheduleArgsWalkInTarget() => BookingConfirmArgs(
  masterId: _kMaster.id,
  master: _kMaster,
  services: const <MasterService>[_kService],
  startAt: _kStartAt,
  idempotencyKey: _kIdemKey,
  rescheduleBookingId: 'booking-1',
  rescheduleTargetIsWalkIn: true,
);

/// Same shape again, but for a track 30.x per-item VISIT reschedule — both
/// `rescheduleBookingId` (the ONE service being moved) AND
/// `rescheduleAppointmentId` (the visit it belongs to — the routing
/// discriminator, checked FIRST in `_submit`) are set. [services] STILL
/// carries exactly the one item being moved, mirroring [_rescheduleArgs]'s
/// single-service shape — this endpoint never touches the visit's siblings.
///
/// [_kStartAt]'s UTC anchoring is load-bearing HERE in particular, not merely
/// stylistic: `_submit`'s per-item branch scopes its `bookingsDayProvider`
/// invalidation to the KYIV calendar day of this instant
/// (`booking_confirm_screen.dart:248`), and the "REGRESSION GUARD — ...
/// invalidates bookingsDayProvider" test below subscribes to July 20 by name.
/// See [_kStartAt]'s own comment for the measured Honolulu failure this fixed.
BookingConfirmArgs _appointmentItemRescheduleArgs() => BookingConfirmArgs(
  masterId: _kMaster.id,
  master: _kMaster,
  services: const <MasterService>[_kService],
  startAt: _kStartAt,
  idempotencyKey: _kIdemKey,
  rescheduleBookingId: 'booking-1',
  rescheduleAppointmentId: 'appt-1',
);

/// [_appointmentItemRescheduleArgs] with a (never-produced-in-practice)
/// `guest` ALSO set — phase-262 case 1: the per-item reschedule branch must
/// still win at TAP time, not just at CTA-label render time (mirrors
/// [_rescheduleArgsWithGuest]'s role for the plain reschedule branch).
BookingConfirmArgs _appointmentItemRescheduleArgsWithGuest() =>
    BookingConfirmArgs(
      masterId: _kMaster.id,
      master: _kMaster,
      services: const <MasterService>[_kService],
      startAt: _kStartAt,
      idempotencyKey: _kIdemKey,
      rescheduleBookingId: 'booking-1',
      rescheduleAppointmentId: 'appt-1',
      guest: _kGuest,
    );

/// Records every [createAppointment] call so the "single call, stable key"
/// criteria can be asserted directly, and either returns [appointmentToReturn]
/// or throws [errorToThrow] when set.
class _FakeAppointmentRepository implements AppointmentRepository {
  _FakeAppointmentRepository({
    this.appointmentToReturn,
    this.errorToThrow,
    this.rescheduleItemErrorToThrow,
  });

  Appointment? appointmentToReturn;
  Object? errorToThrow;

  /// Track 30.x — thrown by [rescheduleAppointmentItem] when set, mirroring
  /// [errorToThrow]'s role for [createAppointment].
  Object? rescheduleItemErrorToThrow;
  final List<CreateAppointmentRequest> requests = <CreateAppointmentRequest>[];

  /// When set, [createAppointment] suspends on this gate before resolving —
  /// lets a test observe the CTA's in-flight (loading) state.
  Completer<void>? gate;

  /// Records every per-item reschedule call so the "single call, correct
  /// appointment id / booking id / time" criteria can be asserted directly —
  /// mirrors `_RecordingRescheduleRepository.rescheduleCalls` for the
  /// single-booking path.
  final List<(String, String, DateTime)> rescheduleItemCalls =
      <(String, String, DateTime)>[];

  /// mobile-qa (2026-08-26) — every `allowClientOverlap` VALUE
  /// [rescheduleAppointmentItem] actually received, in call order. Additive
  /// alongside [rescheduleItemCalls] (which predates the flag) so a test can
  /// assert the override reaches the per-item wire without widening that
  /// tuple's shape.
  final List<bool> rescheduleItemAllowClientOverlapCalls = <bool>[];

  @override
  Future<Appointment> createAppointment(CreateAppointmentRequest req) async {
    requests.add(req);
    final Completer<void>? g = gate;
    if (g != null) await g.future;
    final Object? err = errorToThrow;
    if (err != null) throw err;
    return appointmentToReturn!;
  }

  @override
  Future<Appointment> getAppointment(String id) => throw UnimplementedError();

  @override
  Future<Appointment> rescheduleAppointmentItem(
    String appointmentId,
    String bookingId,
    DateTime newStartAt, {
    bool allowClientOverlap = false,
  }) async {
    rescheduleItemCalls.add((appointmentId, bookingId, newStartAt));
    rescheduleItemAllowClientOverlapCalls.add(allowClientOverlap);
    final Object? err = rescheduleItemErrorToThrow;
    if (err != null) throw err;
    return appointmentToReturn ?? _appointmentFixture();
  }

  @override
  Future<void> completeAppointmentService(
    String appointmentId,
    String bookingId,
  ) => throw UnimplementedError();

  @override
  Future<void> declineAppointmentService(
    String appointmentId,
    String bookingId, {
    String? comment,
  }) => throw UnimplementedError();
}

/// Records reschedule calls and COUNTS the detail / my-bookings reads so the
/// widget-layer invalidation's re-fetch is observable (a still-listened
/// autoDispose provider only re-fetches when invalidated).
class _RecordingRescheduleRepository implements BookingRepository {
  @override
  Future<int> getPendingActionsCount(
    PendingActionsScope scope, {
    CancelToken? cancelToken,
  }) => throw UnimplementedError();

  final List<(String, DateTime)> rescheduleCalls = <(String, DateTime)>[];
  int getBookingByIdCalls = 0;
  int getMyBookingsCalls = 0;

  /// Phase 262 — records every walk-in create call so the branch-order tests
  /// can assert this stayed at ZERO whenever a reschedule branch should have
  /// won instead, and can inspect the exact request the walk-in branch built
  /// when it IS expected to fire.
  final List<(String, CreateMasterBookingRequest)> createMasterBookingCalls =
      <(String, CreateMasterBookingRequest)>[];

  /// When set, [createMasterBooking] throws this instead of returning a
  /// fixture — the 409-duplicate test case (D6).
  Object? createMasterBookingErrorToThrow;

  /// mobile-qa (2026-08-26) — when set, [rescheduleBooking] throws this
  /// instead of returning the fixture. Mutable so a test can clear it
  /// between the rejected attempt and a confirmed resubmit (the
  /// booking-conflict-dialog "proceed" journey), exactly as it would toggle
  /// `FakeBackend.rescheduleClientOverlapConflict` on the integration tier —
  /// mirrors `_FakeAppointmentRepository.errorToThrow`.
  Object? rescheduleErrorToThrow;

  /// Every `allowClientOverlap` VALUE [rescheduleBooking] actually received,
  /// in call order — additive alongside [rescheduleCalls] (which predates
  /// the flag) so a test can assert the override reaches the wire without
  /// widening that tuple's shape.
  final List<bool> rescheduleAllowClientOverlapCalls = <bool>[];

  @override
  Future<Booking> rescheduleBooking(
    String id,
    DateTime newStartAt, {
    bool allowClientOverlap = false,
  }) async {
    rescheduleCalls.add((id, newStartAt));
    rescheduleAllowClientOverlapCalls.add(allowClientOverlap);
    final Object? err = rescheduleErrorToThrow;
    if (err != null) throw err;
    return _bookingFixture();
  }

  @override
  Future<Booking> createBooking(CreateBookingRequest req) =>
      throw UnimplementedError();

  @override
  Future<Appointment> createMasterBooking(
    String masterId,
    CreateMasterBookingRequest request,
  ) async {
    createMasterBookingCalls.add((masterId, request));
    final Object? err = createMasterBookingErrorToThrow;
    if (err != null) throw err;
    return _appointmentFixture();
  }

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
  Future<Booking> getBookingById(String id) async {
    getBookingByIdCalls++;
    return _bookingFixture();
  }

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
  }) async {
    getMyBookingsCalls++;
    return PageResponse<Booking>(
      items: <Booking>[_bookingFixture()],
      page: page,
      totalPages: 1,
      totalElements: 1,
    );
  }

  @override
  Future<void> cancelBooking(String id, {String? reason}) =>
      throw UnimplementedError();

  @override
  Future<void> declineBooking(String id, {String? comment}) =>
      throw UnimplementedError();

  @override
  Future<void> completeBooking(String id) => throw UnimplementedError();

  @override
  Future<void> createReview({
    required String bookingId,
    required int rating,
    String? comment,
  }) => throw UnimplementedError();
}

/// Minimal stub auth session — needed by the `bookingsDayProvider` regression
/// guard below, whose watch (mirroring the real provider footer's day-calendar
/// invalidation) reads `authProvider` for its session-boundary PII cache-key.
/// Mirrors `booking_detail_appointment_child_footer_test.dart`'s `_StubAuth`.
class _StubAuth extends AuthNotifier {
  _StubAuth();

  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'master-1',
      email: 'master@e.com',
      role: UserRole.independentMaster,
    ),
    accessToken: 't',
  );
}

/// Role-parameterised auth session — the input under test for
/// `BookingSuccessScreen`'s «На головну» CTA, which resolves its landing via
/// `roleHomePath(session.user.role)` (Phase 27.2 follow-up). [_StubAuth] above
/// is hard-wired to INDEPENDENT_MASTER for the `bookingsDayProvider` guard and
/// is deliberately left alone.
class _RoleAuth extends AuthNotifier {
  _RoleAuth(this.role);

  final UserRole role;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(id: 'user-1', email: 'user@e.com', role: role),
    accessToken: 't',
  );
}

/// Minimal fake [SlotRepository] for the Date→Time→Confirm push-chain test.
class _FakeChainSlotRepository implements SlotRepository {
  _FakeChainSlotRepository(this.slotsToReturn);

  final List<BookingSlot> slotsToReturn;

  @override
  Future<List<BookingSlot>> getMasterSlots({
    required String masterId,
    required List<String> serviceIds,
    required DateTime date,
    CancelToken? cancelToken,
  }) async => slotsToReturn;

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
}

/// Router mirroring `app_router.dart`'s REAL nesting for the full booking flow:
/// `bookingSlots` → nested `time` → (pushed) `bookingConfirm`, rendering the
/// REAL production screens (exercises the `master-strip-<id>` Hero chain).
GoRouter _slotToConfirmRouter() => GoRouter(
  initialLocation: '/root',
  routes: <RouteBase>[
    GoRoute(
      path: '/root',
      builder: (context, state) => const SizedBox.shrink(),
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
    GoRoute(
      path: RouteNames.bookingConfirm,
      builder: (context, state) =>
          BookingConfirmScreen(args: state.extra! as BookingConfirmArgs),
    ),
    GoRoute(
      path: RouteNames.bookingSuccess,
      builder: (context, state) =>
          BookingSuccessScreen(args: state.extra! as BookingSuccessArgs),
    ),
  ],
);

/// Test-local router mirroring `app_router.dart`'s bookingConfirm →
/// bookingSuccess shape, rendering the REAL production screens.
GoRouter _router() => GoRouter(
  initialLocation: '/root',
  routes: <RouteBase>[
    GoRoute(
      path: '/root',
      builder: (context, state) => const SizedBox.shrink(),
    ),
    GoRoute(
      path: RouteNames.clientBookings,
      builder: (context, state) => const SizedBox.shrink(),
    ),
    GoRoute(
      path: RouteNames.clientHome,
      builder: (context, state) => const SizedBox.shrink(),
    ),
    // Phase 27.2 follow-up — the PROVIDER landing the success screen's
    // «На головну» CTA now resolves to for an INDEPENDENT_MASTER.
    GoRoute(
      path: RouteNames.masterProfile,
      builder: (context, state) => const SizedBox.shrink(),
    ),
    GoRoute(
      path: RouteNames.bookingConfirm,
      builder: (context, state) =>
          BookingConfirmScreen(args: state.extra! as BookingConfirmArgs),
    ),
    GoRoute(
      path: RouteNames.bookingSuccess,
      builder: (context, state) =>
          BookingSuccessScreen(args: state.extra! as BookingSuccessArgs),
    ),
    // MAS-39 — the booking-context public profile the master strip pushes;
    // renders the received URI so a test can pin `?fromBooking=1` exactly.
    GoRoute(
      path: '/masters/:masterId',
      builder: (context, state) =>
          Scaffold(body: Text('profile-stub:${state.uri}')),
    ),
    // Phase 431 — the reschedule-limit dialog's «Написати в підтримку» target.
    GoRoute(
      path: RouteNames.contactSupport,
      builder: (context, state) =>
          const SizedBox.shrink(key: Key('test-contact-support')),
    ),
    // M569 — the client-card stub the strips push (user + guest paths).
    GoRoute(
      path: '${RouteNames.masterClients}/:kind/:id',
      builder: (context, state) =>
          Scaffold(body: Text('card-stub:${state.uri}')),
    ),
  ],
);

/// Reads the router's CURRENT top-of-stack location (`.matches.last`, which
/// reflects the actual top-of-stack for both `.go()` and `.push()`).
String locationOf(GoRouter router) =>
    router.routerDelegate.currentConfiguration.matches.last.matchedLocation;

/// Resolves the session BEFORE the CTA tap so `_submit`'s synchronous
/// `bookingViewerRoleProvider` read sees the real role (it fails closed onto
/// the client branch while auth is still loading). Shared by the
/// client-conflict and phase-431 reschedule-limit groups.
Future<void> warmAuth(WidgetTester tester) async {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(BookingConfirmScreen)),
    listen: false,
  );
  await container.read(authProvider.future);
}

// One pinned clock for the app and for the day the test taps.
// future-date-ok: fixed instant judged against the pinned clockProvider only.
final DateTime _kPinnedNow = DateTime.utc(2026, 6, 15, 12);
DateTime _pinnedClock() => _kPinnedNow;

// Phase 780 — counts the fresh-list requests behind a refused time.
class _CountingSlotRepository extends _FakeChainSlotRepository {
  _CountingSlotRepository() : super(<BookingSlot>[_kFreshSlot]);

  int calls = 0;

  @override
  Future<List<BookingSlot>> getMasterSlots({
    required String masterId,
    required List<String> serviceIds,
    required DateTime date,
    CancelToken? cancelToken,
  }) async {
    calls++;
    return slotsToReturn;
  }
}

final BookingSlot _kFreshSlot = BookingSlot(
  startAt: _kStartAt,
  endAt: _kEndAt,
  available: true,
);

void main() {
  group('BookingConfirmScreen — a refused time (phase 780)', () {
    /// Confirm page over a time page that already holds a day and a pick.
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      required BookingConfirmArgs args,
      required _CountingSlotRepository slots,
      _FakeAppointmentRepository? appointments,
      _RecordingRescheduleRepository? bookings,
      bool picker = true,
    }) async {
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          slotRepositoryProvider.overrideWith((_) => slots),
          appointmentRepositoryProvider.overrideWith(
            (_) => appointments ?? _FakeAppointmentRepository(),
          ),
          bookingRepositoryProvider.overrideWith(
            (_) => bookings ?? _RecordingRescheduleRepository(),
          ),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
        ],
      );
      unawaited(router.push(RouteNames.bookingConfirm, extra: args));
      await tester.pumpAndSettle();
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(BookingConfirmScreen)),
      );
      if (picker) {
        addTearDown(container.listen(slotPickerProvider, (_, _) {}).close);
        final SlotPicker notifier = container.read(slotPickerProvider.notifier);
        await notifier.loadSlots(
          masterId: _kMaster.id,
          serviceIds: <String>[_kService.id],
          date: kyivDayOf(_kStartAt),
        );
        notifier.selectSlot(_kFreshSlot);
      }
      return container;
    }

    Future<void> submit(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await tester.pumpAndSettle();
    }

    AppLocalizations l10nOf(WidgetTester tester) =>
        AppLocalizations.of(tester.element(find.byType(BookingConfirmScreen)));

    // Phase 780 (D7) — back waits for the answer.
    for (final bool system in <bool>[false, true]) {
      for (final bool refused in <bool>[true, false]) {
        testWidgets('${system ? 'system' : 'arrow'} back waits while the '
            'request runs, then ${refused ? '409' : 'success'}', (
          tester,
        ) async {
          final Completer<void> gate = Completer<void>();
          final _FakeAppointmentRepository appointments =
              _FakeAppointmentRepository(
                errorToThrow: refused ? const ConflictFailure() : null,
                appointmentToReturn: _appointmentFixture(),
              )..gate = gate;
          final ProviderContainer container = await pump(
            tester,
            args: _confirmArgs(),
            slots: _CountingSlotRepository(),
            appointments: appointments,
          );
          Future<void> back() async {
            if (system) {
              await tester.binding.handlePopRoute();
            } else {
              await tester.tap(find.byKey(const Key('booking-confirm-back')));
            }
            await tester.pump();
            // fixed-wait-ok: page transition while the spinner never settles
            await tester.pump(const Duration(seconds: 1));
          }

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pump();
          await back();
          await back();
          expect(find.byType(BookingConfirmScreen), findsOneWidget);

          gate.complete();
          await tester.pumpAndSettle();
          if (refused) {
            expect(container.read(slotPickerProvider).selectedSlot, isNull);
            await back();
            await tester.pumpAndSettle();
            expect(find.byType(BookingConfirmScreen), findsNothing);
          } else {
            expect(find.byType(BookingSuccessScreen), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    // Phase 780 — a push or sign-out replaces the page mid-request.
    for (final bool refused in <bool>[true, false]) {
      testWidgets('page closed during the request, then '
          '${refused ? '409' : '201'}: no unhandled exception', (tester) async {
        final Completer<void> gate = Completer<void>();
        await pump(
          tester,
          args: _confirmArgs(),
          slots: _CountingSlotRepository(),
          appointments: _FakeAppointmentRepository(
            errorToThrow: refused ? const ConflictFailure() : null,
            appointmentToReturn: _appointmentFixture(),
          )..gate = gate,
        );
        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pump();
        GoRouter.of(
          tester.element(find.byType(BookingConfirmScreen)),
        ).go('/root');
        await tester.pumpAndSettle();
        expect(find.byType(BookingConfirmScreen), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(BookingSuccessScreen), findsNothing);
      });
    }

    // Phase 780 follow-up (phone check) — the error box sat below the visible
    // part of a long page, so a refusal showed nothing.
    group('the error box is scrolled into view', () {
      void size(WidgetTester tester, Size dp, double textScale) {
        tester.view.physicalSize = dp;
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }

      final List<MasterService> long = <MasterService>[
        for (int i = 0; i < 4; i++) ...<MasterService>[_kService, _kService2],
      ];

      void expectWholeBoxVisible(WidgetTester tester) {
        final Finder box = find.byKey(
          const Key('booking-confirm-submit-error'),
        );
        final Rect view = tester.getRect(
          find.ancestor(of: box, matching: find.byType(SingleChildScrollView)),
        );
        final Rect rect = tester.getRect(box);
        expect(rect.top, greaterThanOrEqualTo(view.top));
        expect(rect.bottom, lessThanOrEqualTo(view.bottom));
      }

      Future<_FakeAppointmentRepository> refuse(
        WidgetTester tester,
        BookingConfirmArgs args, {
        _RecordingRescheduleRepository? bookings,
      }) async {
        final _FakeAppointmentRepository appointments =
            _FakeAppointmentRepository(
              errorToThrow: const ConflictFailure(),
              rescheduleItemErrorToThrow: const ConflictFailure(),
            );
        await pump(
          tester,
          args: args,
          slots: _CountingSlotRepository(),
          appointments: appointments,
          bookings: bookings,
        );
        await submit(tester);
        return appointments;
      }

      for (final (Size dp, double scale) in const <(Size, double)>[
        (Size(360, 800), 1.0),
        (Size(320, 640), 1.3),
        (Size(320, 640), 2.0),
      ]) {
        testWidgets('${dp.width.toInt()} dp x$scale: after a 409 and after '
            'the second press', (tester) async {
          size(tester, dp, scale);
          final _FakeAppointmentRepository appointments = await refuse(
            tester,
            _confirmArgs(services: long),
          );
          expectWholeBoxVisible(tester);

          // Scrolled back up by hand, the same error again.
          await tester.drag(
            find.byType(SingleChildScrollView),
            const Offset(0, 3000),
          );
          await tester.pumpAndSettle();
          final Finder box = find.byKey(
            const Key('booking-confirm-submit-error'),
          );
          expect(
            tester.getRect(box).bottom,
            greaterThan(
              tester.getRect(find.byType(SingleChildScrollView)).bottom,
            ),
            reason: 'out of sight before the second press',
          );
          await submit(tester);
          expect(appointments.requests, hasLength(2));
          expectWholeBoxVisible(tester);
        });
      }

      testWidgets('the unavailable banner, 320 dp x2.0', (tester) async {
        size(tester, const Size(320, 640), 2);
        await pump(
          tester,
          args: _confirmArgs(services: long),
          slots: _CountingSlotRepository(),
          appointments: _FakeAppointmentRepository(
            errorToThrow: const BookingUnavailableFailure(),
          ),
        );
        await submit(tester);

        final Finder banner = find.byKey(
          const Key('booking-unavailable-banner'),
        );
        expect(find.text(l10nOf(tester).bookingErrUnavailable), findsOneWidget);
        final Rect view = tester.getRect(
          find.ancestor(
            of: banner,
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect(tester.getRect(banner).top, greaterThanOrEqualTo(view.top));
        expect(tester.getRect(banner).bottom, lessThanOrEqualTo(view.bottom));
      });

      testWidgets('reschedule, 320 dp x2.0', (tester) async {
        size(tester, const Size(320, 640), 2);
        await refuse(
          tester,
          _rescheduleArgs(),
          bookings: _RecordingRescheduleRepository()
            ..rescheduleErrorToThrow = const ConflictFailure(),
        );
        expectWholeBoxVisible(tester);
      });

      testWidgets('walk-in with the refresh button, 320 dp x2.0', (
        tester,
      ) async {
        size(tester, const Size(320, 640), 2);
        await refuse(
          tester,
          _walkInConfirmArgs(services: long),
          bookings: _RecordingRescheduleRepository()
            ..createMasterBookingErrorToThrow =
                const MasterBookingDuplicateFailure(),
        );
        expect(
          find.byKey(const Key('booking-confirm-duplicate-refresh')),
          findsOneWidget,
        );
        expectWholeBoxVisible(tester);
      });

      testWidgets('the keyboard still closing when the answer arrives', (
        tester,
      ) async {
        size(tester, const Size(360, 800), 1);
        final Completer<void> gate = Completer<void>();
        await pump(
          tester,
          args: _confirmArgs(services: long),
          slots: _CountingSlotRepository(),
          appointments: _FakeAppointmentRepository(
            errorToThrow: const ConflictFailure(),
          )..gate = gate,
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pump();
        gate.complete();
        await tester.pump();
        await tester.pump();
        for (final double inset in <double>[200, 80, 0]) {
          tester.view.viewInsets = FakeViewPadding(bottom: inset);
          // fixed-wait-ok: keyboard frames while the scroll is running
          await tester.pump(const Duration(milliseconds: 80));
        }
        await tester.pumpAndSettle();
        expectWholeBoxVisible(tester);
      });
    });

    final Map<String, BookingConfirmArgs> paths = <String, BookingConfirmArgs>{
      'create, one service': _confirmArgs(),
      'create, two services': _confirmArgs(
        services: const <MasterService>[_kService, _kService2],
      ),
      'reschedule of one service of a group': _appointmentItemRescheduleArgs(),
      'whole-booking reschedule': _rescheduleArgs(),
    };
    for (final MapEntry<String, BookingConfirmArgs> path in paths.entries) {
      testWidgets('409 on ${path.key}: the text, one new list, no pick', (
        tester,
      ) async {
        final _CountingSlotRepository slots = _CountingSlotRepository();
        final ProviderContainer container = await pump(
          tester,
          args: path.value,
          slots: slots,
          appointments: _FakeAppointmentRepository(
            errorToThrow: const ConflictFailure(),
            rescheduleItemErrorToThrow: const ConflictFailure(),
          ),
          bookings: _RecordingRescheduleRepository()
            ..rescheduleErrorToThrow = const ConflictFailure(),
        );

        await submit(tester);

        expect(find.text(l10nOf(tester).errConflict), findsOneWidget);
        expect(slots.calls, 2);
        expect(container.read(slotPickerProvider).selectedSlot, isNull);
      });
    }

    testWidgets('a ValidationFailure keeps the list and its own text', (
      tester,
    ) async {
      final _CountingSlotRepository slots = _CountingSlotRepository();
      final ProviderContainer container = await pump(
        tester,
        args: _confirmArgs(),
        slots: slots,
        appointments: _FakeAppointmentRepository(
          errorToThrow: const ValidationFailure(
            fieldErrors: <String, String>{},
          ),
        ),
      );

      await submit(tester);

      expect(find.text(l10nOf(tester).errValidation), findsOneWidget);
      expect(find.text(l10nOf(tester).errConflict), findsNothing);
      expect(slots.calls, 1);
      expect(container.read(slotPickerProvider).selectedSlot, _kFreshSlot);
    });

    testWidgets('pressed again without going back: same text, one more list', (
      tester,
    ) async {
      final _CountingSlotRepository slots = _CountingSlotRepository();
      await pump(
        tester,
        args: _confirmArgs(),
        slots: slots,
        appointments: _FakeAppointmentRepository(
          errorToThrow: const ConflictFailure(),
        ),
      );

      await submit(tester);
      await submit(tester);

      expect(find.text(l10nOf(tester).errConflict), findsOneWidget);
      expect(slots.calls, 3);
    });

    final Map<String, Failure> others = <String, Failure>{
      'own booking conflict (dialog closed)': ClientBookingConflictFailure(
        startsAt: _kStartAt,
        endsAt: _kEndAt,
      ),
      'blocked client': const BookingUnavailableFailure(),
      'elapsed booking': const BookingAlreadyElapsedFailure(),
    };
    for (final MapEntry<String, Failure> other in others.entries) {
      testWidgets('${other.key}: no new list, the pick stays', (tester) async {
        final _CountingSlotRepository slots = _CountingSlotRepository();
        final ProviderContainer container = await pump(
          tester,
          args: _confirmArgs(),
          slots: slots,
          appointments: _FakeAppointmentRepository(errorToThrow: other.value),
        );

        await submit(tester);
        final Finder dismiss = find.byKey(
          const Key('client-booking-conflict-dismiss'),
        );
        if (dismiss.evaluate().isNotEmpty) {
          await tester.tap(dismiss);
          await tester.pumpAndSettle();
        }

        expect(slots.calls, 1);
        expect(container.read(slotPickerProvider).selectedSlot, _kFreshSlot);
      });
    }

    testWidgets('a walk-in never refreshes', (tester) async {
      final _CountingSlotRepository slots = _CountingSlotRepository();
      await pump(
        tester,
        args: _walkInConfirmArgs(),
        slots: slots,
        bookings: _RecordingRescheduleRepository()
          ..createMasterBookingErrorToThrow = const ConflictFailure(),
      );

      await submit(tester);

      expect(slots.calls, 1);
    });

    testWidgets('opened without the time page: no request, no crash', (
      tester,
    ) async {
      final _CountingSlotRepository slots = _CountingSlotRepository();
      await pump(
        tester,
        args: _confirmArgs(),
        slots: slots,
        picker: false,
        appointments: _FakeAppointmentRepository(
          errorToThrow: const ConflictFailure(),
        ),
      );

      await submit(tester);

      expect(find.text(l10nOf(tester).errConflict), findsOneWidget);
      expect(slots.calls, 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('BookingConfirmScreen', () {
    Future<GoRouter> pump(
      WidgetTester tester,
      _FakeAppointmentRepository fake, {
      BookingConfirmArgs? args,
    }) async {
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          appointmentRepositoryProvider.overrideWith((_) => fake),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
        ],
      );
      unawaited(
        router.push(RouteNames.bookingConfirm, extra: args ?? _confirmArgs()),
      );
      await tester.pumpAndSettle();
      return router;
    }

    // QA LOW (2026-09-24) — the master's venue line uses the SAME short
    // settlement label as every address line (prefix, no oblast).
    testWidgets('a village master renders the prefixed settlement, no oblast', (
      tester,
    ) async {
      final Master village = _kMaster.copyWith(
        city: 'Іванівка',
        region: 'Полтавська',
        citySettlementType: 'VILLAGE',
      );
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          appointmentRepositoryProvider.overrideWith(
            (_) => _FakeAppointmentRepository(
              appointmentToReturn: _appointmentFixture(),
            ),
          ),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (village, const <MasterService>[_kService])),
        ],
      );
      unawaited(router.push(RouteNames.bookingConfirm, extra: _confirmArgs()));
      await tester.pumpAndSettle();

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(BookingConfirmScreen)),
      );
      // i18n-finder-ok: the only UI word (the «с.» prefix) comes from
      // AppLocalizations; the Cyrillic left is fixture data.
      expect(
        find.text(
          'вул. Хрещатик, 22, ${l10n.settlementVillagePrefix} Іванівка',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a booking in another year reads with its year (778 D1)', (
      tester,
    ) async {
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          // future-date-ok: fixed date judged against the pinned clockProvider only.
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 6, 15, 12)),
          appointmentRepositoryProvider.overrideWith(
            (_) => _FakeAppointmentRepository(
              appointmentToReturn: _appointmentFixture(),
            ),
          ),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
        ],
      );
      unawaited(
        router.push(
          RouteNames.bookingConfirm,
          // future-date-ok: fixed date judged against the pinned clockProvider only.
          extra: _confirmArgs(startAt: DateTime.utc(2027, 3, 9, 8)),
        ),
      );
      await tester.pumpAndSettle();

      // i18n-finder-ok: the date label under test
      expect(find.text('вівторок, 9 березня 2027'), findsOneWidget);
    });

    testWidgets('renders the master + service summary once data resolves', (
      tester,
    ) async {
      final fake = _FakeAppointmentRepository(
        appointmentToReturn: _appointmentFixture(),
      );
      await pump(tester, fake);

      expect(find.byType(BookingConfirmScreen), findsOneWidget);
      // i18n-finder-ok: master name is fixture data (_kMaster), not translated UI copy.
      expect(find.text('Олена Ковальчук'), findsOneWidget);
      // i18n-finder-ok: service name is fixture data (_kService), not translated UI copy.
      expect(find.text('Манікюр з покриттям'), findsOneWidget);
    });

    // mobile-qa regression — pins the EXACT locked Ukrainian title so a silent
    // ARB revert is caught (a deliberate exception to the find-by-Key rule).
    testWidgets(
      'renders the exact locked Ukrainian title "Підтвердження" in the top bar',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake);
        // i18n-finder-ok: intentional ARB-lock exception, literal ARB value under test.
        expect(find.text('Підтвердження'), findsOneWidget);
      },
    );

    // MAS-39 — the tap lands on the master's PUBLIC PROFILE in booking
    // context (exact URI incl. `?fromBooking=1`, so dropping the flag is red),
    // and back restores this screen.
    testWidgets('should_pushBookingContextProfile_when_masterStripTapped', (
      tester,
    ) async {
      final fake = _FakeAppointmentRepository(
        appointmentToReturn: _appointmentFixture(),
      );
      final GoRouter router = await pump(tester, fake);

      await tester.ensureVisible(find.byType(MasterStrip));
      await tester.tap(find.byType(MasterStrip));
      await tester.pumpAndSettle();

      expect(
        find.text('profile-stub:/masters/master-1?fromBooking=1'),
        findsOneWidget,
      );

      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(BookingConfirmScreen), findsOneWidget);
      expect(locationOf(router), RouteNames.bookingConfirm);
    });

    testWidgets(
      'shows the master\'s role label and ★rating(reviewCount) inside the '
      'master card',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake);

        final Finder masterStrip = find.byType(MasterStrip);
        expect(masterStrip, findsOneWidget);

        // ── Phase 240 tappability policy (LOCKED) — the TAPPABLE half ──────
        //
        // «Підтвердження» is a TERMINAL screen: leaving it costs the client
        // nothing and a back-swipe restores it exactly, so the strip routes
        // into the master's reviews here. This is the one TAPPABLE screen of
        // the three whose branch had no assertion of its own — the other two
        // («Деталі запису», «Залишити відгук») are pinned in their own
        // suites. Without this, a refactor that made the whole booking flow
        // uniformly inert would break the policy silently in the other
        // direction from the SlotDate/SlotTime assertions.
        expect(
          tester.widget<MasterStrip>(masterStrip).onTap,
          isNotNull,
          reason:
              'the confirm step is terminal — the strip must offer the route '
              'into the master\'s reviews.',
        );

        final l10n = AppLocalizations.of(tester.element(masterStrip));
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

    testWidgets(
      "BookingSummaryCards' showBorder and compactText are NOT set on the "
      'confirm screen',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake);

        final BookingSummaryCards cards = tester.widget<BookingSummaryCards>(
          find.byType(BookingSummaryCards),
        );
        expect(cards.showBorder, isFalse);
        expect(cards.compactText, isFalse);
      },
    );

    testWidgets(
      '«Записатись» calls createAppointment with the ordered service ids + the '
      'stable idempotency key and navigates to /booking/success on success',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        final router = await pump(
          tester,
          fake,
          args: _confirmArgs(
            services: const <MasterService>[_kService, _kService2],
          ),
        );

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(fake.requests, hasLength(1));
        final CreateAppointmentRequest sent = fake.requests.single;
        expect(sent.masterId, _kMaster.id);
        // The WHOLE ordered selection is sent as ONE visit, order preserved.
        expect(sent.masterServiceIds, <String>[_kService.id, _kService2.id]);
        expect(sent.startAt, _kStartAt);
        // The STABLE key carried on the args — never re-minted by this screen.
        expect(sent.idempotencyKey, _kIdemKey);

        expect(locationOf(router), equals(RouteNames.bookingSuccess));
        expect(find.byType(BookingSuccessScreen), findsOneWidget);
      },
    );

    testWidgets(
      'phase 425 — a 409 BOOKING_UNAVAILABLE shows the neutral VelvetBanner '
      'with the server message as-is, no retry action',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
          errorToThrow: const BookingUnavailableFailure(
            serverMessage: 'Запис до цього майстра зараз недоступний',
          ),
        );
        final router = await pump(tester, fake);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals(RouteNames.bookingConfirm));
        expect(
          find.byKey(const Key('booking-unavailable-banner')),
          findsOneWidget,
        );
        expect(find.byType(VelvetBanner), findsOneWidget);
        expect(
          find.byKey(const Key('booking-confirm-submit-error')),
          findsNothing,
        );
        // i18n-finder-ok: backend message rendered verbatim.
        expect(
          // i18n-finder-ok: fixture / verbatim approved copy or server passthrough, asserted literally on purpose
          find.text('Запис до цього майстра зараз недоступний'),
          findsOneWidget,
        );
        final VelvetBanner banner = tester.widget(find.byType(VelvetBanner));
        expect(banner.actionLabel, isNull);
        expect(banner.onAction, isNull);
      },
    );

    testWidgets(
      'a 409 conflict shows ONE inline error banner, does not navigate away, '
      'and a retry reuses the SAME stable idempotency key and succeeds',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
          errorToThrow: const ConflictFailure(),
        );
        final router = await pump(tester, fake);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        // Still on the confirm screen — no crash, no navigation.
        expect(locationOf(router), equals(RouteNames.bookingConfirm));
        expect(find.byType(BookingConfirmScreen), findsOneWidget);

        // ONE inline error banner naming the conflict.
        expect(
          find.byKey(const Key('booking-confirm-submit-error')),
          findsOneWidget,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(BookingConfirmScreen)),
        );
        expect(find.text(l10n.errConflict), findsOneWidget);

        // The comment field is still editable — the screen never got stuck.
        await tester.enterText(
          find.byKey(const Key('booking-confirm-comment-field')),
          'Будь ласка, без запізнень',
        );
        await tester.pump();
        // i18n-finder-ok: arbitrary test-entered text (round-trip check).
        expect(find.text('Будь ласка, без запізнень'), findsOneWidget);

        // Retry — re-attempted with the SAME stable idempotency key (de-dupe).
        fake.errorToThrow = null;
        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(fake.requests, hasLength(2));
        expect(
          fake.requests[1].idempotencyKey,
          equals(fake.requests[0].idempotencyKey),
        );
        expect(fake.requests[1].idempotencyKey, _kIdemKey);
        expect(locationOf(router), equals(RouteNames.bookingSuccess));
      },
    );

    testWidgets(
      'a DUPLICATE_SERVICE 409 surfaces its own localized error banner',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
          errorToThrow: const DuplicateServiceFailure(),
        );
        final router = await pump(tester, fake);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals(RouteNames.bookingConfirm));
        expect(
          find.byKey(const Key('booking-confirm-submit-error')),
          findsOneWidget,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(BookingConfirmScreen)),
        );
        expect(find.text(l10n.bookingErrDuplicateService), findsOneWidget);
      },
    );

    // mobile-qa (MO-3 req 4) — the inline banner is failure-type-agnostic
    // (`failure.userMessage(context)`); these pin that the two remaining
    // create-failure arms decoded by the repository each surface THEIR OWN
    // localized copy in the single banner (never a wrong/generic message), the
    // screen stays put, and no per-appointment rows appear.
    testWidgets(
      'a 409 BOOKING_ALREADY_ELAPSED surfaces its own localized error banner',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
          errorToThrow: const BookingAlreadyElapsedFailure(),
        );
        final router = await pump(tester, fake);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals(RouteNames.bookingConfirm));
        expect(
          find.byKey(const Key('booking-confirm-submit-error')),
          findsOneWidget,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(BookingConfirmScreen)),
        );
        expect(find.text(l10n.bookingErrorAlreadyElapsed), findsOneWidget);
      },
    );

    testWidgets('a 429 rate-limit surfaces its own localized error banner', (
      tester,
    ) async {
      final fake = _FakeAppointmentRepository(
        appointmentToReturn: _appointmentFixture(),
        errorToThrow: const BookingRateLimitedFailure(),
      );
      final router = await pump(tester, fake);

      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await tester.pumpAndSettle();

      expect(locationOf(router), equals(RouteNames.bookingConfirm));
      expect(
        find.byKey(const Key('booking-confirm-submit-error')),
        findsOneWidget,
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(BookingConfirmScreen)),
      );
      expect(find.text(l10n.bookingErrRateLimited), findsOneWidget);
    });

    // mobile-qa (MO-3 req 2) — the SINGLE-service path still books via ONE
    // createAppointment carrying a 1-element ordered list (N=1), UX unchanged.
    testWidgets(
      'a single-service selection books via ONE createAppointment with a '
      '1-element masterServiceIds list',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        final router = await pump(tester, fake); // default args = [_kService]

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(fake.requests, hasLength(1));
        expect(fake.requests.single.masterServiceIds, <String>[_kService.id]);
        expect(locationOf(router), equals(RouteNames.bookingSuccess));
      },
    );

    testWidgets('an empty comment is sent as null, a non-empty comment is '
        'trimmed and forwarded', (tester) async {
      final fake = _FakeAppointmentRepository(
        appointmentToReturn: _appointmentFixture(),
      );
      await pump(tester, fake);

      await tester.enterText(
        find.byKey(const Key('booking-confirm-comment-field')),
        '  Прошу зателефонувати заздалегідь  ',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await tester.pumpAndSettle();

      expect(
        fake.requests.single.clientComment,
        'Прошу зателефонувати заздалегідь',
      );
    });

    testWidgets('the back button pops without submitting a visit', (
      tester,
    ) async {
      final fake = _FakeAppointmentRepository(
        appointmentToReturn: _appointmentFixture(),
      );
      await pump(tester, fake);

      await tester.tap(find.byKey(const Key('booking-confirm-back')));
      await tester.pumpAndSettle();

      expect(fake.requests, isEmpty);
    });

    // A successful RESCHEDULE invalidates bookingDetail(id) + upcoming My
    // Bookings from the widget layer (both re-fetch) and never POSTs a create.
    testWidgets(
      'a successful RESCHEDULE invalidates bookingDetail(id) + upcoming My '
      'Bookings + nextAppointmentProvider from the widget layer (all '
      're-fetch) and navigates to success',
      (tester) async {
        // mobile-qa (Phase 225 fix pass, mobile-perf MEDIUM #4) —
        // nextAppointmentProvider is overridden with its OWN fetch counter
        // (not read off `fake.getMyBookingsCalls`, which the real provider
        // shares with `myBookingsProvider` via `BookingRepository.getMyBookings`
        // and so cannot attribute a refetch to one family over the other).
        // A reschedule may move this booking to/from being the client's
        // soonest upcoming appointment — see `booking_confirm_screen.dart:205`.
        int nextApptFetches = 0;
        final fake = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWith((_) => fake),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
            nextAppointmentProvider.overrideWith((ref) async {
              nextApptFetches++;
              return null;
            }),
          ],
        );
        unawaited(
          router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
        );
        await tester.pumpAndSettle();

        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(BookingConfirmScreen)),
          listen: false,
        );
        final ProviderSubscription<AsyncValue<Booking>> subDetail = container
            .listen(
              bookingDetailProvider('booking-1'),
              (_, _) {},
              fireImmediately: true,
            );
        addTearDown(subDetail.close);
        final ProviderSubscription<AsyncValue<MyBookingsState>> subList =
            container.listen(
              myBookingsProvider(BookingTab.upcoming),
              (_, _) {},
              fireImmediately: true,
            );
        addTearDown(subList.close);
        final ProviderSubscription<AsyncValue<Booking?>> subNextAppt = container
            .listen(nextAppointmentProvider, (_, _) {}, fireImmediately: true);
        addTearDown(subNextAppt.close);
        await container.read(bookingDetailProvider('booking-1').future);
        await container.read(myBookingsProvider(BookingTab.upcoming).future);
        await container.read(nextAppointmentProvider.future);
        expect(fake.getBookingByIdCalls, 1);
        expect(fake.getMyBookingsCalls, 1);
        expect(nextApptFetches, 1);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(fake.rescheduleCalls, hasLength(1));
        expect(fake.rescheduleCalls.single.$1, 'booking-1');
        expect(find.byType(BookingSuccessScreen), findsOneWidget);

        await container.read(bookingDetailProvider('booking-1').future);
        await container.read(myBookingsProvider(BookingTab.upcoming).future);
        await container.read(nextAppointmentProvider.future);
        expect(fake.getBookingByIdCalls, 2);
        expect(fake.getMyBookingsCalls, 2);
        expect(
          nextApptFetches,
          2,
          reason:
              'a successful single-booking reschedule must invalidate '
              'nextAppointmentProvider — the Home Hub card must never show a '
              'stale booking after this write',
        );
      },
    );

    // Track 30.x — a successful per-item VISIT reschedule calls
    // AppointmentRepository.rescheduleAppointmentItem (never
    // BookingRepository.rescheduleBooking), and — because it now shares the
    // exact same single-item shape as the plain single-booking reschedule —
    // invalidates the SAME set from the widget layer: bookingDetail(id) +
    // upcoming My Bookings + nextAppointmentProvider. There is no more a
    // separate provider-only bookingsDayProvider branch to special-case (the
    // earlier whole-visit flow's endpoint is untouched on the backend; only
    // this mobile entry point was retired).
    testWidgets('a successful per-item VISIT reschedule calls '
        'rescheduleAppointmentItem, invalidates bookingDetail(id) + upcoming '
        'My Bookings + nextAppointmentProvider, and navigates to success', (
      tester,
    ) async {
      int nextApptFetches = 0;
      final appointments = _FakeAppointmentRepository();
      final bookings = _RecordingRescheduleRepository();
      final router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          appointmentRepositoryProvider.overrideWith((_) => appointments),
          bookingRepositoryProvider.overrideWith((_) => bookings),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
          nextAppointmentProvider.overrideWith((ref) async {
            nextApptFetches++;
            return null;
          }),
        ],
      );
      unawaited(
        router.push(
          RouteNames.bookingConfirm,
          extra: _appointmentItemRescheduleArgs(),
        ),
      );
      await tester.pumpAndSettle();

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(BookingConfirmScreen)),
        listen: false,
      );
      final ProviderSubscription<AsyncValue<Booking>> subDetail = container
          .listen(
            bookingDetailProvider('booking-1'),
            (_, _) {},
            fireImmediately: true,
          );
      addTearDown(subDetail.close);
      final ProviderSubscription<AsyncValue<MyBookingsState>> subList =
          container.listen(
            myBookingsProvider(BookingTab.upcoming),
            (_, _) {},
            fireImmediately: true,
          );
      addTearDown(subList.close);
      final ProviderSubscription<AsyncValue<Booking?>> subNextAppt = container
          .listen(nextAppointmentProvider, (_, _) {}, fireImmediately: true);
      addTearDown(subNextAppt.close);
      await container.read(bookingDetailProvider('booking-1').future);
      await container.read(myBookingsProvider(BookingTab.upcoming).future);
      await container.read(nextAppointmentProvider.future);
      expect(bookings.getBookingByIdCalls, 1);
      expect(bookings.getMyBookingsCalls, 1);
      expect(nextApptFetches, 1);

      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await tester.pumpAndSettle();

      expect(appointments.rescheduleItemCalls, hasLength(1));
      expect(appointments.rescheduleItemCalls.single.$1, 'appt-1');
      expect(appointments.rescheduleItemCalls.single.$2, 'booking-1');
      // Mirrors `_appointmentItemRescheduleArgs()`'s own anchor — see its doc
      // for why this is `DateTime.utc(...)` and not a bare local literal.
      expect(appointments.rescheduleItemCalls.single.$3, _kStartAt);
      expect(find.byType(BookingSuccessScreen), findsOneWidget);

      await container.read(bookingDetailProvider('booking-1').future);
      await container.read(myBookingsProvider(BookingTab.upcoming).future);
      await container.read(nextAppointmentProvider.future);
      expect(bookings.getBookingByIdCalls, 2);
      expect(bookings.getMyBookingsCalls, 2);
      expect(
        nextApptFetches,
        2,
        reason:
            'a successful per-item reschedule must invalidate '
            'nextAppointmentProvider — the Home Hub card must never show a '
            'stale booking after this write',
      );
    });

    // mobile-qa REGRESSION GUARD (mobile-perf CRITICAL, track 30.x cutover) —
    // the retired whole-visit branch used to ALSO invalidate
    // `bookingsDayProvider` (the PROVIDER's own «Мої записи» day timeline)
    // alongside the detail/list refresh above — see
    // `booking_calendar_invalidation.dart` and `booking_detail_screen.dart`'s
    // `_confirmDecline`/`_confirmComplete` for the SAME pattern on the other
    // two provider-write transitions. When the per-item branch was unified
    // with the plain single-booking one (which never touched
    // `bookingsDayProvider`), this invalidation was silently dropped:
    // `_onReschedule` forwards `appointmentId` for BOTH client and provider
    // viewers, so a PROVIDER moving ONE service of their own multi-service
    // visit now leaves their day-calendar screen showing the booking at its
    // OLD slot until the ≤3-day keepAlive LRU happens to evict. This test
    // pins the CORRECT behaviour and is EXPECTED TO FAIL until `_submit`'s
    // per-item branch also invalidates `bookingsDayProvider`, mirroring
    // `_confirmDecline`/`_confirmComplete`.
    testWidgets(
      'REGRESSION GUARD — a successful per-item VISIT reschedule ALSO '
      'invalidates bookingsDayProvider so the PROVIDER\'s own day-calendar '
      'screen re-fetches and stops showing the moved item at its OLD slot',
      (tester) async {
        final appointments = _FakeAppointmentRepository();
        final bookings = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            appointmentRepositoryProvider.overrideWith((_) => appointments),
            bookingRepositoryProvider.overrideWith((_) => bookings),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
            authProvider.overrideWith(_StubAuth.new),
          ],
        );
        unawaited(
          router.push(
            RouteNames.bookingConfirm,
            extra: _appointmentItemRescheduleArgs(),
          ),
        );
        await tester.pumpAndSettle();

        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(BookingConfirmScreen)),
          listen: false,
        );
        // Pre-warm auth BEFORE subscribing to bookingsDayProvider — that
        // family watches `authProvider.select(...)`, and `_StubAuth.build()`
        // resolves asynchronously (loading → authenticated), which is itself
        // a VALUE CHANGE the `.select` would otherwise see mid-flight,
        // rebuilding `BookingsDayNotifier` a second time and inflating
        // `getMyBookingsCalls` before the reschedule submit ever runs.
        await container.read(authProvider.future);
        final BookingsDayQuery dayQuery = BookingsDayQuery.of(
          day: DateTime(2026, 7, 20),
        );
        final ProviderSubscription<AsyncValue<BookingsDayState>> subDay =
            container.listen(
              bookingsDayProvider(dayQuery),
              (_, _) {},
              fireImmediately: true,
            );
        addTearDown(subDay.close);
        await container.read(bookingsDayProvider(dayQuery).future);
        expect(bookings.getMyBookingsCalls, 1);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(appointments.rescheduleItemCalls, hasLength(1));
        expect(find.byType(BookingSuccessScreen), findsOneWidget);

        await container.read(bookingsDayProvider(dayQuery).future);
        expect(
          bookings.getMyBookingsCalls,
          2,
          reason:
              'a successful per-item VISIT reschedule must invalidate '
              'bookingsDayProvider so the PROVIDER\'s own day-calendar '
              'screen re-fetches — the retired whole-visit branch did this; '
              'the unified per-item branch must too (mobile-perf CRITICAL)',
        );
      },
    );

    // REGRESSION GUARD (mobile-perf HIGH, 2026-08-13) — the sibling guard
    // above subscribes to `BookingsDayQuery.of(day:)`, the EMPTY-status family
    // member. That is NOT the member the master's own «Мої записи» watches:
    // since CANCELLED/DECLINED became hidden by default (locked 2026-08-13),
    // `BookingsDiscoveryView` watches `BookingsDayQuery.dayList(day:)`
    // (`{CONFIRMED, COMPLETED, NOT_COMPLETED}` on the wire). Different family
    // key — so the invalidation loop could stay green here while invalidating
    // nothing the screen actually reads, and `bookings_day_notifier.dart`'s
    // ≤3-day keepAlive LRU pins that stale member ACROSS screen disposal, so
    // the moved item keeps rendering at its OLD slot until a manual
    // pull-to-refresh. This test pins the member the SCREEN uses; keep both.
    testWidgets(
      'REGRESSION GUARD — a successful per-item VISIT reschedule invalidates '
      'the DEFAULT day-list member (BookingsDayQuery.dayList) the master\'s '
      'own «Мої записи» actually watches, not just the empty-status one',
      (tester) async {
        final appointments = _FakeAppointmentRepository();
        final bookings = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            appointmentRepositoryProvider.overrideWith((_) => appointments),
            bookingRepositoryProvider.overrideWith((_) => bookings),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
            authProvider.overrideWith(_StubAuth.new),
          ],
        );
        unawaited(
          router.push(
            RouteNames.bookingConfirm,
            extra: _appointmentItemRescheduleArgs(),
          ),
        );
        await tester.pumpAndSettle();

        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(BookingConfirmScreen)),
          listen: false,
        );
        // Pre-warm auth BEFORE subscribing — see the sibling guard above.
        await container.read(authProvider.future);
        // Built exactly as `BookingsDiscoveryView._rebuildQuery` builds it: the
        // shared factory with the master's RAW (empty) selection, NOT a
        // hand-written `{confirmed, completed, notCompleted}` literal — a
        // literal here would re-create the drift this guard exists to catch.
        final BookingsDayQuery dayListQuery = BookingsDayQuery.dayList(
          day: DateTime(2026, 7, 20),
        );
        expect(
          dayListQuery,
          isNot(BookingsDayQuery.of(day: DateTime(2026, 7, 20))),
          reason:
              'the default day-list member must be a DIFFERENT family key '
              'from the plain empty-status one — if these ever collapse to '
              'one key this guard silently stops testing anything',
        );
        final ProviderSubscription<AsyncValue<BookingsDayState>> subDay =
            container.listen(
              bookingsDayProvider(dayListQuery),
              (_, _) {},
              fireImmediately: true,
            );
        addTearDown(subDay.close);
        await container.read(bookingsDayProvider(dayListQuery).future);
        expect(bookings.getMyBookingsCalls, 1);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(appointments.rescheduleItemCalls, hasLength(1));
        expect(find.byType(BookingSuccessScreen), findsOneWidget);

        await container.read(bookingsDayProvider(dayListQuery).future);
        expect(
          bookings.getMyBookingsCalls,
          2,
          reason:
              'a successful per-item VISIT reschedule must invalidate the '
              'day-list member the master\'s own screen watches — '
              'invalidating only BookingsDayQuery.of(day:) leaves the '
              'kept-alive default member serving the item at its OLD slot',
        );
      },
    );

    // mobile-qa REGRESSION GUARD (UTC/Kyiv date-boundary anchor) — the
    // invalidation loop above used to key `bookingsDayProvider` off
    // `dateOnly(widget.args.startAt)` DIRECTLY. `startAt` is a canonical UTC
    // instant on the wire (the generated built_value client normalises every
    // `DateTime` to UTC), so reading `.year`/`.month`/`.day` straight off it
    // yields the UTC calendar day, not the Kyiv one `BookingsDayQuery` is
    // keyed on. For a visit whose Kyiv wall-clock time falls shortly after
    // Kyiv midnight, the UTC day is the PREVIOUS day — so the invalidation
    // silently targets a family member nobody subscribes to, and the
    // day-calendar screen keeps showing the item at its OLD slot until the
    // ≤3-day keepAlive LRU evicts.
    //
    // Deliberately built on a `DateTime.utc(...)` instant (never a bare
    // `DateTime(...)` literal, which resolves through the HOST process's own
    // zone) so the UTC-vs-Kyiv day split is a REAL, host-timezone-independent
    // property of the instant itself — this must fail identically whichever
    // zone the test happens to run under, not just on the dev VM's zone.
    testWidgets(
      'REGRESSION GUARD — a per-item VISIT reschedule whose new startAt '
      'crosses the UTC/Kyiv date boundary invalidates the KYIV calendar day, '
      'not the UTC one',
      (tester) async {
        // 2026-07-20T22:00:00Z == 2026-07-21 01:00 in Kyiv (UTC+3, summer
        // DST) — the Kyiv calendar day is the 21st, one day AHEAD of the raw
        // UTC calendar day (the 20th). Fixed rather than now-relative because
        // the exact boundary crossing IS the assertion; this screen never
        // reads the value through isPast, so it can never become a
        // stale-fixture time bomb.
        // future-date-ok: fixed instant pins the exact UTC/Kyiv day-boundary split under test
        final DateTime boundaryStartAt = DateTime.utc(2026, 7, 20, 22);
        final BookingConfirmArgs args = BookingConfirmArgs(
          masterId: _kMaster.id,
          master: _kMaster,
          services: const <MasterService>[_kService],
          startAt: boundaryStartAt,
          idempotencyKey: _kIdemKey,
          rescheduleBookingId: 'booking-1',
          rescheduleAppointmentId: 'appt-1',
        );
        final appointments = _FakeAppointmentRepository();
        final bookings = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            appointmentRepositoryProvider.overrideWith((_) => appointments),
            bookingRepositoryProvider.overrideWith((_) => bookings),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
            authProvider.overrideWith(_StubAuth.new),
          ],
        );
        unawaited(router.push(RouteNames.bookingConfirm, extra: args));
        await tester.pumpAndSettle();

        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(BookingConfirmScreen)),
          listen: false,
        );
        // Pre-warm auth BEFORE subscribing to bookingsDayProvider — see the
        // sibling REGRESSION GUARD test above for why.
        await container.read(authProvider.future);

        // Subscribes to the CORRECT (Kyiv) day, July 21st — NOT July 20th,
        // the UTC day the bug used to compute.
        final BookingsDayQuery kyivDayQuery = BookingsDayQuery.of(
          day: DateTime(2026, 7, 21),
        );
        final ProviderSubscription<AsyncValue<BookingsDayState>> subDay =
            container.listen(
              bookingsDayProvider(kyivDayQuery),
              (_, _) {},
              fireImmediately: true,
            );
        addTearDown(subDay.close);
        await container.read(bookingsDayProvider(kyivDayQuery).future);
        expect(bookings.getMyBookingsCalls, 1);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(appointments.rescheduleItemCalls, hasLength(1));
        expect(find.byType(BookingSuccessScreen), findsOneWidget);

        await container.read(bookingsDayProvider(kyivDayQuery).future);
        expect(
          bookings.getMyBookingsCalls,
          2,
          reason:
              'a per-item VISIT reschedule whose new startAt lands just '
              'after Kyiv midnight must invalidate the KYIV calendar day '
              '(the 21st), not the UTC one (the 20th) — otherwise the '
              'day-calendar screen keeps showing the item at its OLD slot',
        );
      },
    );

    // Track 30.x — a failed per-item VISIT reschedule (the requested slot
    // overlaps a sibling, or the master is otherwise busy) shows ONE inline
    // error banner and stays on the confirm screen, mirroring the single-visit
    // CREATE 409 test above — never a raw crash, never a silent navigation.
    // The backend cannot distinguish this from the "changed concurrently"
    // guard on the wire (both are a bare `data: null` 409 — see
    // `HttpAppointmentRepository._mapAppointmentItemRescheduleException`), so
    // both surface as this SAME generic errConflict copy.
    testWidgets(
      'a 409 on a per-item VISIT reschedule shows ONE inline error banner '
      'and does not navigate away',
      (tester) async {
        final fake = _FakeAppointmentRepository(
          rescheduleItemErrorToThrow: const ConflictFailure(),
        );
        final router = await pump(
          tester,
          fake,
          args: _appointmentItemRescheduleArgs(),
        );

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals(RouteNames.bookingConfirm));
        expect(find.byType(BookingConfirmScreen), findsOneWidget);
        expect(
          find.byKey(const Key('booking-confirm-submit-error')),
          findsOneWidget,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(BookingConfirmScreen)),
        );
        expect(find.text(l10n.errConflict), findsOneWidget);
        expect(fake.rescheduleItemCalls, hasLength(1));
      },
    );

    // A successful CREATE (a newly-booked, auto-CONFIRMED visit) invalidates
    // the upcoming My Bookings list from the widget layer — the client shell
    // keeps that branch mounted, so its autoDispose notifier only re-fetches
    // when invalidated. Mirrors the reschedule assertion above.
    testWidgets('a successful CREATE invalidates upcoming My Bookings + '
        'nextAppointmentProvider from the widget layer (both re-fetch) and '
        'navigates to success', (tester) async {
      // mobile-qa (Phase 225 fix pass, mobile-perf MEDIUM #4) —
      // nextAppointmentProvider gets its OWN counter, same rationale as the
      // RESCHEDULE test above: it shares `BookingRepository.getMyBookings`
      // with `myBookingsProvider`, so `bookings.getMyBookingsCalls` alone
      // cannot attribute a refetch to one family over the other. A newly
      // created booking may now BE the client's soonest upcoming
      // appointment — see `booking_confirm_screen.dart:235`.
      int nextApptFetches = 0;
      final appointments = _FakeAppointmentRepository(
        appointmentToReturn: _appointmentFixture(),
      );
      final bookings = _RecordingRescheduleRepository();
      final router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          appointmentRepositoryProvider.overrideWith((_) => appointments),
          bookingRepositoryProvider.overrideWith((_) => bookings),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
          nextAppointmentProvider.overrideWith((ref) async {
            nextApptFetches++;
            return null;
          }),
        ],
      );
      unawaited(router.push(RouteNames.bookingConfirm, extra: _confirmArgs()));
      await tester.pumpAndSettle();

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(BookingConfirmScreen)),
        listen: false,
      );
      final ProviderSubscription<AsyncValue<MyBookingsState>> subList =
          container.listen(
            myBookingsProvider(BookingTab.upcoming),
            (_, _) {},
            fireImmediately: true,
          );
      addTearDown(subList.close);
      final ProviderSubscription<AsyncValue<Booking?>> subNextAppt = container
          .listen(nextAppointmentProvider, (_, _) {}, fireImmediately: true);
      addTearDown(subNextAppt.close);
      await container.read(myBookingsProvider(BookingTab.upcoming).future);
      await container.read(nextAppointmentProvider.future);
      expect(bookings.getMyBookingsCalls, 1);
      expect(nextApptFetches, 1);

      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await tester.pumpAndSettle();

      expect(appointments.requests, hasLength(1));
      expect(find.byType(BookingSuccessScreen), findsOneWidget);

      // The widget-layer invalidate forced a background re-fetch of the still
      // -listened (mounted) upcoming tab (+ the next-appointment card).
      await container.read(myBookingsProvider(BookingTab.upcoming).future);
      await container.read(nextAppointmentProvider.future);
      expect(bookings.getMyBookingsCalls, 2);
      expect(
        nextApptFetches,
        2,
        reason:
            'a successful CREATE must invalidate nextAppointmentProvider — '
            'the Home Hub card must never show a stale booking after this '
            'write',
      );
    });

    // ── Phase 261 — the walk-in path hides the master card + address ──────
    group('hideMasterIdentity (phase-261)', () {
      testWidgets(
        'should_renderMasterCardAndAddress_when_hideMasterIdentityIsFalse',
        (tester) async {
          final fake = _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
          );
          await pump(tester, fake);

          final l10n = AppLocalizations.of(
            tester.element(find.byType(BookingConfirmScreen)),
          );
          expect(find.byType(MasterStrip), findsOneWidget);
          expect(find.text(l10n.bookingAddressLabel), findsOneWidget);
        },
      );

      testWidgets(
        'should_hideMasterCardAndAddress_when_hideMasterIdentityIsTrue',
        (tester) async {
          final fake = _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
          );
          await pump(tester, fake, args: _walkInConfirmArgs());

          final l10n = AppLocalizations.of(
            tester.element(find.byType(BookingConfirmScreen)),
          );
          expect(find.byType(MasterStrip), findsNothing);
          expect(
            find.byWidgetPredicate(
              (Widget w) => w is Hero && w.tag == 'master-strip-${_kMaster.id}',
            ),
            findsNothing,
          );
          expect(find.text(l10n.bookingAddressLabel), findsNothing);
          final String? addressLine = formatStreetCityLine(
            street: _kMaster.street,
            buildingNo: _kMaster.buildingNo,
            city: _kMaster.city,
          );
          expect(addressLine, isNotNull);
          expect(find.text(addressLine!), findsNothing);
        },
      );

      testWidgets('should_hideCommentField_when_hideMasterIdentityIsTrue', (
        tester,
      ) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake, args: _walkInConfirmArgs());

        expect(
          find.byKey(const Key('booking-confirm-comment-field')),
          findsNothing,
        );
      });

      testWidgets('should_keepCommentField_when_clientCreatePath', (
        tester,
      ) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake);

        expect(
          find.byKey(const Key('booking-confirm-comment-field')),
          findsOneWidget,
        );
      });

      testWidgets('should_hideCommentField_when_reschedulePath', (
        tester,
      ) async {
        final fake = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWith((_) => fake),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
          ],
        );
        unawaited(
          router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('booking-confirm-comment-field')),
          findsNothing,
        );
      });

      testWidgets('should_renderZapysatyCta_when_guestIsNonNull', (
        tester,
      ) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake, args: _walkInConfirmArgs());

        final l10n = AppLocalizations.of(
          tester.element(find.byType(BookingConfirmScreen)),
        );
        final BookingCtaFooter footer = tester.widget<BookingCtaFooter>(
          find.byType(BookingCtaFooter),
        );
        expect(footer.label, l10n.masterCreateBookingSubmitCta);
      });

      testWidgets(
        'should_renderRescheduleCta_when_bothRescheduleIdAndGuestSet',
        (tester) async {
          final fake = _RecordingRescheduleRepository();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => fake),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
            ],
          );
          unawaited(
            router.push(
              RouteNames.bookingConfirm,
              extra: _rescheduleArgsWithGuest(),
            ),
          );
          await tester.pumpAndSettle();

          final l10n = AppLocalizations.of(
            tester.element(find.byType(BookingConfirmScreen)),
          );
          final BookingCtaFooter footer = tester.widget<BookingCtaFooter>(
            find.byType(BookingCtaFooter),
          );
          expect(footer.label, l10n.bookingRescheduleSubmitCta);
        },
      );

      testWidgets('should_renderLoadingCta_when_inFlight', (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        )..gate = Completer<void>();
        await pump(tester, fake, args: _walkInConfirmArgs());

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pump();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(BookingConfirmScreen)),
        );
        final BookingCtaFooter footer = tester.widget<BookingCtaFooter>(
          find.byType(BookingCtaFooter),
        );
        expect(footer.label, l10n.bookingSubmitCtaLoading);

        fake.gate!.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('should_stillFetchMasterProfile_when_hidden', (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake, args: _walkInConfirmArgs());

        // The CTA footer only appears once publicMasterProfileProvider
        // resolves — its presence here proves the fetch was NOT skipped
        // despite the card being hidden (phase-261 D4).
        expect(find.byType(BookingCtaFooter), findsOneWidget);
        expect(
          find.byKey(const Key('booking-confirm-submit-cta')),
          findsOneWidget,
        );
      });

      testWidgets('should_keepMasterCard_when_seedIsReschedule', (
        tester,
      ) async {
        final fake = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWith((_) => fake),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
          ],
        );
        unawaited(
          router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
        );
        await tester.pumpAndSettle();

        expect(find.byType(MasterStrip), findsOneWidget);
      });
    });

    // mobile-qa (2026-08-26) — the bottom-banner → popup rework: a 409
    // ClientBookingConflictFailure on the CLIENT path (create OR reschedule)
    // now opens `showClientBookingConflictDialog` instead of rendering
    // `_SubmitErrorBanner`; confirming resubmits with `allowClientOverlap:
    // true`. A PROVIDER-initiated reschedule still rethrows straight to the
    // banner — the backend only honours the flag for a CLIENT actor. See
    // `booking_confirm_screen.dart:250-345`'s own doc for the full contract.
    group('client-booking-conflict dialog (bottom banner -> popup)', () {
      ClientBookingConflictFailure conflictFixture() =>
          ClientBookingConflictFailure(
            conflictingBookingId: 'booking-existing',
            serviceName: 'Стрижка',
            masterName: 'Ірина Бондар',
            startsAt: _kStartAt,
            endsAt: _kStartAt.add(const Duration(minutes: 45)),
          );

      // `bookingViewerRoleProvider` is only ever READ lazily at submit time
      // (`_submit` calls `ref.read`, nothing in `build()` watches it) — so on
      // an authProvider override that resolves asynchronously (`_StubAuth`/
      // `_RoleAuth`, both a `Future`-returning `build()`), the FIRST read can
      // land on the provider's own not-yet-built `AsyncLoading` and fail
      // CLOSED onto the client branch regardless of the overridden role —
      // exactly the race the REGRESSION GUARD tests above pre-warm around.
      // Every reschedule test below that asserts on the RESOLVED role (the
      // PROVIDER-rethrow test, the role-signal-fix pin) needs this or it is
      // either flaky or silently vacuous — see `_StubAuth`'s own doc.
      testWidgets(
        'client-create: a ClientBookingConflictFailure opens the conflict '
        'dialog and renders NO bottom error banner',
        (tester) async {
          final fake = _FakeAppointmentRepository(
            errorToThrow: conflictFixture(),
          );
          await pump(tester, fake);

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('client-booking-conflict-dialog')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('booking-confirm-submit-error')),
            findsNothing,
            reason:
                'a client-conflict 409 must open the dialog INSTEAD of the '
                'bottom error banner',
          );
        },
      );

      testWidgets('client-create: dialog "proceed" resubmits with '
          'allowClientOverlap: true and reaches success', (tester) async {
        final fake = _FakeAppointmentRepository(
          errorToThrow: conflictFixture(),
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('client-booking-conflict-dialog')),
          findsOneWidget,
        );

        // Clears the fixture's error exactly as the real backend would
        // stop 409-ing once the client accepts the overlap — mirrors
        // `FakeBackend.rescheduleClientOverlapConflict`'s doc.
        fake.errorToThrow = null;
        await tester.tap(
          find.byKey(const Key('client-booking-conflict-proceed')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(BookingSuccessScreen), findsOneWidget);
        expect(
          fake.requests,
          hasLength(2),
          reason:
              'the first (rejected) attempt PLUS the confirmed resubmit — '
              'never a third call',
        );
        expect(
          fake.requests[0].allowClientOverlap,
          isFalse,
          reason: 'the FIRST attempt must never set the flag',
        );
        expect(
          fake.requests[1].allowClientOverlap,
          isTrue,
          reason: 'the resubmit must carry allowClientOverlap: true',
        );
      });

      testWidgets(
        'client-create: dialog dismiss shows no banner and submits nothing '
        'further',
        (tester) async {
          final fake = _FakeAppointmentRepository(
            errorToThrow: conflictFixture(),
          );
          await pump(tester, fake);

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(const Key('client-booking-conflict-dismiss')),
          );
          await tester.pumpAndSettle();

          expect(find.byType(BookingSuccessScreen), findsNothing);
          expect(
            find.byKey(const Key('booking-confirm-submit-error')),
            findsNothing,
            reason: 'a dismissed conflict dialog must show no error banner',
          );
          expect(
            fake.requests,
            hasLength(1),
            reason: 'a dismiss must not trigger any resubmit',
          );
        },
      );

      testWidgets(
        'client-reschedule (whole booking): a ClientBookingConflictFailure '
        'opens the conflict dialog and renders NO bottom error banner',
        (tester) async {
          final bookings = _RecordingRescheduleRepository()
            ..rescheduleErrorToThrow = conflictFixture();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => bookings),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
              authProvider.overrideWith(() => _RoleAuth(UserRole.client)),
            ],
          );
          unawaited(
            router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
          );
          await tester.pumpAndSettle();
          await warmAuth(tester);

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('client-booking-conflict-dialog')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('booking-confirm-submit-error')),
            findsNothing,
            reason:
                'a client-conflict 409 must open the dialog INSTEAD of the '
                'bottom error banner, on the RESCHEDULE branch too',
          );
        },
      );

      testWidgets(
        'client-reschedule (whole booking): dialog "proceed" resubmits with '
        'allowClientOverlap: true and reaches success',
        (tester) async {
          final bookings = _RecordingRescheduleRepository()
            ..rescheduleErrorToThrow = conflictFixture();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => bookings),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
              authProvider.overrideWith(() => _RoleAuth(UserRole.client)),
            ],
          );
          unawaited(
            router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
          );
          await tester.pumpAndSettle();
          await warmAuth(tester);

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('client-booking-conflict-dialog')),
            findsOneWidget,
          );

          bookings.rescheduleErrorToThrow = null;
          await tester.tap(
            find.byKey(const Key('client-booking-conflict-proceed')),
          );
          await tester.pumpAndSettle();

          expect(find.byType(BookingSuccessScreen), findsOneWidget);
          expect(
            bookings.rescheduleCalls,
            hasLength(2),
            reason:
                'the first (rejected) attempt PLUS the confirmed resubmit — '
                'never a third call',
          );
          expect(
            bookings.rescheduleAllowClientOverlapCalls,
            <bool>[false, true],
            reason:
                'the FIRST attempt must never set the flag; the resubmit '
                'triggered by "Все одно записатись" must carry '
                'allowClientOverlap: true',
          );
        },
      );

      testWidgets(
        'client-reschedule (whole booking): dialog dismiss shows no banner '
        'and submits nothing further',
        (tester) async {
          final bookings = _RecordingRescheduleRepository()
            ..rescheduleErrorToThrow = conflictFixture();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => bookings),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
              authProvider.overrideWith(() => _RoleAuth(UserRole.client)),
            ],
          );
          unawaited(
            router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
          );
          await tester.pumpAndSettle();
          await warmAuth(tester);

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(const Key('client-booking-conflict-dismiss')),
          );
          await tester.pumpAndSettle();

          expect(find.byType(BookingSuccessScreen), findsNothing);
          expect(
            find.byKey(const Key('booking-confirm-submit-error')),
            findsNothing,
            reason: 'a dismissed conflict dialog must show no error banner',
          );
          expect(
            bookings.rescheduleCalls,
            hasLength(1),
            reason: 'a dismiss must not trigger any resubmit',
          );
        },
      );

      // Security HIGH (2026-11-14): the provider copy is WINDOW-ONLY. Run
      // against a stale backend that still sends the other booking's
      // service/master AND the fixed backend that omits them (null).
      for (final (String shape, ClientBookingConflictFailure Function() make)
          in <(String, ClientBookingConflictFailure Function())>[
            ('names sent', conflictFixture),
            (
              'names omitted',
              () => ClientBookingConflictFailure(
                startsAt: _kStartAt,
                endsAt: _kStartAt.add(const Duration(minutes: 45)),
              ),
            ),
          ]) {
        testWidgets(
          'PROVIDER-initiated reschedule ($shape): a ClientBookingConflictFailure '
          'RETHROWS to the generic banner — the dialog never opens',
          (tester) async {
            final bookings = _RecordingRescheduleRepository()
              ..rescheduleErrorToThrow = make();
            final router = _router();
            await tester.pumpRoutedApp(
              router,
              overrides: <Object>[
                bookingRepositoryProvider.overrideWith((_) => bookings),
                publicMasterProfileProvider(_kMaster.id).overrideWith(
                  (ref) => (_kMaster, const <MasterService>[_kService]),
                ),
                // INDEPENDENT_MASTER — the provider side of the booking.
                authProvider.overrideWith(_StubAuth.new),
                // The window shows the year of another year (778 D1).
                clockProvider.overrideWithValue(() => _kStartAt),
              ],
            );
            unawaited(
              router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
            );
            await tester.pumpAndSettle();
            await warmAuth(tester);

            await tester.tap(
              find.byKey(const Key('booking-confirm-submit-cta')),
            );
            await tester.pumpAndSettle();

            expect(
              find.byKey(const Key('booking-confirm-submit-error')),
              findsOneWidget,
              reason:
                  'a PROVIDER cannot waive the CLIENT\'s own-overlap check on '
                  'their behalf — the backend still 409s regardless, so this '
                  'must fall through to the generic banner',
            );
            // Provider-perspective, WINDOW-ONLY copy (2026-11-14): «У клієнта
            // вже є запис на цей час: {window}» — never the client-voice «У вас
            // вже є запис…», and never the other booking's service/master.
            final l10n = AppLocalizations.of(
              tester.element(find.byType(BookingConfirmScreen)),
            );
            final String expected = l10n.bookingErrClientConflictProvider(
              formatBookingWindow(
                _kStartAt,
                _kStartAt.add(const Duration(minutes: 45)),
                now: _kStartAt,
              ),
            );
            expect(find.text(expected), findsOneWidget);
            // i18n-finder-ok: fixture service/master names must be absent.
            expect(find.textContaining('Стрижка'), findsNothing);
            // i18n-finder-ok: fixture service/master names must be absent.
            expect(find.textContaining('Ірина Бондар'), findsNothing);
            expect(
              find.byKey(const Key('client-booking-conflict-dialog')),
              findsNothing,
            );
            expect(
              bookings.rescheduleCalls,
              hasLength(1),
              reason: 'no dialog means no resubmit is ever offered',
            );
          },
        );
      }

      // THE ROLE-SIGNAL FIX — mobile-qa (2026-08-26). `_submit` used to
      // derive `isProviderReschedule` from `widget.args.hideMasterIdentity`
      // (a presentation flag with a SECOND, role-unrelated producer —
      // `walk_in_service_step_screen.dart:129` hardcodes it `true` by flow
      // construction, no role involved) and now reads
      // `bookingViewerRoleProvider` instead. This fixture pairs a CLIENT
      // session with `hideMasterIdentity: true` — a combination production
      // never mints for a client, but which is EXACTLY what proves which
      // signal the branch actually reads: under the OLD flag-based
      // derivation this would have rethrown straight to the banner for a
      // client who should see the dialog.
      testWidgets(
        'a CLIENT session with hideMasterIdentity: true STILL opens the '
        'conflict dialog — proves isProviderReschedule reads the ROLE '
        'provider, not widget.args.hideMasterIdentity',
        (tester) async {
          final bookings = _RecordingRescheduleRepository()
            ..rescheduleErrorToThrow = conflictFixture();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => bookings),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
              authProvider.overrideWith(() => _RoleAuth(UserRole.client)),
            ],
          );
          unawaited(
            router.push(
              RouteNames.bookingConfirm,
              extra: _rescheduleArgsClientHiddenIdentity(),
            ),
          );
          await tester.pumpAndSettle();
          await warmAuth(tester);

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('client-booking-conflict-dialog')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('booking-confirm-submit-error')),
            findsNothing,
          );
        },
      );

      testWidgets(
        'per-item VISIT reschedule (CLIENT): dialog "proceed" resubmits '
        'with allowClientOverlap: true and reaches success',
        (tester) async {
          final appointments = _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
            rescheduleItemErrorToThrow: conflictFixture(),
          );
          final bookings = _RecordingRescheduleRepository();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              appointmentRepositoryProvider.overrideWith((_) => appointments),
              bookingRepositoryProvider.overrideWith((_) => bookings),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
              authProvider.overrideWith(() => _RoleAuth(UserRole.client)),
            ],
          );
          unawaited(
            router.push(
              RouteNames.bookingConfirm,
              extra: _appointmentItemRescheduleArgs(),
            ),
          );
          await tester.pumpAndSettle();
          await warmAuth(tester);

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('client-booking-conflict-dialog')),
            findsOneWidget,
          );

          appointments.rescheduleItemErrorToThrow = null;
          await tester.tap(
            find.byKey(const Key('client-booking-conflict-proceed')),
          );
          await tester.pumpAndSettle();

          expect(find.byType(BookingSuccessScreen), findsOneWidget);
          expect(
            appointments.rescheduleItemAllowClientOverlapCalls,
            <bool>[false, true],
            reason:
                'the FIRST attempt must never set the flag; the resubmit '
                'must carry allowClientOverlap: true',
          );
        },
      );
    });

    // «Додати в календар» removal on WALK-IN RESCHEDULE (2026-08-21) — an
    // END-TO-END pin, driven through the REAL `_submit` (not a hand-built
    // `BookingSuccessArgs`, which `booking_success_walkin_test.dart` already
    // covers but which never exercises this line). Confirms the
    // `rescheduleTargetIsWalkIn` OR-gate in `_submit`'s `BookingSuccessArgs`
    // construction actually wires up end to end.
    group('rescheduleTargetIsWalkIn end-to-end (calendar-button fix)', () {
      testWidgets(
        'should_hideCalendarButton_when_rescheduleTargetIsWalkInTrue — a '
        'real reschedule submit of a walk-in-target booking hides the '
        'terminal calendar button',
        (tester) async {
          final fake = _RecordingRescheduleRepository();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => fake),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
            ],
          );
          unawaited(
            router.push(
              RouteNames.bookingConfirm,
              extra: _rescheduleArgsWalkInTarget(),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(find.byType(BookingSuccessScreen), findsOneWidget);
          expect(
            find.byKey(const Key('booking-success-add-calendar')),
            findsNothing,
          );
        },
      );

      testWidgets('REGRESSION GUARD — should_keepCalendarButton_when_'
          'rescheduleTargetIsWalkInFalse — an ordinary (real client) reschedule '
          'submit STILL SHOWS the terminal calendar button', (tester) async {
        final fake = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWith((_) => fake),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
          ],
        );
        unawaited(
          router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(find.byType(BookingSuccessScreen), findsOneWidget);
        expect(
          find.byKey(const Key('booking-success-add-calendar')),
          findsOneWidget,
        );
      });
    });

    // Audit-fix cycle 3 (FIX 1, 2026-08-21) — the walk-in GUEST identity
    // card — `BookingClientStrip.walkIn` since 2026-11-25 (was the retired
    // `GuestIdentityCard`), the same card the done screen shows — same key
    // naming convention (`booking-confirm-guest-card` mirrors
    // `booking-success-guest-card`), same `masterCreateBookingGuestLabel`.
    group('guest identity card (audit-fix cycle 3, FIX 1)', () {
      testWidgets(
        'should_showGuestCard_when_guestNonNull — walk-in confirm echoes the '
        'guest name+phone',
        (tester) async {
          final fake = _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
          );
          await pump(tester, fake, args: _walkInConfirmArgs());

          final l10n = AppLocalizations.of(
            tester.element(find.byType(BookingConfirmScreen)),
          );
          expect(
            find.byKey(const Key('booking-confirm-guest-card')),
            findsOneWidget,
          );
          expect(find.text(l10n.masterCreateBookingGuestLabel), findsOneWidget);
          // i18n-finder-ok: guest name/phone are fixture data (_kGuest), not
          // localized copy.
          expect(find.text('Іван Петренко'), findsOneWidget);
          expect(find.text('+380501234567'), findsOneWidget);
        },
      );

      testWidgets(
        'should_hideGuestCard_when_clientCreatePath — the CLIENT path is '
        'completely unaffected',
        (tester) async {
          final fake = _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
          );
          await pump(tester, fake);

          expect(
            find.byKey(const Key('booking-confirm-guest-card')),
            findsNothing,
          );
        },
      );

      testWidgets(
        'should_hideGuestCard_when_reschedulePath — a plain reschedule seed '
        'never carries a guest',
        (tester) async {
          final fake = _RecordingRescheduleRepository();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => fake),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
            ],
          );
          unawaited(
            router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('booking-confirm-guest-card')),
            findsNothing,
          );
        },
      );
    });

    // 2026-11-25 (BOOK-79/80) — the walk-in review card is the shared
    // `BookingClientStrip.walkIn`: a picked client's photo + ★, and the
    // monogram + «—» once the typed identity diverged from the pick
    // (`walkInGuestFrom`, the composition the guest step routes on).
    group('walk-in client strip — picked vs typed (2026-11-25)', () {
      const ClientPrefill picked = ClientPrefill(
        firstName: _kPickedFirst,
        lastName: _kPickedLast,
        phone: _kPickedPhone,
        avatarUrl: _kPickedAvatar,
        rating: _kPickedRating,
        ratingCount: _kPickedRatingCount,
      );
      final Finder card = find.byKey(const Key('booking-confirm-guest-card'));
      Finder inReadout(String text) => find.descendant(
        of: find.descendant(
          of: card,
          matching: find.byType(MasterRatingReadout),
        ),
        matching: find.text(text),
      );

      setUp(() {
        MediaConfig.debugAllowedHosts = <String>{'media.test'};
        debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      });
      tearDown(() {
        debugMediaCacheManager = null;
        MediaConfig.debugAllowedHosts = null;
      });

      testWidgets('a picked client shows its photo and ★ rating', (
        tester,
      ) async {
        final WalkInGuest guest = walkInGuestFrom(
          firstName: _kPickedFirst,
          lastName: _kPickedLast,
          phone: _kPickedPhone,
          picked: picked,
        );
        await pump(
          tester,
          _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
          ),
          args: _confirmArgs(guest: guest, hideMasterIdentity: true),
        );

        expect(tester.widget(card), isA<BookingClientStrip>());
        expect(renderedImageUrls(tester, within: card), <String>[
          _kPickedAvatar,
        ]);
        expect(inReadout(ratingText(_kPickedRating, 'uk')), findsOneWidget);
        expect(inReadout('($_kPickedRatingCount)'), findsOneWidget);
      });

      testWidgets('a typed phone that diverged from the pick shows initials '
          'and «—», no photo', (tester) async {
        final WalkInGuest guest = walkInGuestFrom(
          firstName: _kPickedFirst,
          lastName: _kPickedLast,
          phone: _kTypedPhone,
          picked: picked,
        );
        await pump(
          tester,
          _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
          ),
          args: _confirmArgs(guest: guest, hideMasterIdentity: true),
        );

        expect(card, findsOneWidget);
        expect(renderedImageUrls(tester, within: card), isEmpty);
        expect(
          find.descendant(of: card, matching: find.text(_kPickedInitials)),
          findsOneWidget,
        );
        expect(inReadout(MasterStrip.noRatingLabel), findsOneWidget);
        expect(inReadout(ratingText(_kPickedRating, 'uk')), findsNothing);
      });
    });

    // mobile-qa (client-identity parity, 2026-08-22) — the RESCHEDULE-path
    // counterpart of the guest-identity-card group above. REUSE-FIRST: same
    // client card (`BookingClientStrip`, 2026-11-14), same
    // key-naming convention (`booking-confirm-client-card` mirrors
    // `booking-confirm-guest-card`). Mutually exclusive with the guest card
    // on THIS screen — `_ConfirmBody`'s `if (guest != null) ... else if
    // (rescheduleClientName != null)` — unlike the success screen's two
    // independent `if`s (see `booking_success_walkin_test.dart`'s own
    // group), so no "both cards" probe is meaningful here.
    group('client identity card (client-identity parity, 2026-08-22)', () {
      testWidgets('should_showClientCard_when_rescheduleClientNameNonNull — a '
          'PROVIDER rescheduling a real client\'s booking echoes the client '
          'name in the same visual slot the walk-in guest card occupies', (
        tester,
      ) async {
        final fake = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWith((_) => fake),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
          ],
        );
        unawaited(
          router.push(
            RouteNames.bookingConfirm,
            extra: _rescheduleArgsWithClientName(phone: '+380671112233'),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(BookingConfirmScreen)),
        );
        expect(
          find.byKey(const Key('booking-confirm-client-card')),
          findsOneWidget,
        );
        expect(find.text(l10n.bookingClientLabel), findsOneWidget);
        // i18n-finder-ok: client name/phone are fixture data, not
        // localized copy.
        expect(find.text('Марта Дяченко'), findsOneWidget);
        expect(
          find.text('+380671112233'),
          findsNothing,
          reason:
              'the reschedule client card carries no phone line (security '
              'LOW, 2026-11-14) — production never seeds one either',
        );
        // The walk-in guest card slot stays empty — mutually exclusive.
        expect(
          find.byKey(const Key('booking-confirm-guest-card')),
          findsNothing,
        );
      });

      testWidgets('should_showClientAvatarAndRating_when_providerReschedule — '
          'the client card is the SAME BookingClientStrip «Деталі запису» '
          'uses: monogram avatar fallback + ★ rating readout', (tester) async {
        final fake = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWith((_) => fake),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
          ],
        );
        unawaited(
          router.push(
            RouteNames.bookingConfirm,
            extra: _rescheduleArgsWithClientName().copyWith(
              rescheduleClientInitials: 'МД',
              rescheduleClientRating: 4.6,
              rescheduleClientReviewCount: 7,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder card = find.byKey(
          const Key('booking-confirm-client-card'),
        );
        expect(card, findsOneWidget);
        expect(tester.widget(card), isA<BookingClientStrip>());
        expect(
          // i18n-finder-ok: fixture initials, locale-invariant data.
          find.descendant(of: card, matching: find.text('МД')),
          findsOneWidget,
        );
        final Finder readout = find.descendant(
          of: card,
          matching: find.byType(MasterRatingReadout),
        );
        expect(readout, findsOneWidget);
        expect(
          find.descendant(of: readout, matching: find.text('4,6')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: readout, matching: find.text('(7)')),
          findsOneWidget,
        );
      });

      testWidgets('should_showNoQualifierButRating_when_walkInTarget — '
          'a walk-in client shows its phone-keyed ★ (CLI-101)', (tester) async {
        final fake = _RecordingRescheduleRepository();
        final router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            bookingRepositoryProvider.overrideWith((_) => fake),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
          ],
        );
        unawaited(
          router.push(
            RouteNames.bookingConfirm,
            extra: _rescheduleArgsWithClientName().copyWith(
              rescheduleTargetIsWalkIn: true,
              rescheduleClientInitials: 'МД',
              rescheduleClientRating: 4.6,
              rescheduleClientReviewCount: 2,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder card = find.byKey(
          const Key('booking-confirm-client-card'),
        );
        expect(card, findsOneWidget);
        expect(
          find.descendant(
            of: card,
            // i18n-finder-ok: asserts the removed UA copy never renders
            matching: find.text('Запис за посиланням'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: card, matching: find.text('4,6')),
          findsOneWidget,
        );
      });

      testWidgets('should_hideClientCard_when_clientCreatePath — the ordinary '
          'client-create path is completely unaffected', (tester) async {
        final fake = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        await pump(tester, fake);

        expect(
          find.byKey(const Key('booking-confirm-client-card')),
          findsNothing,
        );
      });

      testWidgets(
        'should_hideClientCard_when_rescheduleClientNameNull — THE GATE '
        'THIS CHANGE RESTS ON: a CLIENT rescheduling their OWN booking (or '
        'any plain reschedule where rescheduleClientName was never '
        'populated) never renders the client card',
        (tester) async {
          final fake = _RecordingRescheduleRepository();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => fake),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
            ],
          );
          unawaited(
            router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('booking-confirm-client-card')),
            findsNothing,
          );
        },
      );

      testWidgets(
        'should_forwardRescheduleClientNameOntoSuccessArgs_when_submitted — '
        'the confirm screen forwards rescheduleClientName/-Phone unchanged '
        'onto BookingSuccessArgs so the done screen can render its own '
        'copy of the card',
        (tester) async {
          final fake = _RecordingRescheduleRepository();
          final router = _router();
          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              bookingRepositoryProvider.overrideWith((_) => fake),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
            ],
          );
          unawaited(
            router.push(
              RouteNames.bookingConfirm,
              extra: _rescheduleArgsWithClientName(phone: '+380671112233'),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(find.byType(BookingSuccessScreen), findsOneWidget);
          final l10n = AppLocalizations.of(
            tester.element(find.byType(BookingSuccessScreen)),
          );
          expect(
            find.byKey(const Key('booking-success-client-card')),
            findsOneWidget,
          );
          expect(find.text(l10n.bookingClientLabel), findsOneWidget);
          // i18n-finder-ok: client name/phone are fixture data, not
          // localized copy.
          expect(find.text('Марта Дяченко'), findsOneWidget);
          expect(
            find.text('+380671112233'),
            findsNothing,
            reason:
                'the reschedule client card carries no phone line (security '
                'LOW, 2026-11-14) — production never seeds one either',
          );
        },
      );
    });

    // Phase 262 — the FOURTH `_submit` branch: the walk-in guest visit.
    // Branch order is safety-critical (HARD CONSTRAINT 3): per-item visit
    // reschedule → per-booking reschedule → walk-in guest → client create,
    // with the walk-in arm an `else if` of the reschedule `if` so it can
    // NEVER pre-empt either reschedule mode. Cases 1/2 below pin that
    // precedence directly, including the case where a walk-in-shaped arg
    // ALSO carries a reschedule id (reschedule must win).
    //
    // Phase 262 D5 (user-locked narrowing) — the screen-owned double-submit
    // guard (`_submitting`) is scoped to ONLY the walk-in branch; the
    // client-create path is approved/retested and must not change
    // behaviour. `should_notAddScreenOwnedGuard_when_clientCreatePath`
    // below pins that the client path still fires TWO calls on a
    // no-pump double tap — i.e. it is UNCHANGED, not fixed.
    group('walk-in submit branch (phase-262)', () {
      Future<GoRouter> pumpConfirm(
        WidgetTester tester,
        BookingConfirmArgs args, {
        required _FakeAppointmentRepository appointments,
        required _RecordingRescheduleRepository bookings,
      }) async {
        final GoRouter router = _router();
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            appointmentRepositoryProvider.overrideWith((_) => appointments),
            bookingRepositoryProvider.overrideWith((_) => bookings),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
          ],
        );
        unawaited(router.push(RouteNames.bookingConfirm, extra: args));
        await tester.pumpAndSettle();
        return router;
      }

      testWidgets(
        'should_callPerItemReschedule_when_bothRescheduleIdsAndGuestSet — '
        'reschedule wins at TAP time even when the seed ALSO carries a '
        'walk-in guest',
        (tester) async {
          final appointments = _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
          );
          final bookings = _RecordingRescheduleRepository();
          await pumpConfirm(
            tester,
            _appointmentItemRescheduleArgsWithGuest(),
            appointments: appointments,
            bookings: bookings,
          );

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(appointments.rescheduleItemCalls, hasLength(1));
          expect(bookings.createMasterBookingCalls, isEmpty);
          expect(find.byType(BookingSuccessScreen), findsOneWidget);
        },
      );

      testWidgets(
        'should_callPlainReschedule_when_rescheduleIdAndGuestSet — plain '
        'reschedule wins at TAP time even when the seed ALSO carries a '
        'walk-in guest',
        (tester) async {
          final appointments = _FakeAppointmentRepository();
          final bookings = _RecordingRescheduleRepository();
          await pumpConfirm(
            tester,
            _rescheduleArgsWithGuest(),
            appointments: appointments,
            bookings: bookings,
          );

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(bookings.rescheduleCalls, hasLength(1));
          expect(bookings.createMasterBookingCalls, isEmpty);
          expect(find.byType(BookingSuccessScreen), findsOneWidget);
        },
      );

      testWidgets(
        'should_callCreateMasterBooking_when_guestSetAndNoRescheduleId',
        (tester) async {
          final appointments = _FakeAppointmentRepository();
          final bookings = _RecordingRescheduleRepository();
          await pumpConfirm(
            tester,
            _walkInConfirmArgs(),
            appointments: appointments,
            bookings: bookings,
          );

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(bookings.createMasterBookingCalls, hasLength(1));
          expect(bookings.createMasterBookingCalls.single.$1, _kMaster.id);
          expect(
            appointments.requests,
            isEmpty,
            reason:
                'the walk-in branch must never touch the CLIENT create '
                'endpoint',
          );
          expect(find.byType(BookingSuccessScreen), findsOneWidget);
        },
      );

      testWidgets('should_notCallCreateMasterBooking_when_clientCreatePath', (
        tester,
      ) async {
        final appointments = _FakeAppointmentRepository(
          appointmentToReturn: _appointmentFixture(),
        );
        final bookings = _RecordingRescheduleRepository();
        await pumpConfirm(
          tester,
          _confirmArgs(),
          appointments: appointments,
          bookings: bookings,
        );

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(appointments.requests, hasLength(1));
        expect(bookings.createMasterBookingCalls, isEmpty);
      });

      // Phase 383 (24.1f, decision 2026-10-07) — an owner booking their OWN
      // master row through this walk-in branch lands on the salon «Записи»
      // board too, so the board's dot set must drop. The owner is in master
      // mode (board not the selected salon tab), so the fan-out POSTPONES
      // it onto the salon board refresh gate — observed on the provider
      // container, not on a widget field.
      testWidgets(
        'should_markSalonBoardStale_when_walkInMasterIsSalonAffiliated — '
        'the master\'s salonId reaches the create fan-out',
        (tester) async {
          const String salonId = 'salon-owner-1';
          final appointments = _FakeAppointmentRepository();
          final bookings = _RecordingRescheduleRepository();
          final Master ownerRow = _kMaster.copyWith(
            type: MasterType.salonOwner,
            salonId: salonId,
          );
          await pumpConfirm(
            tester,
            _walkInConfirmArgs().copyWith(
              master: ownerRow,
              returnRoute: RouteNames.ownerMasterBookings,
            ),
            appointments: appointments,
            bookings: bookings,
          );
          final ProviderContainer container = ProviderScope.containerOf(
            tester.element(find.byType(BookingConfirmScreen)),
          );
          expect(
            container.read(salonBoardRefreshGateProvider).isStale(salonId),
            isFalse,
          );

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(bookings.createMasterBookingCalls, hasLength(1));
          expect(bookings.createMasterBookingCalls.single.$1, _kMaster.id);
          expect(
            container.read(salonBoardRefreshGateProvider).isStale(salonId),
            isTrue,
            reason:
                'the salon board dots must refresh for an owner-row walk-in',
          );
          // The owner chain's «Готово» landing rides through to the done
          // screen.
          expect(
            tester
                .widget<BookingSuccessScreen>(find.byType(BookingSuccessScreen))
                .args
                .returnRoute,
            RouteNames.ownerMasterBookings,
          );
        },
      );

      testWidgets(
        'CONTROL: an INDEPENDENT master walk-in (no salonId) touches no salon '
        'board and carries no returnRoute',
        (tester) async {
          final appointments = _FakeAppointmentRepository();
          final bookings = _RecordingRescheduleRepository();
          await pumpConfirm(
            tester,
            _walkInConfirmArgs(),
            appointments: appointments,
            bookings: bookings,
          );
          final ProviderContainer container = ProviderScope.containerOf(
            tester.element(find.byType(BookingConfirmScreen)),
          );

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(bookings.createMasterBookingCalls, hasLength(1));
          final SalonBoardRefreshGate gate = container.read(
            salonBoardRefreshGateProvider,
          );
          expect(gate.isStale('salon-owner-1'), isFalse);
          expect(gate.isStale(''), isFalse);
          expect(
            tester
                .widget<BookingSuccessScreen>(find.byType(BookingSuccessScreen))
                .args
                .returnRoute,
            isNull,
          );
        },
      );

      testWidgets(
        'should_postAllThreeServiceIds_when_walkInSubmits — order-preserving, '
        'never services.first',
        (tester) async {
          final appointments = _FakeAppointmentRepository();
          final bookings = _RecordingRescheduleRepository();
          await pumpConfirm(
            tester,
            _walkInConfirmArgs(
              services: const <MasterService>[
                _kService,
                _kService2,
                _kService3,
              ],
            ),
            appointments: appointments,
            bookings: bookings,
          );

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();

          expect(bookings.createMasterBookingCalls, hasLength(1));
          final CreateMasterBookingRequest sent =
              bookings.createMasterBookingCalls.single.$2;
          expect(sent.masterServiceIds, <String>[
            _kService.id,
            _kService2.id,
            _kService3.id,
          ]);
          expect(sent.guest, _kGuest);
        },
      );

      testWidgets(
        'should_submitOnce_when_ctaDoubleTapped_onWalkInPath — two taps with '
        'NO pump between them issue exactly ONE createMasterBooking call',
        (tester) async {
          final appointments = _FakeAppointmentRepository();
          final bookings = _RecordingRescheduleRepository();
          await pumpConfirm(
            tester,
            _walkInConfirmArgs(),
            appointments: appointments,
            bookings: bookings,
          );

          final Finder cta = find.byKey(
            const Key('booking-confirm-submit-cta'),
          );
          await tester.tap(cta);
          await tester.tap(cta);
          await tester.pumpAndSettle();

          expect(bookings.createMasterBookingCalls, hasLength(1));
          expect(find.byType(BookingSuccessScreen), findsOneWidget);
        },
      );

      testWidgets(
        'should_notAddScreenOwnedGuard_when_clientCreatePath — user-locked '
        '(phase-262 D5): the client path has NO screen-owned guard, so two '
        'taps dispatched in ONE synchronous burst (no frame, no microtask '
        'between them) fire TWO createAppointment calls — both carrying the '
        'SAME idempotency key, which is the real guarantee (server dedupes)',
        (tester) async {
          final appointments = _FakeAppointmentRepository(
            appointmentToReturn: _appointmentFixture(),
          );
          final bookings = _RecordingRescheduleRepository();
          await pumpConfirm(
            tester,
            _confirmArgs(),
            appointments: appointments,
            bookings: bookings,
          );

          // A same-frame burst, NOT two `await tester.tap`s: an awaited tap
          // lets the first submit's microtask-resolved fake COMPLETE before
          // the second tap lands, so it reads 2 even with a guard on this
          // path. Only a synchronous burst sees a same-frame guard (pattern
          // from `integration_test/tap_reentrancy_flow_test.dart`).
          final Offset centre = tester.getCenter(
            find.byKey(const Key('booking-confirm-submit-cta')),
          );
          for (int i = 0; i < 2; i++) {
            tester.binding.handlePointerEventForSource(
              PointerDownEvent(pointer: 70000 + i, position: centre),
              source: TestBindingEventSource.test,
            );
            tester.binding.handlePointerEventForSource(
              PointerUpEvent(pointer: 70000 + i, position: centre),
              source: TestBindingEventSource.test,
            );
          }
          await tester.pumpAndSettle();

          expect(
            appointments.requests,
            hasLength(2),
            reason:
                'pins the ABSENCE of a screen-owned guard on the client '
                'path — the user locked this behaviour as unchanged (D5); '
                'if this ever drops to 1, a guard leaked onto the client path',
          );
          expect(
            appointments.requests
                .map((CreateAppointmentRequest r) => r.idempotencyKey)
                .toSet(),
            <String>{_kIdemKey},
            reason:
                'one confirm screen = one idempotency key: every POST of a '
                'burst must carry it so the server dedupes them',
          );
        },
      );

      testWidgets(
        'should_reEnableCta_when_submitFails — the walk-in guard clears on '
        'the error path so a retry after a failure is possible',
        (tester) async {
          final appointments = _FakeAppointmentRepository();
          final bookings = _RecordingRescheduleRepository()
            ..createMasterBookingErrorToThrow = const NetworkFailure();
          await pumpConfirm(
            tester,
            _walkInConfirmArgs(),
            appointments: appointments,
            bookings: bookings,
          );

          final Finder cta = find.byKey(
            const Key('booking-confirm-submit-cta'),
          );
          await tester.tap(cta);
          await tester.pumpAndSettle();

          expect(bookings.createMasterBookingCalls, hasLength(1));
          expect(find.byType(BookingConfirmScreen), findsOneWidget);

          bookings.createMasterBookingErrorToThrow = null;
          await tester.tap(cta);
          await tester.pumpAndSettle();

          expect(
            bookings.createMasterBookingCalls,
            hasLength(2),
            reason:
                'a second tap after the failure must reach the notifier '
                'again — the guard must have cleared on the error path',
          );
          expect(find.byType(BookingSuccessScreen), findsOneWidget);
        },
      );

      testWidgets('should_showDuplicateCopy_when_walkInSubmitReturns409', (
        tester,
      ) async {
        final appointments = _FakeAppointmentRepository();
        final bookings = _RecordingRescheduleRepository()
          ..createMasterBookingErrorToThrow =
              const MasterBookingDuplicateFailure();
        await pumpConfirm(
          tester,
          _walkInConfirmArgs(),
          appointments: appointments,
          bookings: bookings,
        );

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        final BuildContext ctx = tester.element(
          find.byType(BookingConfirmScreen),
        );
        expect(
          find.text(AppLocalizations.of(ctx).errMasterBookingDuplicate),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('booking-confirm-duplicate-refresh')),
          findsOneWidget,
        );
      });

      testWidgets(
        'should_popToTimeScreen_when_duplicateRefreshTapped — «Оновити» pops '
        'back to the real SlotTimeScreen already on the stack (page TYPE '
        'pin, not path)',
        (tester) async {
          final BookingSlot slot = BookingSlot(
            // future-date-ok: fixed slot fixture; twin of _kStartAt's rationale
            startAt: DateTime.utc(2026, 7, 20, 7),
            // future-date-ok: fixed slot fixture; twin of _kStartAt's rationale
            endAt: DateTime.utc(2026, 7, 20, 8),
            available: true,
          );
          final fakeSlots = _FakeChainSlotRepository(<BookingSlot>[slot]);
          final bookings = _RecordingRescheduleRepository()
            ..createMasterBookingErrorToThrow =
                const MasterBookingDuplicateFailure();
          final router = _slotToConfirmRouter();
          final args = BookingSlotPickerArgs(
            masterId: _kMaster.id,
            master: _kMaster,
            services: const <MasterService>[_kService],
            guest: _kGuest,
            hideMasterIdentity: true,
          );

          await tester.pumpRoutedApp(
            router,
            overrides: <Object>[
              clockProvider.overrideWithValue(_pinnedClock),
              slotRepositoryProvider.overrideWith((_) => fakeSlots),
              bookingRepositoryProvider.overrideWith((_) => bookings),
              publicMasterProfileProvider(_kMaster.id).overrideWith(
                (ref) => (_kMaster, const <MasterService>[_kService]),
              ),
            ],
          );
          unawaited(router.push(RouteNames.bookingSlots, extra: args));
          await tester.pumpAndSettle();

          final DateTime today = kyivToday(_pinnedClock);
          await tester.tapCalendarDay(today.day);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('booking-summary-cta')));
          await tester.pumpAndSettle();

          expect(find.byType(SlotTimeScreen), findsOneWidget);
          final Finder availableChip = find.byWidgetPredicate(
            (Widget w) => w is SlotChip && w.available,
          );
          expect(availableChip, findsOneWidget);
          await tester.tap(availableChip);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('booking-summary-cta')));
          await tester.pumpAndSettle();

          expect(find.byType(BookingConfirmScreen), findsOneWidget);

          await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('booking-confirm-duplicate-refresh')),
            findsOneWidget,
          );

          await tester.tap(
            find.byKey(const Key('booking-confirm-duplicate-refresh')),
          );
          await tester.pumpAndSettle();

          expect(find.byType(SlotTimeScreen), findsOneWidget);
          expect(find.byType(BookingConfirmScreen), findsNothing);
        },
      );
    });
  });

  group('BookingSuccessScreen', () {
    BookingSuccessArgs successArgs() => BookingSuccessArgs(
      master: _kMaster,
      services: const <MasterService>[_kService],
      startAt: _kStartAt,
    );

    Future<GoRouter> pump(WidgetTester tester) async {
      final GoRouter router = _router();
      await tester.pumpRoutedApp(router);
      router.go(RouteNames.bookingSuccess, extra: successArgs());
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('renders the recap WITHOUT the master card', (tester) async {
      await pump(tester);

      final l10n = AppLocalizations.of(
        tester.element(find.byType(BookingSuccessScreen)),
      );
      expect(find.text(l10n.bookingSuccessTitle), findsOneWidget);
      // i18n-finder-ok: service name is fixture data (_kService).
      expect(find.text('Манікюр з покриттям'), findsOneWidget);
      // No master identity card on the success recap.
      // i18n-finder-ok: master name is fixture data (_kMaster).
      expect(find.text('Олена Ковальчук'), findsNothing);
      expect(find.byType(MasterStrip), findsNothing);
    });

    testWidgets('renders the real Lottie success badge, and the frameBuilder '
        'placeholder path does not crash before the composition loads', (
      tester,
    ) async {
      final GoRouter router = _router();
      await tester.pumpRoutedApp(router);
      router.go(RouteNames.bookingSuccess, extra: successArgs());
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(BookingSuccessScreen), findsOneWidget);

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Lottie), findsOneWidget);
      expect(tester.getSize(find.byType(Lottie)), const Size(80, 80));
    });

    testWidgets(
      "BookingSummaryCards' showBorder and compactText are wired to true on "
      'the success screen',
      (tester) async {
        await pump(tester);

        final BookingSummaryCards cards = tester.widget<BookingSummaryCards>(
          find.byType(BookingSummaryCards),
        );
        expect(cards.showBorder, isTrue);
        expect(cards.compactText, isTrue);
      },
    );

    // Copy regression (fix/booking-success-copy): every booking is created
    // CONFIRMED (auto-approved) and notifications are dark until release, so
    // the subline must state the booking IS confirmed — never that the master
    // "will confirm" it, and never promise a notification.
    testWidgets(
      'subline says the booking is confirmed — no pending-confirmation or '
      'notification promise',
      (tester) async {
        await pump(tester);

        final l10n = AppLocalizations.of(
          tester.element(find.byType(BookingSuccessScreen)),
        );
        expect(find.text(l10n.bookingSuccessSubline), findsOneWidget);
        // i18n-finder-ok: negative regression probes for the retired copy.
        expect(find.textContaining('підтвердить'), findsNothing);
        // i18n-finder-ok: negative regression probe for the retired copy.
        expect(find.textContaining('Сповіщення'), findsNothing);
        // i18n-finder-ok: positive probe for the confirmed-state wording.
        expect(find.textContaining('підтверджено'), findsOneWidget);
        expect(l10n.bookingSuccessSubline, contains(l10n.clientNavBookings));
      },
    );

    testWidgets('subline text renders at fontSize: 11', (tester) async {
      await pump(tester);

      final l10n = AppLocalizations.of(
        tester.element(find.byType(BookingSuccessScreen)),
      );
      final Text subline = tester.widget<Text>(
        find.text(l10n.bookingSuccessSubline),
      );
      expect(subline.style?.fontSize, 11.0);
    });

    testWidgets(
      'lottie controller duration is stretched to 1.4x the raw composition '
      'duration',
      (tester) async {
        await pump(tester);

        final Lottie lottie = tester.widget<Lottie>(find.byType(Lottie));
        final AnimationController? actualController =
            lottie.controller as AnimationController?;
        final Duration? actualDuration = actualController?.duration;
        expect(actualDuration, isNotNull);

        final String? raw = await tester.runAsync(
          () => File('assets/lottie/success.json').readAsString(),
        );
        expect(raw, isNotNull);
        final Map<String, dynamic> json =
            jsonDecode(raw!) as Map<String, dynamic>;
        final double frameRate = (json['fr'] as num).toDouble();
        final double inPoint = (json['ip'] as num).toDouble();
        final double outPoint = (json['op'] as num).toDouble();
        final double rawDurationMs = (outPoint - inPoint) / frameRate * 1000;
        final double expectedStretchedMs = rawDurationMs * 1.4;

        expect(
          actualDuration!.inMicroseconds / 1000,
          closeTo(expectedStretchedMs, 5),
        );
        expect(
          (actualDuration.inMicroseconds / 1000 - rawDurationMs).abs(),
          greaterThan(100),
        );
      },
    );

    testWidgets('blocks back navigation (PopScope canPop: false)', (
      tester,
    ) async {
      await pump(tester);

      final PopScope popScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(popScope.canPop, isFalse);
    });

    testWidgets(
      '«Мої записи» CTA was removed — «На головну» is the sole pinned CTA',
      (tester) async {
        await pump(tester);

        expect(
          find.byKey(const Key('booking-success-my-bookings-cta')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('booking-success-home-cta')),
          findsOneWidget,
        );
      },
    );

    // ── «На головну» — the landing is resolved from the SESSION ROLE. ───────
    //
    // Phase 27.2 follow-up. This CTA used to be a hard-coded
    // `context.go(RouteNames.clientHome)`, which was invisible while the
    // success screen was CLIENT-only — but the same screen is now the last
    // step of a PROVIDER reschedule, so a hard-coded client landing would
    // strand an INDEPENDENT_MASTER inside the CLIENT shell. All three branches
    // of the new expression are pinned below; the pre-existing test (now the
    // first of the three) was covering only the no-session FALLBACK, since
    // this group's `pump` installs no `authProvider` override at all — under
    // the real notifier the session never resolves in a widget test, so
    // `.value` is null and the `clientHome` it asserted came from the `else`
    // arm, not from a CLIENT session. That is worth keeping as its own case,
    // but it is not the CLIENT case, and it could never have caught the
    // provider bug.
    Future<GoRouter> pumpAs(WidgetTester tester, UserRole role) async {
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[authProvider.overrideWith(() => _RoleAuth(role))],
      );
      router.go(RouteNames.bookingSuccess, extra: successArgs());
      await tester.pumpAndSettle();

      // PRE-WARM the session. Nothing on `BookingSuccessScreen` WATCHES
      // `authProvider` — the CTA `ref.read`s it in its `onPressed` — so
      // without this the provider is still un-built at tap time, resolves as
      // `AsyncLoading`, and `.value` is null. Every role would then take the
      // `clientHome` fallback arm and the master case below could never fail.
      // (Discovered by this very test going red on `/home`: the pre-existing
      // «На головну» case had exactly this shape.) `authProvider` is resolved
      // long before this screen in the real app, so pre-warming restores the
      // production precondition rather than papering over it.
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(BookingSuccessScreen)),
        listen: false,
      );
      await container.read(authProvider.future);
      await tester.pumpAndSettle();
      expect(container.read(authProvider).value, isA<Authenticated>());
      return router;
    }

    testWidgets('«На головну» falls back to /home when no session resolved', (
      tester,
    ) async {
      final router = await pump(tester);

      // Pin the PRECONDITION, so this stays the fallback case even if a
      // default auth override is ever added to `pumpRoutedApp`.
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(BookingSuccessScreen)),
        listen: false,
      );
      expect(
        container.read(authProvider).value,
        isNull,
        reason:
            'this case exercises the unauthenticated ELSE arm — see the CLIENT '
            'case below for the resolved-session one',
      );

      await tester.tap(find.byKey(const Key('booking-success-home-cta')));
      await tester.pumpAndSettle();

      expect(locationOf(router), equals(RouteNames.clientHome));
    });

    testWidgets('«На головну» navigates a CLIENT session to /home', (
      tester,
    ) async {
      final router = await pumpAs(tester, UserRole.client);

      await tester.tap(find.byKey(const Key('booking-success-home-cta')));
      await tester.pumpAndSettle();

      expect(locationOf(router), equals(RouteNames.clientHome));
    });

    testWidgets(
      '«На головну» navigates an INDEPENDENT_MASTER session to /master/profile '
      '— a provider that just rescheduled must NOT land in the CLIENT shell',
      (tester) async {
        final router = await pumpAs(tester, UserRole.independentMaster);

        await tester.tap(find.byKey(const Key('booking-success-home-cta')));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals(RouteNames.masterProfile));
        expect(
          locationOf(router),
          isNot(equals(RouteNames.clientHome)),
          reason:
              'the negative half — a hard-coded clientHome would satisfy the '
              'CLIENT and fallback cases above and still be wrong here',
        );
      },
    );
  });

  // MO-3 — the real Date → Time → Confirm push chain (single-visit): pushing
  // all the way from SlotDateScreen through SlotTimeScreen to the REAL
  // BookingConfirmScreen renders the 3rd Hero leg with no tag-collision error,
  // and MasterStrip lands at the same vertical offset on all three screens.
  group('Date → Time → Confirm real push chain', () {
    testWidgets('pushing from SlotDateScreen through SlotTimeScreen to a REAL '
        'BookingConfirmScreen renders the 3rd Hero leg with no tag-collision '
        'error, and MasterStrip stays at the same vertical offset', (
      tester,
    ) async {
      // 07:00Z / 08:00Z == 10:00 / 11:00 Kyiv (UTC+3, summer DST). UTC-anchored
      // for the same reason as `_kStartAt` above — `SlotTimeScreen` renders
      // these through the Kyiv zone, so a bare local literal would render a
      // different wall-clock on every host.
      final BookingSlot slot = BookingSlot(
        // future-date-ok: fixed slot fixture; twin of _kStartAt's rationale
        startAt: DateTime.utc(2026, 7, 20, 7),
        // future-date-ok: fixed slot fixture; twin of _kStartAt's rationale
        endAt: DateTime.utc(2026, 7, 20, 8),
        available: true,
      );
      final fakeSlots = _FakeChainSlotRepository(<BookingSlot>[slot]);
      const fakeProfile = (_kMaster, <MasterService>[_kService]);
      final router = _slotToConfirmRouter();
      final args = BookingSlotPickerArgs(
        masterId: _kMaster.id,
        master: _kMaster,
        services: const <MasterService>[_kService],
      );

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          clockProvider.overrideWithValue(_pinnedClock),
          slotRepositoryProvider.overrideWith((_) => fakeSlots),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => fakeProfile),
        ],
      );
      unawaited(router.push(RouteNames.bookingSlots, extra: args));
      await tester.pumpAndSettle();

      expect(find.byType(SlotDateScreen), findsOneWidget);
      final double dateOffset = tester
          .getTopLeft(
            find.descendant(
              of: find.byType(SlotDateScreen),
              matching: find.byType(MasterStrip),
            ),
          )
          .dy;

      // mobile-qa (F2 timezone fix) — `SlotDateScreen`'s calendar gates
      // "today" via `kyivToday`, fed from the app's injected clock seam (see
      // `lib/core/time/clock_provider.dart`), not the raw device clock; a
      // bare `DateTime.now()` here disagrees with it for roughly a third of
      // every 24h window (UTC ~21:00-24:00, once Kyiv has already rolled to
      // the next calendar day), taps an already-PAST disabled cell, and
      // fails deterministically. Mirrors the same fix in
      // `slot_picker_test.dart` / `salon_time_screen_test.dart`.
      final DateTime today = kyivToday(_pinnedClock);
      await tester.tapCalendarDay(today.day);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SlotTimeScreen), findsOneWidget);
      final double timeOffset = tester
          .getTopLeft(
            find.descendant(
              of: find.byType(SlotTimeScreen),
              matching: find.byType(MasterStrip),
            ),
          )
          .dy;

      final Finder availableChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && w.available,
      );
      expect(availableChip, findsOneWidget);
      await tester.tap(availableChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(BookingConfirmScreen), findsOneWidget);

      final Finder confirmMasterStrip = find.descendant(
        of: find.byType(BookingConfirmScreen),
        matching: find.byType(MasterStrip),
      );
      expect(confirmMasterStrip, findsOneWidget);
      final double confirmOffset = tester.getTopLeft(confirmMasterStrip).dy;

      expect(confirmOffset, closeTo(timeOffset, 0.5));
      expect(confirmOffset, closeTo(dateOffset, 0.5));
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // 2026-09-19 (mobile-qa re-audit, cycle 2) — the WHOLE-BOOKING arm of the
  // reschedule calendar fan-out.
  // ══════════════════════════════════════════════════════════════════════
  //
  // `invalidateBookingsDayAfterAppointmentItemReschedule` used to sit INSIDE
  // `_submit`'s `if (rescheduleAppointmentId != null)`, so only a track-30.x
  // per-item VISIT reschedule dropped the calendar caches. Cycle 1 ungated it
  // (`booking_confirm_screen.dart:411`) — but nothing pinned the new
  // behaviour: every existing guard in this file drives
  // `_appointmentItemRescheduleArgs()` (appointmentId SET), and
  // `rescheduleSalonId` had ZERO occurrences anywhere under `test/` or
  // `integration_test/`. `client_reschedule_flow_test.dart` genuinely runs
  // this arm but asserts nothing about invalidation, so the ungating was
  // proven only as "does not regress", never as "now invalidates".
  //
  // These two tests are the missing half. Asserted by REFETCH COUNT, like
  // every other invalidation guard here: `ref.invalidate` reloads seamlessly
  // and RETAINS the previous `.value`, so no value-shape assertion could ever
  // fail. A live subscription per member is mandatory — invalidating a member
  // with no listener DROPS it instead of refetching, which would make the
  // distinction unobservable in BOTH directions.
  group('BookingConfirmScreen — whole-booking reschedule calendar fan-out', () {
    const String kMeKey = '@me';
    const String kSalonUnderTest = 'salon-1';
    const String kOtherSalon = 'salon-2';

    Future<
      ({
        _FakeAppointmentRepository appointments,
        _RecordingRescheduleRepository bookings,
        ProviderContainer container,
        Map<String, int> dotFetches,
      })
    >
    pumpArm(
      WidgetTester tester, {
      required String? salonId,
      required AuthNotifier Function() authBuilder,
    }) async {
      final Map<String, int> dotFetches = <String, int>{};
      final appointments = _FakeAppointmentRepository();
      final bookings = _RecordingRescheduleRepository();
      final router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          appointmentRepositoryProvider.overrideWith((_) => appointments),
          bookingRepositoryProvider.overrideWith((_) => bookings),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
          authProvider.overrideWith(authBuilder),
          // Counting closures, never the real bodies: both production
          // providers park a 30-minute keepAlive `Timer` that `flutter_test`
          // fails on at teardown, and counting is the only way to observe a
          // seamless invalidate at all. Mirrors
          // `master_create_booking_notifier_test.dart`'s `countingContainer`.
          bookedDaysProvider.overrideWith((ref) async {
            dotFetches[kMeKey] = (dotFetches[kMeKey] ?? 0) + 1;
            return <DateTime>{};
          }),
          salonBookedDaysProvider.overrideWith((ref, String id) async {
            dotFetches[id] = (dotFetches[id] ?? 0) + 1;
            return <DateTime>{};
          }),
        ],
      );
      unawaited(
        router.push(
          RouteNames.bookingConfirm,
          extra: _wholeBookingRescheduleArgs(salonId: salonId),
        ),
      );
      await tester.pumpAndSettle();

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(BookingConfirmScreen)),
        listen: false,
      );
      // Pre-warm auth BEFORE subscribing to any per-user cache — the day/dot
      // providers `ref.watch` the session id for their session-boundary PII
      // fix, so a subscription taken while auth is still loading refetches a
      // second time on its own and poisons every count below.
      await container.read(authProvider.future);
      return (
        appointments: appointments,
        bookings: bookings,
        container: container,
        dotFetches: dotFetches,
      );
    }

    /// Keeps [sub] live for the whole test and settles [future], so a later
    /// `ref.invalidate` REFETCHES the member rather than dropping it.
    Future<void> warm<T>(
      ProviderSubscription<AsyncValue<T>> sub,
      Future<T> future,
    ) async {
      addTearDown(sub.close);
      await future;
    }

    testWidgets(
      'a WHOLE-BOOKING reschedule (rescheduleAppointmentId == null) started '
      'from a SALON board drops the day list, the master dot set AND THIS '
      'salon\'s dot set — leaving another salon\'s member alone',
      (tester) async {
        final r = await pumpArm(
          tester,
          salonId: kSalonUnderTest,
          authBuilder: _StubAuth.new,
        );
        final ProviderContainer c = r.container;

        // The member `BookingsDiscoveryView._rebuildQuery` actually watches —
        // built through the shared factory, never a hand-written status
        // literal (see the per-item guard above for the drift this avoids).
        final BookingsDayQuery dayListQuery = BookingsDayQuery.dayList(
          day: DateTime(2026, 7, 20),
        );
        await warm(
          c.listen(
            bookingsDayProvider(dayListQuery),
            (_, _) {},
            fireImmediately: true,
          ),
          c.read(bookingsDayProvider(dayListQuery).future),
        );
        await warm(
          c.listen(bookedDaysProvider, (_, _) {}, fireImmediately: true),
          c.read(bookedDaysProvider.future),
        );
        for (final String id in const <String>[kSalonUnderTest, kOtherSalon]) {
          await warm(
            c.listen(
              salonBookedDaysProvider(id),
              (_, _) {},
              fireImmediately: true,
            ),
            c.read(salonBookedDaysProvider(id).future),
          );
        }
        expect(r.bookings.getMyBookingsCalls, 1, reason: 'sanity');
        expect(
          r.dotFetches,
          <String, int>{kMeKey: 1, kSalonUnderTest: 1, kOtherSalon: 1},
          reason: 'sanity: one fetch per live member before the submit',
        );

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        // The arm under test really is the whole-booking one: the plain
        // `PATCH /bookings/{id}/reschedule` ran and the appointment-scoped
        // per-item endpoint never did. Without this pair the test could pass
        // against the OLD, gated code by silently taking the per-item arm.
        expect(r.bookings.rescheduleCalls, hasLength(1));
        expect(r.appointments.rescheduleItemCalls, isEmpty);
        expect(find.byType(BookingSuccessScreen), findsOneWidget);

        await c.read(bookingsDayProvider(dayListQuery).future);
        expect(
          r.bookings.getMyBookingsCalls,
          2,
          reason:
              'the whole-booking arm must drop the day-list member the '
              'board renders from — gated on rescheduleAppointmentId it '
              'kept serving the booking at its OLD slot until the ≤3-day '
              'keepAlive LRU evicted',
        );
        await c.read(bookedDaysProvider.future);
        await c.read(salonBookedDaysProvider(kSalonUnderTest).future);
        await c.read(salonBookedDaysProvider(kOtherSalon).future);
        expect(
          r.dotFetches,
          <String, int>{kMeKey: 2, kSalonUnderTest: 2, kOtherSalon: 1},
          reason:
              'BOTH dot sets must drop on this arm (the master rail was stale '
              'here too, not only the salon board) — and the salon FAMILY KEY '
              'is load-bearing: a wrong-argument invalidate would move '
              'salon-2\'s counter instead',
        );
      },
    );

    testWidgets(
      'the CLIENT path (no rescheduleSalonId) drops the master dot set and '
      'touches NO salon member',
      (tester) async {
        // A genuine CLIENT session, not the provider stub: this arm is
        // reached by a client rescheduling their own booking, and the screen
        // routes on `bookingViewerRoleProvider`, not on an args flag.
        final r = await pumpArm(
          tester,
          salonId: null,
          authBuilder: () => _RoleAuth(UserRole.client),
        );
        final ProviderContainer c = r.container;

        // No `bookingsDayProvider` subscription here on purpose: a client has
        // no day-calendar screen, so those members are never built and their
        // invalidate is a documented no-op. What must still be observable is
        // that the salon member is left ALONE.
        await warm(
          c.listen(bookedDaysProvider, (_, _) {}, fireImmediately: true),
          c.read(bookedDaysProvider.future),
        );
        await warm(
          c.listen(
            salonBookedDaysProvider(kSalonUnderTest),
            (_, _) {},
            fireImmediately: true,
          ),
          c.read(salonBookedDaysProvider(kSalonUnderTest).future),
        );
        expect(r.dotFetches, <String, int>{kMeKey: 1, kSalonUnderTest: 1});

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(r.bookings.rescheduleCalls, hasLength(1));
        expect(r.appointments.rescheduleItemCalls, isEmpty);
        expect(find.byType(BookingSuccessScreen), findsOneWidget);

        await c.read(bookedDaysProvider.future);
        await c.read(salonBookedDaysProvider(kSalonUnderTest).future);
        expect(
          r.dotFetches,
          <String, int>{kMeKey: 2, kSalonUnderTest: 1},
          reason:
              'ungating the fan-out widened it onto the CLIENT path too — that '
              'is safe ONLY because rescheduleSalonId is null there. A salon '
              'refetch here would be a real request fired on behalf of a user '
              'with no salon scope at all.',
        );
      },
    );
  });

  // Phase 431 — a PROVIDER reschedule of a guest booking/visit item past the
  // 24 h limit (409 RESCHEDULE_LIMIT_REACHED) blocks with a dialog: no banner,
  // no navigation, no retry; the booking stays as it was.
  group('reschedule limit reached (phase 431)', () {
    /// The dialog's title + body, sourced from the live l10n (never a
    /// literal) and scoped to the dialog, so a key move or copy change can't
    /// silently satisfy it elsewhere on screen.
    void expectLimitDialogCopy(WidgetTester tester) {
      final Finder dialog = find.byKey(const Key('reschedule-limit-dialog'));
      final AppLocalizations l10n = AppLocalizations.of(tester.element(dialog));
      for (final String copy in <String>[
        l10n.bookingRescheduleLimitTitle,
        l10n.bookingErrRescheduleLimitReached,
      ]) {
        expect(
          find.descendant(of: dialog, matching: find.text(copy)),
          findsOneWidget,
        );
      }
    }

    Future<GoRouter> pumpWholeBooking(
      WidgetTester tester,
      _RecordingRescheduleRepository bookings,
    ) async {
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          bookingRepositoryProvider.overrideWith((_) => bookings),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
          authProvider.overrideWith(_StubAuth.new),
        ],
      );
      unawaited(
        router.push(RouteNames.bookingConfirm, extra: _rescheduleArgs()),
      );
      await tester.pumpAndSettle();
      await warmAuth(tester);
      return router;
    }

    testWidgets(
      'whole booking: shows the limit dialog, no banner, stays on confirm, '
      'no retry; «Зрозуміло» closes it and the user stays put',
      (tester) async {
        final bookings = _RecordingRescheduleRepository()
          ..rescheduleErrorToThrow = const RescheduleLimitReachedFailure();
        final GoRouter router = await pumpWholeBooking(tester, bookings);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('reschedule-limit-dialog')),
          findsOneWidget,
        );
        expectLimitDialogCopy(tester);
        expect(
          find.byKey(const Key('booking-confirm-submit-error')),
          findsNothing,
          reason: 'the limit opens the dialog INSTEAD of the inline banner',
        );
        expect(find.byType(BookingSuccessScreen), findsNothing);
        expect(locationOf(router), RouteNames.bookingConfirm);
        expect(bookings.rescheduleCalls, hasLength(1));

        await tester.tap(find.byKey(const Key('reschedule-limit-dismiss')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reschedule-limit-dialog')), findsNothing);
        expect(locationOf(router), RouteNames.bookingConfirm);
        expect(find.byType(BookingConfirmScreen), findsOneWidget);
        expect(
          bookings.rescheduleCalls,
          hasLength(1),
          reason: 'dismissing the dialog must never resubmit',
        );
      },
    );

    testWidgets(
      'whole booking: «Написати в підтримку» opens the support screen',
      (tester) async {
        final bookings = _RecordingRescheduleRepository()
          ..rescheduleErrorToThrow = const RescheduleLimitReachedFailure();
        final GoRouter router = await pumpWholeBooking(tester, bookings);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('reschedule-limit-contact-support')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reschedule-limit-dialog')), findsNothing);
        expect(locationOf(router), RouteNames.contactSupport);
        expect(bookings.rescheduleCalls, hasLength(1));
      },
    );

    testWidgets(
      'whole booking: a barrier tap closes the dialog — no resubmit, no '
      'support route, still on confirm',
      (tester) async {
        final bookings = _RecordingRescheduleRepository()
          ..rescheduleErrorToThrow = const RescheduleLimitReachedFailure();
        final GoRouter router = await pumpWholeBooking(tester, bookings);

        await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('reschedule-limit-dialog')),
          findsOneWidget,
        );

        // Top-left corner: outside the centred dialog card, on the barrier.
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reschedule-limit-dialog')), findsNothing);
        expect(locationOf(router), RouteNames.bookingConfirm);
        expect(find.byType(BookingConfirmScreen), findsOneWidget);
        expect(
          bookings.rescheduleCalls,
          hasLength(1),
          reason: 'a barrier dismissal must never resubmit',
        );
      },
    );

    testWidgets('per-item visit reschedule: shows the same limit dialog', (
      tester,
    ) async {
      final appointments = _FakeAppointmentRepository(
        rescheduleItemErrorToThrow: const RescheduleLimitReachedFailure(),
      );
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          appointmentRepositoryProvider.overrideWith((_) => appointments),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
          authProvider.overrideWith(_StubAuth.new),
        ],
      );
      unawaited(
        router.push(
          RouteNames.bookingConfirm,
          extra: _appointmentItemRescheduleArgs(),
        ),
      );
      await tester.pumpAndSettle();
      await warmAuth(tester);

      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reschedule-limit-dialog')), findsOneWidget);
      expectLimitDialogCopy(tester);
      expect(
        find.byKey(const Key('booking-confirm-submit-error')),
        findsNothing,
      );
      expect(locationOf(router), RouteNames.bookingConfirm);
      expect(appointments.rescheduleItemCalls, hasLength(1));
    });
  });

  // M569 (CLI-101 / CLI-D20) — the confirm screen's client strips open the
  // client card on top; back returns to the confirm step.
  group('M569 client strip tap → client card', () {
    Future<GoRouter> pushConfirm(
      WidgetTester tester,
      BookingConfirmArgs args,
    ) async {
      final GoRouter router = _router();
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          bookingRepositoryProvider.overrideWith(
            (_) => _RecordingRescheduleRepository(),
          ),
          publicMasterProfileProvider(
            _kMaster.id,
          ).overrideWith((ref) => (_kMaster, const <MasterService>[_kService])),
        ],
      );
      unawaited(router.push(RouteNames.bookingConfirm, extra: args));
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('reschedule: tap pushes the target\'s card, back returns to '
        'the confirm step', (tester) async {
      final GoRouter router = await pushConfirm(
        tester,
        _rescheduleArgsWithClientName().copyWith(
          clientCardBase: RouteNames.masterClients,
          clientCardRef: const ClientRef.registered('c-42'),
        ),
      );
      await tester.tap(find.byKey(const Key('booking-confirm-client-strip')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'card-stub:${RouteNames.clientCardUser(RouteNames.masterClients, 'c-42')}',
        ),
        findsOneWidget,
      );
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(BookingConfirmScreen), findsOneWidget);
    });

    testWidgets('reschedule without a card base stays inert', (tester) async {
      await pushConfirm(
        tester,
        _rescheduleArgsWithClientName().copyWith(
          clientCardRef: const ClientRef.guest('booking-1'),
        ),
      );
      expect(
        tester
            .widget<MasterStripShell>(
              find.byKey(const Key('booking-confirm-client-strip')),
            )
            .onTap,
        isNull,
      );
    });

    testWidgets('walk-in: a picked, unchanged client opens their card', (
      tester,
    ) async {
      await pushConfirm(
        tester,
        _walkInConfirmArgs().copyWith(
          guest: _kGuest.copyWith(clientRef: const ClientRef.guest('b-old')),
          clientCardBase: RouteNames.masterClients,
        ),
      );
      await tester.tap(find.byKey(const Key('booking-confirm-guest-strip')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'card-stub:${RouteNames.clientCardGuest(RouteNames.masterClients, 'b-old')}',
        ),
        findsOneWidget,
      );
    });

    testWidgets('walk-in: a hand-typed / edited client (no clientRef) is '
        'inert even with a card base', (tester) async {
      await pushConfirm(
        tester,
        _walkInConfirmArgs().copyWith(clientCardBase: RouteNames.masterClients),
      );
      expect(
        tester
            .widget<MasterStripShell>(
              find.byKey(const Key('booking-confirm-guest-strip')),
            )
            .onTap,
        isNull,
      );
    });
  });

  // M684 (C14).
  group('lone page back (M684)', () {
    lonePageBackCases(
      backKey: const Key('booking-confirm-back'),
      fallback: RouteNames.clientHome,
      pump: (tester, lone) async {
        final GoRouter router = backRouter(
          location: RouteNames.bookingConfirm,
          path: RouteNames.bookingConfirm,
          lone: lone,
          fallbacks: <String>[RouteNames.clientHome],
          builder: (_, _) => BookingConfirmScreen(args: _confirmArgs()),
        );
        await tester.pumpWithRouter(
          router,
          push: lone ? null : RouteNames.bookingConfirm,
          overrides: <Object>[
            appointmentRepositoryProvider.overrideWith(
              (_) => _FakeAppointmentRepository(
                appointmentToReturn: _appointmentFixture(),
              ),
            ),
            publicMasterProfileProvider(_kMaster.id).overrideWith(
              (ref) => (_kMaster, const <MasterService>[_kService]),
            ),
          ],
        );
        return router;
      },
    );
  });
}

// Fixture data for the walk-in picked-vs-typed group (named, never a literal
// at a finder call site).
const String _kPickedFirst = 'Оксана';
const String _kPickedLast = 'Мельник';
const String _kPickedInitials = 'ОМ';
const String _kPickedPhone = '+380671234567';
const String _kTypedPhone = '+380671234568';
const String _kPickedAvatar = 'https://media.test/avatars/u-oksana.png';
const double _kPickedRating = 4.5;
const int _kPickedRatingCount = 3;
