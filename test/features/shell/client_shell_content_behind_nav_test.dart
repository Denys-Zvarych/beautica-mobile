// Regression: the CLIENT shell's body extends under its floating bottom nav
// (`Scaffold.extendBody`). Without it the page was cut off in a full-width strip
// on both sides of the raised centre search disc, because the nav's slot is
// taller than the visible bar by half the disc. From the bar's top edge down
// the page must NOT show: the nav paints an opaque backdrop there.
//
// Surface: a phone with a 24 dp system bottom inset (edge-to-edge).

import 'dart:ui' as ui;

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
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
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

const Key _capture = Key('capture');

final Finder _disc = find.byKey(const Key('client-nav-search-center'));

/// A home branch page that is one long tappable list, padded the way every
/// shell page pads itself.
class _LongList extends StatelessWidget {
  const _LongList({required this.onTap, this.color});

  final ValueChanged<int> onTap;

  /// Fills every row, for the rendered-pixel checks.
  final ValueListenable<Color>? color;

  @override
  Widget build(BuildContext context) => ListView.builder(
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    itemCount: 40,
    itemBuilder: (BuildContext context, int i) => GestureDetector(
      key: Key('row-$i'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onTap(i),
      child: color == null
          ? const SizedBox(height: 56, width: double.infinity)
          : ValueListenableBuilder<Color>(
              valueListenable: color!,
              builder: (BuildContext context, Color value, _) => ColoredBox(
                color: value,
                child: const SizedBox(height: 56, width: double.infinity),
              ),
            ),
    ),
  );
}

Future<GoRouter> _pumpShell(
  WidgetTester tester, {
  String initialLocation = RouteNames.clientHome,
  ValueChanged<int>? onRowTap,
  ValueListenable<Color>? rowColor,
  Widget searchPage = const ClientSearchPlaceholderScreen(),
  List<Object> extraOverrides = const <Object>[],
  double inset = _inset,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _surface;
  tester.view.padding = FakeViewPadding(bottom: inset);
  tester.view.viewPadding = FakeViewPadding(bottom: inset);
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
            _LongList(onTap: onRowTap ?? (_) {}, color: rowColor),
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
    RepaintBoundary(
      key: _capture,
      child: ProviderScope(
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
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// The rendered colour (0xRRGGBBAA) at each of [points].
Future<List<int>> _pixels(WidgetTester tester, List<Offset> points) async {
  final RenderRepaintBoundary boundary = tester
      .renderObject<RenderRepaintBoundary>(find.byKey(_capture));
  late final ByteData data;
  late final int width;
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage();
    width = image.width;
    data = (await image.toByteData())!;
    image.dispose();
  });
  return <int>[
    for (final Offset p in points)
      data.getUint32((p.dy.floor() * width + p.dx.floor()) * 4),
  ];
}

/// The page (rows filled with [color]) renders at every [visible] point and at
/// no [hidden] one. [color] must start magenta.
Future<void> _expectPageShowsOnlyAt(
  WidgetTester tester,
  ValueNotifier<Color> color, {
  required List<Offset> hidden,
  required List<Offset> visible,
}) async {
  // Two page colours: a pixel the page does not reach is identical in both.
  final List<int> magenta = await _pixels(tester, <Offset>[
    ...hidden,
    ...visible,
  ]);
  color.value = const Color(0xFF00FF00);
  await tester.pumpAndSettle();
  final List<int> green = await _pixels(tester, <Offset>[
    ...hidden,
    ...visible,
  ]);

  for (int i = 0; i < hidden.length; i++) {
    expect(green[i], magenta[i], reason: 'page visible at ${hidden[i]}');
  }
  for (int i = 0; i < visible.length; i++) {
    final int m = magenta[hidden.length + i];
    final int g = green[hidden.length + i];
    // Red/blue lead on the magenta page, green on the green one.
    expect(
      ((m >> 24) & 0xFF) - ((m >> 16) & 0xFF),
      greaterThan(60),
      reason: 'no page colour at ${visible[i]}',
    );
    expect(
      ((g >> 16) & 0xFF) - ((g >> 24) & 0xFF),
      greaterThan(60),
      reason: 'no page colour at ${visible[i]}',
    );
  }
}

void main() {
  testWidgets('page content is hit-testable beside the centre button', (
    tester,
  ) async {
    final List<int> taps = <int>[];
    await _pumpShell(tester, onRowTap: taps.add);

    final Rect disc = tester.getRect(_disc);
    // The strip level with the button's top half, on both sides of it.
    final List<Offset> points = <Offset>[
      Offset(disc.left - 40, disc.top + 8),
      Offset(disc.right + 40, disc.top + 8),
    ];
    for (final Offset point in points) {
      final int before = taps.length;
      await tester.tapAt(point);
      await tester.pump();
      expect(taps.length, before + 1, reason: 'no row under $point');
    }
  });

  testWidgets('the page shows beside the button, and nowhere from the bar\'s '
      'top edge down', (tester) async {
    final List<int> taps = <int>[];
    final ValueNotifier<Color> color = ValueNotifier<Color>(
      const Color(0xFFFF00FF),
    );
    addTearDown(color.dispose);
    await _pumpShell(tester, onRowTap: taps.add, rowColor: color);

    final Rect disc = tester.getRect(_disc);
    final double barTop = disc.top + disc.height / 2;
    final List<Offset> hidden = <Offset>[
      Offset(4, barTop + 1), // side margins, at the bar's top edge
      Offset(_surface.width - 4, barTop + 1),
      Offset(4, barTop + 32), // side margin, mid bar
      Offset(18, barTop + 2), // outside the rounded corner
      Offset(_surface.width - 18, barTop + 2),
      Offset(_surface.width / 2, _surface.height - _inset - 8), // margin
      Offset(_surface.width / 2, _surface.height - _inset / 2), // system inset
      Offset(4, _surface.height - 2),
    ];
    final List<Offset> visible = <Offset>[
      Offset(disc.left - 40, disc.top + 4),
      Offset(disc.right + 40, disc.top + 4),
      Offset(4, barTop - 2),
    ];

    await _expectPageShowsOnlyAt(
      tester,
      color,
      hidden: hidden,
      visible: visible,
    );

    for (final Offset point in hidden) {
      await tester.tapAt(point);
      await tester.pump();
    }
    expect(taps, isEmpty, reason: 'hidden rows must not be tappable');
  });

  // The backdrop must follow the real system inset: none (API <= 34) and the
  // 48 dp three-button bar, either side of the 24 dp used above.
  for (final double inset in <double>[0, 48]) {
    testWidgets(
      'nothing of the page shows from the bar top down, at any system '
      'inset ($inset dp)',
      (tester) async {
        final List<int> taps = <int>[];
        final ValueNotifier<Color> color = ValueNotifier<Color>(
          const Color(0xFFFF00FF),
        );
        addTearDown(color.dispose);
        await _pumpShell(
          tester,
          onRowTap: taps.add,
          rowColor: color,
          inset: inset,
        );

        final Rect disc = tester.getRect(_disc);
        final double barTop = disc.top + disc.height / 2;
        expect(
          barTop,
          _surface.height - inset - VelvetSpacing.md - 64,
          reason: 'the bar must sit on top of the inset',
        );
        final List<Offset> hidden = <Offset>[
          Offset(4, barTop + 1),
          Offset(_surface.width - 4, barTop + 1),
          Offset(18, barTop + 2),
          Offset(_surface.width - 18, barTop + 2),
          Offset(_surface.width / 2, _surface.height - inset - 8),
          if (inset > 0)
            Offset(_surface.width / 2, _surface.height - inset / 2),
          Offset(4, _surface.height - 2),
        ];
        final List<Offset> visible = <Offset>[
          Offset(disc.left - 40, disc.top + 4),
          Offset(disc.right + 40, disc.top + 4),
          Offset(4, barTop - 2),
        ];

        await _expectPageShowsOnlyAt(
          tester,
          color,
          hidden: hidden,
          visible: visible,
        );

        for (final Offset point in hidden) {
          await tester.tapAt(point);
          await tester.pump();
        }
        expect(taps, isEmpty, reason: 'hidden rows must not be tappable');
      },
    );
  }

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
    // The page is laid out under that point: only the bar stops the tap.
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
    // The list itself is laid out to the bottom of the screen, under the nav.
    expect(tester.getRect(list).bottom, _surface.height);
  });
}
