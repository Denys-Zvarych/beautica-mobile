// Phase 758 — fake-backed E2E: small photo copies over the REAL router +
// screens + repositories + generated clients, with the switch turned on by the
// test override (Step 2.7 Rule 3b).
//
// JOURNEY: CLIENT on a salon profile (tiles) → tap a photo → swipe → back →
// «Майстри» (avatar list).
//
// WHAT IS CHECKED: the addresses the app asks the photo cache for, and what is
// painted. The fake cache sits ABOVE the HTTP client, so the request headers
// and the fallback to the original are NOT covered here
// (test/core/media/small_photo_client_test.dart owns them).
//
// The expected small addresses are literals on purpose: they must match the
// Cloudflare rule `small photos`, not whatever the production function builds.
//
// Runs headless: `flutter test integration_test/small_photos_flow_test.dart
// -d flutter-tester`.

import 'dart:async';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/salon/presentation/public_salon_profile_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/rendered_image_url.dart';
import 'support/app_harness.dart';
import 'support/pager_drag.dart';

const String _host = 'https://media.test';

String _copy(int px, String path) =>
    '$_host/cdn-cgi/image/fit=scale-down,width=$px,height=$px,quality=80,'
    'format=webp,metadata=none,anim=false$path';

String _portfolio(int i) => '/portfolio/salon-xyz/$i.jpg';

Finder _tile(int i) => find.byKey(Key('portfolio-photo-media-big-$i'));

Finder _page(int i) => find.byKey(PortfolioPhotoViewer.pageKey('media-big-$i'));

/// A decoded bitmap is on screen inside [within] (not just a provider set).
bool _painted(WidgetTester tester, Finder within) => tester
    .widgetList<RawImage>(
      find.descendant(of: within, matching: find.byType(RawImage)),
    )
    .any((RawImage r) => r.image != null);

void main() {
  ensureE2eBinding();

  /// Every address handed to the photo cache, in order.
  final List<String> asked = <String>[];

  /// Completes to let the ORIGINAL portfolio photos arrive.
  late Completer<void> originals;

  /// Call AFTER [AppHarness.boot]: on the host fake-clock tier the boot policy
  /// installs its own always-failing cache over anything set before it.
  void recordPhotoCache() {
    originals = Completer<void>();
    debugMediaCacheManager = FakeMediaCacheManager((String url) {
      asked.add(url);
      if (!url.startsWith('$_host/portfolio/')) return mediaLoaded(url);
      return Stream<FileResponse>.fromFuture(
        originals.future.then((_) => mediaLoaded(url).first),
      );
    });
  }

  setUp(() {
    installOverflowGuard();
    asked.clear();
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    MediaConfig.debugPublicHosts = <String>{'media.test'};
    MediaConfig.debugSmallPhotos = true;
  });
  tearDown(() async {
    debugMediaCacheManager = null;
    MediaConfig.debugSmallPhotos = null;
    MediaConfig.debugPublicHosts = null;
    MediaConfig.debugAllowedHosts = null;
    await AppHarness.tearDownHarness();
  });

  testWidgets(
    'small copies: tiles and avatars ask for the copy, the viewer asks for '
    'the original and shows the tile picture until it arrives',
    (tester) async {
      // A phone: tiles and avatars are small boxes, the viewer is not.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.client
        ..salonPortfolioPhotoCount = 12;
      final GoRouter router = await AppHarness.boot(tester, fb);
      recordPhotoCache();
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await AppHarness.settle(tester);
      unawaited(router.push(RouteNames.salonPublicProfile('salon-xyz')));
      await AppHarness.settle(tester);
      expect(find.byType(PublicSalonProfileScreen), findsOneWidget);

      // ── Profile: the tiles ──
      await tester.scrollUntilVisible(
        find.byKey(const Key('salon-about-portfolio')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.byKey(const Key('salon-about-portfolio')),
      );
      await AppHarness.settle(tester);
      expect(renderedImageUrls(tester, within: _tile(3)), <String>[
        _copy(720, _portfolio(3)),
      ]);
      await AppHarness.pumpUntilRealAsync(
        tester,
        () => _painted(tester, _tile(3)),
        description: 'tile 3 painted',
      );
      expect(
        asked.where((String u) => u.startsWith('$_host/portfolio/')),
        isEmpty,
        reason: 'a tile must not download the original',
      );

      // ── Tap: the original is held back, the tile picture stands in ──
      await tester.tap(_tile(3));
      await AppHarness.settle(tester);
      expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
      expect(
        renderedImageUrls(tester, within: _page(3)),
        <String>['$_host${_portfolio(3)}', _copy(720, _portfolio(3))],
        reason: 'the original is loading over the copy the tile painted',
      );
      expect(_painted(tester, _page(3)), isTrue, reason: 'not a black page');

      originals.complete();
      await AppHarness.pumpUntilRealAsync(
        tester,
        () => renderedImageUrls(tester, within: _page(3)).length == 1,
        description: 'the original replaced the stand-in',
      );
      expect(renderedImageUrls(tester, within: _page(3)), <String>[
        '$_host${_portfolio(3)}',
      ]);
      expect(
        asked.where((String u) => u == '$_host${_portfolio(3)}'),
        hasLength(1),
      );

      // ── Swipe ──
      await dragPagerByOnePage(
        tester,
        PortfolioPhotoViewer.pagerKey,
        forward: true,
        slopLeadIn: 24,
      );
      await AppHarness.settle(tester);
      expect(_page(4).hitTestable(), findsOneWidget);
      expect(renderedImageUrls(tester, within: _page(4)), <String>[
        '$_host${_portfolio(4)}',
      ]);
      expect(
        asked.where((String u) => u.contains('/cdn-cgi/image/')),
        everyElement(contains('/portfolio/')),
      );
      expect(
        asked.where((String u) => u.startsWith(_copy(480, ''))),
        isEmpty,
        reason: 'portfolio copies are 720, never the avatar size',
      );

      // ── Back ──
      final int before = asked.length;
      await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
      await AppHarness.settle(tester);
      expect(find.byType(PortfolioPhotoViewer), findsNothing);
      expect(renderedImageUrls(tester, within: _tile(3)), <String>[
        _copy(720, _portfolio(3)),
      ]);
      expect(asked, hasLength(before), reason: 'back downloads nothing');

      // ── Avatar list ──
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await AppHarness.settle(tester);
      await AppHarness.tapVisible(tester, find.byKey(const Key('salon-tab-1')));
      await AppHarness.settle(tester);
      for (final String id in <String>['master-aaa', 'master-ccc']) {
        final Finder card = find.byKey(Key('salon-master-card-$id'));
        await AppHarness.revealPublicMasterCard(tester, card);
        expect(renderedImageUrls(tester, within: card), <String>[
          _copy(480, '/avatars/$id.png'),
        ]);
        expect(asked, contains(_copy(480, '/avatars/$id.png')));
        expect(asked, isNot(contains('$_host/avatars/$id.png')));
      }
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );
}
