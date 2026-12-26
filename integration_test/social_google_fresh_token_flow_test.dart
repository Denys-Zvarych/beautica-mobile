// M681 (T4, AUTH-128) — E2E: a returning Google user who signs in again right
// after logout is accepted, because every sheet asks for a token bound to a new
// nonce. The REAL service and plugin adapter run over a fake platform that
// models the Credential Manager token cache, and the fake backend refuses a
// reused ID token like the real replay guard (AUTH-100).
//
// NO PATROL FLOW: the real account picker is an OS surface (M681 manual rows
// M1-M10).
import 'package:beautica_mobile/features/auth/data/google_sign_in_adapter.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import '../test/helpers/fakes/fake_google_sign_in_platform.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

void main() {
  ensureE2eBinding();

  late GoogleSignInPlatform original;
  late FakeGoogleSignInPlatform platform;

  setUp(() {
    installOverflowGuard();
    original = GoogleSignInPlatform.instance;
    platform = FakeGoogleSignInPlatform();
    GoogleSignInPlatform.instance = platform;
    PluginGoogleSignInAdapter.resetForTesting();
  });
  tearDown(() async {
    PluginGoogleSignInAdapter.resetForTesting();
    GoogleSignInPlatform.instance = original;
    await AppHarness.tearDownHarness();
  });

  testWidgets('Google sign-in, logout, Google sign-in again: signed in', (
    tester,
  ) async {
    final fb = FakeBackend()
      ..currentRole = UserRole.client
      ..socialGoogleOutcomes.replaceRange(0, 1, <String>['SIGNED_IN'])
      ..socialGoogleRejectReusedTokens = true;
    final GoRouter router = await AppHarness.bootWithGoogle(
      tester,
      fb,
      GoogleSocialSignInService(
        adapter: const PluginGoogleSignInAdapter(),
        serverClientId: 'test-web-client',
      ),
    );

    await AppHarness.tapLoginGoogle(tester);
    // fixed-wait-ok: integration test, real async (auth + redirect).
    await tester.pumpAndSettle(const Duration(seconds: 2));
    AppHarness.expectLocation(router, RouteNames.clientHome);

    await tester.tap(find.byKey(const Key('btn-menu-client')));
    // fixed-wait-ok: integration test, real async (route push).
    await tester.pumpAndSettle(const Duration(seconds: 2));
    await tester.ensureVisible(find.byKey(const Key('row-logout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('row-logout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-logout-confirm')));
    // fixed-wait-ok: integration test, real async (logout + redirect).
    await tester.pumpAndSettle(const Duration(seconds: 2));
    AppHarness.expectLocation(router, RouteNames.login);

    await AppHarness.tapLoginGoogle(tester);
    // fixed-wait-ok: integration test, real async (auth + redirect).
    await tester.pumpAndSettle(const Duration(seconds: 2));

    AppHarness.expectLocation(router, RouteNames.clientHome);
    expect(fb.socialGoogleCalls, 2);
    expect(fb.socialGoogleIdTokens, hasLength(2));
    expect(fb.socialGoogleIdTokens.toSet(), hasLength(2));
    expect(platform.inits, hasLength(2));
    expect(
      platform.inits.map((InitParameters p) => p.nonce).toSet(),
      hasLength(2),
    );
    expect(
      platform.inits.map((InitParameters p) => p.nonce),
      everyElement(isNotNull),
    );
    expect(platform.signOutCalls, 1);
  });
}
