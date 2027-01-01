// Phase 785 — the services sheet lies on the ROOT navigator, over the shell.
// Nothing that moves the app elsewhere may leave it on top: the end of the
// session, and an App Link that opens while it is up.

import 'package:beautica_mobile/features/discovery/data/category_service_providers.dart';
import 'package:beautica_mobile/features/discovery/domain/category_service_option.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/services_sheet.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/authed_router_harness.dart';

Future<(GoRouter, ProviderContainer)> _openSheet(
  WidgetTester tester,
  SettableAuthNotifier auth,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 900);
  addTearDown(tester.view.reset);
  final GoRouter router = await pumpAuthedRouter(
    tester,
    auth,
    categories: const <ServiceCategoryOption>[
      ServiceCategoryOption(name: 'NAILS', displayName: 'Манікюр'),
    ],
    overrides: <Object>[
      categoryServiceOptionsProvider('NAILS').overrideWith(
        (ref) async => const <CategoryServiceOption>[
          CategoryServiceOption(key: 'a', displayName: 'Манікюр'),
        ],
      ),
    ],
  );
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  router.go(RouteNames.clientSearch);
  await settleRouter(tester);
  await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
  await settleRouter(tester);
  await tester.tap(find.byKey(const Key('search_services_value')));
  await settleRouter(tester);
  await tester.tap(find.byKey(const Key('search_service_chip_a')));
  await settleRouter(tester);
  expect(find.byType(ServicesSheet), findsOneWidget);
  expect(container.read(searchServiceSelectionControllerProvider), <String>{
    'a',
  });
  return (router, container);
}

String _path(GoRouter router) => router.state.matchedLocation;

void main() {
  testWidgets('the session ends while the sheet is open: login, no sheet, no '
      'chosen service', (tester) async {
    final SettableAuthNotifier auth = SettableAuthNotifier(harnessUser());
    final (GoRouter router, ProviderContainer container) = await _openSheet(
      tester,
      auth,
    );

    auth.signOut();
    await settleRouter(tester);

    expect(_path(router), RouteNames.login);
    expect(find.byType(ServicesSheet), findsNothing);
    expect(container.read(searchServiceSelectionControllerProvider), isEmpty);
  });

  for (final String link in <String>[
    '/bookings/0f0e0d0c-0000-4000-8000-000000000001',
    RouteNames.settingsSignInMethods,
  ]) {
    testWidgets('a link to $link is not hidden behind the sheet', (
      tester,
    ) async {
      final (GoRouter router, _) = await _openSheet(
        tester,
        SettableAuthNotifier(harnessUser()),
      );

      // What the platform link and the replay do.
      router.go(link);
      await settleRouter(tester);

      expect(_path(router), link);
      expect(find.byType(ServicesSheet), findsNothing);
    });
  }
}
