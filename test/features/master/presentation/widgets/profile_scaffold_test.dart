// Phase 24.1a — [ProfileScaffold] back-affordance forwarding.
//
// `onBack` replaces the hard-wired `context.pop()`; `backLabel` /
// `backSemanticLabel` reach the rendered [VelvetTopBar]. With all three null
// the scaffold still pops, exactly as before.

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_scaffold.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/pump_app.dart';

// Test-supplied label passed INTO the widget under test — not l10n copy.
const String _kBackLabel = 'Салон';

const Key _kHome = Key('ps_test_home');
const Key _kOpen = Key('ps_test_open');

/// `/` hosts a button that pushes `/profile` (the [ProfileScaffold]) so a
/// default `context.pop()` has somewhere to return to.
GoRouter _router(Widget Function() scaffold) => GoRouter(
  initialLocation: '/',
  routes: <RouteBase>[
    GoRoute(
      path: '/',
      builder: (BuildContext context, GoRouterState state) => Scaffold(
        key: _kHome,
        body: TextButton(
          key: _kOpen,
          onPressed: () => context.push('/profile'),
          child: const Text('open'),
        ),
      ),
    ),
    GoRoute(
      path: '/profile',
      builder: (BuildContext context, GoRouterState state) => scaffold(),
    ),
  ],
);

Future<void> _open(WidgetTester tester, Widget Function() scaffold) async {
  await tester.pumpRoutedApp(_router(scaffold));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(_kOpen));
  await tester.pumpAndSettle();
  expect(find.byType(ProfileScaffold), findsOneWidget);
}

void main() {
  testWidgets('a pull that starts below short content refreshes once', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(411, 914);
    addTearDown(tester.view.reset);
    int refreshes = 0;
    await _open(
      tester,
      () => ProfileScaffold(
        title: 'Профіль',
        onRefresh: () async => refreshes++,
        child: const SizedBox(key: Key('short'), height: 100),
      ),
    );
    final Offset below = Offset(
      200,
      tester.getRect(find.byKey(const Key('short'))).bottom + 200,
    );

    await tester.flingFrom(below, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(refreshes, 1);
  });

  testWidgets('default back (no onBack) pops the route', (tester) async {
    await _open(
      tester,
      () => const ProfileScaffold(title: 'Профіль', child: SizedBox()),
    );

    await tester.tap(find.byType(NeumorphicIconButton));
    await tester.pumpAndSettle();

    expect(find.byType(ProfileScaffold), findsNothing);
    expect(find.byKey(_kHome), findsOneWidget);
  });

  testWidgets('custom onBack is called instead of pop', (tester) async {
    var backs = 0;
    await _open(
      tester,
      () => ProfileScaffold(
        title: 'Профіль',
        onBack: () => backs++,
        child: const SizedBox(),
      ),
    );

    await tester.tap(find.byType(NeumorphicIconButton));
    await tester.pumpAndSettle();

    expect(backs, 1);
    expect(
      find.byType(ProfileScaffold),
      findsOneWidget,
      reason: 'a custom onBack must REPLACE the default pop, not add to it',
    );
  });

  testWidgets('backLabel + backSemanticLabel reach the rendered top bar', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _open(
      tester,
      () => ProfileScaffold(
        title: 'Профіль',
        backLabel: _kBackLabel,
        backSemanticLabel: 'Назад до салону',
        onBack: () {},
        child: const SizedBox(),
      ),
    );

    expect(
      find.descendant(
        of: find.byType(NeumorphicIconButton),
        matching: find.text(_kBackLabel),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Назад до салону'), findsOneWidget);

    handle.dispose();
  });

  testWidgets('fitWholeTitle reaches the VelvetTopBar (default false)', (
    tester,
  ) async {
    await _open(
      tester,
      () => ProfileScaffold(
        title: 'Профіль',
        backLabel: _kBackLabel,
        onBack: () {},
        fitWholeTitle: true,
        child: const SizedBox(),
      ),
    );
    expect(
      tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).fitWholeTitle,
      isTrue,
    );
    await _open(
      tester,
      () => const ProfileScaffold(title: 'Профіль', child: SizedBox()),
    );
    expect(
      tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).fitWholeTitle,
      isFalse,
    );
  });

  testWidgets('shrinkTitle reaches the VelvetTopBar (default false)', (
    tester,
  ) async {
    for (final String? semantic in <String?>[null, 'x']) {
      await _open(
        tester,
        () => ProfileScaffold(
          title: 'T',
          backSemanticLabel: semantic,
          shrinkTitle: true,
          child: const SizedBox(),
        ),
      );
      expect(
        tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).shrinkTitle,
        isTrue,
      );
    }
    await _open(
      tester,
      () => const ProfileScaffold(title: 'T', child: SizedBox()),
    );
    expect(
      tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).shrinkTitle,
      isFalse,
    );
  });

  testWidgets('null backSemanticLabel keeps the bar default «Назад»', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _open(
      tester,
      () => const ProfileScaffold(title: 'Профіль', child: SizedBox()),
    );

    expect(find.bySemanticsLabel('Назад'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NeumorphicIconButton),
        matching: find.byType(Text),
      ),
      findsNothing,
    );

    handle.dispose();
  });

  testWidgets('showBack: false hides the back button even with onBack', (
    tester,
  ) async {
    await _open(
      tester,
      () => ProfileScaffold(
        title: 'Профіль',
        showBack: false,
        onBack: () {},
        backLabel: _kBackLabel,
        child: const SizedBox(),
      ),
    );

    expect(find.byType(NeumorphicIconButton), findsNothing);
    expect(find.text(_kBackLabel), findsNothing);
  });

  testWidgets('slivers: null keeps the SingleChildScrollView body', (
    tester,
  ) async {
    await _open(
      tester,
      () => const ProfileScaffold(title: 'Профіль', child: SizedBox()),
    );
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(find.byType(CustomScrollView), findsNothing);
  });

  testWidgets('slivers: child first, then the slivers, at the same padding', (
    tester,
  ) async {
    await _open(
      tester,
      () => ProfileScaffold(
        title: 'Профіль',
        slivers: <Widget>[
          SliverList.builder(
            itemCount: 200,
            itemBuilder: (_, int i) =>
                SizedBox(key: ValueKey<int>(i), height: 40),
          ),
        ],
        child: const SizedBox(key: Key('head'), height: 10),
      ),
    );
    expect(find.byType(SingleChildScrollView), findsNothing);
    expect(find.byType(CustomScrollView), findsOneWidget);
    final Rect head = tester.getRect(find.byKey(const Key('head')));
    final Rect first = tester.getRect(find.byKey(const ValueKey<int>(0)));
    expect(first.top, head.bottom, reason: 'the slivers follow the child');
    expect(first.left, head.left, reason: 'same horizontal padding');
    expect(
      find.byKey(const ValueKey<int>(199), skipOffstage: false),
      findsNothing,
      reason: 'the tail is lazy',
    );
  });
  group('full-bleed body (phase 591)', () {
    const Key bio = Key('ps_test_bio');
    const Key gutterBio = Key('ps_test_gutter_bio');
    const List<PortfolioPhoto> photos = <PortfolioPhoto>[
      PortfolioPhoto(id: 'a', url: 'https://media.test/a.webp'),
      PortfolioPhoto(id: 'b', url: 'https://media.test/b.webp'),
      PortfolioPhoto(id: 'c', url: 'https://media.test/c.webp'),
    ];
    const Widget rail = PortfolioRail(key: Key('ps_test_rail'), photos: photos);

    testWidgets('bodyPadding: fullBleedBodyPadding lets the rail span the '
        'whole screen while a ProfileGutter section stays inset', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _open(
        tester,
        () => const ProfileScaffold(
          title: 'Профіль',
          bodyPadding: ProfileScaffold.fullBleedBodyPadding,
          child: Column(
            children: <Widget>[
              ProfileGutter(
                child: SizedBox(
                  key: gutterBio,
                  height: 20,
                  width: double.infinity,
                ),
              ),
              rail,
            ],
          ),
        ),
      );

      final Rect railRect = tester.getRect(
        find.byKey(const Key('ps_test_rail')),
      );
      expect(railRect.left, 0, reason: 'rail starts at the left screen edge');
      expect(railRect.right, 360, reason: 'rail ends at the right screen edge');
      final Rect bioRect = tester.getRect(find.byKey(gutterBio));
      expect(bioRect.left, VelvetSpacing.lg);
      expect(bioRect.right, 360 - VelvetSpacing.lg);
    });

    testWidgets('default bodyPadding (null): content stays inset by the page '
        'gutter, exactly as before', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _open(
        tester,
        () => const ProfileScaffold(
          title: 'Профіль',
          child: SizedBox(key: bio, height: 20, width: double.infinity),
        ),
      );

      final Rect r = tester.getRect(find.byKey(bio));
      expect(r.left, VelvetSpacing.lg);
      expect(r.right, 360 - VelvetSpacing.lg);
    });
  });
}
