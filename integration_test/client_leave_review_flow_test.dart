// Phase 14.6 (CLIENT leave-review) — E2E: the «МОЇ ЗАПИСИ» → «Деталі запису»
// → «Відгук про майстра» → submit journey.
//
// WHY THIS FILE EXISTS (Step 2.7 Rule 3b — integration-test gate)
// --------------------------------------------------------------
// leave_review_screen_test.dart proves each surface in isolation: the rating
// gate, the star fill, the createReview call args, the success pop +
// VelvetSnack, the `!canReview` info state, and the booking-detail entry
// CTA's presence + push. NONE of them proves the REAL journey wired together
// against a mutating backend:
//
//   1. CLIENT logs in and opens the Записи branch.
//   2. A COMPLETED, still-reviewable booking is visible in Минулі («Виконано»).
//   3. Opening it lands on «Деталі запису» with the «Залишити відгук» CTA.
//   4. Tapping it PUSHES «Відгук про майстра» onto the Записи branch.
//   5. Rating 5 + a comment + submit fires POST /reviews carrying the exact
//      bookingId/rating/comment, and the server flips the booking's canReview
//      false.
//   6. The screen thanks the client («Дякуємо за відгук!») and pops back to the
//      detail, whose invalidated re-fetch now HIDES the leave-review CTA (a
//      second review is no longer offered).
//
// The FakeBackend seeds `booking-1` COMPLETED + canReview:true and flips
// canReview false on the review POST, so the detail re-fetch reflects the move.
//
// KEY POLICY (AppHarness): all TAPS are key-based; Ukrainian text appears in
// CONTENT ASSERTIONS only, and status copy is asserted through l10n.

import 'dart:async';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_detail_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/leave_review_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/my_bookings_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_card.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/bookings_tab_bar.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/star_rating_input.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/asset_star_finder.dart';
import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/pixel_census.dart';
import '../test/helpers/rendered_image_url.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';
import 'support/nav_bar_probe.dart';
import 'support/edge_to_edge_inset.dart';

void main() {
  ensureE2eBinding();

  setUp(() {
    installOverflowGuard();
    // Phase 9.7 — open the media allow-list to the fixture host and serve a
    // decodable image, so a seeded master photo is actually rendered.
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoaded);
  });
  tearDown(() async {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    await AppHarness.tearDownHarness();
  });

  // The rendered centre colour of the five input stars, in order — the shared
  // pixel helper (fix/review-stars-fill: the old OUTLINE asset left a
  // "filled" star's centre the ground colour).
  Future<List<(int, int, int)>> starCentres(WidgetTester tester) =>
      assetStarCentreColors(
        tester,
        find.descendant(
          of: find.byType(StarRatingInput),
          matching: findAssetStar(),
        ),
      );

  AppLocalizations l10nOf(WidgetTester tester, Type screen) =>
      AppLocalizations.of(tester.element(find.byType(screen)));

  testWidgets(
    'CLIENT opens a COMPLETED booking, leaves a 5★ review with a comment, and '
    'the detail hides the leave-review CTA afterwards',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        // Seed the booking as a finished, still-reviewable visit.
        ..bookingStatus = 'COMPLETED'
        ..bookingCanReview = true;
      final GoRouter router = await AppHarness.boot(tester, fb);

      // Cold start → /login.
      expect(find.byKey(const ValueKey<String>('login_email')), findsOneWidget);
      await AppHarness.loginAs(tester, fb, UserRole.client);

      // ── 1. Open the Записи branch (bottom-nav tile 3). ────────────────────
      await tester.tap(find.byKey(const Key('client-nav-tile-3')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.clientBookings);
      expect(find.byType(MyBookingsScreen), findsOneWidget);

      // ── 2. Switch to Минулі — the COMPLETED booking lives there. ──────────
      final AppLocalizations tabsL10n = l10nOf(tester, MyBookingsScreen);
      await tester.tap(
        find.descendant(
          of: find.byType(MyBookingsTabBar),
          matching: find.text(tabsL10n.myBookingsTabPast),
        ),
      );
      await AppHarness.settle(tester);

      expect(
        find.byKey(const ValueKey<String>('service-booking-1')),
        findsOneWidget,
        reason: 'the COMPLETED booking must appear under Минулі',
      );
      expect(
        find.text(tabsL10n.bookingStatusCompleted),
        findsOneWidget,
        reason: 'the card must carry the «Виконано» status badge',
      );

      // ── 3. Open «Деталі запису» → the leave-review CTA is offered. ────────
      await tester.tap(find.byType(BookingCard));
      await AppHarness.settle(tester);
      // `/bookings/:bookingId` is a child GoRoute INSIDE the client shell's
      // bookings branch, reached via `context.push` — so `matches.last` stays a
      // ShellRouteMatch and plain `expectLocation` reads the stale branch root
      // `/bookings`. Only the drill-down resolver sees the pushed leaf.
      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.bookingDetail('booking-1'),
      );
      expect(find.byType(BookingDetailScreen), findsOneWidget);
      expect(
        find.byKey(const Key('booking-detail-leave-review')),
        findsOneWidget,
        reason: 'a reviewable COMPLETED booking must offer «Залишити відгук»',
      );

      // ── 4. Tap it → «Відгук про майстра» is pushed. ───────────────────────
      await tester.tap(find.byKey(const Key('booking-detail-leave-review')));
      await AppHarness.settle(tester);
      expect(find.byType(LeaveReviewScreen), findsOneWidget);
      // Phase 9.7 — the seeded booking carries no masterAvatarUrl, so the
      // master card keeps the gradient glyph (the photo half is the test below).
      expectAvatarFallback(
        tester,
        find.byKey(const Key('leave-review-master-card')),
      );

      // ── 5. Rate 4 → stars 1-4 PAINT solid, star 5 stays faint (regression:
      // the outline star.svg rendered a "filled" star as a ring). Then rate 5,
      // write a comment, submit. ─────────────────────────────────────────────
      await tester.tap(find.byKey(const ValueKey<String>('review-star-4')));
      await AppHarness.settle(tester);
      (int, int, int) rgb(Color c) =>
          (channel8(c.r), channel8(c.g), channel8(c.b));
      final (int, int, int) filled = rgb(BrandColors.accent);
      final (int, int, int) empty = rgb(BrandColors.faint);
      expect(
        await starCentres(tester),
        <(int, int, int)>[filled, filled, filled, filled, empty],
        reason: 'after tapping the 4th star, stars 1-4 are painted solid',
      );

      await tester.tap(find.byKey(const ValueKey<String>('review-star-5')));
      await AppHarness.settle(tester);
      // The live readout confirms the 5★ selection registered.
      final AppLocalizations reviewL10n = l10nOf(tester, LeaveReviewScreen);
      expect(find.text(reviewL10n.reviewRatingLabel5), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('leave-review-comment')),
        'Дуже задоволена, дякую!',
      );
      await AppHarness.settle(tester);

      // Phase 784 — in the real shell the form runs to the screen bottom,
      // behind the button and the nav pill.
      final Size screen =
          tester.view.physicalSize / tester.view.devicePixelRatio;
      final Rect form = tester.getRect(
        find.descendant(
          of: find.byType(LeaveReviewScreen),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      final Rect submit = tester.getRect(
        find.byKey(const Key('leave-review-submit')),
      );
      // Half a logical pixel of slack: on a device the pixel ratio is not a
      // whole number, so the two sides differ by float rounding.
      expect(form.bottom, moreOrLessEquals(screen.height, epsilon: 0.5));
      expect(submit.bottom, lessThanOrEqualTo(restingPill(tester).top + 0.5));

      await tester.tap(find.byKey(const Key('leave-review-submit')));
      await AppHarness.settle(tester);

      // ── 6. POST /reviews fired with the exact payload; canReview flipped. ─
      expect(fb.createReviewCalls, 1, reason: 'exactly one POST /reviews');
      expect(fb.lastReviewBookingId, 'booking-1');
      expect(fb.lastReviewRating, 5);
      expect(fb.lastReviewComment, 'Дуже задоволена, дякую!');
      expect(
        fb.bookingCanReview,
        isFalse,
        reason: 'the server marks the booking no longer reviewable',
      );

      // The thank-you VelvetSnack surfaced…
      expectVelvetSnack(
        reviewL10n.reviewSubmitSuccess,
        variant: VelvetSnackVariant.success,
      );

      // ── 7. Popped back to the detail, which now HIDES the entry CTA. ──────
      expect(
        find.byType(LeaveReviewScreen),
        findsNothing,
        reason: 'a successful submit pops back to the detail',
      );
      expect(find.byType(BookingDetailScreen), findsOneWidget);
      // The invalidate re-fetch lands after settle returns on a real device.
      await AppHarness.pumpUntilGone(
        tester,
        find.byKey(const Key('booking-detail-leave-review')),
      );
      expect(
        find.byKey(const Key('booking-detail-leave-review')),
        findsNothing,
        reason:
            'the invalidated detail re-fetch re-resolved canReview:false — a '
            'second review is no longer offered',
      );

      // Drain the dwell Timer so none is pending at teardown.
      await pumpPastVelvetSnack(tester);
    },
  );

  testWidgets(
    'Phase 9.7 — «Залишити відгук» shows the master photo the booking carries',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..bookingStatus = 'COMPLETED'
        ..bookingCanReview = true
        ..bookingMasterAvatarUrl = 'https://media.test/avatars/master-aaa.png';
      await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);

      await tester.tap(find.byKey(const Key('client-nav-tile-3')));
      await AppHarness.settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(MyBookingsTabBar),
          matching: find.text(
            l10nOf(tester, MyBookingsScreen).myBookingsTabPast,
          ),
        ),
      );
      await AppHarness.settle(tester);
      await tester.tap(find.byType(BookingCard));
      await AppHarness.settle(tester);
      expect(find.byType(BookingDetailScreen), findsOneWidget);

      // «Деталі запису» first: wire `masterAvatarUrl` →
      // `Booking.masterAvatarUrl` → `MasterStrip.fromBooking` → the rendered
      // image provider in the counterparty header.
      final Finder detailStrip = find.byKey(
        const Key('booking-detail-master-strip'),
      );
      await tester.ensureVisible(detailStrip);
      await tester.pumpAndSettle();
      expect(renderedImageUrls(tester, within: detailStrip), <String>[
        'https://media.test/avatars/master-aaa.png',
      ]);

      await tester.tap(find.byKey(const Key('booking-detail-leave-review')));
      await AppHarness.settle(tester);
      expect(find.byType(LeaveReviewScreen), findsOneWidget);

      // Wire `masterAvatarUrl` → `Booking.masterAvatarUrl` →
      // `MasterFeedbackCard.avatarImageUrl` → the rendered image provider.
      expect(
        renderedImageUrls(
          tester,
          within: find.byKey(const Key('leave-review-master-card')),
        ),
        <String>['https://media.test/avatars/master-aaa.png'],
      );
    },
  );
  testWidgets(
    'Phase 9.7 — «Деталі запису» falls back to the glyph when the booking '
    'carries no master photo',
    (tester) async {
      // `bookingMasterAvatarUrl` left at its `null` default: the wire body
      // carries `masterAvatarUrl: null`.
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..bookingStatus = 'COMPLETED'
        ..bookingCanReview = true;
      await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);

      await tester.tap(find.byKey(const Key('client-nav-tile-3')));
      await AppHarness.settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(MyBookingsTabBar),
          matching: find.text(
            l10nOf(tester, MyBookingsScreen).myBookingsTabPast,
          ),
        ),
      );
      await AppHarness.settle(tester);
      await tester.tap(find.byType(BookingCard));
      await AppHarness.settle(tester);
      expect(find.byType(BookingDetailScreen), findsOneWidget);

      final Finder detailStrip = find.byKey(
        const Key('booking-detail-master-strip'),
      );
      await tester.ensureVisible(detailStrip);
      await tester.pumpAndSettle();
      expectAvatarFallback(tester, detailStrip);
    },
  );
  // ── Phase 422 — edge-to-edge: the pinned submit CTA clears the system bar ─
  //
  // The review screen is reached two ways. Inside the client shell (the flow
  // above) the ClientBottomNav sits under it and absorbs the bottom inset. From
  // the notification feed (`/notifications/bookings/:id/review`, the Phase 364
  // root-level alias the review push deep-links into) there is NO shell, so the
  // screen's own SafeArea is the ONLY thing between the pinned «Надіслати» CTA
  // and a 48 dp 3-button navigation bar. Pre-422 that SafeArea was
  // `bottom: false`: under edge-to-edge the CTA was drawn under the bar.
  testWidgets(
    'phase 422 — from the notification feed (no shell), under a 48 dp system '
    'inset the submit CTA sits above the navigation bar and a tap submits',
    (tester) async {
      final double inset = simulateBottomSystemInset(tester);
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..bookingStatus = 'COMPLETED'
        ..bookingCanReview = true;
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);

      // The feed-scoped detail alias — what a notification tap opens.
      unawaited(router.push(RouteNames.notificationBookingDetail('booking-1')));
      await AppHarness.settle(tester);
      expect(find.byType(BookingDetailScreen), findsOneWidget);
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('booking-detail-leave-review')),
      );
      await AppHarness.settle(tester);
      expect(find.byType(LeaveReviewScreen), findsOneWidget);
      AppHarness.expectLocation(
        router,
        RouteNames.notificationBookingReview('booking-1'),
      );

      await tester.tap(find.byKey(const ValueKey<String>('review-star-5')));
      await AppHarness.settle(tester);

      final Finder submit = find.byKey(const Key('leave-review-submit'));
      expectAboveBottomInset(tester, submit, inset, what: 'the submit CTA');

      await tester.tap(submit);
      await AppHarness.settle(tester);

      expect(fb.createReviewCalls, 1, reason: 'exactly one POST /reviews');
      expect(fb.lastReviewBookingId, 'booking-1');
      expect(fb.lastReviewRating, 5);
      expect(find.byType(LeaveReviewScreen), findsNothing);
      await pumpPastVelvetSnack(tester);
    },
  );
}
