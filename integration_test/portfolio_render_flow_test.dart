// Phase 404 (9.9) — fake-backed E2E: the independent master's own profile
// renders the REAL portfolio (not placeholder tiles) over the shared
// `FakeBackend` (`wirePortfolio: true` — the phase-403 public read
// `GET /masters/{masterRowId}/portfolio`).
//
// Asserts observable outcomes only: one tile per stored row, found by the
// per-photo key `portfolio-photo-<id>`, in the stored (newest-first) order,
// and the read hitting the master path; an empty portfolio shows the own
// empty-state line instead of tiles.
//
// mobile-qa extension (2026-10-12) — the spec's remaining locked rules, end to
// end over the REAL router + repositories + generated clients:
//   • salon management «Про салон» shows the SALON's photos for the owner
//     (`salon-owner-1`, reached via their salon shell) AND the bound admin
//     (`salon-admin-1`);
//   • a CLIENT on an independent master's public profile (`master-aaa`) sees
//     the photos; with none, NO section at all (the read is proven to have
//     happened, so the absence is not an unwired-route artefact);
//   • phase 613 (MED-10 / MED-38): a CLIENT on a salon master's public
//     profile sees that master's OWN photos (master path, never a salon
//     path); the salon master's own profile shows the editable rail;
//   • the owner / admin own profiles (and owner master mode) never request
//     a portfolio.
// "No request" is observed by an interceptor on the app's real Dio
// ([_recordPortfolioRequests]) — it sees UNMATCHED routes too, which the
// fake's per-route counters cannot. Every negative is paired with a positive
// control in the same harness shape.
//
// Assertions target per-photo KEYS after scrolling the rail into view (never
// "all N tiles exist at once"), so they survive the rail becoming a lazy,
// capped horizontal list.
//
// Runs headless: `flutter test integration_test/portfolio_render_flow_test.dart
// -d flutter-tester`.

import 'dart:async';

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/public_master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/salon_master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_profile_tabs.dart';
import 'package:beautica_mobile/features/salon/presentation/admin_own_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/owner_own_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_management_profile_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/portfolio_flow_support.dart' show pfOpenPortfolioTab;

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  Future<FakeBackend> bootMaster(
    WidgetTester tester,
    void Function(FakeBackend fb) seed,
  ) async {
    final FakeBackend fb = FakeBackend(wirePortfolio: true)
      ..currentRole = UserRole.independentMaster;
    seed(fb);
    await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
    await AppHarness.pumpUntilFound(tester, find.byType(MasterProfileScreen));
    await tester.pumpAndSettle();
    expect(find.byType(MasterProfileScreen), findsOneWidget);
    await pfOpenPortfolioTab(tester, 'master-profile');
    return fb;
  }

  testWidgets('INDEPENDENT_MASTER own profile: real tiles per stored photo, '
      'in stored order, read from the master portfolio path', (tester) async {
    final FakeBackend fb = await bootMaster(tester, (FakeBackend fb) {
      fb.masterPortfolioRows
        ..add(fb.portfolioRow('MASTER', fb.masterRowId))
        ..add(fb.portfolioRow('MASTER', fb.masterRowId));
    });

    final Finder first = find.byKey(const Key('portfolio-photo-pf-1'));
    await tester.scrollUntilVisible(
      first,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // Per-key, in-order — not a global tile count, which a lazy rail (R1)
    // only satisfies while every tile happens to be inside the viewport.
    _expectTilesInOrder(tester, const <String>['pf-1', 'pf-2']);
    expect(
      fb.portfolioReadUris.map((Uri u) => u.path),
      everyElement('/api/v1/masters/${fb.masterRowId}/portfolio'),
    );
    expect(fb.portfolioReadUris, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('INDEPENDENT_MASTER own profile, empty portfolio: the own '
      'empty-state line, no tiles', (tester) async {
    await bootMaster(tester, (_) {});

    final Finder empty = find.byKey(const Key('portfolio-rail-empty'));
    await tester.scrollUntilVisible(
      empty,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(empty, findsOneWidget);
    expect(find.byType(PortfolioTile), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 90)));

  // ── Salon management «Про салон» — owner AND admin see the SALON's photos ──

  testWidgets('SALON_OWNER «Про салон»: the salon\'s real photos, keyed per '
      'photo, in stored order; read for THIS salon, never a master path', (
    tester,
  ) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(wirePortfolio: true)
        ..currentRole = UserRole.salonOwner;
      fb.ownerSalonPortfolioRows
        ..add(fb.portfolioRow('SALON', FakeBackend.kOwnerSalonId))
        ..add(fb.portfolioRow('SALON', FakeBackend.kOwnerSalonId));
      // A regression reading the owner's personal (master) portfolio would
      // find data here — the path assertion below catches it.
      fb.masterPortfolioRows.add(fb.portfolioRow('MASTER', fb.masterRowId));
      final List<String> requests = _recordPortfolioRequests(fb);
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
      await AppHarness.settle(tester);

      // The owner's manage route lands on their salon shell, whose «Профіль»
      // slot IS the management screen.
      router.go(RouteNames.salonManage(FakeBackend.kOwnerSalonId));
      await AppHarness.settle(tester);
      expect(find.byType(SalonManagementProfileScreen), findsOneWidget);

      await _scrollIntoView(tester, const Key('portfolio-photo-pf-1'));
      _expectTilesInOrder(tester, const <String>['pf-1', 'pf-2']);
      expect(
        find.descendant(
          of: find.byKey(const Key('salon-manage-portfolio')),
          matching: find.byKey(const Key('portfolio-photo-pf-1')),
        ),
        findsOneWidget,
      );
      // pf-3 is the MASTER row seeded third above (ids are sequential) —
      // the viewer's personal portfolio must not leak onto «Про салон».
      expect(find.byKey(const Key('portfolio-photo-pf-3')), findsNothing);
      expect(
        requests,
        everyElement(
          'GET /api/v1/salons/${FakeBackend.kOwnerSalonId}/portfolio',
        ),
      );
      expect(requests, isNotEmpty);
    });
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('SALON_ADMIN «Про салон»: the bound salon\'s real photos, read '
      'from that salon\'s path only', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(wirePortfolio: true)
        ..currentRole = UserRole.salonAdmin;
      fb.adminSalonPortfolioRows
        ..add(fb.portfolioRow('SALON', 'salon-admin-1'))
        ..add(fb.portfolioRow('SALON', 'salon-admin-1'));
      // A regression that read the admin's OWN (master) portfolio would find
      // data here and render it — the path assertion below catches it.
      fb.masterPortfolioRows.add(fb.portfolioRow('MASTER', fb.masterRowId));
      final List<String> requests = _recordPortfolioRequests(fb);
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.salonAdmin);
      await AppHarness.settle(tester);

      router.go(RouteNames.salonManage('salon-admin-1'));
      await AppHarness.settle(tester);
      expect(find.byType(SalonManagementProfileScreen), findsOneWidget);

      await _scrollIntoView(tester, const Key('portfolio-photo-pf-1'));
      _expectTilesInOrder(tester, const <String>['pf-1', 'pf-2']);
      // pf-3 is the MASTER row seeded third above (ids are sequential) —
      // the viewer's personal portfolio must not leak onto «Про салон».
      expect(find.byKey(const Key('portfolio-photo-pf-3')), findsNothing);
      expect(
        requests,
        everyElement('GET /api/v1/salons/salon-admin-1/portfolio'),
      );
      expect(requests, isNotEmpty);
    });
  }, timeout: const Timeout(Duration(seconds: 90)));

  // ── CLIENT on a public master profile ─────────────────────────────────────

  testWidgets('CLIENT on an independent master\'s public profile sees the '
      'real photos, read from that master\'s public path', (tester) async {
    final _ClientHarness h = await _bootClientOnMasterAaa(tester, (fb) {
      fb.publicMasterPortfolioRows
        ..add(fb.portfolioRow('MASTER', 'master-aaa'))
        ..add(fb.portfolioRow('MASTER', 'master-aaa'));
    });

    await _scrollIntoView(tester, const Key('portfolio-photo-pf-1'));
    _expectTilesInOrder(tester, const <String>['pf-1', 'pf-2']);
    expect(
      find.descendant(
        of: find.byKey(const Key('public-master-profile-portfolio')),
        matching: find.byKey(const Key('portfolio-photo-pf-2')),
      ),
      findsOneWidget,
    );
    expect(
      h.requests,
      everyElement('GET /api/v1/masters/master-aaa/portfolio'),
    );
    expect(h.requests, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('CLIENT: four tabs in order, the photos only in «Портфоліо»; a '
      'failed load shows error + retry, never the empty line', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(wirePortfolio: true)
        ..currentRole = UserRole.client;
      fb.publicMasterPortfolioRows.add(fb.portfolioRow('MASTER', 'master-aaa'));
      // Fails the portfolio read at the real Dio while [fail] is true. A 404
      // is terminal (no provider retry), so the error state settles.
      bool fail = true;
      fb.dio.interceptors.insert(
        0,
        InterceptorsWrapper(
          onRequest: (RequestOptions o, RequestInterceptorHandler handler) {
            if (fail && o.uri.path.endsWith('/portfolio')) {
              handler.reject(
                DioException.badResponse(
                  statusCode: 404,
                  requestOptions: o,
                  response: Response<dynamic>(
                    requestOptions: o,
                    statusCode: 404,
                  ),
                ),
                true,
              );
              return;
            }
            handler.next(o);
          },
        ),
      );
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await AppHarness.settle(tester);
      unawaited(router.push(RouteNames.masterPublicProfile('master-aaa')));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('public-master-profile-about-tab')),
      );
      await AppHarness.settle(tester);

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(PublicMasterProfileScreen)),
      );
      Finder tab(MasterProfileTab t) =>
          find.byKey(Key('public-master-profile-tab-${t.index}'));
      final Map<MasterProfileTab, String> labels = <MasterProfileTab, String>{
        MasterProfileTab.about: l10n.publicMasterTabAbout,
        MasterProfileTab.portfolio: l10n.masterPortfolioLabel,
        MasterProfileTab.services: l10n.salonTabServices,
        MasterProfileTab.reviews: l10n.salonTabReviews,
      };
      double previousX = double.negativeInfinity;
      for (final MapEntry<MasterProfileTab, String> e in labels.entries) {
        expect(
          find.descendant(of: tab(e.key), matching: find.text(e.value)),
          findsOneWidget,
          reason: e.key.name,
        );
        final double x = tester.getTopLeft(tab(e.key)).dx;
        expect(x, greaterThan(previousX), reason: '${e.key.name} order');
        previousX = x;
      }
      expect(find.byType(PortfolioRail), findsNothing, reason: 'about');

      await pfOpenPortfolioTab(tester, 'public-master-profile');
      final Finder retry = find.byKey(const Key('portfolio-rail-retry'));
      await AppHarness.pumpUntilFound(tester, retry);
      expect(find.byKey(const Key('portfolio-rail-error')), findsOneWidget);
      expect(find.text(l10n.masterPortfolioEmptyPublic), findsNothing);

      fail = false;
      await AppHarness.tapVisible(tester, retry);
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('portfolio-photo-pf-1')),
      );
      expect(find.byKey(const Key('portfolio-rail-error')), findsNothing);
      expect(find.byKey(const Key('portfolio-add-tile')), findsNothing);

      for (final MasterProfileTab other in <MasterProfileTab>[
        MasterProfileTab.services,
        MasterProfileTab.reviews,
        MasterProfileTab.about,
      ]) {
        await AppHarness.tapVisible(tester, tab(other));
        await AppHarness.settle(tester);
        expect(find.byType(PortfolioRail), findsNothing, reason: other.name);
      }
    });
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('CLIENT on an independent master with NO photos: the read '
      'happened and answered empty, and the «Портфоліо» tab says so', (
    tester,
  ) async {
    final _ClientHarness h = await _bootClientOnMasterAaa(tester, (_) {});

    expect(h.requests, contains('GET /api/v1/masters/master-aaa/portfolio'));
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(PublicMasterProfileScreen)),
    );
    expect(find.text(l10n.masterPortfolioEmptyPublic), findsOneWidget);
    expect(find.byKey(const Key('portfolio-rail-empty')), findsNothing);
    expect(find.byKey(const Key('portfolio-rail-error')), findsNothing);
    expect(find.byType(PortfolioRail), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('CLIENT on a SALON_MASTER\'s public profile (phase 613, MED-10 / '
      'MED-38): the master\'s OWN photos, read from that master\'s public '
      'path, never a salon path; no add tile', (tester) async {
    final _ClientHarness h = await _bootClientOnMasterAaa(tester, (fb) {
      fb.publicMasterTypeSalon = true;
      fb.publicMasterPortfolioRows
        ..add(fb.portfolioRow('MASTER', 'master-aaa'))
        ..add(fb.portfolioRow('MASTER', 'master-aaa'));
    });

    await _scrollIntoView(tester, const Key('portfolio-photo-pf-1'));
    _expectTilesInOrder(tester, const <String>['pf-1', 'pf-2']);
    expect(
      find.descendant(
        of: find.byKey(const Key('public-master-profile-portfolio')),
        matching: find.byKey(const Key('portfolio-photo-pf-1')),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('portfolio-add-tile')), findsNothing);
    expect(
      h.requests,
      everyElement('GET /api/v1/masters/master-aaa/portfolio'),
    );
    expect(h.requests, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 90)));

  // ── Phase 613 (MED-10): the SALON_MASTER edits their OWN portfolio ────────

  testWidgets('SALON_MASTER own profile (/staff/profile): the personal '
      'portfolio rail with the add tile and the stored photos, read from '
      'the master path only (never a salon path)', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(wirePortfolio: true)
        ..currentRole = UserRole.salonMaster;
      fb.masterPortfolioRows.add(fb.portfolioRow('MASTER', fb.masterRowId));
      final List<String> requests = _recordPortfolioRequests(fb);
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.salonMaster);
      await AppHarness.settle(tester);

      router.go(RouteNames.salonMasterProfile);
      await AppHarness.settle(tester);
      expect(find.byType(SalonMasterProfileScreen), findsOneWidget);
      await pfOpenPortfolioTab(tester, 'salon-master-profile');

      await _scrollIntoView(tester, const Key('portfolio-photo-pf-1'));
      expect(find.byType(PortfolioRail), findsOneWidget);
      expect(find.byKey(const Key('portfolio-add-tile')), findsOneWidget);
      _expectTilesInOrder(tester, const <String>['pf-1']);
      expect(
        requests,
        everyElement('GET /api/v1/masters/${fb.masterRowId}/portfolio'),
      );
      expect(requests, isNotEmpty);
    });
  }, timeout: const Timeout(Duration(seconds: 90)));

  // ── Owner own profile: the owner's OWN master portfolio (phase 621) ───────
  // The owner has a rail on BOTH routes (MAS-48) that reads THEIR master
  // portfolio — never the salon's; the admin's own profile has no rail.

  for (final String route in <String>[
    RouteNames.ownerOwnProfile,
    RouteNames.ownerMasterProfile,
  ]) {
    testWidgets('salonOwner own profile ($route) renders the own rail and '
        'reads the owner\'s master portfolio (never the salon\'s)', (
      tester,
    ) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend(wirePortfolio: true)
          ..currentRole = UserRole.salonOwner
          ..hasMasterProfile = true;
        fb.masterPortfolioRows.add(fb.portfolioRow('MASTER', fb.masterRowId));
        final List<String> requests = _recordPortfolioRequests(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);
        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        await AppHarness.settle(tester);

        router.go(route);
        await AppHarness.settle(tester);

        expect(find.byType(OwnerOwnProfileScreen), findsOneWidget);
        await pfOpenPortfolioTab(tester, 'owner-own-profile');
        await _scrollIntoView(tester, const Key('portfolio-photo-pf-1'));
        expect(find.byType(PortfolioRail), findsOneWidget);
        expect(find.byKey(const Key('portfolio-add-tile')), findsOneWidget);
        _expectTilesInOrder(tester, const <String>['pf-1']);
        expect(
          requests.where((String r) => r.contains('/masters/')),
          everyElement('GET /api/v1/masters/${fb.masterRowId}/portfolio'),
        );
        expect(
          requests.where((String r) => r.contains('/masters/')),
          isNotEmpty,
          reason: 'the owner\'s own master portfolio was read',
        );
        // The salon shell's own «Про салон» may read the SALON portfolio;
        // the owner's rail never does, and nothing is written.
        expect(requests.where((String r) => !r.startsWith('GET ')), isEmpty);
      });
    }, timeout: const Timeout(Duration(seconds: 90)));
  }

  testWidgets('salonAdmin own profile (${RouteNames.adminOwnProfile}) '
      'requests no personal portfolio and renders no rail', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(wirePortfolio: true)
        ..currentRole = UserRole.salonAdmin;
      fb.masterPortfolioRows.add(fb.portfolioRow('MASTER', fb.masterRowId));
      final List<String> requests = _recordPortfolioRequests(fb);
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.salonAdmin);
      await AppHarness.settle(tester);

      router.go(RouteNames.adminOwnProfile);
      await AppHarness.settle(tester);

      expect(find.byType(AdminOwnProfileScreen), findsOneWidget);
      expect(find.byType(PortfolioRail), findsNothing);
      // Over the WHOLE session: no personal portfolio, read or write. A salon
      // shell's own «Про салон» may legitimately read the SALON's portfolio.
      expect(
        requests.where((String r) => !r.startsWith('GET /api/v1/salons/')),
        isEmpty,
      );
    });
  }, timeout: const Timeout(Duration(seconds: 90)));
}

/// Records `METHOD path` of every request whose path mentions `portfolio`,
/// at the app's real [Dio] — matched or not by the fake's routes.
List<String> _recordPortfolioRequests(FakeBackend fb) {
  final List<String> log = <String>[];
  fb.dio.interceptors.insert(
    0,
    InterceptorsWrapper(
      onRequest: (RequestOptions o, RequestInterceptorHandler handler) {
        if (o.uri.path.contains('portfolio')) {
          log.add('${o.method} ${o.uri.path}');
        }
        handler.next(o);
      },
    ),
  );
  return log;
}

/// Scrolls the profile's vertical scroll until [key] is built and visible.
Future<void> _scrollIntoView(WidgetTester tester, Key key) async {
  await tester.scrollUntilVisible(
    find.byKey(key),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await AppHarness.settle(tester);
}

/// Each id's tile is on screen, left-to-right in [ids] order.
void _expectTilesInOrder(WidgetTester tester, List<String> ids) {
  double? previousX;
  for (final String id in ids) {
    final Finder tile = find.byKey(Key('portfolio-photo-$id'));
    expect(tile, findsOneWidget, reason: 'tile $id is rendered');
    final double x = tester.getTopLeft(tile).dx;
    if (previousX != null) {
      expect(x, greaterThan(previousX), reason: 'tile $id follows its peer');
    }
    previousX = x;
  }
}

final class _ClientHarness {
  const _ClientHarness(this.fb, this.requests);

  final FakeBackend fb;
  final List<String> requests;
}

Future<_ClientHarness> _bootClientOnMasterAaa(
  WidgetTester tester,
  void Function(FakeBackend fb) seed,
) async {
  final FakeBackend fb = FakeBackend(wirePortfolio: true)
    ..currentRole = UserRole.client;
  seed(fb);
  final List<String> requests = _recordPortfolioRequests(fb);
  final GoRouter router = await AppHarness.boot(tester, fb);
  await AppHarness.loginAs(tester, fb, UserRole.client);
  await AppHarness.settle(tester);

  unawaited(router.push(RouteNames.masterPublicProfile('master-aaa')));
  await AppHarness.pumpUntilFound(
    tester,
    find.byKey(const Key('public-master-profile-about-tab')),
  );
  await AppHarness.settle(tester);
  expect(find.byType(PublicMasterProfileScreen), findsOneWidget);
  expect(requests, isEmpty, reason: 'no portfolio read before the tab opens');
  await pfOpenPortfolioTab(tester, 'public-master-profile');
  return _ClientHarness(fb, requests);
}
