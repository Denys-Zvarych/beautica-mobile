// Phase 665 R14 — regression guard for the Riverpod 3.2.1 debug assert
// "Expected pausedActiveSubscriptionCount to be 6, but was 7"
// (element.dart:1086).
//
// BUG: `setupHubProvider` watched `masterProfileProvider.future`. When
// `/master/profile` resumed (TickerMode re-enabled) after a route pushed over it
// had saved and invalidated `masterProfileProvider`, the `.future` listener
// fired synchronously mid-resume and the hub's `invalidateSelf` paused its own
// subscription in the middle of that resume. FIX: `selectAsync((m) => m)`.
//
// REAL `setupHubProvider` + REAL hints over the shared `HubWorld` fakes (only
// the data sources are faked, never the hub). Flow: profile → push a route over
// it (profile goes offstage → its subscriptions pause) → change the master row
// and invalidate `masterProfileProvider` → pop (resume) → no framework
// exception, and the card shows the new state.

import 'dart:async';

import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/features/master/data/setup_hub_hidden_store.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/setup/widgets/setup_hub_compact_card.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/fakes/fake_diagnostics_store.dart';
import '../../../helpers/fakes/fake_media_upload_repository.dart';
import '../../../helpers/pump_app.dart';
import 'setup/setup_hub_test_world.dart';

class _MockMasterRepository extends Mock implements MasterRepository {}

class _MockServiceRepository extends Mock implements ServiceRepository {}

const User _user = User(
  id: 'user-1',
  email: 'test@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Тест',
  lastName: 'Майстер',
);

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _user, accessToken: 'tkn');
}

void main() {
  testWidgets(
    'profile resumes after a pushed route saved and invalidated the master '
    'row: no framework exception, card reflects the new bio',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Not bookable (no schedule/services) so the card always shows.
      final HubWorld world = HubWorld();
      final GoRouter router = GoRouter(
        initialLocation: RouteNames.masterProfile,
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.masterProfile,
            builder: (_, _) => const MasterProfileScreen(),
          ),
          GoRoute(
            path: RouteNames.masterMenu,
            builder: (_, _) =>
                const Scaffold(body: SizedBox(key: Key('pushed-edit-route'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ...hubWorldOverrides((String _) => world),
          setupHubHiddenStoreProvider.overrideWithValue(
            SetupHubHiddenStore(FakeDiagnosticsStore()),
          ),
          masterNavSetupHintsProvider.overrideWithValue(
            BookingLinkSetupHints.none,
          ),
          mediaUploadRepositoryProvider.overrideWithValue(
            FakeMediaUploadRepository(),
          ),
          authProvider.overrideWith(_Auth.new),
          masterRepositoryProvider.overrideWithValue(_MockMasterRepository()),
          serviceRepositoryProvider.overrideWithValue(_MockServiceRepository()),
          approvedCategoriesProvider.overrideWith((ref) async => const []),
        ],
        retry: (_, _) => null,
      );
      await tester.pumpAndSettle();

      final Finder card = find.byType(SetupHubCompactCard);
      expect(card, findsOneWidget);
      expect(
        tester.widget<SetupHubCompactCard>(card).state.isDone(HubTask.about),
        isFalse,
      );

      // Push an "edit" route over the profile: it goes offstage and its
      // provider subscriptions pause.
      unawaited(router.push<void>(RouteNames.masterMenu));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pushed-edit-route')), findsOneWidget);

      // The edit saved: the master row changed and was invalidated.
      world.bio = 'Новий опис про себе';
      ProviderScope.containerOf(
        tester.element(find.byKey(const Key('pushed-edit-route'))),
      ).invalidate(masterProfileProvider);
      await tester.pump();

      // Pop: TickerMode re-enables and the profile's subscriptions resume.
      router.pop();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('pushed-edit-route')), findsNothing);
      expect(card, findsOneWidget);
      expect(
        tester.widget<SetupHubCompactCard>(card).state.isDone(HubTask.about),
        isTrue,
      );
    },
  );
}
