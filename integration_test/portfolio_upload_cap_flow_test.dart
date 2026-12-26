// Phase 405 / 613 — fake-backed E2E, the cap + failure half of the portfolio
// upload flows (split out of `portfolio_upload_flow_test.dart` for the
// per-file runtime budget; shared drivers in
// `support/portfolio_flow_support.dart`):
//   • the cap (phase 613, MED-39): at 30 the add tile stays and a tap shows
//     the limit error with no sheet / picker; a 409 PORTFOLIO_LIMIT_REACHED
//     shows the same error;
//   • a 503 busy leaves a failed tile; retry succeeds; discard removes it;
//   • a 403 mid-session shows the no-permission snack and re-reads the list.
//
// Assertions target user-visible outcomes and KEYS, never the pending id
// scheme. The 403-on-add case asserts NO failed tile is left behind (S3 — its
// retry could only 403 again).
//
// Runs headless: `flutter test integration_test/portfolio_upload_cap_flow_test.dart
// -d flutter-tester`.

import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/shared/feedback/photo_upload_pill.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart'
    show VelvetSnackVariant;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/app_harness.dart';
import 'support/fixture_avatar_gateway.dart';
import 'support/portfolio_flow_support.dart';

void main() {
  ensureE2eBinding();
  registerPortfolioFlowHooks();

  // ── Cap / failures ────────────────────────────────────────────────────────

  testWidgets('the cap (MED-39): at 30 photos the add tile stays; a tap opens '
      'no source sheet and no picker and shows the limit error; after a '
      'delete a server 409 PORTFOLIO_LIMIT_REACHED shows the same error and '
      'stores nothing', (tester) async {
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.salonOwner;
    for (int i = 0; i < kPortfolioMaxPhotos; i++) {
      fb.ownerSalonPortfolioRows.add(fb.portfolioRow('SALON', pfOwnerSalon));
    }
    final FixtureAvatarGateway gateway = FixtureAvatarGateway();
    final GoRouter router = await pfBootAs(
      tester,
      fb,
      UserRole.salonOwner,
      gateway: gateway,
    );
    await pfOpenManage(tester, router, pfOwnerSalon);
    await pfScrollTo(tester, pfPhoto('pf-1'));
    pfExpectSalonCount(tester, kPortfolioMaxPhotos);
    expect(pfBadge('pf-1'), findsOneWidget, reason: 'still deletable at cap');

    // ── Full: the tile is there; a tap = the limit error, nothing opens ──
    final String limitError = pfL10n(
      tester,
    ).uploadErrorPortfolioLimit(kPortfolioMaxPhotos);
    await pfScrollToAddTile(tester);
    expect(find.byKey(pfAddTile), findsOneWidget);
    await AppHarness.tapVisible(tester, find.byKey(pfAddTile));
    await pfWaitSnack(tester, limitError);
    expect(find.byKey(const Key('image-source-gallery')), findsNothing);
    expect(gateway.lastLimit, isNull, reason: 'no picker at the cap');
    expect(gateway.picks, 0);
    expect(fb.portfolioUploadUris, isEmpty);
    await pfWaitSnackGone(tester, limitError);

    await pfDeleteVia(tester, 'pf-1');
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoDeleted);
    pfExpectSalonCount(tester, kPortfolioMaxPhotos - 1);
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoDeleted);

    // The server is authoritative (e.g. another manager filled the slot).
    fb.failPortfolioUploads(409, code: 'PORTFOLIO_LIMIT_REACHED');
    await pfAddFromGallery(tester);
    await pfWaitPill(tester, limitError);
    pfExpectPillVariant(VelvetSnackVariant.error);
    // The message is shown in full (wrapped, not clipped) and carries no
    // «no Material ancestor» fallback underline.
    final Finder limitText = find.descendant(
      of: find.descendant(
        of: find.byKey(PhotoUploadPill.pillKey),
        matching: find.text(limitError),
      ),
      matching: find.byType(RichText),
    );
    expect(
      tester.renderObject<RenderParagraph>(limitText).didExceedMaxLines,
      isFalse,
    );
    expect(
      tester.widget<RichText>(limitText).text.style?.decoration,
      isNot(TextDecoration.underline),
    );
    // MED-E05: the 409 keeps no failed tile.
    expect(pfPendingTile(), findsNothing);
    expect(gateway.lastLimit, 1, reason: 'one free slot');
    expect(fb.portfolioUploadUris, hasLength(1));
    expect(fb.ownerSalonPortfolioRows, hasLength(kPortfolioMaxPhotos - 1));
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('503 busy: a failed tile with retry; retry re-sends and the '
      'photo lands; a second 503 → discard removes the failed tile and '
      'stores nothing', (tester) async {
    final FakeBackend fb = FakeBackend(
      masterRowId: pfMasterRow,
      wirePortfolio: true,
    )..currentRole = UserRole.independentMaster;
    await pfBootAs(tester, fb, UserRole.independentMaster);
    await pfOpenOwnMasterProfile(tester);

    fb.failPortfolioUploads(503, retryAfterSeconds: 2);
    await pfAddFromGallery(tester);
    // Phase 617 (MED-49) — a gallery batch ends in ONE summary on the pill:
    // «Не вдалося додати фото: 1 з 1».
    final String batchFailed = pfL10n(tester).portfolioPhotosAddFailed(1, 1);
    await pfWaitPill(tester, batchFailed);
    final Finder failedRetry = find.descendant(
      of: pfPendingTile(),
      matching: find.byKey(const Key('upload-retry')),
    );
    await AppHarness.pumpUntilFound(tester, failedRetry);
    expect(fb.masterPortfolioRows, isEmpty);
    await pfWaitPillGone(tester);

    // ── Retry succeeds ──
    fb.failPortfolioUploads(null);
    await AppHarness.tapVisible(tester, failedRetry);
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoAdded);
    await AppHarness.pumpUntilGone(tester, pfPendingTile());
    expect(pfPhoto('pf-1'), findsOneWidget);
    expect(fb.portfolioUploadUris, hasLength(2), reason: 'the SAME photo');
    pfExpectCount(tester, 1);
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoAdded);

    // ── Discard ──
    fb.failPortfolioUploads(503, retryAfterSeconds: 2);
    await pfAddFromGallery(tester);
    await AppHarness.pumpUntilFound(tester, failedRetry);
    pfExpectCount(tester, 2);
    await AppHarness.tapVisible(
      tester,
      pfKeyed('portfolio-pending-discard-').first,
    );
    await AppHarness.pumpUntilGone(tester, pfPendingTile());
    pfExpectCount(tester, 1);
    expect(fb.masterPortfolioRows, hasLength(1));
    expect(fb.portfolioUploadUris, hasLength(3));
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('403 mid-session on add (the role changed): the no-permission '
      'snack, the portfolio list is re-read from the server, and no failed '
      'tile is left to retry', (tester) async {
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.salonAdmin;
    fb.adminSalonPortfolioRows.add(fb.portfolioRow('SALON', pfSharedSalon));
    final GoRouter router = await pfBootAs(tester, fb, UserRole.salonAdmin);
    await pfOpenManage(tester, router, pfSharedSalon);
    await pfScrollToLoadedSalonRail(tester);
    expect(find.byKey(pfAddTile), findsOneWidget);
    final int readsBefore = fb.portfolioReadUris.length;

    fb.failPortfolioUploads(403);
    await pfAddFromGallery(tester);
    await pfWaitSnack(tester, pfL10n(tester).uploadErrorForbidden);
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.portfolioReadUris.length > readsBefore,
      description: 'the salon portfolio to be re-read after the 403',
    );
    expect(
      fb.portfolioReadUris.skip(readsBefore).map((Uri u) => u.path),
      everyElement('/api/v1/salons/$pfSharedSalon/portfolio'),
    );
    expect(pfPhoto('pf-1'), findsOneWidget);
    expect(fb.adminSalonPortfolioRows, hasLength(1));
    // S3 — no failed tile is left behind: its retry could only 403 again.
    await AppHarness.pumpUntilGone(tester, pfPendingTile());
    expect(find.byKey(const Key('upload-retry')), findsNothing);
    pfExpectSalonCount(tester, 1);
  }, timeout: const Timeout(Duration(seconds: 90)));
}
