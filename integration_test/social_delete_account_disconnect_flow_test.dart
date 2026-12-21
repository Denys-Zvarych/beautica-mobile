// Phase 677 (D7, AUTH-112) — E2E: deleting the account clears the provider's
// device sign-in state, so the next «Продовжити з Google» shows the picker.
//
//   CLIENT → settings hub → delete account → confirm → 204 → the fake Google
//   service records `disconnect` EXACTLY once, AFTER the delete call; the
//   session is gone and the user lands on /login.
//
// NO PATROL FLOW: the real picker is an OS surface (manual release check).

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'delete account → the provider device state is cleared once (disconnect)',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..meHasPassword = false
        ..seedIdentity('GOOGLE');
      final sheet = FakeSocialSignInService();
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await AppHarness.settle(tester);

      await tester.tap(find.byKey(const Key('btn-menu-client')));
      await AppHarness.settle(tester);
      await tester.tap(find.byKey(const Key('row-account')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.settings);
      expect(sheet.events, isNot(contains('disconnect')));

      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('row-delete-account')),
      );
      await AppHarness.settle(tester);
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('btn-delete-account-confirm')),
      );
      await AppHarness.settle(tester);

      expect(fb.deleteMyAccountCalls, 1);
      expect(
        sheet.events.where((String e) => e == 'disconnect'),
        hasLength(1),
        reason: 'AUTH-112: cleared once, after a successful delete',
      );
      AppHarness.expectLocation(router, RouteNames.login);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
