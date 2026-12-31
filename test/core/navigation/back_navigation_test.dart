// Phase 684 — `context.popOrGo` + `PopOrGoScope` on a real GoRouter.

import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/back_router.dart';
import '../../helpers/pump_app.dart';

const String _page = '/page';
const String _fallback = '/fallback';
const Key _back = Key('harness-back');

GoRouter _router({
  required bool lone,
  String? fallback = _fallback,
  bool blocked = false,
}) => backRouter(
  location: _page,
  path: _page,
  lone: lone,
  fallbacks: const <String>[_fallback],
  builder: (BuildContext context, _) => PopOrGoScope(
    fallback: fallback,
    blocked: blocked,
    child: Scaffold(
      body: TextButton(
        key: _back,
        onPressed: () => context.popOrGo(_fallback),
        child: const Text('back'),
      ),
    ),
  ),
);

void main() {
  // Phase 780 (D7).
  for (final bool lone in <bool>[true, false]) {
    testWidgets('blocked: ${lone ? 'lone' : 'pushed'} system back stays', (
      tester,
    ) async {
      final GoRouter router = _router(lone: lone, blocked: true);
      await tester.pumpWithRouter(router, push: lone ? null : _page);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(locationOf(router), _page);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('H1 pushed + popOrGo pops', (tester) async {
    final GoRouter router = _router(lone: false);
    await tester.pumpWithRouter(router, push: _page);
    await tester.tap(find.byKey(_back));
    await tester.pumpAndSettle();
    expect(locationOf(router), kBackStub);
    expect(tester.takeException(), isNull);
  });

  testWidgets('H2 lone + popOrGo goes to the fallback', (tester) async {
    final GoRouter router = _router(lone: true);
    await tester.pumpWithRouter(router);
    await tester.tap(find.byKey(_back));
    await tester.pumpAndSettle();
    expect(locationOf(router), _fallback);
    expect(tester.takeException(), isNull);
  });

  testWidgets('H3 lone + system back goes to the fallback', (tester) async {
    final GoRouter router = _router(lone: true);
    await tester.pumpWithRouter(router);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(locationOf(router), _fallback);
    expect(tester.takeException(), isNull);
  });

  testWidgets('H4 pushed + system back pops', (tester) async {
    final GoRouter router = _router(lone: false);
    await tester.pumpWithRouter(router, push: _page);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(locationOf(router), kBackStub);
    expect(tester.takeException(), isNull);
  });

  testWidgets('H5 lone + no fallback leaves system back to the OS', (
    tester,
  ) async {
    final GoRouter router = _router(lone: true, fallback: null);
    await tester.pumpWithRouter(router);
    expect(await tester.binding.handlePopRoute(), isFalse);
    await tester.pumpAndSettle();
    expect(locationOf(router), _page);
    expect(tester.takeException(), isNull);
  });

  // ── DC6 frame lock. `tester.tap` cannot drive it (the Navigator ignores
  // pointers during a transition), so these call `popOrGo` directly.
  // Falsified: FC1 (no lock) turns H6/H8 red; FC8 (lock never cleared) turns
  // H7/H9 red.
  testWidgets('H6 two same-frame calls pop exactly one page', (tester) async {
    late BuildContext captured;
    final GoRouter router = _deepRouter((BuildContext c) => captured = c);
    await _pumpDeep(tester, router);
    captured.popOrGo(_fallback);
    captured.popOrGo(_fallback);
    await tester.pumpAndSettle();
    expect(locationOf(router), '/a');
    expect(tester.takeException(), isNull);
  });

  testWidgets('H7 the lock is released after the frame', (tester) async {
    late BuildContext captured;
    final GoRouter router = _deepRouter((BuildContext c) => captured = c);
    await _pumpDeep(tester, router);
    captured.popOrGo(_fallback);
    await tester.pump();
    captured.popOrGo(_fallback);
    await tester.pumpAndSettle();
    expect(locationOf(router), kBackStub);
    expect(tester.takeException(), isNull);
  });

  testWidgets('H8 lone: two same-frame calls navigate once', (tester) async {
    late BuildContext captured;
    int redirects = 0;
    final GoRouter router = _loneRouter(
      (BuildContext c) => captured = c,
      () => redirects++,
      at: _page,
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(router);
    await tester.pumpAndSettle();
    final int before = redirects;
    captured.popOrGo(_fallback);
    captured.popOrGo(_fallback);
    await tester.pumpAndSettle();
    expect(redirects - before, 1);
    expect(locationOf(router), _fallback);
    expect(tester.takeException(), isNull);
  });

  testWidgets('H9 a go that changes nothing still releases the lock', (
    tester,
  ) async {
    late BuildContext captured;
    int redirects = 0;
    final GoRouter router = _loneRouter(
      (BuildContext c) => captured = c,
      () => redirects++,
      at: _fallback,
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(router);
    await tester.pumpAndSettle();
    final int before = redirects;
    captured.popOrGo(_fallback);
    expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
    await tester.pump();
    captured.popOrGo(_fallback);
    await tester.pumpAndSettle();
    expect(redirects - before, 2);
    expect(tester.takeException(), isNull);
  });
}

GoRouter _deepRouter(void Function(BuildContext) capture) => GoRouter(
  initialLocation: kBackStub,
  routes: <RouteBase>[
    GoRoute(path: kBackStub, builder: (_, _) => const Scaffold()),
    GoRoute(path: '/a', builder: (_, _) => const Scaffold()),
    GoRoute(
      path: '/b',
      builder: (_, _) => Builder(
        builder: (BuildContext context) {
          capture(context);
          return const Scaffold();
        },
      ),
    ),
  ],
);

Future<void> _pumpDeep(WidgetTester tester, GoRouter router) async {
  addTearDown(router.dispose);
  await tester.pumpRoutedApp(router);
  await tester.pumpAndSettle();
  router.push<void>('/a').ignore();
  await tester.pumpAndSettle();
  router.push<void>('/b').ignore();
  await tester.pumpAndSettle();
}

/// A lone page at [at] that captures its context; [onNavigate] counts every
/// navigation the router processes.
GoRouter _loneRouter(
  void Function(BuildContext) capture,
  VoidCallback onNavigate, {
  required String at,
}) {
  Widget page() => Builder(
    builder: (BuildContext context) {
      capture(context);
      return const Scaffold();
    },
  );
  return GoRouter(
    initialLocation: at,
    redirect: (_, _) {
      onNavigate();
      return null;
    },
    routes: <RouteBase>[
      GoRoute(path: _page, builder: (_, _) => page()),
      GoRoute(path: _fallback, builder: (_, _) => page()),
    ],
  );
}
