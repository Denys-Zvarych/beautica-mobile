// Phase 677 — the «Вхід і безпека» row is on the personal settings page of
// EVERY role (one section, one entry), and opens the sign-in methods route.
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/settings/presentation/settings_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/pump_app.dart';

class _As extends AuthNotifier {
  _As(this.role);
  final UserRole role;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(id: 'u-${role.name}', email: '${role.name}@b.ua', role: role),
    accessToken: 'tok',
  );
}

void main() {
  for (final UserRole role in UserRole.values) {
    testWidgets('M677: ${role.name} sees «Вхід і безпека» and it opens', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final GoRouter router = GoRouter(
        initialLocation: RouteNames.settings,
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.settings,
            builder: (_, _) => const SettingsScreen(),
          ),
          GoRoute(
            path: RouteNames.settingsSignInMethods,
            builder: (_, _) => const Scaffold(body: Text('sign-in-methods')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          authProvider.overrideWith(() => _As(role)),
          authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
        ],
      );
      await tester.pumpAndSettle();

      final Finder row = find.byKey(const Key('row-sign-in-security'));
      expect(row, findsOneWidget);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('sign-in-methods'), findsOneWidget);
    });
  }
}
