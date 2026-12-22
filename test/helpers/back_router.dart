// Phase 684 — a real GoRouter around one page, either LONE (the page is the
// initial location) or PUSHED (over a stub), with marker fallback routes.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'pump_app.dart';

const String kBackStub = '/back-stub';

GoRouter backRouter({
  required String location,
  required String path,
  required GoRouterWidgetBuilder builder,
  required List<String> fallbacks,
  bool lone = true,
}) => GoRouter(
  initialLocation: lone ? location : kBackStub,
  routes: <RouteBase>[
    GoRoute(path: kBackStub, builder: (_, _) => const Scaffold()),
    GoRoute(path: path, builder: builder),
    for (final String fallback in fallbacks)
      GoRoute(path: fallback, builder: (_, _) => const Scaffold()),
  ],
);

extension PumpWithRouter on WidgetTester {
  /// Pumps [router]; when [push] is given, pushes it over the stub.
  Future<void> pumpWithRouter(
    GoRouter router, {
    List<Object> overrides = const <Object>[],
    String? push,
  }) async {
    addTearDown(router.dispose);
    await pumpRoutedApp(router, overrides: overrides);
    await pumpAndSettle();
    if (push != null) {
      router.push<void>(push).ignore();
      await pumpAndSettle();
      // Pins that the pushed-page asserts can tell the two pages apart.
      expect(locationOf(router), push);
    }
  }
}

/// The DISPLAYED location. A bare `currentConfiguration.uri` excludes pushed
/// pages, which would make every "pushed page popped" assert vacuous (same
/// unwrap as `AppHarness.location`).
String locationOf(GoRouter router) {
  // router-location-ok: the push-safe unwrap itself
  final RouteMatchList configuration =
      router.routerDelegate.currentConfiguration;
  final RouteMatchBase last = configuration.matches.last;
  return (last is ImperativeRouteMatch ? last.matches.uri : configuration.uri)
      .toString();
}
