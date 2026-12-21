// M679 (D1) — the four retired «Контакти» paths are registered for one release
// as go_router `redirect`s to «Вхід і безпека» (`/settings/sign-in-methods`):
//
//   masterEditContacts       /master/edit/contacts
//   salonMasterEditContacts  /staff/edit/contacts
//   adminEditContacts        /profile/admin/settings/contacts
//   clientEditContacts       /client/edit/contacts
//
// Asserted on the PRODUCTION route tree: each path matches ITS OWN literal leaf
// (no `:param` sibling shadows it — a location-string check cannot tell), that
// leaf's redirect resolves to `/settings/sign-in-methods`, and the target is
// itself a registered builder route reachable by every role (the role gates
// live in `auth_redirect.dart`, see `auth_redirect_test.dart`).
//
// MUTATION: pointing one redirect at `/settings` turned the matching test red.
//
// Layer: Unit/widget over the real `appRouterProvider` route tree.

import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/routing/role_home.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/test_container.dart';

class _Auth extends AuthNotifier {
  _Auth(this.role);

  final UserRole role;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(id: 'u1', email: 'a@b.ua', role: role),
    accessToken: 'token',
  );
}

class _State extends Fake implements GoRouterState {}

GoRouter _router([UserRole role = UserRole.client]) {
  final container = makeTestContainer(
    overrides: [
      authProvider.overrideWith(() => _Auth(role)),
      authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
      secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
    ],
  );
  final GoRouter router = container.read(appRouterProvider);
  addTearDown(router.dispose);
  return router;
}

GoRoute? _leaf(GoRouter router, String location) {
  final RouteMatchList match = router.configuration.findMatch(
    Uri.parse(location),
  );
  if (match.isError || match.matches.isEmpty) return null;
  final RouteBase route = match.last.route;
  return route is GoRoute ? route : null;
}

void main() {
  const Map<String, String> retired = <String, String>{
    'masterEditContacts': RouteNames.masterEditContacts,
    'salonMasterEditContacts': RouteNames.salonMasterEditContacts,
    'adminEditContacts': RouteNames.adminEditContacts,
    'clientEditContacts': RouteNames.clientEditContacts,
  };

  retired.forEach((String label, String path) {
    testWidgets('$label ($path) ends up at /settings/sign-in-methods', (
      tester,
    ) async {
      // The admin leaf is gated by `salonAdminOnlyGuard`, so it is exercised
      // as the only role that is let through; the others as a CLIENT.
      final GoRouter router = _router(
        path == RouteNames.adminEditContacts
            ? UserRole.salonAdmin
            : UserRole.client,
      );
      final GoRoute? leaf = _leaf(router, path);

      expect(leaf, isNotNull);
      expect(leaf!.path, path, reason: 'its own literal leaf, not shadowed');
      expect(leaf.redirect, isNotNull);

      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (BuildContext c) {
            context = c;
            return const SizedBox();
          },
        ),
      );
      expect(
        await leaf.redirect!(context, _State()),
        RouteNames.settingsSignInMethods,
      );
    });
  });

  // S1: the admin leaf runs `salonAdminOnlyGuard` first, so a non-admin lands
  // on its own role home, never on the shared sign-in-methods page.
  for (final UserRole role in <UserRole>[
    UserRole.salonOwner,
    UserRole.independentMaster,
    UserRole.client,
  ]) {
    testWidgets('adminEditContacts as ${role.name} lands on its role home', (
      tester,
    ) async {
      final GoRouter router = _router(role);
      final GoRoute? leaf = _leaf(router, RouteNames.adminEditContacts);
      expect(leaf?.redirect, isNotNull);

      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (BuildContext c) {
            context = c;
            return const SizedBox();
          },
        ),
      );
      expect(await leaf!.redirect!(context, _State()), roleHomePath(role));
    });
  }

  test(
    'the target /settings/sign-in-methods is a registered builder route',
    () {
      final GoRoute? leaf = _leaf(_router(), RouteNames.settingsSignInMethods);

      expect(leaf?.path, RouteNames.settingsSignInMethods);
      expect(leaf?.builder, isNotNull);
      expect(
        leaf?.redirect,
        isNull,
        reason: 'the target never redirects again',
      );
    },
  );
}
