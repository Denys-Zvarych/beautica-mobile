// Phase 760 — fake-backed E2E: the work photos on the search result cards over
// the REAL router, screens, repositories and generated clients (Step 2.7
// Rule 3b).
//
//   • results → owner check (each card shows only its OWN photos, MED-09) →
//     drag a row (the list stays) → «+4» → the 10th photo opens the viewer at
//     «10 / 14» and only THEN is the portfolio read → the 11th page → close →
//     row and list where they were → card → profile → back → same place →
//     left-edge swipe at a row's height leaves the results;
//   • SECURITY: a forced logout with the viewer opened from a result card
//     leaves no viewer route and lands on /login.
//
// Only settled end states are asserted (no animation timing).
//
// Runs headless: `flutter test integration_test/search_result_photos_flow_test.dart
// -d flutter-tester`.

import 'dart:async';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/public_master_profile_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/rendered_image_url.dart';
import 'support/app_harness.dart';
import 'support/pager_drag.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

final Finder _viewer = find.byType(PortfolioPhotoViewer);
final Finder _list = find.byKey(const Key('results_list'));
final Finder _masterCard = find.byKey(const Key('master_card_master-aaa'));

/// Photo [i] (1-based) of [owner] in the row or, offstage, anywhere.
Finder _tile(String owner, int i) =>
    find.byKey(Key('portfolio-photo-${FakeBackend.searchPhotoId(owner, i)}'));

double _listOffset(WidgetTester tester) =>
    tester.widget<ScrollView>(_list).controller!.offset;

/// The horizontal offset of the row holding [tile].
double _rowOffset(WidgetTester tester, Finder tile) =>
    Scrollable.of(tester.element(tile)).position.pixels;

/// CLIENT → Пошук → «Показати майстрів» with no filters, at a phone size.
Future<GoRouter> _openResults(WidgetTester tester, FakeBackend fb) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  final GoRouter router = await AppHarness.boot(tester, fb);
  await AppHarness.loginAs(tester, fb, UserRole.client);
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(const Key('client-nav-search-center')));
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(const Key('search_show_masters_cta')));
  await AppHarness.pumpUntilFound(tester, _tile('master-aaa', 1));
  await AppHarness.settle(tester);
  return router;
}

/// Every photo of [card] is under [owner]'s own path (MED-09).
void _expectOwnPhotos(WidgetTester tester, Finder card, String owner) {
  final List<String> urls = renderedImageUrls(tester, within: card);
  expect(urls, isNotEmpty, reason: '$owner: the card renders photos');
  expect(
    urls.where((String u) => !u.contains('/portfolio/$owner/')),
    isEmpty,
    reason: '$owner: only its own photos',
  );
}

Future<void> _scrollListTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find
        .descendant(of: _list, matching: find.byType(Scrollable))
        .first,
  );
  await AppHarness.settle(tester);
}

void main() {
  ensureE2eBinding();

  setUp(() {
    installOverflowGuard();
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoaded);
  });
  tearDown(() async {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    await AppHarness.tearDownHarness();
  });

  testWidgets('CLIENT: drag a result card\'s photo row, open a photo, load the '
      'rest past «+4», close, open the profile and come back to the same '
      'place', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.client
        ..seedSearchPhotoProviders();
      final GoRouter router = await _openResults(tester, fb);

      _expectOwnPhotos(tester, _masterCard, 'master-aaa');
      expect(fb.portfolioReadUris, isEmpty, reason: 'nothing before a tap');

      // ── A sideways drag moves the row, not the list. ──
      final double listBefore = _listOffset(tester);
      await tester.drag(_tile('master-aaa', 2), const Offset(-2000, 0));
      await AppHarness.settle(tester);
      expect(_listOffset(tester), listBefore);
      final Finder tenth = _tile('master-aaa', 10);
      final double rowOffset = _rowOffset(tester, tenth);
      expect(rowOffset, greaterThan(0));
      expect(_tile('master-aaa', 11), findsNothing);
      expect(
        find.descendant(
          of: tenth,
          // i18n-finder-ok: the «+N» pill is a number, not copy.
          matching: find.text('+4'),
        ),
        findsOneWidget,
      );

      // ── The 10th photo: the viewer, «10 / 14», ONE portfolio read. ──
      await tester.tap(tenth);
      await AppHarness.settle(tester);
      expect(_viewer, findsOneWidget);
      expect(find.text(_l10n.portfolioViewerCounter(10, 14)), findsOneWidget);
      expect(fb.portfolioReadUris, hasLength(1));
      await dragPagerByOnePage(
        tester,
        PortfolioPhotoViewer.pagerKey,
        forward: true,
        slopLeadIn: 24,
      );
      expect(find.text(_l10n.portfolioViewerCounter(11, 14)), findsOneWidget);
      final Finder eleventh = find.byKey(
        PortfolioPhotoViewer.pageKey(
          FakeBackend.searchPhotoId('master-aaa', 11),
        ),
      );
      expect(renderedImageUrls(tester, within: eleventh), <String>[
        FakeBackend.searchPhotoUrl('master-aaa', 11),
      ]);

      // ── Close → same place. ──
      await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
      await AppHarness.settle(tester);
      expect(_viewer, findsNothing);
      expect(_rowOffset(tester, tenth), rowOffset);
      expect(_listOffset(tester), listBefore);

      // ── Card → profile → back → same place. ──
      await tester.tap(find.byKey(const Key('master_card_name')).first);
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('public-master-back')),
      );
      await AppHarness.settle(tester);
      expect(find.byType(PublicMasterProfileScreen), findsOneWidget);
      expect(_viewer, findsNothing);
      await tester.tap(find.byKey(const Key('public-master-back')));
      await AppHarness.settle(tester);
      expect(find.byType(PublicMasterProfileScreen), findsNothing);
      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.clientSearchResults,
      );
      expect(_rowOffset(tester, tenth), rowOffset);
      expect(_listOffset(tester), listBefore);

      // ── The other kinds: 10 (no «+N»), 2, 0 (no row). ──
      final Finder ten = find.byKey(const Key('master_card_master-bbb'));
      await _scrollListTo(tester, _tile('master-bbb', 1));
      _expectOwnPhotos(tester, ten, 'master-bbb');
      final Finder two = find.byKey(const Key('salon_card_salon-photos-two'));
      await _scrollListTo(tester, _tile('salon-photos-two', 2));
      _expectOwnPhotos(tester, two, 'salon-photos-two');
      final Finder none = find.byKey(const Key('salon_card_salon-xyz'));
      await _scrollListTo(tester, none);
      expect(
        find.descendant(of: none, matching: find.byType(PortfolioRail)),
        findsNothing,
      );

      // ── Left-edge swipe at a row's height goes back. ──
      final Rect strip = tester.getRect(
        find.byKey(const Key('edge-swipe-back')),
      );
      final double rowY = tester.getCenter(_tile('salon-photos-two', 1)).dy;
      await tester.dragFrom(Offset(strip.left + 5, rowY), const Offset(220, 0));
      await AppHarness.settle(tester);
      expect(_list, findsNothing);
      AppHarness.expectLocation(router, RouteNames.clientSearch);
    });
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets(
    'session expiry while the viewer opened from a result card is up: '
    'no viewer route remains and the user lands on /login',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend()
          ..currentRole = UserRole.client
          ..seedSearchPhotoProviders();
        final GoRouter router = await _openResults(tester, fb);
        await tester.tap(_tile('master-aaa', 2));
        await AppHarness.settle(tester);
        expect(_viewer, findsOneWidget);

        // The entry point RefreshInterceptor calls on a revoked session.
        // Not awaited: the logout request finishes only while frames are pumped
        // (fake clock); awaiting it here would hang the host tier.
        unawaited(
          ProviderScope.containerOf(
            tester.element(_viewer),
          ).read(authProvider.notifier).logoutForced(),
        );
        await AppHarness.pumpUntilFound(
          tester,
          find.byKey(const ValueKey<String>('login_email')),
        );
        await AppHarness.settle(tester);

        expect(
          find.byType(PortfolioPhotoViewer, skipOffstage: false),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        AppHarness.expectLocation(router, RouteNames.login);
      });
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
