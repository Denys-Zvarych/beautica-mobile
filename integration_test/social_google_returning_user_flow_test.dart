// Phase 676 — E2E: a returning Google user (the Google account is already
// linked): login → «Продовжити з Google» → SIGNED_IN → the role home. No role
// step, no wizard, nothing registered; Google signs in with a single tap.
//
// M688: a double tap while the sheet is open starts ONE exchange.
//
// NO PATROL FLOW: the provider sheet is faked; its OS behaviour is a manual
// release check (phase 676).
import 'dart:async';

import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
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

  testWidgets('a linked Google account signs straight in to the client home', (
    tester,
  ) async {
    final fb = FakeBackend()
      ..currentRole = UserRole.client
      ..socialGoogleOutcomes.replaceRange(0, 1, <String>['SIGNED_IN']);
    final sheet = FakeSocialSignInService()
      ..enqueue(googleCredential('google-id-token'));
    final GoRouter router = await AppHarness.bootWithGoogle(tester, fb, sheet);

    expect(find.byKey(const ValueKey<String>('login-google')), findsOneWidget);
    await AppHarness.tapLoginGoogle(tester);
    // fixed-wait-ok: integration test, real async (auth + redirect).
    await tester.pumpAndSettle(const Duration(seconds: 2));

    AppHarness.expectLocation(router, RouteNames.clientHome);
    expect(fb.socialGoogleCalls, 1);
    expect(fb.lastSocialGoogleBody!['idToken'], 'google-id-token');
    expect(fb.socialRegisterCalls, 0, reason: 'a sign-in registers nothing');
    expect(fb.registrationCodeSendCalls, 0, reason: 'no phone wizard');
    expect(fb.loginCalls, 0, reason: 'no password login');
  });

  testWidgets('a second tap while the Google sheet is open starts no second '
      'exchange', (tester) async {
    final fb = FakeBackend()
      ..currentRole = UserRole.client
      ..socialGoogleOutcomes.replaceRange(0, 1, <String>['SIGNED_IN']);
    final sheet = FakeSocialSignInService()
      ..enqueue(googleCredential('google-id-token'))
      ..hold = Completer<void>();
    final GoRouter router = await AppHarness.bootWithGoogle(tester, fb, sheet);
    final Finder google = find.byKey(const ValueKey<String>('login-google'));

    await tester.ensureVisible(google);
    await tester.tap(google);
    await tester.pump();
    await tester.tap(google, warnIfMissed: false);
    await tester.pump();
    sheet.hold!.complete();
    // fixed-wait-ok: integration test, real async (auth + redirect).
    await tester.pumpAndSettle(const Duration(seconds: 2));

    AppHarness.expectLocation(router, RouteNames.clientHome);
    expect(sheet.authenticateCalls, 1);
    expect(fb.socialGoogleCalls, 1);
  });

  testWidgets('cancelling the Google sheet leaves the login screen untouched', (
    tester,
  ) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final sheet = FakeSocialSignInService()
      ..enqueue(const SocialSignInCancelled());
    final GoRouter router = await AppHarness.bootWithGoogle(tester, fb, sheet);

    await AppHarness.tapLoginGoogle(tester);

    AppHarness.expectLocation(router, RouteNames.login);
    expect(fb.socialGoogleCalls, 0, reason: 'no token, no request');
    expect(
      find.byKey(const ValueKey<String>('social_error_banner')),
      findsNothing,
    );
  });
}
