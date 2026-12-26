// Shared helpers for the portfolio-upload E2E flows
// (`portfolio_upload_flow_test.dart`, `portfolio_upload_cap_flow_test.dart`):
// the boot (fake backend + headless pick gateway), finders, scroll / pick /
// delete drivers. Extracted so the two files (split for the per-file runtime
// budget) share ONE copy.

import 'dart:io';

import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_profile_tabs.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_management_profile_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/photo_upload_pill.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart'
    show VelvetSnackVariant;
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../test/helpers/fake_media_cache.dart';
import '../../test/helpers/overflow_guard.dart';
import 'app_harness.dart';
import 'fixture_avatar_gateway.dart';

const String pfOwnerSalon = FakeBackend.kOwnerSalonId;

/// The admin's bound salon — listed as the owner's SECOND salon in the
/// shared-salon test, so both managers edit the SAME salon portfolio.
const String pfSharedSalon = FakeBackend.kAdminSalonId;

/// The independent master's row id — `master-aaa` is also the client-facing
/// public fixture, so the client reads the SAME portfolio the master wrote.
const String pfMasterRow = 'master-aaa';

const Key pfAddTile = Key('portfolio-add-tile');
const Key pfDeleteDialog = Key('portfolio-delete-dialog');
const Key pfDeleteConfirm = Key('portfolio-delete-confirm');
const Key pfDeleteDismiss = Key('portfolio-delete-dismiss');

Finder pfPhoto(String id) => find.byKey(Key('portfolio-photo-$id'));
Finder pfBadge(String id) => find.byKey(Key('portfolio-photo-delete-$id'));

/// Any widget whose string key starts with [prefix] (and is not a [except]).
Finder pfKeyed(String prefix, {String? except}) => find.byWidgetPredicate(
  (Widget w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith(prefix) &&
      (except == null ||
          !(w.key! as ValueKey<String>).value.startsWith(except)),
);

/// A pending (not yet stored) upload tile — by key PREFIX, so the id scheme
/// may change without breaking the flow.
Finder pfPendingTile() =>
    pfKeyed('portfolio-pending-', except: 'portfolio-pending-discard-');

/// Every delete badge on screen (for "none on a public profile").
Finder pfAnyBadge() => pfKeyed('portfolio-photo-delete-');

/// A public salon tile for [id] — the shared [PortfolioRail]'s
/// `portfolio-photo-<id>` (phase 406 moved the public salon onto it).
Finder pfPublicSalonPhoto(String id) => find.byKey(Key('portfolio-photo-$id'));

/// Registers the shared `setUp` / `tearDown` of every portfolio-upload flow.
void registerPortfolioFlowHooks() {
  setUp(() {
    installOverflowGuard();
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
    // The decoded-image cache outlives a test, and URLs repeat across FakeBackends.
    purgeBeauticaDecodedImages();
    // The auto-retry URL set in beautica_image.dart is process-global and
    // FakeBackend reuses the same URLs (master-aaa/N.jpg) across tests: a URL
    // left by a previous test (its 2 s retry timer fired on a slow emulator)
    // would block the one-time retry for pf-2. Reset it here —
    // flutter_test_config.dart does not apply to on-device integration runs.
    debugResetRemoteImageRetried();
  });
  tearDown(() async {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    await AppHarness.tearDownHarness();
  });
}

Future<GoRouter> pfBootAs(
  WidgetTester tester,
  FakeBackend fb,
  UserRole role, {
  FixtureAvatarGateway? gateway,
}) async {
  // Phase 617 — a gallery batch reports on the app-level pill (no snack), so
  // every portfolio flow mounts the pill host as `BeauticaApp` does.
  // Phase 613 — «Галерея» is a multi-pick; the fixture returns ONE photo
  // by default, so each gallery tap below adds exactly one photo.
  gateway ??= FixtureAvatarGateway();
  final Directory scratch = Directory.systemTemp.createTempSync('pf_upload');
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

AppLocalizations pfL10n(WidgetTester t) =>
    AppLocalizations.of(t.element(find.byType(Scaffold).first));

ProviderContainer pfContainer(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(Scaffold).first));

Future<void> pfSwitchUser(
  WidgetTester tester,
  FakeBackend fb,
  UserRole role,
) async {
  await pfContainer(tester).read(authProvider.notifier).logout();
  await AppHarness.pumpUntilFound(
    tester,
    find.byKey(const ValueKey<String>('login_email')),
  );
  await AppHarness.loginAs(tester, fb, role);
  await AppHarness.settle(tester);
}

/// Scrolls the screen's vertical scroll until [target] is built + visible.
/// [within] scopes the scrollable to one screen (after a session switch
/// the previous shell's lists can still be first in the tree).
Future<void> pfScrollTo(
  WidgetTester tester,
  Finder target, {
  Finder? within,
}) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: within == null
        ? find.byType(Scrollable).first
        : find.descendant(of: within, matching: find.byType(Scrollable)).first,
  );
  await AppHarness.settle(tester);
}

Future<void> pfOpenManage(
  WidgetTester tester,
  GoRouter router,
  String salonId,
) async {
  router.go(RouteNames.salonManage(salonId));
  await AppHarness.settle(tester);
  await AppHarness.pumpUntilFound(
    tester,
    find.byKey(const Key('salon-manage-hero-card')),
  );
  expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
}

/// Scrolls to the salon editor's rail, then waits for the stored photos: with
/// animations off (CI) `settle` returns while they are still loading. The
/// counter, the add tile and the badges exist only once the portfolio landed.
Future<void> pfScrollToLoadedSalonRail(WidgetTester tester) async {
  await pfScrollTo(tester, find.byKey(const Key('salon-manage-portfolio')));
  await AppHarness.pumpUntilFound(tester, find.byKey(pfAddTile));
}

/// Phase 696 — a master's portfolio lives in its own tab. [prefix] is the
/// screen's tab-key prefix (`master-profile`, `public-master-profile`,
/// `salon-master-profile`, `owner-own-profile`, `salon-staff-profile`).
Future<void> pfOpenPortfolioTab(WidgetTester tester, String prefix) async {
  final Finder tab = find.byKey(
    Key('$prefix-tab-${MasterProfileTab.portfolio.index}'),
  );
  await AppHarness.pumpUntilFound(tester, tab);
  // A just-pushed page is still sliding in: tap only once it has settled.
  await AppHarness.settle(tester);
  await Scrollable.ensureVisible(tester.element(tab), alignment: 0.5);
  await tester.pump();
  await tester.tap(tab);
  await AppHarness.settle(tester);
}

Future<void> pfOpenOwnMasterProfile(WidgetTester tester) async {
  await AppHarness.pumpUntilFound(tester, find.byType(MasterProfileScreen));
  await AppHarness.settle(tester);
  await pfOpenPortfolioTab(tester, 'master-profile');
}

/// The counter of a MASTER's own portfolio tab («n з 30 фото»).
void pfExpectCount(WidgetTester tester, int n) => expect(
  find.text(pfL10n(tester).portfolioCountOnly(n, kPortfolioMaxPhotos)),
  findsOneWidget,
  reason: 'the editor counter reads $n/$kPortfolioMaxPhotos',
);

/// The counter of the SALON rail on «Про салон» («Портфоліо · n/30»).
void pfExpectSalonCount(WidgetTester tester, int n) => expect(
  find.text(pfL10n(tester).portfolioLabelWithCount(n, kPortfolioMaxPhotos)),
  findsOneWidget,
  reason: 'the editor counter reads $n/$kPortfolioMaxPhotos',
);

/// Brings the add tile on screen: the page scroll to the rail, then the
/// rail's own horizontal row back to its START (the add tile is item 0; a
/// `scrollUntilVisible` on a photo's badge also `ensureVisible`s the row,
/// which can scroll the add tile out to the left — the vertical scroll
/// alone can never bring it back).
Future<void> pfScrollToAddTile(WidgetTester tester) async {
  final Finder rail = find.byType(PortfolioRail).first;
  await pfScrollTo(tester, rail);
  await tester.scrollUntilVisible(
    find.byKey(pfAddTile),
    -200,
    scrollable: find
        .descendant(of: rail, matching: find.byType(Scrollable))
        .first,
  );
  await AppHarness.settle(tester);
}

/// Add tile → «Галерея». Returns once the upload request has been SENT
/// (never settles while it is in flight).
Future<void> pfAddFromGallery(WidgetTester tester) async {
  await pfScrollToAddTile(tester);
  await AppHarness.tapVisible(tester, find.byKey(pfAddTile));
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('image-source-gallery')),
  );
  await tester.pump();
}

Future<void> pfWaitSnack(WidgetTester tester, String text) =>
    AppHarness.pumpUntilFound(
      tester,
      find.text(text),
      timeout: const Duration(seconds: 15),
    );

Future<void> pfWaitSnackGone(WidgetTester tester, String text) =>
    AppHarness.pumpUntilGone(
      tester,
      find.text(text),
      timeout: const Duration(seconds: 15),
    );

/// Badge → dialog → confirm (or back out when [confirm] is false).
Future<void> pfDeleteVia(
  WidgetTester tester,
  String id, {
  bool confirm = true,
}) async {
  await pfScrollTo(tester, pfBadge(id));
  await AppHarness.tapVisible(tester, pfBadge(id));
  await AppHarness.pumpUntilFound(tester, find.byKey(pfDeleteDialog));
  await AppHarness.tapVisible(
    tester,
    find.byKey(confirm ? pfDeleteConfirm : pfDeleteDismiss),
  );
  await AppHarness.settle(tester);
}

/// [first] is laid out left of [second] on the rail.
void pfExpectLeftOf(WidgetTester tester, Finder first, Finder second) =>
    expect(tester.getTopLeft(first).dx, lessThan(tester.getTopLeft(second).dx));

// ── Phase 617 — the background upload pill (MED-49) ───────────────────────

/// The pill itself (by key), on screen.
Finder pfPill() => find.byKey(PhotoUploadPill.pillKey);

/// The pill showing [text] (the copy comes from l10n, never re-typed).
Finder pfPillWith(String text) =>
    find.descendant(of: pfPill(), matching: find.text(text));

Future<void> pfWaitPill(WidgetTester tester, String text) =>
    AppHarness.pumpUntilFound(
      tester,
      pfPillWith(text),
      timeout: const Duration(seconds: 20),
    );

/// The pill has left (a result auto-dismisses after 3 s / 5 s).
Future<void> pfWaitPillGone(WidgetTester tester) => AppHarness.pumpUntilGone(
  tester,
  pfPill(),
  timeout: const Duration(seconds: 20),
);

/// The pill shows a RESULT of [variant] (error vs warning differ by variant,
/// not by text).
void pfExpectPillVariant(VelvetSnackVariant variant) => expect(
  find.byWidgetPredicate(
    (Widget w) => w is PhotoUploadPill && w.progress.result?.variant == variant,
  ),
  findsOneWidget,
  reason: 'the pill shows a $variant result',
);
