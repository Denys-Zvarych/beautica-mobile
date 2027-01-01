// The CLIENT shell's body extends under its floating bottom nav
// (`Scaffold.extendBody`) and ONLY the pill and the search disc are opaque
// (phase 752, CLI-143): the page shows and takes taps beside, below and in the
// cut corners of the pill, and in the system strip.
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
import 'package:beautica_mobile/features/discovery/data/category_service_providers.dart';
import 'package:beautica_mobile/features/discovery/domain/category_service_option.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_filters_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/services_sheet.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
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
import 'package:beautica_mobile/shared/widgets/nav_selection_capsule.dart';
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

List<Object> _searchOverrides({bool withServices = false}) => <Object>[
  authProvider.overrideWith(_ClientAuth.new),
  clientEditProfileProvider.overrideWith(_ClientProfile.new),
  approvedCategoriesProvider.overrideWith(
    (ref) async => <ServiceCategoryOption>[
      if (withServices)
        const ServiceCategoryOption(name: 'NAILS', displayName: 'Манікюр'),
    ],
  ),
  if (withServices)
    categoryServiceOptionsProvider('NAILS').overrideWith(
      (ref) async => const <CategoryServiceOption>[
        CategoryServiceOption(key: 'a', displayName: 'Манікюр'),
      ],
    ),
];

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

  for (final double inset in <double>[0, 24, 48]) {
    testWidgets(
      'the page shows and is tappable all around the pill, and nowhere '
      'inside it, at a $inset dp system inset',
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
        final double barBottom = _surface.height - (VelvetSpacing.md + inset);
        expect(
          barTop,
          barBottom - 64,
          reason: 'the bar floats 16 above the system inset',
        );
        // The pill as painted (it is narrower than the screen).
        final Rect pill = tester.getRect(
          find.byWidgetPredicate(
            (Widget w) => w is CustomPaint && w.painter is NavRimPainter,
          ),
        );
        final List<Offset> visible = <Offset>[
          Offset(disc.left - 40, disc.top + 4),
          Offset(disc.right + 40, disc.top + 4),
          Offset(4, barTop + 32), // beside the pill
          Offset(_surface.width - 4, barTop + 32),
          Offset(_surface.width / 2, barBottom + 8), // below the pill
          Offset(4, _surface.height - 2),
          if (inset > 0)
            Offset(_surface.width / 2, _surface.height - inset / 2),
        ];
        // Inside the pill's inner padding.
        final List<Offset> hidden = <Offset>[
          Offset(pill.left + 4, barTop + 34),
          Offset(pill.right - 4, barTop + 34),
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
        expect(taps, isEmpty, reason: 'the pill must absorb taps');
        // The cut corners belong to the page for taps. The pill's own shadow
        // tints them, so they are not colour-sampled.
        for (final Offset point in <Offset>[
          ...visible,
          Offset(pill.left + 2, barTop + 2),
          Offset(pill.right - 2, barTop + 2),
        ]) {
          final int before = taps.length;
          await tester.tapAt(point);
          await tester.pump();
          expect(taps.length, before + 1, reason: 'no row under $point');
        }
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

  testWidgets('a tap in the pill\'s inner padding does nothing', (
    tester,
  ) async {
    final List<int> taps = <int>[];
    final GoRouter router = await _pumpShell(tester, onRowTap: taps.add);

    final Rect home = tester.getRect(
      find.byKey(const Key('client-nav-tile-0')),
    );
    // Between the pill's edge and the first tile.
    final Offset gap = Offset(home.left - 4, home.center.dy);
    expect(home.contains(gap), isFalse);
    // The page is laid out under that point: only the bar stops the tap.
    expect(tester.getRect(find.byType(_LongList)).contains(gap), isTrue);

    await tester.tapAt(gap);
    await tester.pumpAndSettle();

    expect(router.state.uri.path, RouteNames.clientHome);
    expect(taps, isEmpty);
  });

  testWidgets('the real search page runs behind its button and the pill, takes '
      'a tap between them and scrolls clear of both', (tester) async {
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
    // Low enough that the shorter page (phase 785) still scrolls.
    tester.view.physicalSize = const Size(400, 480);
    await tester.pumpAndSettle();

    final Finder list = find.byType(ListView).first;
    expect(tester.getRect(list).bottom, 480);

    final ScrollPosition page = tester
        .widget<ListView>(list)
        .controller!
        .position;
    final Finder button = find.byKey(const Key('search_show_masters_cta'));
    final Finder choice = find.byKey(const Key('search_rating_4.5'));
    // The rating choice under the gap between the button and the pill.
    final Offset gap = Offset(
      tester.getCenter(choice).dx,
      tester.getRect(button).bottom + 8,
    );
    page.jumpTo(page.pixels + tester.getCenter(choice).dy - gap.dy);
    await tester.pumpAndSettle();
    expect(tester.getRect(choice).contains(gap), isTrue);

    await tester.tapAt(gap);
    await tester.pumpAndSettle();
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(ClientSearchScreen)),
    );
    expect(container.read(searchFiltersControllerProvider).minRating, 4.5);

    for (int i = 0; i < 2; i++) {
      page.jumpTo(page.maxScrollExtent);
      await tester.pumpAndSettle();
    }
    // The last row ends above «Скинути фільтри», which ends above the button.
    expect(
      tester.getRect(choice).bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const Key('search_clear_filters'))).top,
      ),
    );
    expect(
      tester.getRect(button).bottom,
      lessThanOrEqualTo(tester.getRect(_disc).top),
    );
  });

  // Phase 785 — on a 360 x 800 phone with a 28 dp status bar and three system
  // buttons every filter choice is above the button without scrolling, also
  // with a category chosen. Only the reset link then needs a scroll (D12).
  for (final bool category in <bool>[false, true]) {
    testWidgets('the search filters fit 360 x 800 above the button '
        '${category ? 'with' : 'without'} a category', (tester) async {
      await _pumpShell(
        tester,
        initialLocation: RouteNames.clientSearch,
        searchPage: const ClientSearchScreen(),
        inset: 48,
        extraOverrides: _searchOverrides(withServices: category),
      );
      tester.view.physicalSize = const Size(360, 800);
      tester.view.padding = const FakeViewPadding(top: 28, bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(top: 28, bottom: 48);
      await tester.pumpAndSettle();
      if (category) {
        await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
        await tester.pumpAndSettle();
      }

      final ScrollPosition page = tester
          .widget<ListView>(find.byType(ListView).first)
          .controller!
          .position;
      expect(
        tester.getRect(find.byKey(const Key('search_rating_4.5'))).bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const Key('search_show_masters_cta'))).top,
        ),
      );
      // The status bar is really there.
      expect(tester.getRect(find.byType(ListView).first).top, 56 + 28);
      expect(page.maxScrollExtent, category ? closeTo(50, 1) : 0);
    });
  }

  testWidgets('the services sheet covers the nav bar', (tester) async {
    await _pumpShell(
      tester,
      initialLocation: RouteNames.clientSearch,
      searchPage: const ClientSearchScreen(),
      extraOverrides: _searchOverrides(withServices: true),
    );
    await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('search_services_value')));
    await tester.pumpAndSettle();

    final Offset disc = tester.getCenter(_disc);
    expect(find.byKey(const Key('services_sheet_done')), findsOneWidget);
    expect(_disc.hitTestable(), findsNothing);
    expect(
      tester.getRect(find.byType(ServicesSheet)).bottom,
      greaterThan(disc.dy),
    );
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
