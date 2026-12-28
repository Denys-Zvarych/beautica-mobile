// Phase 752 (D1) — the master bar stands still because tab roots reached by
// `go` are built with NO transition, while the same page PUSHED keeps the
// theme's slide and swipe-back. Every claim is checked on every pumped frame.
//
// Layer: Widget (real GoRouter + real bar, no network).

import 'dart:async';

import 'package:beautica_mobile/core/theme/app_theme.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/tab_root_page.dart';
import 'package:beautica_mobile/shared/widgets/velvet_bottom_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const Duration _frame = Duration(milliseconds: 16);

Widget _screen(String name, int tab) => Scaffold(
  key: Key('screen-$name'),
  body: Text(name),
  bottomNavigationBar: VelvetBottomNavBar(activeIndex: tab),
);

GoRoute _tab(String path, int tab) => GoRoute(
  path: path,
  pageBuilder: (context, state) =>
      TabRootPage<void>(key: state.pageKey, child: _screen(path, tab)),
);

GoRouter _router({String initial = '/a'}) => GoRouter(
  initialLocation: initial,
  routes: <RouteBase>[
    _tab('/a', 4),
    _tab('/b', 0),
    GoRoute(
      path: '/plain',
      builder: (context, state) => const Scaffold(body: Text('plain')),
    ),
    ShellRoute(
      pageBuilder: (context, state, child) =>
          TabRootPage<void>(key: state.pageKey, child: child),
      routes: <RouteBase>[_tab('/s/a', 4), _tab('/s/b', 0)],
    ),
  ],
);

Future<GoRouter> _pump(WidgetTester tester, {String initial = '/a'}) async {
  final GoRouter router = _router(initial: initial);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      theme: velvetTheme(),
      routerConfig: router,
      locale: const Locale('uk'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// Pumps frame by frame, returning every on-screen bar rect of each frame.
Future<List<List<Rect>>> _barsPerFrame(WidgetTester tester) async {
  final List<List<Rect>> frames = <List<Rect>>[];
  void sample() {
    final Finder bars = find.byType(VelvetBottomNavBar);
    frames.add(<Rect>[
      for (int b = 0; b < bars.evaluate().length; b++)
        tester.getRect(bars.at(b)),
    ]);
  }

  await tester.pump();
  sample();
  // Every frame until nothing moves any more.
  while (tester.hasRunningAnimations) {
    // fixed-wait-ok: samples one animation frame
    await tester.pump(_frame);
    sample();
  }
  return frames;
}

void _expectStill(List<List<Rect>> frames, Rect still) {
  for (int i = 0; i < frames.length; i++) {
    expect(frames[i], isNotEmpty, reason: 'no bar on frame $i');
    for (final Rect r in frames[i]) {
      expect(r, still, reason: 'bar moved on frame $i');
    }
  }
}

Rect _bar(WidgetTester tester) =>
    tester.getRect(find.byType(VelvetBottomNavBar));

void main() {
  testWidgets('go between tabs: the bar rect is constant on every frame', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester);
    final Rect still = _bar(tester);

    router.go('/b');
    _expectStill(await _barsPerFrame(tester), still);
    expect(find.byKey(const Key('screen-/b')), findsOneWidget);

    router.go('/a');
    _expectStill(await _barsPerFrame(tester), still);
  });

  testWidgets('push slides the tab page and swipe-back pops it', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester);
    final Rect still = _bar(tester);

    unawaited(router.push<void>('/b'));
    final List<List<Rect>> frames = await _barsPerFrame(tester);
    expect(
      frames.expand((f) => f).any((r) => r.left > still.left + 1),
      isTrue,
      reason: 'the pushed page must slide in from the right',
    );
    await tester.pumpAndSettle();

    final TestGesture gesture = await tester.startGesture(const Offset(2, 300));
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(
      tester.getTopLeft(find.byKey(const Key('screen-/b'))).dx,
      greaterThan(0),
    );
    await gesture.moveBy(const Offset(500, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('screen-/b')), findsNothing);
    expect(find.byKey(const Key('screen-/a')), findsOneWidget);
  });

  testWidgets('programmatic back from a pushed tab page still slides', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester);
    unawaited(router.push<void>('/b'));
    await tester.pumpAndSettle();

    router.pop();
    await tester.pump();
    // fixed-wait-ok: a partial frame of a running route transition
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.getTopLeft(find.byKey(const Key('screen-/b'))).dx,
      greaterThan(0),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('tab tap on a PUSHED tab page back to the tab beneath is still', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester);
    final Rect still = _bar(tester);
    unawaited(router.push<void>('/b'));
    await tester.pumpAndSettle();

    router.go('/a');
    _expectStill(await _barsPerFrame(tester), still);
    expect(find.byKey(const Key('screen-/b')), findsNothing);
  });

  testWidgets('a page pushed over a tab slides', (tester) async {
    final GoRouter router = await _pump(tester);
    unawaited(router.push<void>('/plain'));
    await tester.pump();
    // fixed-wait-ok: a partial frame of a running route transition
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getTopLeft(find.text('plain')).dx, greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('inside a ShellRoute: entered by go, tabs are still; a page '
      'pushed over one slides', (tester) async {
    final GoRouter router = await _pump(tester);
    final Rect still = _bar(tester);

    router.go('/s/a');
    _expectStill(await _barsPerFrame(tester), still);
    router.go('/s/b');
    _expectStill(await _barsPerFrame(tester), still);

    unawaited(router.push<void>('/plain'));
    await tester.pump();
    // fixed-wait-ok: a partial frame of a running route transition
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getTopLeft(find.text('plain')).dx, greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('a ShellRoute entered by push slides; its tabs stay still', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester);
    final Rect still = _bar(tester);

    unawaited(router.push<void>('/s/a'));
    final List<List<Rect>> frames = await _barsPerFrame(tester);
    expect(frames.expand((f) => f).any((r) => r.left > still.left + 1), isTrue);
    await tester.pumpAndSettle();

    router.go('/s/b');
    _expectStill(await _barsPerFrame(tester), still);
  });
}
