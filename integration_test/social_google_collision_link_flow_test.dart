// Phase 676 — E2E: the Google account (or the phone) already belongs to an
// existing Beautica account → the user proves ownership with the password and
// the Google identity is LINKED (`POST /auth/social/link-login`).
//
//   1. ACCOUNT_EXISTS at the login screen: dialog → «Увійти паролем» → login in
//      link mode (banner, ticket held) → email + password → client home.
//   2. AUTH-E08: a Google sign-up whose SMS step answers 409
//      PHONE_ALREADY_REGISTERED → dialog → login in link mode with the phone
//      LOCKED → password → link-login carries THAT phone → client home.
//   3. A wrong password in link mode keeps link mode and the ticket (retry).
//   4. M690: the link-login adopts the Gmail — the own email is replaced.
//
// NO PATROL FLOW: the provider sheet is faked (manual release check).
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/pump_app.dart' show PumpUntil;
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final Finder f = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

Future<void> _submitLogin(WidgetTester tester) async {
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

  testWidgets(
    'ACCOUNT_EXISTS → dialog → password → the Google identity is linked and '
    'the user lands on the client home',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..socialGoogleOutcomes.replaceRange(0, 1, <String>['ACCOUNT_EXISTS']);
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('google-id-token'));
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );

      await AppHarness.tapLoginGoogle(tester);
      expect(
        find.byKey(const ValueKey<String>('social-exists-dialog')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('social-exists-login')),
      );
      await tester.pumpAndSettle();

      AppHarness.expectLocation(router, RouteNames.login);
      expect(
        find.byKey(const ValueKey<String>('login-link-banner')),
        findsOneWidget,
        reason: 'link mode: the banner names the Google account',
      );

      await _enter(tester, 'login_email', 'client@beautica.ua');
      await _enter(tester, 'login_password', 'Secret1234');
      await _submitLogin(tester);

      AppHarness.expectLocation(router, RouteNames.clientHome);
      expect(fb.socialLinkLoginCalls, 1);
      final Map<String, dynamic> body = fb.lastSocialLinkLoginBody!;
      expect(body['socialTicket'], FakeBackend.kFakeSocialTicket);
      expect(body['identifier'], 'client@beautica.ua');
      expect(body['password'], 'Secret1234');
      expect(
        fb.loginCalls,
        0,
        reason: 'link mode never uses plain /auth/login',
      );
    },
  );

  testWidgets(
    'AUTH-E08: a phone that already has an account → dialog → link-login with '
    'THAT phone locked into the identifier',
    (tester) async {
      final fb = FakeBackend(
        registrationCodeVerifyFailure: (409, 'PHONE_ALREADY_REGISTERED'),
      )..currentRole = UserRole.client;
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('google-id-token'));
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );

      await AppHarness.tapLoginGoogle(tester);
      AppHarness.expectLocation(router, RouteNames.registerRole);
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('role_client')),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('role_continue')),
      );
      await tester.pumpAndSettle();
      await _enter(tester, 'step1_phone', '067 123 45 67');
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('step1_terms_checkbox')),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('step1_submit')),
      );
      await tester.pumpAndSettle();
      await _enter(tester, 'phone_code_input', '123456');
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('phone_code_submit')),
      );
      // The confirm button keeps its spinner while the dialog is open, so the
      // tree never settles: wait for the dialog itself.
      await tester.pumpUntilFound(
        find.byKey(const ValueKey<String>('social-exists-dialog')),
      );

      expect(
        find.byKey(const ValueKey<String>('social-exists-dialog')),
        findsOneWidget,
        reason: '409 PHONE_ALREADY_REGISTERED in social sign-up → the dialog',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('social-exists-login')),
      );
      await tester.pumpAndSettle();

      AppHarness.expectLocation(router, RouteNames.login);
      expect(
        find.byKey(const ValueKey<String>('login-link-banner')),
        findsOneWidget,
      );
      final TextField id = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('login_email')),
          matching: find.byType(TextField),
        ),
      );
      expect(id.enabled, isFalse, reason: 'the proven phone is locked');
      expect(id.controller!.text, '+380671234567');

      await _enter(tester, 'login_password', 'Secret1234');
      await _submitLogin(tester);

      AppHarness.expectLocation(router, RouteNames.clientHome);
      expect(fb.socialLinkLoginCalls, 1);
      expect(fb.lastSocialLinkLoginBody!['identifier'], '+380671234567');
      expect(fb.lastSocialLinkLoginBody!['socialTicket'], isNotEmpty);
      expect(fb.socialRegisterCalls, 0);
    },
  );

  testWidgets(
    'M690: link-login replaces the own email → the «Email» row shows the '
    'Gmail, managed',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..meConfirmedEmail = 'olena@salon.ua'
        ..meEmailVerified = true
        ..linkEmailOutcome = 'ADOPTED'
        ..socialGoogleOutcomes.replaceRange(0, 1, <String>['ACCOUNT_EXISTS']);
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('google-id-token'));
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );

      await AppHarness.tapLoginGoogle(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('social-exists-login')),
      );
      await tester.pumpAndSettle();
      await _enter(tester, 'login_email', 'client@beautica.ua');
      await _enter(tester, 'login_password', 'Secret1234');
      await _submitLogin(tester);
      AppHarness.expectLocation(router, RouteNames.clientHome);

      router.go(RouteNames.settingsSignInMethods);
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);

      final SettingsRow row = tester.widget<SettingsRow>(
        find.byKey(const Key('row-notification-email')),
      );
      expect(row.value, fb.linkAdoptedEmail);
      expect(row.showChevron, isFalse);
    },
  );

  testWidgets(
    'a wrong password in link mode keeps link mode so the user can retry',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..socialLinkLoginFailure = (401, 'INVALID_CREDENTIALS')
        ..socialGoogleOutcomes.replaceRange(0, 1, <String>['ACCOUNT_EXISTS']);
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('google-id-token'));
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );

      await AppHarness.tapLoginGoogle(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('social-exists-login')),
      );
      await tester.pumpAndSettle();
      await _enter(tester, 'login_email', 'client@beautica.ua');
      await _enter(tester, 'login_password', 'WrongPass1');
      await _submitLogin(tester);

      AppHarness.expectLocation(router, RouteNames.login);
      expect(fb.socialLinkLoginCalls, 1);
      expect(
        find.byKey(const ValueKey<String>('login-link-banner')),
        findsOneWidget,
        reason: 'the ticket survives a wrong password (no forced re-pick)',
      );
    },
  );
}
