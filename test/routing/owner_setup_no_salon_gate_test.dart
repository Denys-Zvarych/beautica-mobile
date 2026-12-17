// Phase 671 R1 — the REAL router sends a SALON_OWNER with no salon away from
// EVERY `/owner/setup/*` route (hub, «Фото», «Про салон», «Команда») to the salon home,
// through the ONE `_OwnerSetupSalonGate` — never onto a master-row error.
//
// WHY A ROUTER-LEVEL TEST: each screen's own test pumps it under a private
// router; only the production `app_router.dart` builders carry the gate.

import 'package:beautica_mobile/core/app_start_time.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_about_task_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_photos_task_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_setup_hub_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_team_task_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_media_upload_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/test_container.dart';

const User _owner = User(
  id: 'owner-nosalon',
  email: 'owner@example.com',
  role: UserRole.salonOwner,
  firstName: 'Owner',
  lastName: 'User',
);

class _OwnerAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _owner, accessToken: 'token');
}

/// A settled owner who owns NO salon.
class _NoSalons extends MySalons {
  _NoSalons([this._salons = const <Salon>[]]);

  final List<Salon> _salons;

  @override
  Future<List<Salon>> build() async => _salons;
}

Future<GoRouter> _pumpRouter(
  WidgetTester tester, [
  List<Salon> salons = const <Salon>[],
]) async {
  final ProviderContainer container = makeTestContainer(
    retry: (_, _) => null,
    overrides: [
      masterNavSetupHintsProvider.overrideWithValue(BookingLinkSetupHints.none),
      portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
      authProvider.overrideWith(_OwnerAuth.new),
      authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
      secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
      mySalonsProvider.overrideWith(() => _NoSalons(salons)),
    ],
  );
  final GoRouter router = container.read(appRouterProvider);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk', 'UA'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// The landing is the salon home — or, if its resolver legitimately forwards,
/// somewhere in the `/salons/...` subtree — and explicitly NOT login or the
/// setup subtree (a bounce to login would also have left `/owner/setup`).
void _expectSalonHomeNotLogin(GoRouter router) {
  final String path = router.state.uri.path;
  expect(path, isNot(startsWith(RouteNames.login)), reason: 'never login');
  expect(path, isNot(startsWith(RouteNames.ownerSetup)));
  expect(
    path == RouteNames.salonHome || path.startsWith('/salons/'),
    isTrue,
    reason: 'the gate redirects to the salon home, landed on $path',
  );
}

void main() {
  setUp(
    () => AppStartTime.setStartForTest(
      DateTime.now().subtract(const Duration(seconds: 5)),
    ),
  );
  tearDown(AppStartTime.resetForTest);

  for (final String location in <String>[
    RouteNames.ownerSetup,
    RouteNames.ownerSetupPhotos,
    RouteNames.ownerSetupAbout,
    RouteNames.ownerSetupTeam,
  ]) {
    testWidgets('an owner with no salon deep-linking to $location leaves '
        'the setup subtree (no task page mounts)', (tester) async {
      final GoRouter router = await _pumpRouter(tester);
      router.go(location);
      await tester.pumpAndSettle();

      _expectSalonHomeNotLogin(router);
      expect(find.byType(SalonSetupHubScreen), findsNothing);
      expect(find.byType(SalonPhotosTaskScreen), findsNothing);
      expect(find.byType(SalonAboutTaskScreen), findsNothing);
      expect(find.byType(SalonTeamTaskScreen), findsNothing);
    });
  }

  // The gate's predicate is `primarySalonOf(..) == null`, which is ALSO true for
  // several salons with none flagged primary. Pinned so that behaviour is
  // explicit (architect INFO; unchanged by design).
  testWidgets('an owner with several salons and none primary also leaves the '
      'setup subtree', (tester) async {
    final GoRouter router = await _pumpRouter(tester, const <Salon>[
      Salon(id: 's1', name: 'One'),
      Salon(id: 's2', name: 'Two'),
    ]);
    router.go(RouteNames.ownerSetup);
    await tester.pumpAndSettle();

    _expectSalonHomeNotLogin(router);
    expect(find.byType(SalonSetupHubScreen), findsNothing);
  });
}
