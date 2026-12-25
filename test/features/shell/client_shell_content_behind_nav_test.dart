// Regression: the CLIENT shell's body runs BEHIND its floating bottom nav
// (`Scaffold.extendBody`). Without it the page was cut off in a full-width strip
// on both sides of the raised centre search disc, because the nav's slot is
// taller than the visible bar by half the disc.
//
// Surface: a phone with a 24 dp system bottom inset (edge-to-edge).

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_filters_screen.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/favorites/data/favorite_repository_provider.dart';
import 'package:beautica_mobile/features/favorites/domain/favorite_item.dart';
import 'package:beautica_mobile/features/favorites/presentation/favorites_screen.dart';
import 'package:beautica_mobile/features/shell/presentation/branch_placeholders.dart';
import 'package:beautica_mobile/features/shell/presentation/client_shell.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/fakes/fake_favorite_repository.dart';
import '../favorites/presentation/favorites_test_fixtures.dart';

const User _client = User(
  id: 'u-client',
  email: 'client@beautica.ua',
  role: UserRole.client,
  firstName: 'Test',
  lastName: 'Client',
);

class _ClientAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _client, accessToken: 't');
}

class _ClientProfile extends ClientEditProfile {
  @override
  Future<User> build() async => _client;
}

const Size _surface = Size(400, 800);
const double _inset = 24;

final Finder _disc = find.byKey(const Key('client-nav-search-center'));

/// A home branch page that is one long tappable list, padded the way every
/// shell page pads itself.
class _LongList extends StatelessWidget {
  const _LongList({required this.onTap});

  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => ListView.builder(
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    itemCount: 40,
    itemBuilder: (BuildContext context, int i) => GestureDetector(
      key: Key('row-$i'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onTap(i),
      child: const SizedBox(height: 56, width: double.infinity),
    ),
  );
}

Future<GoRouter> _pumpShell(
  WidgetTester tester, {
  String initialLocation = RouteNames.clientHome,
  ValueChanged<int>? onRowTap,
  Widget searchPage = const ClientSearchPlaceholderScreen(),
  List<Object> extraOverrides = const <Object>[],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _surface;
  tester.view.padding = const FakeViewPadding(bottom: _inset);
  tester.view.viewPadding = const FakeViewPadding(bottom: _inset);
  addTearDown(tester.view.reset);

  StatefulShellBranch branch(int index, String path, Widget page) =>
      StatefulShellBranch(
        navigatorKey: clientBranchNavigatorKeys[index],
        routes: <RouteBase>[
          GoRoute(path: path, builder: (context, state) => page),
        ],
      );

  final GoRouter router = GoRouter(
    initialLocation: initialLocation,
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            ClientShell(navigationShell: navigationShell),
        branches: <StatefulShellBranch>[
          branch(
            kClientHomeBranch,
            RouteNames.clientHome,
            _LongList(onTap: onRowTap ?? (_) {}),
          ),
          branch(
            kClientFavoritesBranch,
            RouteNames.clientFavorites,
            const FavoritesScreen(),
          ),
          branch(kClientSearchBranch, RouteNames.clientSearch, searchPage),
          branch(
            kClientBookingsBranch,
            RouteNames.clientBookings,
            const ClientBookingsPlaceholderScreen(),
          ),
          branch(
            kClientPassportBranch,
            RouteNames.clientPassport,
            const ClientPassportPlaceholderScreen(),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  final FakeFavoriteRepository favorites = FakeFavoriteRepository()
    ..masters = <FavoriteItem>[for (int i = 0; i < 12; i++) favMaster('m$i')];

  await tester.pumpWidget(
    ProviderScope(
      retry: beauticaProviderRetry,
      overrides: [
        favoriteRepositoryProvider.overrideWithValue(favorites),
        ...extraOverrides.cast(),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('page content is hit-testable beside the centre button', (
    tester,
  ) async {
    final List<int> taps = <int>[];
    await _pumpShell(tester, onRowTap: taps.add);

    final Rect disc = tester.getRect(_disc);
    // The strip level with the button's top half, on both sides of it, and the
    // margin below the floating bar.
    final List<Offset> points = <Offset>[
      Offset(disc.left - 40, disc.top + 8),
      Offset(disc.right + 40, disc.top + 8),
      Offset(_surface.width / 2, _surface.height - _inset - 8),
    ];
    for (final Offset point in points) {
      final int before = taps.length;
      await tester.tapAt(point);
      await tester.pump();
      expect(taps.length, before + 1, reason: 'no row under $point');
    }
  });

  testWidgets('a tap on the top half of the button still opens search', (
    tester,
  ) async {
    final List<int> taps = <int>[];
    await _pumpShell(tester, onRowTap: taps.add);

    final Rect disc = tester.getRect(_disc);
    await tester.tapAt(Offset(disc.center.dx, disc.top + 4));
    await tester.pumpAndSettle();

    expect(find.byType(ClientSearchPlaceholderScreen), findsOneWidget);
    expect(taps, isEmpty, reason: 'the button must not pass the tap through');
  });

  testWidgets('a tap on a tab switches tab, not the row behind the bar', (
    tester,
  ) async {
    final List<int> taps = <int>[];
    await _pumpShell(tester, onRowTap: taps.add);

    await tester.tap(find.byKey(const Key('client-nav-tile-3')));
    await tester.pumpAndSettle();

    expect(find.byType(ClientBookingsPlaceholderScreen), findsOneWidget);
    expect(taps, isEmpty);
  });

  testWidgets('a tap in a gap between tabs does nothing', (tester) async {
    final List<int> taps = <int>[];
    final GoRouter router = await _pumpShell(tester, onRowTap: taps.add);

    final Rect home = tester.getRect(
      find.byKey(const Key('client-nav-tile-0')),
    );
    final Rect favorites = tester.getRect(
      find.byKey(const Key('client-nav-tile-1')),
    );
    final Offset gap = Offset(
      (home.right + favorites.left) / 2,
      home.center.dy,
    );
    expect(home.contains(gap) || favorites.contains(gap), isFalse);
    // The page really does run behind that point.
    expect(tester.getRect(find.byType(_LongList)).contains(gap), isTrue);

    await tester.tapAt(gap);
    await tester.pumpAndSettle();

    expect(router.state.uri.path, RouteNames.clientHome);
    expect(taps, isEmpty);
  });

  testWidgets('«show masters» on search stays above the centre button', (
    tester,
  ) async {
    await _pumpShell(
      tester,
      initialLocation: RouteNames.clientSearch,
      searchPage: const ClientSearchScreen(),
      extraOverrides: <Object>[
        authProvider.overrideWith(_ClientAuth.new),
        clientEditProfileProvider.overrideWith(_ClientProfile.new),
        approvedCategoriesProvider.overrideWith(
          (ref) async => const <ServiceCategoryOption>[],
        ),
      ],
    );

    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(ClientSearchScreen)),
    );
    final Rect cta = tester.getRect(
      find.ancestor(
        of: find.text(l10n.searchCtaShowMasters),
        matching: find.byType(NeumorphicButton),
      ),
    );
    expect(cta.bottom, lessThanOrEqualTo(tester.getRect(_disc).top));
  });

  testWidgets('the last favourite scrolls fully clear of the button', (
    tester,
  ) async {
    await _pumpShell(tester, initialLocation: RouteNames.clientFavorites);

    final Finder list = find.descendant(
      of: find.byType(FavoritesScreen),
      matching: find.byType(CustomScrollView),
    );
    final ScrollableState scrollable = tester.state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)).first,
    );
    // Lazy sliver: the extent is an estimate until the tail is built.
    for (int i = 0; i < 3; i++) {
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pumpAndSettle();
    }

    final Rect last = tester.getRect(
      find.byKey(const ValueKey<String>('favorites-master-m11')),
    );
    final double discTop = tester.getRect(_disc).top;
    expect(last.bottom, lessThanOrEqualTo(discTop));
    // ...and not left floating far above it (no doubled clearance).
    expect(discTop - last.bottom, lessThan(40));
    // The list itself runs to the bottom of the screen, behind the nav.
    expect(tester.getRect(list).bottom, _surface.height);
  });
}
