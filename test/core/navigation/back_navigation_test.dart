// Phase 684 — `context.popOrGo` + `PopOrGoScope` on a real GoRouter.

import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/back_router.dart';

const String _page = '/page';
const String _fallback = '/fallback';
const Key _back = Key('harness-back');

GoRouter _router({required bool lone, String? fallback = _fallback}) =>
    backRouter(
      location: _page,
      path: _page,
      lone: lone,
      fallbacks: const <String>[_fallback],
      builder: (BuildContext context, _) => PopOrGoScope(
        fallback: fallback,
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
}
