// M688 (D1) — the social ticket survives an app switch: ACCOUNT_EXISTS →
// background → resume → password → linked, with ONE provider picker.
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

/// A real app switch and back.
Future<void> _backgroundAndResume(WidgetTester tester) async {
  for (final AppLifecycleState s in <AppLifecycleState>[
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pumpAndSettle();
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

  testWidgets('link-login after an app switch keeps the ticket', (
    tester,
  ) async {
    final (fb, sheet, router) = await _toLinkMode(tester);

    await _backgroundAndResume(tester);
    await _submitLogin(tester);

    AppHarness.expectLocation(router, RouteNames.clientHome);
    expect(
      fb.lastSocialLinkLoginBody!['socialTicket'],
      FakeBackend.kFakeSocialTicket,
    );
    expect(fb.loginCalls, 0);
    expect(sheet.authenticateCalls, 1);
  });
}
