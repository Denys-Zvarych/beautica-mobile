// Shell-owned ClientTopBar behaviour net (2026-06-24 wordmark-jump hoist).
//
// The CLIENT top bar (wordmark · bell · burger) is now mounted ONCE by
// [ClientShell] above `navigationShell`, NOT per branch screen. This test pins
// the per-branch bar CONFIG that used to be asserted inside the individual
// screen tests (home_hub_screen_test / search_filters_screen_test /
// passport_screen_test) but no longer can be — those screens no longer build a
// bar. It boots the REAL [appRouter] as an authenticated CLIENT, hops each
// branch via the real bottom-nav tiles, and asserts:
//   • the per-branch bell + burger Keys (home → btn-menu-client, passport →
//     btn-menu-passport, favorites/bookings → their own keys, search omits the
//     burger);
//   • the burger icon (Icons.tune_rounded) + the bell button presence;
//   • tapping the burger pushes the CLIENT settings hub (/client/menu).
//
// Finders key off Keys + Types + route constants — never raw Ukrainian text
// (mobile-qa M2). Pumps are bounded (pumpAndSettle after each hop; the staggered
// reveal is a one-shot SlideTransition that settles).

import 'dart:async';

import 'package:beautica_mobile/core/app_start_time.dart';
import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository_provider.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/shell/presentation/widgets/client_bottom_nav.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/home/presentation/client_settings_hub_screen.dart';
import 'package:beautica_mobile/features/notifications/presentation/notifications_screen.dart';
import 'package:beautica_mobile/features/notifications/presentation/unread_notifications_notifier.dart';
import 'package:beautica_mobile/features/shell/presentation/client_shell.dart';
import 'package:beautica_mobile/features/shell/presentation/widgets/client_top_bar.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/notification_bell_button.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/fakes/fake_auth_repository.dart';
import '../../helpers/fakes/fake_secure_storage.dart';
import '../../helpers/test_container.dart';

void main() {
  setUp(
    () => AppStartTime.setStartForTest(
      DateTime.now().subtract(const Duration(seconds: 5)),
    ),
  );
  tearDown(AppStartTime.resetForTest);

  // T6 — the active branch is a REAL nested Navigator; its route barrier used
  // to drop the bar painted above it from the accessibility tree. Walks the
  // semantics tree itself, so a widget that is merely built does not count.
  group('ClientTopBar stays in the accessibility tree', () {
    testWidgets('bell and settings are announced, tappable, on every tab', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final harness = await _ShellHarness.boot(tester);
      final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));

      for (final (int branch, bool burger) in <(int, bool)>[
        (kClientHomeBranch, true),
        (kClientFavoritesBranch, true),
        (kClientSearchBranch, false),
        (kClientBookingsBranch, true),
        (kClientPassportBranch, true),
      ]) {
        if (branch != kClientHomeBranch) await harness.goBranch(branch);
        for (final String label in <String>[
          l10n.notificationBellLabel,
          if (burger) l10n.settingsHubMenuButton,
        ]) {
          final SemanticsFinder node = find.semantics.byLabel(label);
          expect(node, findsOne, reason: 'branch $branch: «$label»');
          expect(
            node.evaluate().single.getSemanticsData().hasAction(
              SemanticsAction.tap,
            ),
            isTrue,
            reason: 'branch $branch: «$label» must be tappable',
          );
        }
      }

      handle.dispose();
      harness.dispose();
    });
  });

  group('search results (phase 761)', () {
    Future<_ShellHarness> openResults(
      WidgetTester tester,
      _OneMasterSearch search,
    ) async {
      final harness = await _ShellHarness.boot(tester, search: search);
      await harness.goBranch(kClientSearchBranch);
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('client-search-results')), findsOneWidget);
      return harness;
    }

    testWidgets('the bar is hidden on the results only: shown on the filters, '
        'on a profile above them, and after back', (tester) async {
      final harness = await openResults(tester, _OneMasterSearch());

      expect(find.byType(ClientTopBar), findsNothing);
      expect(find.byType(ClientBottomNav), findsOneWidget);

      // i18n-finder-ok: fixture data
      final Finder page = find.byKey(
        const Key('client-search-results'),
        skipOffstage: false,
      );
      final Rect before = tester.getRect(page);
      // The page slides sideways under the profile; top and height must hold.
      Future<void> expectStill() async {
        for (int frame = 0; frame < 60; frame++) {
          // fixed-wait-ok: samples every frame of the transition on purpose.
          await tester.pump(const Duration(milliseconds: 16));
          final Rect now = tester.getRect(page);
          expect(now.top, before.top, reason: 'frame $frame');
          expect(now.height, before.height, reason: 'frame $frame');
        }
      }

      // i18n-finder-ok: fixture data
      await tester.tap(find.text('Марія Іванюк'));
      await expectStill();
      await tester.pumpAndSettle();
      expect(harness.topLocation, RouteNames.masterPublicProfile('m1'));
      expect(find.byType(ClientTopBar, skipOffstage: false), findsNothing);

      harness.router.pop();
      await expectStill();
      await tester.pumpAndSettle();
      expect(find.byType(ClientTopBar), findsNothing);

      await tester.tap(find.byKey(const Key('results_back_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('client-search-results')), findsNothing);
      expect(find.byType(ClientTopBar), findsOneWidget);

      harness.dispose();
    });

    testWidgets('a left-edge swipe closes the suggestions first, a second one '
        'leaves the results (D19)', (tester) async {
      final harness = await openResults(tester, _OneMasterSearch());
      Future<void> swipe() async {
        await tester.dragFrom(const Offset(4, 300), const Offset(300, 0));
        await tester.pumpAndSettle();
      }

      await tester.enterText(
        find.byKey(const Key('search_query_field')).last,
        'ма',
      );
      // 1–2 letters open the overlay only on a search try (778 D3).
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('results_search_overlay')), findsOneWidget);

      await swipe();
      expect(find.byKey(const Key('results_search_overlay')), findsNothing);
      expect(find.byKey(const Key('client-search-results')), findsOneWidget);
      // Given up: the searched text (none here) is back (778 D10).
      // i18n-finder-ok: the text this test typed.
      expect(find.text('ма'), findsNothing);

      await swipe();
      expect(find.byKey(const Key('client-search-results')), findsNothing);
      expect(harness.topLocation, RouteNames.clientSearch);

      harness.dispose();
    });

    testWidgets('text, place and price changed on the results are on the '
        'filters page, and go back to the results', (tester) async {
      // Tall enough for the whole filters page, price section included.
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final _OneMasterSearch search = _OneMasterSearch();
      final harness = await _ShellHarness.boot(tester, search: search);
      await harness.goBranch(kClientSearchBranch);
      final SearchFiltersController filters = harness.container.read(
        searchFiltersControllerProvider.notifier,
      );
      filters.applyPlace(cityId: 'city-kyiv', cityName: 'Київ');
      filters.setMaxPrice(1500);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await tester.pumpAndSettle();
      expect(search.searched.last.cityId, 'city-kyiv');
      // i18n-finder-ok: fixture data
      expect(find.text('Київ'), findsWidgets);

      await tester.enterText(
        find.byKey(const Key('search_query_field')).last,
        'манікюр',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('results_place_clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('results_filter_chip_price')));
      await tester.pumpAndSettle();
      expect(search.searched.last.query, 'манікюр');
      expect(search.searched.last.cityId, isNull);
      expect(search.searched.last.maxPrice, isNull);

      await tester.tap(find.byKey(const Key('results_filter_button')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<TextField>(find.byKey(const Key('search_query_field')))
            .controller!
            .text,
        'манікюр',
      );
      // i18n-finder-ok: fixture data
      expect(find.text('Київ'), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('search_price_max_field')))
            .controller!
            .text,
        isEmpty,
      );

      harness.dispose();
    });
  });

  group('shell-owned ClientTopBar — per-branch config', () {
    testWidgets('home (branch 0) mounts the bar with btn-menu-client + bell', (
      tester,
    ) async {
      final harness = await _ShellHarness.boot(tester);

      // Landed on /home with the shell + its single bar.
      expect(harness.currentLocation, equals(RouteNames.clientHome));
      expect(find.byType(ClientShell), findsOneWidget);
      expect(find.byType(ClientTopBar), findsOneWidget);

      // Home: bell + burger present, burger uses the preserved btn-menu-client
      // Key and the tune_rounded glyph.
      expect(find.byKey(const Key('home_hub_bell_button')), findsOneWidget);
      expect(find.byKey(const Key('btn-menu-client')), findsOneWidget);
      expect(find.byType(NeumorphicIconButton), findsOneWidget);
      expect(find.byIcon(Icons.tune_rounded), findsOneWidget);

      harness.dispose();
    });

    testWidgets('tapping the home burger pushes the CLIENT settings hub', (
      tester,
    ) async {
      final harness = await _ShellHarness.boot(tester);

      await tester.tap(find.byKey(const Key('btn-menu-client')));
      await tester.pumpAndSettle();

      // The push lands ClientSettingsHubScreen (/client/menu) ON TOP of the
      // shell branch — so the shell's base `.uri` stays /home while the topmost
      // matched location is /client/menu. Assert both: the destination screen
      // rendered AND the topmost route is the settings hub.
      expect(
        find.byType(ClientSettingsHubScreen),
        findsOneWidget,
        reason: 'shell burger onTap must push the CLIENT settings hub screen',
      );
      expect(
        harness.topLocation,
        equals(RouteNames.clientMenu),
        reason: 'topmost pushed route must be RouteNames.clientMenu',
      );

      harness.dispose();
    });

    testWidgets('search (branch 2) omits the burger — bell only', (
      tester,
    ) async {
      final harness = await _ShellHarness.boot(tester);
      await harness.goBranch(kClientSearchBranch);

      expect(harness.currentLocation, equals(RouteNames.clientSearch));
      // Bell still present under its search Key…
      expect(find.byKey(const Key('search_bell_button')), findsOneWidget);
      // …but the burger is omitted on Пошук: the only NeumorphicIconButton in
      // the bar is the burger, so a zero count proves it did not render.
      expect(find.byType(NeumorphicIconButton), findsNothing);

      harness.dispose();
    });

    testWidgets('should_showDot_when_unreadPositive', (tester) async {
      final harness = await _ShellHarness.boot(tester, unread: 4);

      final AppIcon icon = tester.widget<AppIcon>(
        find.byKey(NotificationBellButton.bellIconKey),
      );
      expect(icon.asset, BeauticaAssetIcons.notificationUnread);

      harness.dispose();
    });

    testWidgets('no dot when unread is zero', (tester) async {
      final harness = await _ShellHarness.boot(tester, unread: 0);

      final AppIcon icon = tester.widget<AppIcon>(
        find.byKey(NotificationBellButton.bellIconKey),
      );
      expect(icon.asset, BeauticaAssetIcons.notificationPlain);

      harness.dispose();
    });

    testWidgets('tapping the bell pushes the notification feed', (
      tester,
    ) async {
      final harness = await _ShellHarness.boot(tester, unread: 0);

      await tester.tap(find.byKey(const Key('home_hub_bell_button')));
      await tester.pumpAndSettle();

      expect(harness.topLocation, equals(RouteNames.notifications));
      expect(find.byType(NotificationsScreen), findsOneWidget);

      harness.dispose();
    });

    testWidgets('passport (branch 4) keeps the btn-menu-passport burger Key', (
      tester,
    ) async {
      final harness = await _ShellHarness.boot(tester);
      await harness.goBranch(kClientPassportBranch);

      expect(harness.currentLocation, equals(RouteNames.clientPassport));
      expect(find.byKey(const Key('passport_bell_button')), findsOneWidget);
      expect(find.byKey(const Key('btn-menu-passport')), findsOneWidget);

      harness.dispose();
    });

    testWidgets('favorites (branch 1) + bookings (branch 3) show the burger', (
      tester,
    ) async {
      final harness = await _ShellHarness.boot(tester);

      await harness.goBranch(kClientFavoritesBranch);
      expect(harness.currentLocation, equals(RouteNames.clientFavorites));
      expect(find.byKey(const Key('btn-menu-favorites')), findsOneWidget);

      await harness.goBranch(kClientBookingsBranch);
      expect(harness.currentLocation, equals(RouteNames.clientBookings));
      expect(find.byKey(const Key('btn-menu-bookings')), findsOneWidget);

      harness.dispose();
    });
  });
}

// ---------------------------------------------------------------------------
// Fake search — one master, records the filters of every search.
// ---------------------------------------------------------------------------

class _OneMasterSearch implements SearchRepository {
  final List<SearchFilters> searched = <SearchFilters>[];

  @override
  Future<SearchPage<MasterSearchItem>> searchMasters({
    required SearchFilters filters,
    required int page,
    int size = kSearchPageSize,
    CancelToken? cancelToken,
  }) async {
    searched.add(filters);
    return const SearchPage<MasterSearchItem>(
      items: <MasterSearchItem>[
        MasterSearchItem(
          masterId: 'm1',
          firstName: 'Марія',
          lastName: 'Іванюк',
          avatarUrl: null,
          avgRating: 4.8,
          reviewCount: 12,
          cityLabel: 'Львів',
          districtLabel: 'Центр',
          minEffectivePrice: 600,
          priceMax: null,
          street: null,
          buildingNo: null,
          locationNote: null,
          serviceNames: <String>[],
          servicesLine: null,
        ),
      ],
      page: 0,
      totalPages: 1,
      totalElements: 1,
    );
  }

  @override
  Future<SearchPage<SalonSearchItem>> searchSalons({
    required SearchFilters filters,
    required int page,
    int size = kSearchPageSize,
    CancelToken? cancelToken,
  }) async => const SearchPage<SalonSearchItem>(
    items: <SalonSearchItem>[],
    page: 0,
    totalPages: 1,
    totalElements: 0,
  );
}

// ---------------------------------------------------------------------------
// Harness — boots the real router as an authenticated CLIENT.
// ---------------------------------------------------------------------------

class _ShellHarness {
  _ShellHarness._(this.tester, this.container, this.router);

  final WidgetTester tester;
  final ProviderContainer container;
  final GoRouter router;

  static Future<_ShellHarness> boot(
    WidgetTester tester, {
    int? unread,
    SearchRepository? search,
  }) async {
    final container = makeTestContainer(
      overrides: [
        if (search != null) ...[
          searchRepositoryProvider.overrideWithValue(search),
          approvedCategoriesProvider.overrideWith(
            (ref) async => const <ServiceCategoryOption>[],
          ),
        ],
        if (unread != null)
          unreadNotificationsProvider.overrideWith(() => _FixedUnread(unread)),
        authProvider.overrideWith(() => _FixedAuthNotifier(_clientSession())),
        authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
        secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
      ],
    );
    final router = container.read(appRouterProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk', 'UA'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return _ShellHarness._(tester, container, router);
  }

  String get currentLocation =>
      router.routerDelegate.currentConfiguration.uri.toString();

  /// The topmost matched location — reflects a route PUSHED on top of the shell
  /// (the shell's base `.uri` does not change on a push, only on a goBranch).
  String get topLocation =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;

  Future<void> goBranch(int branchIndex) async {
    final Finder control = branchIndex == kClientSearchBranch
        ? find.byKey(const Key('client-nav-search-center'))
        : find.byKey(Key('client-nav-tile-$branchIndex'));
    expect(control, findsOneWidget);
    await tester.tap(control);
    await tester.pumpAndSettle();
  }

  void dispose() {
    router.dispose();
    container.dispose();
  }
}

AsyncData<AuthSession> _clientSession() => const AsyncData<AuthSession>(
  AuthSession.authenticated(
    user: User(
      id: 'u-client',
      email: 'client@example.com',
      role: UserRole.client,
      firstName: 'Test',
      lastName: 'Client',
    ),
    accessToken: 'token',
  ),
);

class _FixedUnread extends UnreadNotifications {
  _FixedUnread(this._count);

  final int _count;

  @override
  FutureOr<int> build() => _count;
}

class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this._fixed);

  final AsyncValue<AuthSession> _fixed;

  @override
  Future<AuthSession> build() async {
    state = _fixed;
    return _fixed.value ?? const AuthSession.unauthenticated();
  }
}
