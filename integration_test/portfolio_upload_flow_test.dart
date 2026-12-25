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
import 'dart:convert';
import 'dart:typed_data';

import 'package:beautica_mobile/core/media/beautica_image.dart'
    show debugMediaCacheManager;
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/core/widgets/upload_state_overlay.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/public_master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_profile_tabs.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/png_fixtures.dart';
import 'support/app_harness.dart';
import 'support/fixture_avatar_bytes.dart';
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

    // «Послуги» unmounts the «Портфоліо» rail — the rail's own watch of the
    // write controller goes away while the upload is still in flight. No
    // settle here: the in-flight overlay may keep frames scheduled.
    final Finder services = find.byKey(
      Key('master-profile-tab-${MasterProfileTab.services.index}'),
    );
    await Scrollable.ensureVisible(tester.element(services), alignment: 0.5);
    await tester.pump();
    await tester.tap(services);
    await AppHarness.pumpUntilGone(tester, find.byType(PortfolioRail));
    // Still in flight: the reply (held by `portfolioUploadDelay`) has not
    // landed, so no result snack yet. (The fake stores the row BEFORE the
    // delay, so the row list is no signal.)
    expect(find.text(pfL10n(tester).portfolioPhotoAdded), findsNothing);
    expect(fb.portfolioUploadUris, hasLength(1));

    final Finder portfolio = find.byKey(
      Key('master-profile-tab-${MasterProfileTab.portfolio.index}'),
    );
    await Scrollable.ensureVisible(tester.element(portfolio), alignment: 0.5);
    await tester.pump();
    await tester.tap(portfolio);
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
    await Scrollable.ensureVisible(tester.element(portfolio), alignment: 0.5);
    await tester.pump();
    await tester.tap(portfolio);
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-2'));
    pfExpectCount(tester, 2);
    await AppHarness.settle(tester);

    // ── MED-48: a FAILED tile survives the same tab switch ──
    fb.failPortfolioUploads(503, retryAfterSeconds: 2);
    await pfAddFromGallery(tester);
    await pfWaitPill(tester, pfL10n(tester).portfolioPhotosAddFailed(1, 1));
    await pfWaitPillGone(tester);
    final Finder failedRetry = find.descendant(
      of: pfPendingTile(),
      matching: find.byKey(const Key('upload-retry')),
    );
    await AppHarness.pumpUntilFound(tester, failedRetry);
    await Scrollable.ensureVisible(tester.element(services), alignment: 0.5);
    await tester.pump();
    await tester.tap(services);
    await AppHarness.pumpUntilGone(tester, find.byType(PortfolioRail));
    await Scrollable.ensureVisible(tester.element(portfolio), alignment: 0.5);
    await tester.pump();
    await tester.tap(portfolio);
    await AppHarness.pumpUntilFound(tester, failedRetry);
    expect(failedRetry, findsOneWidget, reason: 'the failed tile survived');
    await AppHarness.tapVisible(
      tester,
      pfKeyed('portfolio-pending-discard-').first,
    );
    await AppHarness.pumpUntilGone(tester, pfPendingTile());
    fb.failPortfolioUploads(null);
    pfExpectCount(tester, 2);

    // ── A CLIENT on the public master profile ──
    await pfSwitchUser(tester, fb, UserRole.client);
    unawaited(router.push(RouteNames.masterPublicProfile(pfMasterRow)));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('public-master-profile-about-tab')),
    );
    await pfOpenPortfolioTab(tester, 'public-master-profile');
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

  // ── Phase 616 (MED-44 / MED-E10) — stored photos that cannot decode ───────

  testWidgets('CLIENT on a public master profile whose portfolio holds a '
      'valid JPEG, an HTML page and a pixel-bomb PNG: the rail shows 1 photo '
      '+ 2 placeholders with no crash; a tap on a placeholder opens the '
      'viewer, which shows ITS placeholder too', (tester) async {
    final Uint8List jpeg = decodeAvatarFixtureBytes();
    final Uint8List html = Uint8List.fromList(
      utf8.encode('<html><body>Not an image</body></html>'),
    );
    final Uint8List bomb = pngHeaderOnly(30000, 30000);
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.client;
    // pf-1 valid JPEG, pf-2 HTML, pf-3 pixel-bomb (urls .../1.jpg .. 3.jpg).
    for (int i = 0; i < 3; i++) {
      fb.publicMasterPortfolioRows.add(fb.portfolioRow('MASTER', 'master-aaa'));
    }
    final Map<String, Uint8List> bodies = <String, Uint8List>{
      'https://media.test/portfolio/master-aaa/1.jpg': jpeg,
      'https://media.test/portfolio/master-aaa/2.jpg': html,
      'https://media.test/portfolio/master-aaa/3.jpg': bomb,
    };
    // Per-URL bodies through the media cache seam (the app never fetches
    // from the fake backend's HTTP adapter for photo bytes). Set BEFORE boot:
    // providers capture the manager at construction.
    debugMediaCacheManager = FakeMediaCacheManager(
      (String url) => mediaLoadedWith(url, bodies[url]!),
    );
    final GoRouter router = await pfBootAs(tester, fb, UserRole.client);
    unawaited(router.push(RouteNames.masterPublicProfile('master-aaa')));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('public-master-profile-about-tab')),
    );
    await pfOpenPortfolioTab(tester, 'public-master-profile');
    await pfScrollTo(
      tester,
      pfPhoto('pf-1'),
      within: find.byType(PublicMasterProfileScreen),
    );

    Finder glyphIn(Finder tile) =>
        find.descendant(of: tile, matching: find.byIcon(Icons.photo_outlined));

    // Poll (not a fixed wait) until the failed decodes surfaced their glyph.
    await AppHarness.pumpUntilFound(tester, glyphIn(pfPhoto('pf-2')));
    await AppHarness.pumpUntilFound(tester, glyphIn(pfPhoto('pf-3')));
    // pf-1 must have PAINTED a decoded frame (not merely mounted an Image).
    await AppHarness.pumpUntilFound(
      tester,
      find.descendant(
        of: pfPhoto('pf-1'),
        matching: find.byWidgetPredicate(
          (Widget w) => w is RawImage && w.image != null,
        ),
      ),
    );
    expect(glyphIn(pfPhoto('pf-1')), findsNothing, reason: 'valid JPEG shows');
    expect(
      find.descendant(of: pfPhoto('pf-1'), matching: find.byType(Image)),
      findsOneWidget,
    );
    expect(glyphIn(pfPhoto('pf-2')), findsOneWidget);
    expect(glyphIn(pfPhoto('pf-3')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'no crash on bad photos');

    // Tap a placeholder → the viewer opens on THAT photo and shows its
    // placeholder (the viewer's own broken-image glyph), still no crash.
    // `tapVisible`: a section above the rail can land late and push it down.
    await AppHarness.tapVisible(tester, pfPhoto('pf-3'));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(PortfolioPhotoViewer.pageKey('pf-3')),
    );
    await AppHarness.pumpUntilFound(
      tester,
      find.descendant(
        of: find.byKey(PortfolioPhotoViewer.pageKey('pf-3')),
        matching: find.byIcon(Icons.broken_image_outlined),
      ),
    );
    expect(find.byKey(PortfolioPhotoViewer.pagerKey), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'no crash in the viewer');
  }, timeout: const Timeout(Duration(seconds: 90)));

  // ── Phase 619 (MED-55) — a failed tile load reloads once, no tap ──────────

  testWidgets('CLIENT on a public master profile with a 30-photo portfolio '
      'whose FIRST image fetch per URL fails: every tile paints its photo '
      'with no tap', (tester) async {
    final Uint8List jpeg = decodeAvatarFixtureBytes();
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.client;
    for (int i = 0; i < kPortfolioMaxPhotos; i++) {
      fb.publicMasterPortfolioRows.add(fb.portfolioRow('MASTER', 'master-aaa'));
    }
    final Map<String, int> fetches = <String, int>{};
    PaintingBinding.instance.imageCache.clear();
    debugMediaCacheManager = FakeMediaCacheManager((String url) {
      final int n = fetches[url] = (fetches[url] ?? 0) + 1;
      return n == 1 ? mediaFetchError(url) : mediaLoadedWith(url, jpeg);
    });
    final GoRouter router = await pfBootAs(tester, fb, UserRole.client);
    unawaited(router.push(RouteNames.masterPublicProfile('master-aaa')));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('public-master-profile-about-tab')),
    );
    await pfOpenPortfolioTab(tester, 'public-master-profile');
    final Finder screen = find.byType(PublicMasterProfileScreen);
    await pfScrollTo(tester, find.byType(PortfolioRail).first, within: screen);
    final Finder row = find
        .descendant(
          of: find.byType(PortfolioRail).first,
          matching: find.byType(Scrollable),
        )
        .first;
    // With animations off (CI) `settle` returns while the portfolio is still
    // loading. Its placeholder row scrolls too: dragging it right would leave
    // `pf-1` behind the left edge, and the search below never drags back.
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-1'));

    for (int i = 1; i <= kPortfolioMaxPhotos; i++) {
      final Finder tile = pfPhoto('pf-$i');
      await tester.scrollUntilVisible(tile, 200, scrollable: row);
      await AppHarness.pumpUntilFound(
        tester,
        find.descendant(
          of: tile,
          matching: find.byWidgetPredicate(
            (Widget w) => w is RawImage && w.image != null,
          ),
        ),
        timeout: const Duration(seconds: 20),
      );
      expect(
        find.descendant(of: tile, matching: find.byIcon(Icons.photo_outlined)),
        findsNothing,
        reason: 'pf-$i painted its photo, not the glyph',
      );
    }
    expect(fetches.length, kPortfolioMaxPhotos);
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 180)));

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
    await pfScrollToLoadedSalonRail(tester);
    pfExpectSalonCount(tester, 0);
    await pfAddFromGallery(tester);
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoAdded);
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-1')); // owner's
    pfExpectSalonCount(tester, 1);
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
    await pfScrollToLoadedSalonRail(tester);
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
    await pfScrollToLoadedSalonRail(tester);
    expect(pfBadge('pf-2'), findsOneWidget, reason: 'the ADMIN\'s photo');
    await pfDeleteVia(tester, 'pf-2');
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoDeleted);
    expect(pfPhoto('pf-2'), findsNothing);
    pfExpectSalonCount(tester, 0);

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
    await pfScrollToLoadedSalonRail(tester);
    await pfAddFromGallery(tester);
    await pfWaitSnack(tester, pfL10n(tester).portfolioPhotoAdded);
    await AppHarness.pumpUntilFound(tester, pfPhoto('pf-2'));
    pfExpectLeftOf(tester, pfPhoto('pf-2'), pfPhoto('pf-1'));
    pfExpectSalonCount(tester, 2);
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
