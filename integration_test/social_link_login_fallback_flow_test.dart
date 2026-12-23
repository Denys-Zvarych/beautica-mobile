// M688 (D2) — a refused link-login falls back to ONE plain login; an account
// without a password stays in link mode with no login at all.
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final Finder f = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

Future<(FakeBackend, FakeSocialSignInService, GoRouter)> _toLinkMode(
  WidgetTester tester, {
  (int, String)? linkFailure,
}) async {
  final fb = FakeBackend()
    ..currentRole = UserRole.client
    ..socialLinkLoginFailure = linkFailure
    ..socialGoogleOutcomes.replaceRange(0, 1, <String>['ACCOUNT_EXISTS']);
  final sheet = FakeSocialSignInService()
    ..enqueue(googleCredential('google-id-token'));
  final GoRouter router = await AppHarness.bootWithGoogle(tester, fb, sheet);
  await AppHarness.tapLoginGoogle(tester);
  await tester.tap(find.byKey(const ValueKey<String>('social-exists-login')));
  await tester.pumpAndSettle();
  return (fb, sheet, router);
}

Future<void> _submitLogin(WidgetTester tester) async {
  await _enter(tester, 'login_email', 'client@beautica.ua');
  await _enter(tester, 'login_password', 'Secret1234');
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('login_submit')),
  );
  // fixed-wait-ok: integration test, real async (auth + redirect).
  await tester.pumpAndSettle(const Duration(seconds: 2));
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('link-login 400 → plain login → client home', (tester) async {
    final (fb, _, router) = await _toLinkMode(
      tester,
      linkFailure: (400, 'SOCIAL_TICKET_INVALID'),
    );

    await _submitLogin(tester);

    AppHarness.expectLocation(router, RouteNames.clientHome);
    expect(fb.socialLinkLoginCalls, 1);
    expect(fb.loginCalls, 1);
  });

  testWidgets('409 PASSWORD_NOT_SET → banner, no plain login', (tester) async {
    final (fb, _, router) = await _toLinkMode(
      tester,
      linkFailure: (409, 'PASSWORD_NOT_SET'),
    );

    await _submitLogin(tester);

    AppHarness.expectLocation(router, RouteNames.login);
    expect(fb.loginCalls, 0);
    expect(
      find.byKey(const ValueKey<String>('social_error_banner')),
      findsOneWidget,
    );
  });
}
