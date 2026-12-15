// [ServiceSetupScreen] widget tests: phase 663 (D4) — the setup hub opens the
// production screen with `?from=setup`: a SUCCESSFUL save pops `true` back to
// the hub, a failed save stays, and the additive `intro` renders under the top
// bar. Without the additive params nothing changes (the rest of this folder
// stays green). Fixtures live in `service_setup_test_harness.dart`.

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/master/presentation/setup/widgets/setup_task_intro.dart';
import 'package:beautica_mobile/features/services/domain/master_service_input.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/domain/service_type_option.dart';
import 'package:beautica_mobile/features/services/presentation/service_setup_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/velvet_snack_matchers.dart';
import 'service_setup_test_harness.dart';

void main() {
  late Harness h;
  late List<Object?> results;

  setUp(() {
    h = Harness();
    results = <Object?>[];
    registerFallbackValue(const <MasterServiceBulkItem>[]);
  });

  /// Pumps the screen PUSHED over a stub hub, like the setup hub does.
  Future<void> pumpPushed(
    WidgetTester tester, {
    required bool fromSetup,
    Widget? intro,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final GoRouter router = GoRouter(
      initialLocation: '/hub',
      routes: <RouteBase>[
        GoRoute(
          path: '/hub',
          builder: (BuildContext context, _) => Scaffold(
            body: TextButton(
              key: const Key('hub-stub-open'),
              onPressed: () async => results.add(
                await context.push<bool>(RouteNames.serviceSetup),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.serviceSetup,
          builder: (_, _) =>
              ServiceSetupScreen(fromSetup: fromSetup, intro: intro),
        ),
        GoRoute(
          path: RouteNames.services,
          builder: (_, _) => const Scaffold(body: Text('SERVICES_LIST_STUB')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: beauticaProviderRetry,
        overrides: h
            .overrides(
              categories: const AsyncData(<ServiceCategoryOption>[manicure]),
              typesBySlug: <String, List<ServiceTypeOption>>{
                'MANICURE': <ServiceTypeOption>[typeClassic],
              },
            )
            .cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hub-stub-open')));
    await tester.pumpAndSettle();
  }

  Future<void> fillAndSave(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('cat_MANICURE')));
    await tester.pumpAndSettle();
    await toggleRowOn(tester, 'type-classic');
    await fillRowFixed(tester, 'type-classic', duration: '60', price: '500');
    await tester.tap(find.byKey(const Key('btn-setup-save')));
    await tester.pumpAndSettle();
  }

  group('phase 663 — from=setup', () {
    testWidgets('a successful save pops `true` to the hub (not the list)', (
      tester,
    ) async {
      when(
        () => h.repo.bulkCreate(any()),
      ).thenAnswer((_) async => createdService);
      await pumpPushed(tester, fromSetup: true);

      await fillAndSave(tester);

      verify(() => h.repo.bulkCreate(any())).called(1);
      expect(results, <Object?>[true]);
      expect(find.byKey(const Key('hub-stub-open')), findsOneWidget);
      expect(find.text('SERVICES_LIST_STUB'), findsNothing);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('WITHOUT the flag a pushed screen pops with no result — '
        'today\'s navigation, unchanged', (tester) async {
      when(
        () => h.repo.bulkCreate(any()),
      ).thenAnswer((_) async => createdService);
      await pumpPushed(tester, fromSetup: false);

      await fillAndSave(tester);

      expect(results, <Object?>[null]);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('a failed save stays on the screen and returns nothing', (
      tester,
    ) async {
      when(
        () => h.repo.bulkCreate(any()),
      ).thenAnswer((_) async => throw const ServerFailure(statusCode: 500));
      await pumpPushed(tester, fromSetup: true);

      await fillAndSave(tester);

      expect(find.byType(ServiceSetupScreen), findsOneWidget);
      expect(results, isEmpty);
      await pumpPastVelvetSnack(tester);
    });
  });

  group('phase 663 — additive intro', () {
    testWidgets('renders the headline + lead under the top bar', (
      tester,
    ) async {
      await pumpPushed(
        tester,
        fromSetup: true,
        intro: const SetupTaskIntro(title: 'INTRO-T', lead: 'INTRO-L'),
      );
      expect(find.byKey(const Key('setup-task-intro')), findsOneWidget);
      expect(find.text('INTRO-T'), findsOneWidget);
      expect(find.text('INTRO-L'), findsOneWidget);
    });

    testWidgets('absent by default — nothing extra renders', (tester) async {
      await pumpPushed(tester, fromSetup: false);
      expect(find.byKey(const Key('setup-task-intro')), findsNothing);
    });
  });
}
