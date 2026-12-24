// Track 24.x (booking auto-confirm) — E2E: the CLIENT reschedule journey.
//
// WHY THIS FILE EXISTS (Step 2.7 Rule 3b — integration-test gate)
// --------------------------------------------------------------
// The widget/unit tier proves the reschedule pieces in isolation:
//   • booking_detail_interactions_test.dart — «Перенести» seeds the slot
//     picker with `rescheduleBookingId`;
//   • reschedule_navigation_test.dart — the helper's UNAVAILABLE guards;
//   • independent_booking_submit_reschedule_test.dart — the notifier swaps
//     `createBooking` → `rescheduleBooking` and fires the two invalidations.
// NONE proves the REAL journey wired together against a mutating backend: a
// CLIENT opening «Деталі запису», tapping «Перенести», picking a NEW date+time
// through the REAL slot picker, confirming on a screen whose CTA reads
// «Перенести запис» and hides the comment field, submitting so the fake backend
// receives `PATCH /bookings/{id}/reschedule` (NOT a new `POST /bookings`),
// landing on the reschedule success screen, and — the load-bearing part — the
// moved booking's detail AND the upcoming My-Bookings list both re-fetching
// (proving both provider invalidations took effect).
//
// The FakeBackend seeds ONE booking (`booking-1`, CONFIRMED, booked service
// `pub-assign-1` = one of `master-aaa`'s public catalogue services) and mutates
// its start/end on the reschedule PATCH, keeping it CONFIRMED.
//
// mobile-qa (track 30.x per-item VISIT reschedule cutover) — Test 2 below
// closes a SEPARATE gap: the per-item endpoint
// (`PATCH /appointments/{id}/services/{bookingId}/reschedule`) moves ONE
// service of a multi-service visit and is DELIBERATELY relaxed on contiguity
// (no re-layout, no cascade, no gap-closing — the visit may legally become
// non-contiguous). Nothing at the widget tier can prove this end to end:
// `booking_confirm_test.dart` hand-builds `BookingConfirmArgs` and never goes
// through the real `_onReschedule`/picker chain, and
// `reschedule_navigation_test.dart` / `booking_detail_appointment_child_footer
// _test.dart` mock the repository. Test 2 drives the REAL journey — «Деталі
// запису» → «Перенести» → the REAL slot picker → confirm → submit — against a
// mutating `FakeBackend` seeded with `booking-1` (the moved item) AND
// `booking-2` (its sibling, sharing `bookingAppointmentId` but with its OWN
// independent window — see `FakeBackend.siblingBookingStartsAt`/
// `siblingBookingEndsAt`/`rescheduleChild`, mirroring the per-service DECLINE
// regression `master_appointment_child_booking_actions_flow_test.dart`
// already proves the same way), then re-fetches `booking-2` THROUGH THE
// REPOSITORY LAYER (`bookingDetailProvider('booking-2').future` off the live
// `ProviderContainer` — a genuine `GET /bookings/booking-2` round trip via
// `FakeBackend`'s `DioAdapter`, not a value this fake merely remembers) to
// prove its window is BYTE-FOR-BYTE UNCHANGED — the actual semantic guarantee
// the per-item cutover exists to deliver. NOT a second rendered detail
// screen: a raw `router.push(RouteNames.bookingDetail('booking-2'))` while
// `booking-1`'s own detail page is still on the SAME client-shell bookings
// branch trips a GoRouter/Navigator duplicate-page-key assertion — unrelated
// to this feature, so the round trip is proven one layer down instead.
//
// `AppointmentRepository` is hand-faked for Test 2 (never a real
// `/appointments/.../reschedule` route on `FakeBackend`'s `DioAdapter`) —
// mirrors `master_appointment_child_booking_actions_flow_test.dart` /
// `client_visit_render_flow_test.dart`'s established precedent (avoids the
// generated `AppointmentControllerApi` client's real-Dio timer leak against
// the fake adapter). Test 1's plain single-booking reschedule is UNAFFECTED —
// it never touches `AppointmentRepository` (`Booking.appointmentId` stays
// null), so it keeps using the REAL `BookingRepository` against the fake
// adapter exactly as before.
//
// mobile-qa FIX (both tests) — `pickNewDateAndTime`'s calendar-day tap used
// to read `DateTime.now()`, the HOST clock, to pick which day cell to tap.
// `SlotDateScreen._today` instead derives from `kyivToday(ref.read
// (clockProvider))`, which `AppHarness.boot` pins to `kFixedNow` (2026-06-14)
// — fully decoupled from the real run date. A bare `DateTime.now().day`
// happened to tap an available June cell only when the REAL day-of-month was
// >= 14; on any run before the 14th (as this one was, discovered while
// authoring Test 2) it tapped an ALREADY-PAST June cell — `onTap: null`, a
// silent no-op — so «Далі» never navigated and the flow died with
// "SlotTimeScreen: found 0 widgets", failing Test 1 too even though Test 1
// itself is untouched by track 30.x. Fixed to `kyivToday(() => kFixedNow)`,
// mirroring `master_bookings_flow_test.dart`'s established `_kyivToday`
// pattern (its own doc comment covers the identical reasoning in more
// depth). `independent_multi_service_booking_flow_test.dart` and
// `public_master_profile_flow_test.dart` carried the SAME bare-
// `DateTime.now()` pattern and were flagged here as a latent flake; both have
// since been converted to `kyivToday(() => kFixedNow)` too, so no E2E flow
// still picks a calendar cell off the host clock. In
// `public_master_profile_flow_test.dart` two of those reads were worse than
// flaky — they fed `forceNonWorkingDate` /
// `forceNonWorkingDateWhenServiceScoped` a date the pinned June-2026 calendar
// never renders, making those flows' negative-path assertions VACUOUS (the
// probed cell was untappable because it was PAST, not because the working-days
// endpoint disabled it).
//
// KEY POLICY (AppHarness): all TAPS are key-based; Ukrainian text appears in
// CONTENT ASSERTIONS only, and reschedule copy is asserted through l10n.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/application/booking_detail_notifier.dart';
import 'package:beautica_mobile/features/booking/data/appointment_repository.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/domain/appointment.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/create_appointment_request.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_confirm_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_detail_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_success_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/my_bookings_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/slot_picker_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_card.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_strip.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/slot_chip.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/street_city_line.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/pump_app.dart';
import 'support/app_harness.dart';

/// Track 30.x per-item VISIT reschedule — hand-faked (see the file header for
/// why no real `/appointments/.../reschedule` adapter route exists). Only
/// [rescheduleAppointmentItem] is exercised by Test 2 below; every other
/// member throws [UnimplementedError], matching this suite's other
/// appointment hand-fakes (`master_appointment_child_booking_actions_flow_test
/// .dart`'s `_FakeAppointmentRepository`).
class _FakeAppointmentRepository implements AppointmentRepository {
  _FakeAppointmentRepository(this._fb);

  final FakeBackend _fb;

  int rescheduleItemCalls = 0;
  String? lastAppointmentId;
  String? lastBookingId;
  DateTime? lastNewStartAt;

  @override
  Future<Appointment> rescheduleAppointmentItem(
    String appointmentId,
    String bookingId,
    DateTime newStartAt, {
    bool allowClientOverlap = false,
  }) async {
    rescheduleItemCalls++;
    lastAppointmentId = appointmentId;
    lastBookingId = bookingId;
    lastNewStartAt = newStartAt;
    // `booking-1`'s booked service (`pub-assign-1`) is 90 minutes on the
    // public catalogue this suite's `FakeBackend` serves. Moves ONLY
    // [bookingId]'s window via [FakeBackend.rescheduleChild] — `booking-2`
    // (the sibling) keeps its own independent window untouched, exactly the
    // per-item ("no cascade") contract Test 2 pins.
    final DateTime newEnd = newStartAt.add(const Duration(minutes: 90));
    _fb.rescheduleChild(bookingId, newStartAt, newEnd);
    return Appointment(
      id: appointmentId,
      status: BookingStatus.confirmed,
      masterId: 'master-aaa',
      masterFirstName: 'Софія',
      masterLastName: 'Бондар',
      masterType: 'INDEPENDENT_MASTER',
      startAt: newStartAt,
      endAt: newEnd,
      totalDurationMinutes: 90,
      totalPrice: 650,
      items: <AppointmentItem>[
        AppointmentItem(
          bookingId: bookingId,
          masterServiceId: 'pub-assign-1',
          serviceName: 'Манікюр з покриттям',
          startAt: newStartAt,
          endAt: newEnd,
          durationMinutes: 90,
          price: 650,
        ),
      ],
    );
  }

  @override
  Future<Appointment> getAppointment(String id) => throw UnimplementedError();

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

  @override
  Future<Appointment> createAppointment(CreateAppointmentRequest req) =>
      throw UnimplementedError();
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  AppLocalizations l10nOf(WidgetTester tester, Type screen) =>
      AppLocalizations.of(tester.element(find.byType(screen)));

  // Drives the slot picker (SlotDateScreen → SlotTimeScreen): picks "today"
  // (admissible per the fixture's wide always-working window), advances to the
  // time step, and taps the first available chip → «Підтвердити». Mirrors the
  // create-booking picker drive in public_master_profile_flow_test.dart.
  Future<void> pickNewDateAndTime(WidgetTester tester) async {
    expect(find.byType(SlotDateScreen), findsOneWidget);
    await AppHarness.settle(tester);

    // mobile-qa fix (was `DateTime.now()`) — Kyiv "today" AS THE APP UNDER
    // TEST COMPUTES IT, derived from the harness's INJECTED clock
    // (`kFixedNow`, 2026-06-14 12:00 UTC), never the host device clock.
    // `SlotDateScreen._today` reads `clockProvider`, which `AppHarness.boot`
    // overrides to `kFixedNow`, so the visible month + "today" cell are
    // always June 2026 no matter what day the suite runs on. The bare
    // `DateTime.now()` this used to read instead passed only by ACCIDENT,
    // whenever the real run date's day-of-month happened to land on/after
    // the 14th — any run on the 1st–13th tapped an ALREADY-PAST June cell
    // (`onTap: null`), which is a silent no-op, so the CTA below never
    // navigated and the flow died with "SlotTimeScreen: found 0 widgets".
    // Mirrors `master_bookings_flow_test.dart`'s `_kyivToday` (same fix, same
    // reasoning, documented there in detail).
    final DateTime today = kyivToday(() => kFixedNow);
    final Finder todayCell = find.byKey(
      Key('booking-calendar-day-${today.day}'),
    );
    expect(todayCell, findsOneWidget);
    // `tapCalendarDay` scrolls the cell into view first — a blind tap on a
    // below-the-fold row lands on the summary bar instead (see the extension's
    // doc comment in test/helpers/pump_app.dart).
    await tester.tapCalendarDay(today.day);
    await AppHarness.settle(tester);

    // «Далі» → SlotTimeScreen.
    await tester.tap(find.byKey(const Key('booking-summary-cta')));
    await AppHarness.settle(tester);
    expect(find.byType(SlotTimeScreen), findsOneWidget);

    final Finder availableChip = find.byWidgetPredicate(
      (Widget w) => w is SlotChip && w.available,
    );
    expect(availableChip, findsWidgets);
    await tester.tap(availableChip.first);
    await AppHarness.settle(tester);

    // «Підтвердити» → BookingConfirmScreen.
    await tester.tap(find.byKey(const Key('booking-summary-cta')));
    await AppHarness.settle(tester);
  }

  // ==========================================================================
  // Test 1 — the full reschedule journey from «МОЇ ЗАПИСИ».
  // ==========================================================================
  testWidgets(
    'CLIENT reschedules a CONFIRMED booking end-to-end: detail «Перенести» → '
    'slot picker → new date+time → confirm shows «Перенести запис» with NO '
    'comment field → submit calls PATCH /reschedule (never POST /bookings) → '
    'reschedule success → detail + upcoming list both re-fetch',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      expect(find.byKey(const ValueKey<String>('login_email')), findsOneWidget);
      await AppHarness.loginAs(tester, fb, UserRole.client);

      // ── Open «МОЇ ЗАПИСИ» (bottom-nav tile 3) and land on the detail. ──────
      await tester.tap(find.byKey(const Key('client-nav-tile-3')));
      await AppHarness.settle(tester);
      // settle only proves the screen mounted; wait for the first fake page.
      await AppHarness.waitForFirstPage(tester, find.byType(BookingCard));
      AppHarness.expectLocation(router, RouteNames.clientBookings);
      expect(find.byType(MyBookingsScreen), findsOneWidget);
      expect(find.byType(BookingCard), findsOneWidget);

      await tester.tap(find.byType(BookingCard));
      await AppHarness.settle(tester);
      // `/bookings/:bookingId` is a child GoRoute INSIDE the client shell's
      // bookings branch, reached via `context.push` — so `matches.last` stays a
      // ShellRouteMatch and plain `expectLocation` reads the stale branch root
      // `/bookings`. Only the drill-down resolver sees the pushed leaf. (The
      // `bookingSlots`/`bookingConfirm`/`bookingSuccess` assertions below stay
      // on plain `expectLocation` — those routes live OUTSIDE the shell.)
      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.bookingDetail('booking-1'),
      );
      expect(find.byType(BookingDetailScreen), findsOneWidget);

      // ── «Перенести» → the shared reschedule helper seeds + pushes the slot
      // picker (loads master-aaa's public profile to recover the booked
      // service). ──────────────────────────────────────────────────────────
      final Finder reschedule = find.byKey(
        const Key('booking-detail-reschedule'),
      );
      expect(
        reschedule,
        findsOneWidget,
        reason: 'a CONFIRMED booking must offer «Перенести»',
      );
      await tester.tap(reschedule);
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.bookingSlots);

      // AUDIT-FIX CYCLE 3 (FIX 3, 2026-08-21) — the LOCKED regression guard:
      // a CLIENT rescheduling their OWN booking must still SEE the master
      // identity card on the date-picker step. FIX 3 hides this card ONLY
      // when the reschedule VIEWER is the provider
      // (`reschedule_navigation.dart`'s `bookingViewerRoleProvider`-derived
      // `hideMasterIdentity`); this CLIENT session must be completely
      // unaffected. `client_reschedule_flow_test.dart` is the ONE E2E flow
      // that drives a CLIENT through this exact `startBookingReschedule`
      // seeding path — the provider-side mirror-image assertion
      // (hideMasterIdentity: true) lives in
      // `booking_detail_provider_footer_test.dart`'s "provider reschedule"
      // group, which always drives a PROVIDER session.
      expect(
        find.byType(MasterStrip),
        findsOneWidget,
        reason:
            'a CLIENT reschedule must still show the master card on the date '
            'step — FIX 3 must only hide it for a PROVIDER-initiated '
            'reschedule',
      );

      // ── Pick a NEW date + time through the real picker. ───────────────────
      await pickNewDateAndTime(tester);

      // ── The confirm screen is in RESCHEDULE mode. ─────────────────────────
      AppHarness.expectLocation(router, RouteNames.bookingConfirm);
      expect(find.byType(BookingConfirmScreen), findsOneWidget);
      // Same regression guard, now on the confirm screen (master card +
      // address block, both gated by the SAME `hideMasterIdentity`).
      expect(
        find.byType(MasterStrip),
        findsOneWidget,
        reason:
            'a CLIENT reschedule must still show the master card on the '
            'confirm screen too',
      );
      final AppLocalizations confirmL10n = l10nOf(tester, BookingConfirmScreen);
      // CTA reads «Перенести запис» (never «Записатись»).
      expect(find.text(confirmL10n.bookingRescheduleSubmitCta), findsOneWidget);
      expect(find.text(confirmL10n.bookingSubmitCta), findsNothing);
      // The «Коментар для майстра» field is HIDDEN on the reschedule path (the
      // reschedule endpoint has no comment channel).
      expect(
        find.byKey(const Key('booking-confirm-comment-field')),
        findsNothing,
        reason: 'the comment field must be hidden when rescheduling',
      );
      // The ONE visit recap card lists the booked service.
      //
      // This used to assert a per-service `booking-confirm-appt-<id>` card key.
      // MO-3 (`442f5528`) replaced the per-service appointment cards with a
      // SINGLE `BookingSummaryCards` visit recap, deleting that key from
      // `lib/` entirely — so the assertion had become unfalsifiable-in-reverse
      // (it could only ever fail). It never surfaced because the blind
      // calendar tap above (finding #2) killed this flow before line 162 was
      // reached. Re-pointed at what the screen actually renders today.
      expect(
        find.byKey(const Key('booking-confirm-visit-card')),
        findsOneWidget,
        reason: 'the reschedule confirm screen shows one visit recap card',
      );
      expect(
        // FakeBackend fixture DATA (the seeded serviceName for pub-assign-1),
        // not UI copy — echoed back from the wire verbatim, never translated.
        // i18n-finder-ok: seeded serviceName, locale-invariant wire data
        find.text('Манікюр з покриттям'),
        findsWidgets,
        reason: 'the recap must name the booked service (pub-assign-1)',
      );

      // ── Submit → PATCH /reschedule fires; NO POST /bookings. ──────────────
      final int detailFetchesBefore = fb.getBookingDetailCalls;
      final int listFetchesBefore = fb.getMyBookingsCalls;

      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await AppHarness.settle(tester);

      // Landed on the RESCHEDULE success screen.
      AppHarness.expectLocation(router, RouteNames.bookingSuccess);
      expect(find.byType(BookingSuccessScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      final AppLocalizations successL10n = l10nOf(tester, BookingSuccessScreen);
      expect(
        find.text(successL10n.bookingRescheduleSuccessTitle),
        findsOneWidget,
        reason: 'the success screen must show the reschedule title',
      );

      // ── CALENDAR CTA — THE «CLIENT KEEPS IT» DIRECTION (2026-09-18). ──────
      //
      // `BookingSuccessArgs.isProviderViewer` now suppresses «Додати в
      // календар» when a PROVIDER reaches this screen. That gate is
      // one-directional at the widget tier unless BOTH arms are pinned
      // end-to-end: this is the arm that must stay TRUE. A CLIENT
      // rescheduling their OWN booking is a locked product decision — they
      // KEEP the button — and this is the only E2E that drives a real CLIENT
      // session through the real `startBookingReschedule` → confirm → submit
      // chain, so nothing else can catch the gate silently inverting (the
      // provider arm is pinned in
      // `master_booking_provider_actions_flow_test.dart`'s reschedule
      // journey).
      //
      // `isProviderViewer` is seeded from `hideMasterIdentity`, which the
      // helper derives from the LIVE session role + this booking's real
      // `clientId` — neither is a value this test hands in, so the assertion
      // is a genuine round trip, not a restated fixture.
      expect(
        find.byKey(const Key('booking-success-add-calendar')),
        findsOneWidget,
        reason:
            'a CLIENT rescheduling their OWN booking must KEEP «Додати в '
            'календар» — the provider-viewer gate must never catch a client',
      );

      // Exactly one reschedule PATCH, carrying a real new start — and no
      // create ever happened (FakeBackend wires no POST /bookings, so a
      // createBooking would have thrown and failed the flow before here).
      expect(
        fb.rescheduleBookingCalls,
        1,
        reason: 'submit must call PATCH /bookings/{id}/reschedule exactly once',
      );
      expect(fb.lastRescheduleNewStartsAt, isNotNull);

      // ── BOTH invalidations took effect — asserted on the RETURN JOURNEY. ──
      //
      // Do NOT assert an IMMEDIATE re-fetch here. While the app is parked on
      // `BookingSuccessScreen` (a top-level route that COVERS both consumers),
      // `BookingDetailScreen` and `_BookingsTabView` are mounted but NOT
      // subscribed: `Consumer` stops listening whenever its widget stops being
      // visible — it reads `TickerMode.of` and calls `ProviderSubscription
      // .pause` (flutter_riverpod-3.3.1 `src/core/consumer.dart:73-76`,
      // `:405-417`), and Navigator disables `TickerMode` for covered routes.
      // Both providers are `autoDispose` (`booking_detail_notifier.dart:22`,
      // `my_bookings_notifier.dart:95`), so `ref.invalidate` with only PAUSED
      // listeners does not re-fetch there and then — the fetch lands on
      // RESUME. "Mounted" is not "subscribed".
      //
      // (Corrected 2026-08-06: this used to say invalidate DISPOSES such a
      // provider. It does not at riverpod 3.1.0 — `_performDispose` skips it
      // because `hasNonWeakListeners` counts PAUSED subscriptions,
      // `scheduler.dart:167` / `element.dart:407`, measured `exists` → true.
      // The deferred-to-resume observable this test relies on is unchanged.)
      //
      // So walk the user's actual return path and assert the fetch where it
      // really happens. This is strictly STRONGER than an offstage-count
      // check: it proves the client SEES the moved booking, which an offstage
      // re-fetch alone would never establish. Counterfactual (confirmed):
      // comment out `booking_confirm_screen.dart:199-200`'s invalidations and
      // both counters stay at 1 through the whole return journey — i.e. the
      // user is shown the STALE pre-reschedule time. Those two `ref.invalidate`
      // calls are load-bearing.

      // «На головну» → /home, then «МОЇ ЗАПИСИ» → the bookings branch, whose
      // navigator still has the pushed detail on top. The detail RESUMES, its
      // disposed provider rebuilds, and the moved booking is re-fetched.
      await tester.tap(find.byKey(const Key('booking-success-home-cta')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.clientHome);

      await tester.tap(find.byKey(const Key('client-nav-tile-3')));
      await AppHarness.settle(tester);
      expect(find.byType(BookingDetailScreen), findsOneWidget);
      expect(
        fb.getBookingDetailCalls,
        greaterThan(detailFetchesBefore),
        reason:
            'bookingDetailProvider(id) was invalidated while paused, so the '
            'detail must RE-FETCH the moved booking when it resumes',
      );

      // Pop the detail → the upcoming My-Bookings list resumes and re-fetches.
      await tester.tap(find.byKey(const Key('booking-detail-back')));
      await AppHarness.settle(tester);
      expect(find.byType(MyBookingsScreen), findsOneWidget);
      expect(
        fb.getMyBookingsCalls,
        greaterThan(listFetchesBefore),
        reason:
            'myBookingsProvider(upcoming) was invalidated while paused, so the '
            'upcoming list must RE-FETCH when it resumes',
      );
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  // ==========================================================================
  // Test 2 (was RETIRED — see git history for the earlier Home-Hub entry
  // point this slot used to cover; superseded when the Home Hub's populated
  // card switched to the read-only `BookingCard` widget, which has no
  // «Перенести» trigger of its own). mobile-qa (track 30.x cutover) reclaims
  // this slot for the per-item VISIT reschedule's actual semantic guarantee.
  // ==========================================================================
  testWidgets(
    'CLIENT reschedules ONE service of a multi-service visit end-to-end: '
    'detail «Перенести» → slot picker → new date+time → confirm (per-item '
    'endpoint) → submit calls PATCH /appointments/{id}/services/{bookingId}'
    '/reschedule (never the per-booking PATCH /bookings/{id}/reschedule) → '
    'success, while the visit\'s SIBLING service (booking-2) stays at its '
    'ORIGINAL time across a real re-fetch',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        // `booking-1` becomes one service of a multi-service visit
        // (`appt-1`); `booking-2` is its sibling, sharing the same
        // `appointmentId` but carrying its OWN independent window
        // (`siblingBookingStartsAt`/`siblingBookingEndsAt`) — the window
        // whose survival is the entire point of the per-item fix.
        ..bookingAppointmentId = 'appt-1';
      final fakeAppointments = _FakeAppointmentRepository(fb);
      final DateTime originalSiblingStart = DateTime.parse(
        fb.siblingBookingStartsAt,
      );
      final String originalSiblingEnd = fb.siblingBookingEndsAt;

      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        extraOverrides: <Object>[
          appointmentRepositoryProvider.overrideWithValue(fakeAppointments),
        ],
      );

      expect(find.byKey(const ValueKey<String>('login_email')), findsOneWidget);
      await AppHarness.loginAs(tester, fb, UserRole.client);

      // ── Open «МОЇ ЗАПИСИ» and land on `booking-1`'s detail. The default
      //    `/bookings/me` fixture always hands back exactly ONE row
      //    (`booking-1`) regardless of `bookingAppointmentId` — `booking-2`
      //    is reachable only via its own `GET /bookings/booking-2` detail
      //    route below, never through the list — so this is the SAME
      //    single-`BookingCard` navigation Test 1 uses. ─────────────────────
      await tester.tap(find.byKey(const Key('client-nav-tile-3')));
      await AppHarness.settle(tester);
      // settle only proves the screen mounted; wait for the first fake page.
      await AppHarness.waitForFirstPage(tester, find.byType(BookingCard));
      expect(find.byType(BookingCard), findsOneWidget);
      await tester.tap(find.byType(BookingCard));
      await AppHarness.settle(tester);
      expect(find.byType(BookingDetailScreen), findsOneWidget);

      // ── «Перенести» → the shared `startBookingReschedule` helper forwards
      //    `appointmentId: 'appt-1'`, the per-item routing discriminator
      //    `BookingConfirmScreen._submit` checks FIRST. ─────────────────────
      final Finder reschedule = find.byKey(
        const Key('booking-detail-reschedule'),
      );
      expect(reschedule, findsOneWidget);
      await tester.tap(reschedule);
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.bookingSlots);

      // ── Pick a NEW date + time through the REAL picker. ───────────────────
      await pickNewDateAndTime(tester);

      AppHarness.expectLocation(router, RouteNames.bookingConfirm);
      expect(find.byType(BookingConfirmScreen), findsOneWidget);

      // ── Submit → the PER-ITEM endpoint fires. ─────────────────────────────
      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.bookingSuccess);
      expect(find.byType(BookingSuccessScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      // ── The write went to the PER-ITEM endpoint with THIS child's id,
      //    never the per-booking `PATCH /bookings/{id}/reschedule` — asserted
      //    both positively (the hand-fake's own call) and negatively
      //    (`FakeBackend.rescheduleBookingCalls` stays at 0). ───────────────
      expect(fakeAppointments.rescheduleItemCalls, 1);
      expect(fakeAppointments.lastAppointmentId, 'appt-1');
      expect(fakeAppointments.lastBookingId, 'booking-1');
      expect(
        fb.rescheduleBookingCalls,
        0,
        reason:
            'a per-item VISIT reschedule must never reach the per-booking '
            'PATCH /bookings/{id}/reschedule endpoint',
      );

      // ── `booking-1` genuinely MOVED. ───────────────────────────────────────
      expect(
        DateTime.parse(fb.bookingStartsAt),
        fakeAppointments.lastNewStartAt,
      );

      // ── THE SEMANTIC GUARANTEE — `booking-2` (the sibling) is
      //    BYTE-FOR-BYTE UNCHANGED on the fake backend: no re-layout, no
      //    cascade, no gap-closing (track 30.x's locked "no cascade"
      //    invariant — the retired whole-visit reschedule moved every child
      //    in lockstep). ────────────────────────────────────────────────────
      expect(
        fb.siblingBookingStartsAt,
        originalSiblingStart.toIso8601String(),
        reason:
            'moving booking-1 must NEVER move booking-2 — the per-item '
            'endpoint must leave siblings byte-for-byte unchanged',
      );
      expect(fb.siblingBookingEndsAt, originalSiblingEnd);

      // ── …and this is REFLECTED in a REAL re-fetch through the repository
      //    layer — a genuine `GET /bookings/booking-2` round trip via
      //    `FakeBackend`'s `DioAdapter` — not just a value this fake merely
      //    remembers. (A raw `router.push(RouteNames.bookingDetail(...))`
      //    for a SECOND detail page inside the same client-shell bookings
      //    branch trips a GoRouter/Navigator duplicate-page-key assertion —
      //    unrelated to this feature, and out of scope to chase here — so the
      //    round trip is proven at the provider layer instead, exactly as
      //    real as the HTTP call a rendered screen would have made.) ────────
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(BookingSuccessScreen)),
        listen: false,
      );
      // Held so the autoDispose provider lives while `settle` pumps the GET.
      final ProviderSubscription<AsyncValue<Booking>> siblingSub = container
          .listen(bookingDetailProvider('booking-2'), (_, _) {});
      addTearDown(siblingSub.close);
      final Future<Booking> siblingLoad = container.read(
        bookingDetailProvider('booking-2').future,
      );
      await AppHarness.settle(tester);
      final Booking sibling = await siblingLoad;
      expect(fb.getSiblingBookingDetailCalls, greaterThanOrEqualTo(1));
      expect(
        sibling.startAt,
        originalSiblingStart,
        reason:
            "the sibling's RE-FETCHED start time must be UNCHANGED after "
            'booking-1 moved',
      );
      expect(sibling.endAt, DateTime.parse(originalSiblingEnd));
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  // ==========================================================================
  // Test 3 — mobile-qa (2026-08-26). The bottom-banner → popup rework: a
  // CLIENT-actor reschedule that 409s with CLIENT_BOOKING_CONFLICT now opens
  // `showClientBookingConflictDialog` instead of the bottom error banner;
  // confirming resubmits the SAME reschedule with `allowClientOverlap: true`
  // and reaches success. Drives the REAL slot picker + confirm screen + the
  // REAL `FakeBackend` `DioAdapter` route (not a hand-fake), proving the
  // dialog wiring survives end to end through `HttpBookingRepository`'s own
  // 409-envelope decoding — the widget-tier tests
  // (`booking_confirm_test.dart`) mock the repository directly and so never
  // exercise that decode step.
  // ==========================================================================
  testWidgets(
    'CLIENT reschedule that 409s CLIENT_BOOKING_CONFLICT opens the conflict '
    'dialog (never the bottom banner); confirming resubmits with '
    'allowClientOverlap: true and reaches success',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..rescheduleClientOverlapConflict = true;
      final GoRouter router = await AppHarness.boot(tester, fb);

      expect(find.byKey(const ValueKey<String>('login_email')), findsOneWidget);
      await AppHarness.loginAs(tester, fb, UserRole.client);

      await tester.tap(find.byKey(const Key('client-nav-tile-3')));
      await AppHarness.settle(tester);
      // settle only proves the screen mounted; wait for the first fake page.
      await AppHarness.waitForFirstPage(tester, find.byType(BookingCard));
      expect(find.byType(BookingCard), findsOneWidget);
      await tester.tap(find.byType(BookingCard));
      await AppHarness.settle(tester);
      expect(find.byType(BookingDetailScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('booking-detail-reschedule')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.bookingSlots);

      await pickNewDateAndTime(tester);

      AppHarness.expectLocation(router, RouteNames.bookingConfirm);
      expect(find.byType(BookingConfirmScreen), findsOneWidget);

      // ── Submit → PATCH /reschedule 409s CLIENT_BOOKING_CONFLICT. ──────────
      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await AppHarness.settle(tester);

      // Still on the confirm screen — the dialog is a popup ON TOP of it,
      // never a navigation.
      AppHarness.expectLocation(router, RouteNames.bookingConfirm);
      expect(
        find.byKey(const Key('client-booking-conflict-dialog')),
        findsOneWidget,
        reason: 'a CLIENT_BOOKING_CONFLICT 409 must open the popup',
      );
      expect(
        find.byKey(const Key('booking-confirm-submit-error')),
        findsNothing,
        reason: 'the bottom error banner must NOT render for this failure',
      );
      expect(
        fb.rescheduleBookingCalls,
        1,
        reason: 'the first (rejected) attempt is exactly one PATCH call',
      );
      // `HttpBookingRepository.rescheduleBooking` OMITS the wire field
      // entirely when `false` (`allowClientOverlap ? true : null` —
      // `booking_repository.dart:741`) rather than sending a literal
      // `false` — so the first (rejected) attempt's decoded value is
      // `null`, never `false`. Unlike the widget-tier tests
      // (`booking_confirm_test.dart`), which assert on the Dart METHOD
      // parameter (always `false`/`true`) because they mock the repository
      // directly and never touch the wire.
      expect(fb.lastRescheduleAllowClientOverlap, isNull);

      // ── Confirm «Все одно записатись» → resubmits with the override; the
      //    fake flips back to a clean 200, exactly as the flow requires it to
      //    itself between the rejected attempt and the resubmit (see
      //    [FakeBackend.rescheduleClientOverlapConflict]'s own doc). ────────
      fb.rescheduleClientOverlapConflict = false;
      await tester.tap(
        find.byKey(const Key('client-booking-conflict-proceed')),
      );
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.bookingSuccess);
      expect(find.byType(BookingSuccessScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        fb.rescheduleBookingCalls,
        2,
        reason:
            'the first (rejected) attempt PLUS the confirmed resubmit — '
            'never a third call',
      );
      expect(
        fb.lastRescheduleAllowClientOverlap,
        isTrue,
        reason:
            'the resubmit triggered by "Все одно записатись" must carry '
            'allowClientOverlap: true on the WIRE, decoded from the real '
            'PATCH body',
      );
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  // ==========================================================================
  // Test 3 (2026-09-18) — the VENUE-ADDRESS fix, and the CLIENT half of the
  // calendar-CTA gate, on a SALON booking.
  // ==========================================================================
  //
  // WHY THIS IS A SEPARATE TEST AND NOT AN ASSERTION BOLTED ONTO TEST 1
  // ------------------------------------------------------------------
  // Test 1 runs the DEFAULT fixture, where `master-aaa`'s public profile and
  // `booking-1` carry the IDENTICAL address. An "the address renders"
  // assertion there is VACUOUS: the `Master` fallback composes the very same
  // string, so it passes byte-for-byte with the `venue*` override present OR
  // removed. Only a fixture where the two DISAGREE can go red.
  //
  // So this test seeds the shape the bug actually occurred in:
  //   • `publicMasterAddressSuppressed` — the real backend DELIBERATELY nulls
  //     a salon master's USER-level street/buildingNo/city
  //     (`MasterDetailResponse.java:104-127`), so the `Master` the reschedule
  //     helper loads has NO address at all → `formatStreetCityLine` returns
  //     `null` → the recap used to fall back to «Адресу не вказано».
  //   • a DISTINCT salon address on the `Booking` itself (`kSalonVenue*` —
  //     different street AND different building number), which the backend
  //     resolved salon-vs-independent server-side
  //     (`BookingDetailResponse.java:580-648`).
  // The only way «вул. Спаська, 5, Київ» can reach the done screen is through
  // `Booking` → `BookingSlotPickerArgs.venue*` → `BookingConfirmArgs.venue*` →
  // `BookingSuccessArgs.venue*` → `_addressLine`. Every link is real: a real
  // `GET /bookings/booking-1`, the real helper, the real picker, the real
  // confirm submit.
  //
  // It ALSO carries the client half of the calendar gate on the salon shape:
  // a CLIENT rescheduling their own booking keeps «Додати в календар» whether
  // the provider is independent or a salon master (the gate is
  // `isProviderViewer`, never `isReschedule` and never the master's type).
  testWidgets(
    'CLIENT reschedules a SALON booking end-to-end → the done screen renders '
    'the SALON\'s own address (threaded off the Booking) instead of the '
    '«address unknown» placeholder the nulled Master address used to '
    'produce, keeps its arrival note, and still offers «Додати в календар»',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        // A genuine salon booking on the wire (the trio the fixture's own doc
        // prescribes — `salon-xyz` is the id this fake already serves).
        ..bookingMasterType = 'SALON_MASTER'
        ..bookingSalonId = 'salon-xyz'
        ..bookingSalonName = 'Студія Краси «Камелія»'
        // ...whose master therefore has NO personal address on the public
        // profile, exactly as the real backend serves it.
        ..publicMasterAddressSuppressed = true
        // ...while the BOOKING carries the salon's business address.
        ..bookingStreet = FakeBackend.kSalonVenueStreet
        ..bookingBuildingNo = FakeBackend.kSalonVenueBuildingNo
        ..bookingCityLabel = FakeBackend.kSalonVenueCity
        ..bookingLocationNote = FakeBackend.kSalonVenueLocationNote;

      // Composed through the SAME shared formatter `lib/` uses, off the SAME
      // fixture constants the fake serves — never a hand-typed literal (which
      // `scripts/forbid_cyrillic_finder.sh` would reject, and which would
      // silently rot the day the fixture address changed).
      final String expectedVenueLine = formatStreetCityLine(
        street: FakeBackend.kSalonVenueStreet,
        buildingNo: FakeBackend.kSalonVenueBuildingNo,
        city: FakeBackend.kSalonVenueCity,
      )!;
      // GUARD ON THE GUARD — if this ever stops holding, the fixture has been
      // edited into one where the assertion below could not fail.
      expect(
        expectedVenueLine,
        isNot(
          formatStreetCityLine(
            street: FakeBackend.kPublicMasterStreet,
            buildingNo: FakeBackend.kPublicMasterBuildingNo,
            city: FakeBackend.kPublicMasterCity,
          ),
        ),
        reason:
            'the venue address MUST differ from the master\'s own, or this '
            'test cannot distinguish the fix from the fallback',
      );

      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);

      await tester.tap(find.byKey(const Key('client-nav-tile-3')));
      await AppHarness.settle(tester);
      expect(find.byType(MyBookingsScreen), findsOneWidget);
      await tester.tap(find.byType(BookingCard));
      await AppHarness.settle(tester);
      expect(find.byType(BookingDetailScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('booking-detail-reschedule')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.bookingSlots);

      await pickNewDateAndTime(tester);
      expect(find.byType(BookingConfirmScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.bookingSuccess);
      expect(find.byType(BookingSuccessScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(fb.rescheduleBookingCalls, 1);

      final AppLocalizations successL10n = l10nOf(tester, BookingSuccessScreen);
      final Finder recap = find.byKey(const Key('booking-success-visit-card'));

      // ── POSITIVE CONTROL, FIRST. ──────────────────────────────────────────
      // Every assertion below is about what the recap says; if the recap were
      // gone (or emptied) the absence assertions would all pass for the wrong
      // reason. Pin that it is there AND rendering real booked data before
      // asserting anything is missing from it.
      expect(recap, findsOneWidget);
      expect(
        find.descendant(
          of: recap,
          // FakeBackend fixture DATA (the seeded serviceName for
          // `pub-assign-1`) echoed back from the wire verbatim, never
          // translated — the same exemption Test 1 takes.
          // i18n-finder-ok: seeded serviceName, locale-invariant wire data
          matching: find.text('Манікюр з покриттям'),
        ),
        findsOneWidget,
        reason: 'the recap must still be a real recap, not an empty shell',
      );

      // ── THE FIX: the value MOVED. ─────────────────────────────────────────
      expect(
        find.descendant(of: recap, matching: find.text(expectedVenueLine)),
        findsOneWidget,
        reason:
            'the done screen must render the SALON address the Booking '
            'carries — the Master it was composing from has none',
      );
      expect(
        find.descendant(
          of: recap,
          matching: find.text(successL10n.bookingAddressUnknown),
        ),
        findsNothing,
        reason:
            'the «address unknown» placeholder is exactly the defect this '
            'change removed; its absence is only meaningful paired with the '
            'positive assertion above',
      );
      // The arrival hint rides the same venue-first precedence.
      expect(
        find.descendant(
          of: recap,
          matching: find.text(FakeBackend.kSalonVenueLocationNote),
        ),
        findsOneWidget,
        reason: 'venueLocationNote must reach the recap\'s detail row',
      );

      // ── The CLIENT still gets the calendar CTA on a SALON booking too. ────
      expect(
        find.byKey(const Key('booking-success-add-calendar')),
        findsOneWidget,
        reason:
            'the provider-viewer gate keys off WHO is acting, never off the '
            'master\'s type — a client keeps the button on a salon booking',
      );
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );
}
