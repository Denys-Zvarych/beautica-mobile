// Phase 613 — fake-backed E2E: portfolio gallery MULTI-PICK with no crop,
// the SALON_MASTER personal portfolio, and the full-portfolio limit error.
// REAL router + screens + `PortfolioEditController` + `MediaPickService` +
// `HttpMediaUploadRepository` + generated clients; only the native picker is
// replaced, by the shared headless `FixtureAvatarGateway` (its
// `multiPickCount` / `lastLimit` / `cropCalls` are set EXPLICITLY per case).
//
// Cases (rule -> test):
//   1. MED-33/MED-35  — pick 3: no crop, 3 sequential POSTs, 3 tiles land in
//      order, ONE summary on the pill (no snack); the add tile sits 24 dp from the left edge
//      (Part D).
//   2. MED-34         — 28 stored + 5 picked: the picker limit is 2, only 2
//      are uploaded, the limit message shows, the rail reads 30/30.
//   3. MED-10/MED-38  — SALON_MASTER adds on `/staff/profile` via the own rail
//      (POST /media/portfolio); the salon's public page never shows them.
//   4. MED-39         — 30 stored: the add tile stays, a tap = limit error,
//      no sheet, no picker, no POST.
//   5. MED-E05        — a 409 mid-batch: limit error, the queue stops (no 3rd
//      POST), the failed tile is discarded.
//   6. MED-D07        — the avatar flow still crops exactly once, and the
//      portfolio add that ran before it did not.
//   Phase 621 (MED-D11 / MAS-48) — the SALON_OWNER's own master portfolio:
//   7. add 3 on master-mode «Профіль» -> 3 × POST /media/portfolio, no salon
//      write; 8. the same 3 on `/profile/owner` (own «Команда» row); 9. the
//      owner's public master profile shows them; 10. delete 1 -> 2 tiles +
//      DELETE /media/portfolio/{id}; 11. a stranded master row -> 403, the
//      failed tile is discarded.
//
// Keys only, settled end states only (no animation-timing asserts), no fixed
// waits. Runs headless: `flutter test
// integration_test/portfolio_multi_pick_flow_test.dart -d flutter-tester`.

import 'dart:io';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/presentation/master_bookings_screen.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/public_master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/salon_master_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/owner_own_profile_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/fixture_avatar_gateway.dart';
import 'support/portfolio_flow_support.dart'
    show
        pfExpectPillVariant,
        pfOpenPortfolioTab,
        pfPill,
        pfPillWith,
        pfWaitPill,
        pfWaitPillGone;

const String _ownerSalon = FakeBackend.kOwnerSalonId;
const String _masterRow = 'master-aaa';
const String _masterWritePath = '/api/v1/media/portfolio';

const Key _addTile = Key('portfolio-add-tile');

Finder _photo(String id) => find.byKey(Key('portfolio-photo-$id'));

Finder _keyed(String prefix, {String? except}) => find.byWidgetPredicate(
  (Widget w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith(prefix) &&
      (except == null ||
          !(w.key! as ValueKey<String>).value.startsWith(except)),
);

Finder _pendingTile() =>
    _keyed('portfolio-pending-', except: 'portfolio-pending-discard-');

void main() {
  ensureE2eBinding();

  setUp(() {
    installOverflowGuard();
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
  });
  tearDown(() async {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    await AppHarness.tearDownHarness();
  });

  Future<GoRouter> bootAs(
    WidgetTester tester,
    FakeBackend fb,
    UserRole role,
    FixtureAvatarGateway gateway,
  ) async {
    final Directory scratch = Directory.systemTemp.createTempSync('pf_multi');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final GoRouter router = await AppHarness.boot(
      tester,
      fb,
      mountUploadPill: true,
      extraOverrides: <Object>[
        imagePickGatewayProvider.overrideWithValue(gateway),
        mediaPickServiceProvider.overrideWithValue(
          MediaPickService(gateway, tempDir: () async => scratch),
        ),
      ],
    );
    await AppHarness.loginAs(tester, fb, role);
    await AppHarness.settle(tester);
    return router;
  }

  AppLocalizations l10n(WidgetTester t) =>
      AppLocalizations.of(t.element(find.byType(Scaffold).first));

  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await AppHarness.settle(tester);
  }

  /// Page scroll to the rail, then the rail's own row back to its START (the
  /// add tile is item 0).
  Future<void> scrollToAddTile(WidgetTester tester) async {
    final Finder rail = find.byType(PortfolioRail).first;
    await scrollTo(tester, rail);
    await tester.scrollUntilVisible(
      find.byKey(_addTile),
      -200,
      scrollable: find
          .descendant(of: rail, matching: find.byType(Scrollable))
          .first,
    );
    await AppHarness.settle(tester);
  }

  Future<void> tapAddThenGallery(WidgetTester tester) async {
    await scrollToAddTile(tester);
    await AppHarness.tapVisible(tester, find.byKey(_addTile));
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('image-source-gallery')),
    );
    await tester.pump();
  }

  Future<void> waitSnack(WidgetTester tester, String text) =>
      AppHarness.pumpUntilFound(
        tester,
        find.text(text),
        timeout: const Duration(seconds: 20),
      );

  /// The snack carrying [text] is of [variant] (error vs warning differ by
  /// the `VelvetSnack.variant`, not by text).
  void expectSnackVariant(String text, VelvetSnackVariant variant) => expect(
    find.byWidgetPredicate(
      (Widget w) =>
          w is VelvetSnack && w.message == text && w.variant == variant,
    ),
    findsOneWidget,
    reason: 'a $variant snack reads «$text»',
  );

  void expectSalonCount(WidgetTester tester, int n) => expect(
    find.text(l10n(tester).portfolioLabelWithCount(n, kPortfolioMaxPhotos)),
    findsOneWidget,
    reason: 'the salon counter reads $n/$kPortfolioMaxPhotos',
  );

  void expectCount(WidgetTester tester, int n) => expect(
    find.text(l10n(tester).portfolioCountOnly(n, kPortfolioMaxPhotos)),
    findsOneWidget,
    reason: 'the editor counter reads $n/$kPortfolioMaxPhotos',
  );

  void seedMasterRows(FakeBackend fb, int n) {
    for (int i = 0; i < n; i++) {
      fb.masterPortfolioRows.add(fb.portfolioRow('MASTER', _masterRow));
    }
  }

  FakeBackend independentMaster({Duration? uploadDelay}) => FakeBackend(
    masterRowId: _masterRow,
    wirePortfolio: true,
    portfolioUploadDelay: uploadDelay,
  )..currentRole = UserRole.independentMaster;

  Future<void> openOwnMasterProfile(WidgetTester tester) async {
    await AppHarness.pumpUntilFound(tester, find.byType(MasterProfileScreen));
    await AppHarness.settle(tester);
    await pfOpenPortfolioTab(tester, 'master-profile');
  }

  testWidgets('MED-33/35: picking 3 from the gallery skips the crop, sends 3 '
      'sequential POSTs and lands 3 tiles in order with ONE summary on the '
      'pill (no snack); '
      'the add tile sits 24 dp from the left edge', (tester) async {
    final FakeBackend fb = independentMaster();
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 3;
    await bootAs(tester, fb, UserRole.independentMaster, gateway);
    await openOwnMasterProfile(tester);

    await scrollToAddTile(tester);
    expect(
      tester.getTopLeft(find.byKey(_addTile)).dx,
      24,
      reason: 'Part D: the rail row is inset by the page gutter',
    );
    // Phase 696 — an empty own portfolio shows the hint and no counter.
    expect(find.byKey(const Key('portfolio-rail-empty')), findsOneWidget);

    await tapAddThenGallery(tester);
    await pfWaitPill(tester, l10n(tester).portfolioPhotosAdded(3));
    await AppHarness.pumpUntilGone(tester, _pendingTile());
    expect(
      find.byType(VelvetSnack),
      findsNothing,
      reason:
          'the pill is the '
          'only batch message (MED-49)',
    );

    expect(fb.portfolioUploadUris.map((Uri u) => u.path), <String>[
      _masterWritePath,
      _masterWritePath,
      _masterWritePath,
    ]);
    expect(fb.portfolioUploadPartNames, everyElement(<String>['file']));
    expect(gateway.lastLimit, kPortfolioMaxPhotos, reason: 'all slots free');
    expect(gateway.cropCalls, 0, reason: 'portfolio photos are not cropped');
    expect(gateway.lastCropLabels, isNull);
    expect(
      fb.masterPortfolioRows.map((Map<String, dynamic> r) => r['id']),
      <Object?>['pf-3', 'pf-2', 'pf-1'],
      reason: 'sent in pick order, newest first',
    );
    expectCount(tester, 3);
    final double x3 = tester.getTopLeft(_photo('pf-3')).dx;
    final double x2 = tester.getTopLeft(_photo('pf-2')).dx;
    final double x1 = tester.getTopLeft(_photo('pf-1')).dx;
    expect(x3, lessThan(x2));
    expect(x2, lessThan(x1));
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('MED-34: 28 stored, 5 picked — the picker limit is the 2 free '
      'slots, only 2 are uploaded and the limit message shows', (tester) async {
    final FakeBackend fb = independentMaster();
    seedMasterRows(fb, 28);
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 5;
    await bootAs(tester, fb, UserRole.independentMaster, gateway);
    await openOwnMasterProfile(tester);
    await scrollTo(tester, find.byType(PortfolioRail).first);
    expectCount(tester, 28);

    await tapAddThenGallery(tester);
    await pfWaitPill(
      tester,
      l10n(tester).uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
    );
    pfExpectPillVariant(VelvetSnackVariant.warning);
    await AppHarness.pumpUntilGone(tester, _pendingTile());

    expect(gateway.lastLimit, 2, reason: '30 - 28 stored - 0 pending');
    expect(fb.portfolioUploadUris, hasLength(2), reason: 'extras dropped');
    expect(fb.masterPortfolioRows, hasLength(kPortfolioMaxPhotos));
    expect(gateway.cropCalls, 0);
    expectCount(tester, kPortfolioMaxPhotos);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('MED-10/38: a SALON_MASTER adds 2 photos on /staff/profile via '
      'the own rail (POST /media/portfolio); the salon\'s public page never '
      'shows them', (tester) async {
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.salonMaster;
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 2;
    final GoRouter router = await bootAs(
      tester,
      fb,
      UserRole.salonMaster,
      gateway,
    );
    expect(find.byType(SalonMasterProfileScreen), findsOneWidget);
    await pfOpenPortfolioTab(tester, 'salon-master-profile');

    await tapAddThenGallery(tester);
    await pfWaitPill(tester, l10n(tester).portfolioPhotosAdded(2));
    await AppHarness.pumpUntilGone(tester, _pendingTile());

    expect(fb.portfolioUploadUris.map((Uri u) => u.path), <String>[
      _masterWritePath,
      _masterWritePath,
    ]);
    expectCount(tester, 2);
    expect(_photo('pf-1'), findsOneWidget);
    expect(_photo('pf-2'), findsOneWidget);
    expect(gateway.cropCalls, 0);
    expect(
      fb.ownerSalonPortfolioRows,
      isEmpty,
      reason: 'never written to a salon portfolio',
    );

    // The salon has ONE photo of its own (pf-3); a client sees only that.
    fb.ownerSalonPortfolioRows.add(fb.portfolioRow('SALON', _ownerSalon));
    await container(tester).read(authProvider.notifier).logout();
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const ValueKey<String>('login_email')),
    );
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await AppHarness.settle(tester);
    router.go(RouteNames.salonPublicProfile(_ownerSalon));
    await AppHarness.settle(tester);
    await scrollTo(tester, _photo('pf-3'));
    expect(_photo('pf-3'), findsOneWidget, reason: 'the salon\'s own photo');
    expect(_photo('pf-1'), findsNothing);
    expect(_photo('pf-2'), findsNothing);
    expect(find.byKey(_addTile), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 150)));

  testWidgets('MED-39: at 30 photos the add tile stays; a tap opens no sheet '
      'and no picker, sends no POST and shows the limit error', (tester) async {
    final FakeBackend fb = independentMaster();
    seedMasterRows(fb, kPortfolioMaxPhotos);
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 3;
    await bootAs(tester, fb, UserRole.independentMaster, gateway);
    await openOwnMasterProfile(tester);
    await scrollTo(tester, find.byType(PortfolioRail).first);
    // With animations off (CI) `settle` returns while the photos still load;
    // the counter and the add tile exist only once they landed.
    await AppHarness.pumpUntilFound(tester, find.byKey(_addTile));
    expectCount(tester, kPortfolioMaxPhotos);

    await scrollToAddTile(tester);
    expect(find.byKey(_addTile), findsOneWidget);
    await AppHarness.tapVisible(tester, find.byKey(_addTile));
    await waitSnack(
      tester,
      l10n(tester).uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
    );

    expectSnackVariant(
      l10n(tester).uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
      VelvetSnackVariant.error,
    );
    expect(find.byKey(const Key('image-source-gallery')), findsNothing);
    expect(gateway.lastLimit, isNull, reason: 'the picker never opened');
    expect(gateway.picks, 0);
    expect(fb.portfolioUploadUris, isEmpty);
    expect(_pendingTile(), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('MED-E05: a 409 on the 2nd of 3 POSTs shows the limit error, '
      'stops the queue (no 3rd POST) and leaves no failed tile', (
    tester,
  ) async {
    final FakeBackend fb = independentMaster(
      uploadDelay: const Duration(milliseconds: 1500),
    );
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 3;
    await bootAs(tester, fb, UserRole.independentMaster, gateway);
    await openOwnMasterProfile(tester);

    await tapAddThenGallery(tester);
    // POST #1 is recorded on arrival and answers after the delay; flip the
    // server to 409 now, so only POST #2 (sent after #1 lands) is rejected.
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.portfolioUploadUris.length == 1,
      description: 'the first portfolio POST to reach the server',
    );
    fb.failPortfolioUploads(409, code: 'PORTFOLIO_LIMIT_REACHED');

    await pfWaitPill(
      tester,
      l10n(tester).uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
    );
    pfExpectPillVariant(VelvetSnackVariant.error);
    await AppHarness.pumpUntilGone(tester, _pendingTile());

    expect(fb.portfolioUploadUris, hasLength(2), reason: 'queue stopped');
    expect(fb.masterPortfolioRows, hasLength(1), reason: 'only #1 stored');
    expect(find.byKey(const Key('upload-retry')), findsNothing);
    expect(_photo('pf-1'), findsOneWidget);
    expectCount(tester, 1);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('MED-35: a 500 on the 2nd of 3 POSTs keeps a failed tile with '
      'retry, the 3rd still uploads and ONE «Не вдалося додати фото: 1 з 3» '
      'error pill shows; retry then lands the photo', (tester) async {
    final FakeBackend fb = independentMaster();
    fb.failNthPortfolioUpload(2);
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 3;
    await bootAs(tester, fb, UserRole.independentMaster, gateway);
    await openOwnMasterProfile(tester);

    await tapAddThenGallery(tester);
    final String summary = l10n(tester).portfolioPhotosAddFailed(1, 3);
    await pfWaitPill(tester, summary);
    pfExpectPillVariant(VelvetSnackVariant.error);
    final Finder failedRetry = find.descendant(
      of: _pendingTile(),
      matching: find.byKey(const Key('upload-retry')),
    );
    await AppHarness.pumpUntilFound(tester, failedRetry);

    expect(fb.portfolioUploadUris, hasLength(3), reason: '3rd still sent');
    expect(fb.masterPortfolioRows, hasLength(2), reason: '#1 and #3 stored');
    expect(failedRetry, findsOneWidget, reason: 'only the 2nd failed');
    expectCount(tester, 3); // 2 stored + the failed tile

    await pfWaitPillGone(tester);

    await AppHarness.tapVisible(tester, failedRetry);
    await AppHarness.pumpUntilGone(tester, _pendingTile());
    expect(fb.portfolioUploadUris, hasLength(4), reason: 'the SAME photo');
    expect(fb.masterPortfolioRows, hasLength(3));
    expectCount(tester, 3);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('MED-D07: a SALON_OWNER multi-picks 2 photos on «Про салон» — '
      'both POST to the salon path, no crop, success pill', (tester) async {
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.salonOwner;
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 2;
    final GoRouter router = await bootAs(
      tester,
      fb,
      UserRole.salonOwner,
      gateway,
    );
    router.go(RouteNames.salonManage(_ownerSalon));
    await AppHarness.settle(tester);
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('salon-manage-hero-card')),
    );

    await tapAddThenGallery(tester);
    await pfWaitPill(tester, l10n(tester).portfolioPhotosAdded(2));
    await AppHarness.pumpUntilGone(tester, _pendingTile());

    expect(fb.portfolioUploadUris.map((Uri u) => u.path), <String>[
      '/api/v1/salons/$_ownerSalon/portfolio',
      '/api/v1/salons/$_ownerSalon/portfolio',
    ]);
    expect(fb.ownerSalonPortfolioRows, hasLength(2));
    expect(fb.masterPortfolioRows, isEmpty);
    expect(gateway.cropCalls, 0);
    expect(gateway.lastLimit, kPortfolioMaxPhotos);
    expectSalonCount(tester, 2);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('MED-D07: after a portfolio add (no crop) the avatar flow still '
      'opens the crop step exactly once', (tester) async {
    final FakeBackend fb = independentMaster();
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 1;
    final GoRouter router = await bootAs(
      tester,
      fb,
      UserRole.independentMaster,
      gateway,
    );
    await openOwnMasterProfile(tester);

    await tapAddThenGallery(tester);
    await pfWaitPill(tester, l10n(tester).portfolioPhotoAdded);
    await AppHarness.pumpUntilGone(tester, _pendingTile());
    expect(gateway.cropCalls, 0, reason: 'portfolio: no crop');

    router.go(RouteNames.masterEditPersonal);
    await AppHarness.settle(tester);
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('avatar-edit-badge')),
    );
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('image-source-gallery')),
    );
    await tester.pump();
    await waitSnack(tester, l10n(tester).avatarUpdated);

    expect(gateway.cropCalls, 1, reason: 'avatar keeps its crop step');
    expect(gateway.picks, 1, reason: 'single pick, not the multi-pick');
    expect(fb.mediaAvatarUploadCalls, 1);
    expect(fb.portfolioUploadUris, hasLength(1));
  }, timeout: const Timeout(Duration(seconds: 120)));

  // ── Phase 617 — the batch keeps going in the background (MED-48..50) ──────
  //
  // `holdPortfolioUploads` parks each POST on the fake server until the test
  // releases it, so "mid-batch" is a state, not a wall-clock race. Only the
  // pill's keyed widget and l10n copy are asserted; no animation timing.

  /// POST [n] of [total] reached the server and is parked; the pill shows
  /// «Завантаження n з total…» — then it is released.
  Future<void> releaseNext(
    WidgetTester tester,
    FakeBackend fb,
    int n,
    int total,
  ) async {
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.heldPortfolioUploads == 1,
      description: 'POST #$n parked on the fake server',
    );
    expect(fb.portfolioUploadUris, hasLength(n));
    await pfWaitPill(tester, l10n(tester).photoUploadPillProgress(n, total));
    fb.releasePortfolioUpload();
  }

  Future<void> goToBookingsTab(WidgetTester tester) async {
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('master-nav-tile-1')),
    );
    await AppHarness.pumpUntilFound(tester, find.byType(MasterBookingsScreen));
    await AppHarness.settle(tester);
    expect(
      find.byType(MasterProfileScreen),
      findsNothing,
      reason: 'the profile (the only listener) is gone',
    );
  }

  testWidgets('MED-54: 30 picked, the server answers 429 (Retry-After: 1) '
      'after every 10 uploads — all 30 are stored, no failed overlay, the '
      'pill ends on the success summary', (tester) async {
    final FakeBackend fb = independentMaster()
      ..enforcePortfolioUploadRateLimit();
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = kPortfolioMaxPhotos;
    await bootAs(tester, fb, UserRole.independentMaster, gateway);
    await openOwnMasterProfile(tester);

    await tapAddThenGallery(tester);
    await pfWaitPill(
      tester,
      l10n(tester).portfolioPhotosAdded(kPortfolioMaxPhotos),
    );
    pfExpectPillVariant(VelvetSnackVariant.success);
    await pfWaitPillGone(tester);

    expect(fb.masterPortfolioRows, hasLength(kPortfolioMaxPhotos));
    expect(
      fb.portfolioUploadUris.length,
      greaterThan(kPortfolioMaxPhotos),
      reason: 'the limited photos were sent again',
    );
    expect(_pendingTile(), findsNothing, reason: 'no failed / pending tile');
    expect(find.byType(VelvetSnack), findsNothing);
    expectCount(tester, kPortfolioMaxPhotos);
  }, timeout: const Timeout(Duration(seconds: 150)));

  testWidgets('MED-48/49: leaving the profile mid-batch keeps uploading — the '
      'pill counts 1..5 over another screen, shows «Додано фото: 5», then '
      'auto-dismisses; the rail holds 5 photos, no pending tile, no snack', (
    tester,
  ) async {
    final FakeBackend fb = independentMaster()..holdPortfolioUploads = true;
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 5;
    final GoRouter router = await bootAs(
      tester,
      fb,
      UserRole.independentMaster,
      gateway,
    );
    await openOwnMasterProfile(tester);

    await tapAddThenGallery(tester);
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.heldPortfolioUploads == 1,
      description: 'the first portfolio POST parked',
    );
    await pfWaitPill(tester, l10n(tester).photoUploadPillProgress(1, 5));

    // A tab tap while the pill is up works (non-modal), and the pill stays.
    await goToBookingsTab(tester);
    expect(
      pfPillWith(l10n(tester).photoUploadPillProgress(1, 5)),
      findsOneWidget,
      reason: 'the pill follows the user to another screen',
    );

    fb.releasePortfolioUpload();
    for (int n = 2; n <= 5; n++) {
      await releaseNext(tester, fb, n, 5);
    }
    await pfWaitPill(tester, l10n(tester).portfolioPhotosAdded(5));
    pfExpectPillVariant(VelvetSnackVariant.success);
    expect(find.byType(MasterBookingsScreen), findsOneWidget);
    await pfWaitPillGone(tester);

    router.go(RouteNames.masterProfile);
    await openOwnMasterProfile(tester);
    await scrollTo(tester, find.byType(PortfolioRail).first);
    expect(fb.portfolioUploadUris, hasLength(5));
    expect(fb.masterPortfolioRows, hasLength(5));
    expectCount(tester, 5);
    expect(_pendingTile(), findsNothing, reason: 'all stored, none pending');
    expect(find.byType(VelvetSnack), findsNothing, reason: 'no batch snack');
  }, timeout: const Timeout(Duration(seconds: 150)));

  testWidgets('MED-48/35: a 500 on the 2nd of 5 POSTs while the user is on '
      'another screen — the pill reads «Не вдалося додати фото: 1 з 5» and the '
      'failed tile with retry is on the rail on return', (tester) async {
    final FakeBackend fb = independentMaster()
      ..holdPortfolioUploads = true
      ..failNthPortfolioUpload(2);
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 5;
    final GoRouter router = await bootAs(
      tester,
      fb,
      UserRole.independentMaster,
      gateway,
    );
    await openOwnMasterProfile(tester);

    await tapAddThenGallery(tester);
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.heldPortfolioUploads == 1,
      description: 'the first portfolio POST parked',
    );
    await goToBookingsTab(tester);
    fb.releasePortfolioUpload();
    for (int n = 2; n <= 5; n++) {
      await releaseNext(tester, fb, n, 5);
    }

    final String summary = l10n(tester).portfolioPhotosAddFailed(1, 5);
    await pfWaitPill(tester, summary);
    pfExpectPillVariant(VelvetSnackVariant.error);
    await pfWaitPillGone(tester);

    router.go(RouteNames.masterProfile);
    await openOwnMasterProfile(tester);
    await scrollTo(tester, find.byType(PortfolioRail).first);
    final Finder failedRetry = find.descendant(
      of: _pendingTile(),
      matching: find.byKey(const Key('upload-retry')),
    );
    await AppHarness.pumpUntilFound(tester, failedRetry);
    expect(failedRetry, findsOneWidget, reason: 'only the 2nd failed');
    expect(fb.masterPortfolioRows, hasLength(4));
    expectCount(tester, 5); // 4 stored + the failed tile
  }, timeout: const Timeout(Duration(seconds: 150)));

  testWidgets('MED-50: logout mid-batch (after 2 of 5) hides the pill with no '
      'result and sends no further POST; logging back in leaves nothing '
      'pending', (tester) async {
    final FakeBackend fb = independentMaster()..holdPortfolioUploads = true;
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 5;
    await bootAs(tester, fb, UserRole.independentMaster, gateway);
    await openOwnMasterProfile(tester);

    await tapAddThenGallery(tester);
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.heldPortfolioUploads == 1,
      description: 'the first portfolio POST parked',
    );
    await goToBookingsTab(tester);
    fb.releasePortfolioUpload();
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.heldPortfolioUploads == 1 && fb.portfolioUploadUris.length == 2,
      description: 'POST #2 parked (1 of 5 done)',
    );
    await pfWaitPill(tester, l10n(tester).photoUploadPillProgress(2, 5));
    final AppLocalizations t = l10n(tester);

    await container(tester).read(authProvider.notifier).logout();
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const ValueKey<String>('login_email')),
    );
    // Settled end state: the pill's 200 ms exit fade may still be running.
    await AppHarness.pumpUntilGone(tester, pfPill());

    // The parked POST #2 is answered late; the queue must NOT go on.
    fb.releasePortfolioUpload();
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
    await AppHarness.settle(tester);
    await openOwnMasterProfile(tester);
    expect(
      fb.portfolioUploadUris,
      hasLength(2),
      reason: 'no POST after the logout',
    );
    expect(pfPill(), findsNothing, reason: 'no result is ever shown');
    expect(find.text(t.portfolioPhotosAdded(5)), findsNothing);
    expect(find.text(t.portfolioPhotosAddFailed(4, 5)), findsNothing);
    expect(_pendingTile(), findsNothing, reason: 'nothing pending after login');
  }, timeout: const Timeout(Duration(seconds: 150)));

  // ── Phase 621 (MED-D11 / MAS-48) — the owner's OWN master portfolio ───────
  //
  // The owner-as-master's row id is distinct from the session user id and from
  // the salon id, so a write keyed on the wrong id misses its wired route.
  const String ownerMasterRow = 'master-row-owner-1';

  FakeBackend ownerWorkingAsMaster() =>
      FakeBackend(
          masterRowId: ownerMasterRow,
          masterSalonId: _ownerSalon,
          wireOwnRowServices: true,
          wireOwnRowSchedule: true,
          wirePortfolio: true,
        )
        ..currentRole = UserRole.salonOwner
        ..hasMasterProfile = true;

  /// The salon shell's «Профіль» tile -> master-mode `/owner/master/profile`.
  Future<void> enterOwnerMasterMode(WidgetTester tester) async {
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('salon-nav-tile-4')).hitTestable(),
      timeout: const Duration(seconds: 20),
    );
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('salon-nav-tile-4')),
    );
    await AppHarness.pumpUntilFound(
      tester,
      find.byType(OwnerOwnProfileScreen),
      timeout: const Duration(seconds: 20),
    );
    await AppHarness.settle(tester);
    await pfOpenPortfolioTab(tester, 'owner-own-profile');
  }

  testWidgets('MED-D11/MAS-48: a SALON_OWNER adds 3 photos on master-mode '
      '«Профіль» — pill «Додано фото: 3», 3 tiles, 3 × POST /media/portfolio '
      'and no salon portfolio write; the same 3 show on /profile/owner (own '
      '«Команда» row) and on the owner\'s public master profile (as a client)', (
    tester,
  ) async {
    final FakeBackend fb = ownerWorkingAsMaster();
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 3;
    final GoRouter router = await bootAs(
      tester,
      fb,
      UserRole.salonOwner,
      gateway,
    );
    await enterOwnerMasterMode(tester);
    AppHarness.expectLocation(router, RouteNames.ownerMasterProfile);

    await tapAddThenGallery(tester);
    await pfWaitPill(tester, l10n(tester).portfolioPhotosAdded(3));
    await AppHarness.pumpUntilGone(tester, _pendingTile());

    expect(fb.portfolioUploadUris.map((Uri u) => u.path), <String>[
      _masterWritePath,
      _masterWritePath,
      _masterWritePath,
    ]);
    expect(fb.ownerSalonPortfolioRows, isEmpty, reason: 'no salon write');
    expect(fb.masterPortfolioRows, hasLength(3));
    expect(gateway.cropCalls, 0);
    expect(find.byType(VelvetSnack), findsNothing, reason: 'the pill only');
    for (final String id in <String>['pf-1', 'pf-2', 'pf-3']) {
      expect(_photo(id), findsOneWidget, reason: 'tile $id on master mode');
    }
    expectCount(tester, 3);

    // ── «‹ Салон» -> «Команда» -> the owner's OWN row = /profile/owner ──────
    await pfWaitPillGone(tester);
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('owner-master-mode-back')),
    );
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('salon-nav-tile-2')).hitTestable(),
      timeout: const Duration(seconds: 20),
    );
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('salon-nav-tile-2')),
    );
    final Finder ownRow = find.byKey(
      const Key('salon-manage-staff-card-user-owner-1'),
    );
    await AppHarness.revealRosterCard(tester, ownRow);
    await AppHarness.pumpUntilFound(
      tester,
      ownRow.hitTestable(),
      timeout: const Duration(seconds: 20),
    );
    await tester.tap(ownRow);
    await tester.pump();
    await AppHarness.pumpUntilFound(
      tester,
      find.byType(OwnerOwnProfileScreen),
      timeout: const Duration(seconds: 20),
    );
    await AppHarness.settle(tester);
    AppHarness.expectLocation(router, RouteNames.ownerOwnProfile);
    await pfOpenPortfolioTab(tester, 'owner-own-profile');
    await scrollTo(tester, find.byType(PortfolioRail).first);
    for (final String id in <String>['pf-1', 'pf-2', 'pf-3']) {
      expect(_photo(id), findsOneWidget, reason: 'tile $id on /profile/owner');
    }
    expectCount(tester, 3);

    // ── The owner's public master profile, seen by a CLIENT (the route is
    // client-only), shows the same 3 read-only ──────────────────────────────
    await container(tester).read(authProvider.notifier).logout();
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const ValueKey<String>('login_email')),
    );
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await AppHarness.settle(tester);
    router.go(RouteNames.masterPublicProfile(ownerMasterRow));
    await AppHarness.pumpUntilFound(
      tester,
      find.byType(PublicMasterProfileScreen),
      timeout: const Duration(seconds: 20),
    );
    await AppHarness.settle(tester);
    await pfOpenPortfolioTab(tester, 'public-master-profile');
    await scrollTo(tester, _photo('pf-1'));
    final Finder publicRail = find.byKey(
      const Key('public-master-profile-portfolio'),
    );
    for (final String id in <String>['pf-1', 'pf-2', 'pf-3']) {
      expect(
        find.descendant(of: publicRail, matching: _photo(id)),
        findsOneWidget,
        reason: 'tile $id on the public master profile',
      );
    }
    expect(find.byKey(_addTile), findsNothing, reason: 'public = read-only');
    expect(fb.portfolioUploadUris, hasLength(3), reason: 'no extra write');
  }, timeout: const Timeout(Duration(seconds: 180)));

  testWidgets('MED-D11/MAS-48: the owner deletes 1 of 3 photos on '
      '/owner/master/profile — 2 tiles remain and DELETE '
      '/media/portfolio/{id} is the only delete', (tester) async {
    final FakeBackend fb = ownerWorkingAsMaster();
    for (int i = 0; i < 3; i++) {
      fb.masterPortfolioRows.add(fb.portfolioRow('MASTER', ownerMasterRow));
    }
    await bootAs(tester, fb, UserRole.salonOwner, FixtureAvatarGateway());
    await enterOwnerMasterMode(tester);
    await scrollTo(tester, find.byType(PortfolioRail).first);
    expectCount(tester, 3);

    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('portfolio-photo-delete-pf-2')),
    );
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('portfolio-delete-confirm')),
    );
    await AppHarness.pumpUntilGone(tester, _photo('pf-2'));

    expect(fb.portfolioDeleteUris.map((Uri u) => u.path), <String>[
      '$_masterWritePath/pf-2',
    ]);
    expect(fb.masterPortfolioRows, hasLength(2));
    expect(_photo('pf-1'), findsOneWidget);
    expect(_photo('pf-3'), findsOneWidget);
    expect(find.byType(PortfolioTile), findsNWidgets(2));
    expectCount(tester, 2);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('MED-E14: an owner whose master row is stranded gets 403 on '
      'the add — one POST, the queue stops, the failed tile is discarded '
      '(no retry) and the error pill shows', (tester) async {
    final FakeBackend fb = ownerWorkingAsMaster()..failPortfolioUploads(403);
    final FixtureAvatarGateway gateway = FixtureAvatarGateway()
      ..multiPickCount = 3;
    await bootAs(tester, fb, UserRole.salonOwner, gateway);
    await enterOwnerMasterMode(tester);

    await tapAddThenGallery(tester);
    await pfWaitPill(tester, l10n(tester).uploadErrorForbidden);
    pfExpectPillVariant(VelvetSnackVariant.error);
    await AppHarness.pumpUntilGone(tester, _pendingTile());

    expect(fb.portfolioUploadUris, hasLength(1), reason: 'the queue stopped');
    expect(fb.masterPortfolioRows, isEmpty);
    expect(fb.ownerSalonPortfolioRows, isEmpty);
    expect(find.byKey(const Key('upload-retry')), findsNothing);
    expect(_pendingTile(), findsNothing, reason: 'failed tile discarded');
    // Phase 696 — an empty own portfolio shows the hint and no counter.
    expect(find.byKey(const Key('portfolio-rail-empty')), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 120)));
}

ProviderContainer container(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(Scaffold).first));
