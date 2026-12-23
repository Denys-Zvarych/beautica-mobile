// M688 (D1, UX-Q1) — a Google sign-up survives an app switch at the SMS-code
// step (the user reads the code): the account is created with ONE picker.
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

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('background at the code step, then finish: one picker', (
    tester,
  ) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final sheet = FakeSocialSignInService()
      ..enqueue(googleCredential('google-id-token'));
    final GoRouter router = await AppHarness.bootWithGoogle(tester, fb, sheet);

    await AppHarness.tapLoginGoogle(tester);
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
    AppHarness.expectLocation(router, RouteNames.registerCode);

    await _backgroundAndResume(tester);

    await _enter(tester, 'phone_code_input', '123456');
    await AppHarness.tapVisible(
      tester,
      find.byKey(const ValueKey<String>('phone_code_submit')),
    );
    await tester.pumpAndSettle();
    await AppHarness.tapVisible(
      tester,
      find.byKey(const ValueKey<String>('step2_submit')),
    );
    await tester.pumpAndSettle();
    await AppHarness.tapVisible(
      tester,
      find.byKey(const ValueKey<String>('address_skip')),
    );
    await AppHarness.pumpUntilCondition(
      tester,
      () => AppHarness.location(router) == RouteNames.done,
      description: 'social register → /done',
    );

    expect(fb.socialRegisterCalls, 1);
    expect(sheet.authenticateCalls, 1);
  });
}
