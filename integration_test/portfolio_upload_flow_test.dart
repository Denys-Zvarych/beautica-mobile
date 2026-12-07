// Phase 405 (9.10) — fake-backed E2E: add / delete portfolio photos from the
// rail, for every editor role, over the REAL router + screens +
// `PortfolioEditController` + `MediaPickService` + `HttpMediaUploadRepository`
// + generated clients. Only the native pick / crop plugin is replaced, by the
// shared headless `FixtureAvatarGateway` (REUSE-FIRST — it is media-kind
// agnostic; the fixture JPEG goes through the real pipeline).
//
// Proves, end to end:
//   • INDEPENDENT_MASTER: add → pending tile + progress → the photo lands
//     FIRST, «Фото додано», counter n → n+1; delete dialog (back out keeps,
//     confirm removes); a failed delete brings the photo back + snack;
//   • the upload survives a tab switch (the screen holds the auto-dispose
//     write controller with `ref.listen`) — then a CLIENT sees the photo on
//     the public master profile, with no add tile and no delete badges;
//   • the SALON_OWNER adds on «Про салон» of their SECOND salon (request to
//     THAT salon's path); the SALON_ADMIN of the same salon deletes the
//     owner-uploaded photo, and the owner deletes the admin-uploaded one (no
//     uploader gating, O3/D8); the admin gets no logo / cover edit but does
//     get portfolio edit;
//   • a CLIENT sees an owner-added photo on the public salon profile, with no
//     add tile and no delete badges;
//
// The cap / 503 / 403 flows live in `portfolio_upload_cap_flow_test.dart`
// (split for the per-file runtime budget; shared drivers in
// `support/portfolio_flow_support.dart`).
//
// Assertions target user-visible outcomes and KEYS (the add tile, per-photo
// keys, the pending-tile key PREFIX, the dialog keys), never the pending id
// scheme or how the rail watches progress. The 403-on-add case asserts NO
// failed tile is left behind (S3 — its retry could only 403 again).
//
// Runs headless: `flutter test integration_test/portfolio_upload_flow_test.dart
// -d flutter-tester`.

import 'dart:async';

import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/core/widgets/upload_state_overlay.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/public_master_profile_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/app_harness.dart';
import 'support/fixture_avatar_gateway.dart';
import 'support/portfolio_flow_support.dart';

void main() {
  ensureE2eBinding();
  registerPortfolioFlowHooks();

  // ── INDEPENDENT_MASTER ────────────────────────────────────────────────────

  testWidgets('INDEPENDENT_MASTER adds a photo: pending tile + progress, then '
      'it lands FIRST with «Фото додано» and the counter 1 → 2; delete: back '
      'out keeps it, confirm removes it; a failed delete brings the photo '
      'back with the delete-failed snack', (tester) async {
    final FakeBackend fb = FakeBackend(
      masterRowId: pfMasterRow,
      wirePortfolio: true,
      portfolioUploadDelay: const Duration(milliseconds: 1500),
    )..currentRole = UserRole.independentMaster;
    fb.masterPortfolioRows.add(fb.portfolioRow('MASTER', pfMasterRow)); // pf-1
    final FixtureAvatarGateway gateway = FixtureAvatarGateway();
    await pfBootAs(tester, fb, UserRole.independentMaster, gateway: gateway);
    await pfOpenOwnMasterProfile(tester);
    await pfScrollTo(tester, pfPhoto('pf-1'));
    pfExpectCount(tester, 1);

    // ── Add ──
    await pfAddFromGallery(tester);
    await AppHarness.pumpUntilFound(
      tester,
      find.descendant(
        of: pfPendingTile(),
        matching: find.byType(UploadProgressOverlay),
      ),
    );
    pfExpectCount(tester, 2);
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoAdded);
    await AppHarness.pumpUntilGone(tester, pfPendingTile());
    expect(pfPhoto('pf-2'), findsOneWidget);
    pfExpectLeftOf(tester, pfPhoto('pf-2'), pfPhoto('pf-1'));
    pfExpectCount(tester, 2);
    expect(fb.portfolioUploadUris.map((Uri u) => u.path), <String>[
      '/api/v1/media/portfolio',
    ]);
    expect(fb.portfolioUploadPartNames, <List<String>>[
      <String>['file'],
    ]);
    // Phase 613 (MED-33) — the gallery multi-pick, no crop step.
    expect(gateway.lastLimit, kPortfolioMaxPhotos - 1, reason: 'free slots');
    expect(gateway.cropCalls, 0, reason: 'portfolio photos are not cropped');
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoAdded);

    // ── Delete: back out keeps the photo ──
    await pfDeleteVia(tester, 'pf-2', confirm: false);
    expect(find.byKey(pfDeleteDialog), findsNothing);
    expect(pfPhoto('pf-2'), findsOneWidget);
    expect(fb.portfolioDeleteUris, isEmpty);

    // ── Delete: confirm removes it ──
    await pfDeleteVia(tester, 'pf-2');
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoDeleted);
    expect(pfPhoto('pf-2'), findsNothing);
    expect(pfPhoto('pf-1'), findsOneWidget);
    pfExpectCount(tester, 1);
    expect(fb.portfolioDeleteUris.map((Uri u) => u.path), <String>[
      '/api/v1/media/portfolio/pf-2',
    ]);
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoDeleted);

    // ── A failed delete: the photo comes back + the delete-failed snack ──
    fb.failPortfolioDeletes(500);
    await pfDeleteVia(tester, 'pf-1');
    await pfWaitSnack(tester, pfL10n(tester).portfolioDeleteFailed);
    expect(pfPhoto('pf-1'), findsOneWidget);
    expect(fb.portfolioDeleteUris, hasLength(2));
    expect(fb.masterPortfolioRows, hasLength(1));
    pfExpectCount(tester, 1);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('INDEPENDENT_MASTER: an upload in flight SURVIVES a switch to '
      '«Послуги» and back (the screen holds the write controller); one that '
      'LANDS while «Послуги» is open still shows «Фото додано»; then a '
      'CLIENT sees the photo on the public master profile — no add tile, no '
      'delete badges', (tester) async {
    final FakeBackend fb = FakeBackend(
      masterRowId: pfMasterRow,
      wirePortfolio: true,
      portfolioUploadDelay: const Duration(seconds: 4),
    )..currentRole = UserRole.independentMaster;
    final GoRouter router = await pfBootAs(
      tester,
      fb,
      UserRole.independentMaster,
    );
    await pfOpenOwnMasterProfile(tester);

    await pfAddFromGallery(tester);
    await AppHarness.pumpUntilFound(tester, pfPendingTile());

    // «Послуги» unmounts the «Про мене» rail — the rail's own watch of the
    // write controller goes away while the upload is still in flight. No
    // settle here: the in-flight overlay may keep frames scheduled.
    final Finder services = find.byKey(const Key('master-profile-tab-1'));
    await Scrollable.ensureVisible(tester.element(services), alignment: 0.5);
    await tester.pump();
    await tester.tap(services);
    await AppHarness.pumpUntilGone(tester, find.byType(PortfolioRail));
    // Still in flight: the reply (held by `portfolioUploadDelay`) has not
    // landed, so no result snack yet. (The fake stores the row BEFORE the
    // delay, so the row list is no signal.)
    expect(find.text(pfL10n(tester).portfolioPhotoAdded), findsNothing);
    expect(fb.portfolioUploadUris, hasLength(1));

    final Finder about = find.byKey(const Key('master-profile-tab-0'));
    await Scrollable.ensureVisible(tester.element(about), alignment: 0.5);
    await tester.pump();
    await tester.tap(about);
    // Back BEFORE the reply lands: the SAME upload is still pending (a
    // disposed controller would have cancelled it and come back empty).
    await AppHarness.pumpUntilFound(tester, pfPendingTile());
    expect(find.text(pfL10n(tester).portfolioPhotoAdded), findsNothing);
    await AppHarness.pumpUntilGone(tester, pfPendingTile());
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-1'));
    pfExpectCount(tester, 1);
    expect(fb.portfolioUploadUris, hasLength(1), reason: 'never re-sent');
    await AppHarness.settle(tester);

    // ── Q1: an upload that LANDS while «Послуги» is open still shows
    // «Фото додано» (the snack is not tied to the unmounted rail) ──
    await pfAddFromGallery(tester);
    await AppHarness.pumpUntilFound(tester, pfPendingTile());
    await Scrollable.ensureVisible(tester.element(services), alignment: 0.5);
    await tester.pump();
    await tester.tap(services);
    await AppHarness.pumpUntilGone(tester, find.byType(PortfolioRail));
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoAdded);
    expect(
      find.byType(PortfolioRail),
      findsNothing,
      reason: 'the snack showed while the rail was still unmounted',
    );
    expect(fb.portfolioUploadUris, hasLength(2));
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoAdded);
    await Scrollable.ensureVisible(tester.element(about), alignment: 0.5);
    await tester.pump();
    await tester.tap(about);
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-2'));
    pfExpectCount(tester, 2);
    await AppHarness.settle(tester);

    // ── A CLIENT on the public master profile ──
    await pfSwitchUser(tester, fb, UserRole.client);
    unawaited(router.push(RouteNames.masterPublicProfile(pfMasterRow)));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('public-master-profile-about-tab')),
    );
    expect(find.byType(PublicMasterProfileScreen), findsOneWidget);
    await pfScrollTo(
      tester,
      pfPhoto('pf-1'),
      within: find.byType(PublicMasterProfileScreen),
    );
    expect(pfPhoto('pf-1'), findsOneWidget);
    expect(find.byKey(pfAddTile), findsNothing);
    expect(find.byType(PortfolioAddTile), findsNothing);
    expect(pfAnyBadge(), findsNothing);
    expect(pfPendingTile(), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 150)));

  // ── SALON — owner and admin manage the SAME salon ─────────────────────────

  testWidgets('one salon, two managers: the OWNER adds on «Про салон» of '
      'their SECOND salon (that salon\'s path); the ADMIN gets portfolio edit '
      'but no logo / cover edit, adds a photo and deletes the OWNER\'s; the '
      'OWNER then deletes the ADMIN\'s — no uploader gating', (tester) async {
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.salonOwner;
    fb.mySalons.add(<String, dynamic>{
      'id': pfSharedSalon,
      'ownerId': 'user-owner-1',
      'name': 'Студія «Друга»',
      'city': 'Київ',
      'cityId': 'city-kyiv',
      'oblastId': 'oblast-kyiv',
      'street': 'Хрещатик',
      'buildingNo': '12',
      'isActive': true,
      'isPrimary': false,
    });
    final GoRouter router = await pfBootAs(tester, fb, UserRole.salonOwner);

    // ── OWNER adds to salon #2 ──
    await pfOpenManage(tester, router, pfSharedSalon);
    expect(find.byKey(const Key('salon-logo-editor')), findsOneWidget);
    await pfScrollToSalonRail(tester);
    pfExpectCount(tester, 0);
    await pfAddFromGallery(tester);
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoAdded);
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-1')); // owner's
    pfExpectCount(tester, 1);
    expect(fb.portfolioUploadUris.map((Uri u) => u.path), <String>[
      '/api/v1/salons/$pfSharedSalon/portfolio',
    ]);
    expect(fb.ownerSalonPortfolioRows, isEmpty, reason: 'never salon #1');
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoAdded);

    // ── ADMIN: portfolio edit yes, logo / cover no ──
    await pfSwitchUser(tester, fb, UserRole.salonAdmin);
    await pfOpenManage(tester, router, pfSharedSalon);
    expect(find.byKey(const Key('salon-cover-edit')), findsNothing);
    expect(find.byKey(const Key('salon-logo-edit-badge')), findsNothing);
    expect(find.byKey(const Key('salon-logo-editor')), findsNothing);
    await pfScrollToSalonRail(tester);
    expect(find.byKey(pfAddTile), findsOneWidget);
    expect(pfBadge('pf-1'), findsOneWidget, reason: 'the OWNER\'s photo');

    await pfAddFromGallery(tester);
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoAdded);
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-2')); // admin's
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoAdded);

    await pfDeleteVia(tester, 'pf-1');
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoDeleted);
    expect(pfPhoto('pf-1'), findsNothing);
    expect(pfPhoto('pf-2'), findsOneWidget);
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoDeleted);

    // ── OWNER deletes the ADMIN's photo ──
    await pfSwitchUser(tester, fb, UserRole.salonOwner);
    await pfOpenManage(tester, router, pfSharedSalon);
    await pfScrollToSalonRail(tester);
    expect(pfBadge('pf-2'), findsOneWidget, reason: 'the ADMIN\'s photo');
    await pfDeleteVia(tester, 'pf-2');
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoDeleted);
    expect(pfPhoto('pf-2'), findsNothing);
    pfExpectCount(tester, 0);

    expect(fb.portfolioUploadUris.map((Uri u) => u.path), <String>[
      '/api/v1/salons/$pfSharedSalon/portfolio',
      '/api/v1/salons/$pfSharedSalon/portfolio',
    ]);
    expect(fb.portfolioDeleteUris.map((Uri u) => u.path), <String>[
      '/api/v1/salons/$pfSharedSalon/portfolio/pf-1',
      '/api/v1/salons/$pfSharedSalon/portfolio/pf-2',
    ]);
    expect(fb.adminSalonPortfolioRows, isEmpty);
  }, timeout: const Timeout(Duration(seconds: 180)));

  testWidgets('SALON_OWNER adds on «Про салон»; a CLIENT then sees the photo '
      'on the public salon profile — no add tile, no delete badges', (
    tester,
  ) async {
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.salonOwner;
    fb.ownerSalonPortfolioRows.add(
      fb.portfolioRow('SALON', pfOwnerSalon), // pf-1
    );
    final GoRouter router = await pfBootAs(tester, fb, UserRole.salonOwner);
    await pfOpenManage(tester, router, pfOwnerSalon);
    await pfScrollToSalonRail(tester);
    await pfAddFromGallery(tester);
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoAdded);
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-2'));
    pfExpectLeftOf(tester, pfPhoto('pf-2'), pfPhoto('pf-1'));
    pfExpectCount(tester, 2);
    await pfWaitSnackGone(tester, pfL10n(tester).portfolioPhotoAdded);

    await pfSwitchUser(tester, fb, UserRole.client);
    router.go(RouteNames.salonPublicProfile(pfOwnerSalon));
    await AppHarness.settle(tester);
    await pfScrollTo(tester, pfPublicSalonPhoto('pf-2'));
    expect(pfPublicSalonPhoto('pf-2'), findsOneWidget);
    expect(pfPublicSalonPhoto('pf-1'), findsOneWidget);
    expect(find.byKey(pfAddTile), findsNothing);
    expect(find.byType(PortfolioAddTile), findsNothing);
    expect(pfAnyBadge(), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 120)));
}
