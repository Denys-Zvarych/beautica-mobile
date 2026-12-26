// Phase 676 (D8, P-4) — E2E: logging out of a Google session clears the
// provider's device state, so the NEXT «Продовжити з Google» shows the account
// picker again instead of silently re-using the previous account.
//
// Google sign-in → client home → settings hub → logout → /login, refresh token
// wiped, provider `signOut()` called exactly once AFTER the wipe → tapping
// Google again asks the provider sheet again (a second `authenticate()`).
//
// NO PATROL FLOW: the real account picker is an OS surface (manual release
// check: «logout → picker» in phase 676).
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_secure_storage.dart';
import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'logout signs the provider out once; the next Google tap shows the picker '
    'again',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..socialGoogleOutcomes.replaceRange(0, 1, <String>['SIGNED_IN']);
      final storage = FakeSecureStorage();
      String? tokenAtProviderSignOut = 'unset';
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('first'))
        ..enqueue(googleCredential('second'))
        ..onSignOut = () {
          // `async` body: the map is read synchronously at call time.
          storage.readRefreshToken().then((String? v) {
            tokenAtProviderSignOut = v;
          });
        };
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
        storage: storage,
      );

      await AppHarness.tapLoginGoogle(tester);
      // fixed-wait-ok: integration test, real async (auth + redirect).
      await tester.pumpAndSettle(const Duration(seconds: 2));
      AppHarness.expectLocation(router, RouteNames.clientHome);
      final String? stored = await storage.readRefreshToken();
      expect(stored, isNotNull);
      expect(sheet.authenticateCalls, 1);

      await tester.tap(find.byKey(const Key('btn-menu-client')));
      // fixed-wait-ok: integration test, real async (route push).
      await tester.pumpAndSettle(const Duration(seconds: 2));
      AppHarness.expectLocation(router, RouteNames.clientMenu);
      await tester.ensureVisible(find.byKey(const Key('row-logout')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('row-logout')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-logout-confirm')));
      // fixed-wait-ok: integration test, real async (logout + redirect).
      await tester.pumpAndSettle(const Duration(seconds: 2));

      AppHarness.expectLocation(router, RouteNames.login);
      // M688 (D4): the server is told WHICH refresh token to revoke.
      expect(fb.logoutRequests.single.body['refreshToken'], stored);
      expect(await storage.readRefreshToken(), isNull);
      expect(sheet.signOutCalls, 1, reason: 'provider signOut exactly once');
      expect(
        tokenAtProviderSignOut,
        isNull,
        reason: 'the provider signOut ran AFTER the token wipe',
      );

      // Next Google tap → the provider sheet is asked again.
      await AppHarness.tapLoginGoogle(tester);
      // fixed-wait-ok: integration test, real async (auth + redirect).
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(sheet.authenticateCalls, 2);
      expect(fb.lastSocialGoogleBody!['idToken'], 'second');
    },
  );
}
