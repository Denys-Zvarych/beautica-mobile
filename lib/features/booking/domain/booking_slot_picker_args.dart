// Phase 14.1 — navigation payload for the slot-picker route (`/booking/slots`
// and its nested `/booking/slots/time` step).
//
// Carries everything both the date and time screens need WITHOUT a second
// network round-trip: the target [master] (already loaded by
// [ServiceSelectorSheet] via `publicMasterProfileProvider`) and the client's
// [services] selection from Step 1. [masterId] is kept alongside [master] (not
// derived from it) so the slot picker never has to assume `master.id ==
// masterId` — it is always the exact id the flow was entered with.
//
// [services] is the client's FULL multi-selection from the Step 1 service
// picker (carried for DISPLAY — the "Послуги та ціни" summary shelf + the
// summed-duration chosen-window line, both per the approved
// `docs/signup-designs/BookingSlotPicker/` design). The underlying booking
// data layer (Phase 14.0 — `SlotRepository.getMasterSlots`,
// `CreateBookingRequest`) supports exactly ONE service per booking, so the
// slot picker and the `/booking/confirm` handoff operate on `services.first`
// as the PRIMARY (operative) service for slot-fetching and booking creation.
// This is a deliberate, documented scope boundary — see the file header of
// `slot_picker_screen.dart` for the full rationale — not an oversight.
//
// [rescheduleBookingId] is the reschedule extension point (Phase 14.8, wired):
// when non-null, `/booking/confirm`'s submit swaps the create POST for a
// `PATCH /bookings/{id}/reschedule` call.
//
// [rescheduleAppointmentId] is track 30.x's per-item VISIT counterpart
// (`PATCH /appointments/{id}/services/{bookingId}/reschedule`): non-null only
// when [rescheduleBookingId] identifies ONE service of a multi-service visit
// (`Booking.appointmentId != null`) — either footer of
// `booking_detail_screen.dart`'s `_onReschedule` may set it, the endpoint
// being dual-actor (the visit's own CLIENT or an assigned PROVIDER).
// [services] still carries exactly the ONE item being moved, mirroring the
// plain single-booking reschedule shape above — this per-item endpoint moves
// ONLY that service, never its siblings (no re-layout, no cascade, no
// gap-closing; the visit may legally become non-contiguous afterwards). This
// SUPERSEDES an earlier whole-VISIT reschedule flow that used to populate
// [services] with the visit's FULL ordered selection and call
// `PATCH /appointments/{id}/reschedule` — that route was removed (backend
// B475) once the backend grew the per-item route; see `BookingConfirmScreen._submit`, which checks
// [rescheduleAppointmentId] FIRST alongside [rescheduleBookingId].
//
// [returnSlotToCaller] (Phase 273) — when `true`, `SlotTimeScreen`'s confirm
// action calls `context.pop(selectedSlot.start)` instead of pushing
// `RouteNames.bookingConfirm`. This is the seam the salon multi-service
// schedule hub (Phase 275) opens the picker through: it awaits
// `context.push<DateTime?>(...)`, writes the popped value into that
// service's draft, and never lets the picker itself build a
// `BookingConfirmArgs` (the hub owns the eventual multi-booking submit).
// Defaults to `false` so every existing call site (client create, walk-in
// create, single-booking reschedule, per-item visit reschedule) is
// unaffected — see phase-273 D2.
//
// [excludeWindows] (Phase 274) — windows `SlotTimeScreen` must hide from the
// candidate slot list, one per OTHER service the client has already
// scheduled in the same multi-service draft, regardless of which master
// each is with (the client-conflict rule — `assertNoClientConflict`,
// `BookingService.java:2069`, `:2240-2244` — is master-agnostic). A
// candidate slot is hidden iff its own window overlaps ANY window here,
// using the HALF-OPEN comparison in `time_window_overlap.dart` (so
// back-to-back stays bookable — see phase-274 D3). Defaults to empty so
// every existing call site is unaffected — see phase-274 D2.
//
// Pure Dart except for [DateTimeRange] (`package:flutter/material.dart`),
// carried here per phase-274 D2's locked field type rather than a
// hand-rolled pure-Dart pair — everywhere else in this file stays
// Flutter-free.

import 'package:flutter/material.dart' show DateTimeRange;
import 'package:freezed_annotation/freezed_annotation.dart';

import '../../master/domain/master.dart';
import '../../services/domain/master_service.dart';
import 'booking_create_seed.dart';
import '../../clients/domain/client_summary.dart';
import 'create_master_booking_request.dart';
import 'working_days_query.dart';

part 'booking_slot_picker_args.freezed.dart';

/// Navigation extra for `RouteNames.bookingSlots` / `RouteNames.bookingSlotsTime`.
@freezed
abstract class BookingSlotPickerArgs with _$BookingSlotPickerArgs {
  @Assert(
    '!allowAddHours || guest != null',
    'allowAddHours is provider walk-in only: it requires a walk-in guest seed',
  )
  const factory BookingSlotPickerArgs({
    required String masterId,
    required Master master,

    /// The client's service selection from Step 1 (1..n). Never empty on a
    /// well-formed push — [ServiceSelectorSheet] only enables its "Далі" CTA
    /// once at least one service is selected.
    required List<MasterService> services,

    /// Non-null only when this flow was entered from the reschedule surface.
    /// See the file header. Set for BOTH a single-booking reschedule AND a
    /// whole-visit reschedule (in the latter case it identifies the ONE
    /// booking whose detail screen triggered the flow, not the routing
    /// target — see [rescheduleAppointmentId]).
    String? rescheduleBookingId,

    /// Non-null only for a track 27.x/MO-6 whole-VISIT reschedule. See the
    /// file header.
    String? rescheduleAppointmentId,

    /// 2026-09-19 (mobile-perf MEDIUM) — the SALON whose «Записи» board this
    /// reschedule was started FROM, threaded so
    /// `BookingConfirmScreen._submit`'s post-write fan-out can also drop
    /// `salonBookedDaysProvider(salonId)`, the board's own day-rail dot set.
    /// A reschedule genuinely MOVES a dot between days; without this the
    /// board kept both the vacated day's dot and the new day's absence for
    /// up to the provider's thirty-minute `keepAlive` TTL.
    ///
    /// Seeded by `startBookingReschedule` from `BookingDetailScreen.salonId`
    /// (a ROUTE parameter — `BookingDetailResponse` carries no `salonId`, so
    /// it cannot be read off the booking). `null` on EVERY other path: the
    /// CLIENT reschedule, the independent master's own reschedule, and every
    /// create/walk-in push — so this chain link is inert there, exactly like
    /// the venue-address fields beside it.
    String? rescheduleSalonId,

    /// Non-null only when this flow was entered from the master's own
    /// WALK-IN («Новий запис») entry point — the guest identity to submit
    /// with `CreateMasterBookingRequest`. See phase-258.
    WalkInGuest? guest,

    /// `true` when the viewer IS the master being booked (the walk-in path),
    /// so the slot/confirm screens must not render the master identity card
    /// back at them. Deliberately NOT derived from `guest != null` — see
    /// phase-258 D4. Defaults to `false` so every existing call site renders
    /// unchanged.
    @Default(false) bool hideMasterIdentity,

    /// `true` when this flow was entered from the RESCHEDULE surface AND the
    /// booking being moved is itself a WALK-IN — the existing booking carries
    /// no registered client (`Booking.isGuestBooking`, `booking_display_x
    /// .dart`). [reschedule_navigation.dart]'s `startBookingReschedule` reads
    /// this off the SAME fresh `Booking` fetch it already uses for
    /// [rescheduleAppointmentId] and `hideMasterIdentity`, so it can never
    /// disagree with the booking's actual shape.
    ///
    /// This is NOT the same signal as [guest]: [guest] carries the identity
    /// a WALK-IN CREATE flow is about to submit, and is always `null` on
    /// reschedule (no guest step exists there). This field exists only to
    /// recover, on the reschedule path, the same "no registered client" fact
    /// [guest] carries on the create path — both are folded together by
    /// `BookingConfirmScreen._submit` into one `BookingSuccessArgs.isWalkIn`,
    /// so the terminal screen's existing `isWalkIn` gate (including its
    /// «Додати в календар» suppression) applies uniformly regardless of WHY
    /// the visit has no client. Defaults to `false` so every existing call
    /// site (create, and every reschedule of a real client's booking) is
    /// unaffected.
    @Default(false) bool rescheduleTargetIsWalkIn,

    /// RESCHEDULE-ONLY, client-identity parity fields (2026-08-22). `null` on
    /// every CREATE path (client or walk-in) — populated ONLY by
    /// `reschedule_navigation.dart`'s `startBookingReschedule`, and ONLY when
    /// the reschedule VIEWER is the PROVIDER (the same `hideMasterIdentity`
    /// gate), from the freshly-fetched `Booking`'s
    /// `BookingDisplayX.clientName`. A CLIENT rescheduling their own booking
    /// must not see an identity card of themselves, so both stay `null` on
    /// that path. Threaded unchanged onto [BookingConfirmArgs] /
    /// [BookingSuccessArgs] so the confirm/done screens can render the SAME
    /// client card (`BookingClientStrip`) the walk-in CREATE path renders
    /// (via `BookingClientStrip.walkIn`) instead of leaving that visual slot
    /// empty. `Booking` carries no client phone field, so
    /// [rescheduleClientPhone] is always `null` today — kept nullable rather
    /// than dropped so a future phone field needs no new plumbing.
    String? rescheduleClientName,
    String? rescheduleClientPhone,

    /// RESCHEDULE-ONLY (2026-11-14) — the rest of the client strip the
    /// provider sees on «Деталі запису» (photo, monogram, ★ rating), read off
    /// the SAME fresh `Booking` and populated under the SAME
    /// `hideMasterIdentity` gate as [rescheduleClientName]; `null` on every
    /// other path. [rescheduleClientRating] is already display-normalized
    /// (`BookingDisplayX.clientDisplayRating`).
    String? rescheduleClientAvatarUrl,
    String? rescheduleClientInitials,
    double? rescheduleClientRating,
    int? rescheduleClientReviewCount,

    /// See the file header (phase-273 D2). Defaults to `false` so every
    /// existing call site is unaffected.
    @Default(false) bool returnSlotToCaller,

    /// See the file header (phase-274 D2). Defaults to empty so every
    /// existing call site is unaffected.
    @Default(<DateTimeRange>[]) List<DateTimeRange> excludeWindows,

    /// Phase 275 D5 — seeds `SlotDateScreen`'s initially-visible calendar
    /// MONTH (never auto-selects a day — the client still taps a date to
    /// fetch slots, same as every other entry into this picker). The salon
    /// schedule hub passes the earliest already-scheduled draft entry's date
    /// when opening the picker for an UNSCHEDULED row: a client booking
    /// several services usually wants them close together, so opening on
    /// "today" when they already picked next Tuesday costs a month of
    /// scrolling. `null` (the default) leaves `SlotDateScreen` on its
    /// existing "open on the current Kyiv month" behaviour — every existing
    /// call site is unaffected.
    DateTime? initialVisibleDate,

    /// VENUE ADDRESS OVERRIDE (2026-09-18) — the address of the place the
    /// visit actually happens, threaded through the picker → confirm → done
    /// chain so the terminal recap can render it.
    ///
    /// Needed because the recap's default source — `Master.street /
    /// .buildingNo / .city`, read off `MasterDetailResponse` — is
    /// DELIBERATELY nulled by the backend for a `SALON_MASTER` /
    /// `SALON_OWNER` ("a salon master's precise address is the salon's
    /// business address", `MasterDetailResponse.java:104-127`), so a salon
    /// booking's done screen fell back to «Адресу не вказано».
    /// `reschedule_navigation.dart`'s `startBookingReschedule` seeds these
    /// from the SAME freshly-fetched `Booking` it already reads
    /// `rescheduleAppointmentId` / `hideMasterIdentity` off — `Booking
    /// .street` / `.buildingNo` / `.cityLabel` / `.locationNote`, which the
    /// backend already resolved salon-vs-independent server-side
    /// (`BookingDetailResponse.java:580-648`).
    ///
    /// ALL default to `null`, and the done screen falls back to the `Master`
    /// composition when the venue line comes out `null`, so every CREATE call
    /// site (client, walk-in) renders byte-identically. Applies to BOTH a
    /// client's and a provider's reschedule — a client rescheduling a salon
    /// booking hits the identical empty-address bug.
    String? venueStreet,
    String? venueBuildingNo,
    String? venueCity,
    String? venueLocationNote,

    /// Phase 383 (24.1f) — where the walk-in done screen's «Готово» lands.
    /// Forwarded unchanged picker → `BookingConfirmArgs.returnRoute` →
    /// `BookingSuccessArgs.returnRoute`. `null` (the default) keeps today's
    /// `RouteNames.masterBookings`; the owner master-mode walk-in chain sets
    /// `RouteNames.ownerMasterBookings`, since `/master/*` would bounce a
    /// SALON_OWNER. Inert on every non-walk-in path.
    String? returnRoute,

    /// M569 (CLI-101 / CLI-D20) — the provider's client-card list base
    /// (`RouteNames.masterClients` / `salonMasterClients` /
    /// `RouteNames.salonClients(salonId)`) the confirm / done client strips
    /// open the card under, and [clientCardRef] — the RESCHEDULE target's
    /// card handle (a walk-in create carries its picked client on
    /// `WalkInGuest.clientRef` instead). Forwarded unchanged picker →
    /// confirm → done. ADDITIVE: `null` (every other path) keeps the strips
    /// inert. In memory only (route `extra`).
    String? clientCardBase,
    ClientRef? clientCardRef,

    /// Phase 487 — the empty week-grid tap's day + time hint
    /// ([BookingCreateSeed]). `SlotDateScreen` applies it ONCE: opens the
    /// seed month, selects the seed day when bookable, then the matching (or
    /// nearest offered) slot. `null` (the default, every other caller and the
    /// (+) path) keeps the picker's unseeded behaviour exactly.
    BookingCreateSeed? seed,

    /// M559 — provider walk-in only: lets the picker open the add-hours flow
    /// (a tappable day off / no-schedule day, the time-step empty state and the
    /// «+ Додати ще години» link). `false` (the default; the client, public-link
    /// and guest flows) keeps both steps exactly as before.
    @Default(false) bool allowAddHours,
  }) = _BookingSlotPickerArgs;
}

/// The ordered service ids of the whole visit — the SINGLE derivation shared by
/// the working-days key, the slot loads and the add-hours flow.
List<String> serviceIdsFor(BookingSlotPickerArgs args) => <String>[
  for (final MasterService s in args.services) s.id,
];

/// The month `working-days` query key for [args] — the SINGLE builder shared
/// by the date screen's watch/retry and the add-hours flow's post-save
/// invalidate, so both address the exact same family member.
///
/// MO-3: carries the WHOLE visit's ordered service ids (never null), so the
/// backend's availability-aware `working` flag matches `getMasterSlots`.
///
/// [serviceIds] is an optional pre-built id list (a caller that already holds
/// the memoised list avoids a fresh allocation per build); when omitted it is
/// derived from [args]. Either way the query is value-equal (freezed), so both
/// spellings address the same family member.
WorkingDaysQuery workingDaysQueryFor(
  BookingSlotPickerArgs args,
  DateTime anyDayInMonth, {
  List<String>? serviceIds,
  DateTime? notAfter,
}) => WorkingDaysQuery.month(
  masterId: args.masterId,
  anyDayInMonth: anyDayInMonth,
  serviceIds: serviceIds ?? serviceIdsFor(args),
  notAfter: notAfter,
);
