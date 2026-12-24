// M688 (M-Q5) — E2E: the REAL `GET /app/config` gates the social buttons (no
// provider-flags override). Google off → no button on login or Settings; Apple
// absent → the disabled «Незабаром» control. Google on → the buttons are there
// (the control that proves the gate is what hides them). Role choice has no
// provider button in either state (M691).
//
// NO PATROL FLOW: no native surface is crossed.
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/sign_in_methods_flow_support.dart';

const Key _loginGoogle = ValueKey<String>('login-google');
const Key _appleSoon = ValueKey<String>('social_apple_soon');

Future<(FakeBackend, GoRouter)> _boot(
  WidgetTester tester,
  List<String> providers,
) async {
  final FakeBackend fb = FakeBackend()
    ..currentRole = UserRole.independentMaster
    ..wireAppConfig(minVersionCode: 0, socialProviders: () => providers);
  final GoRouter router = await AppHarness.boot(
    tester,
    fb,
    mountUpdateGate: true,
    extraOverrides: <Object>[
      socialSignInServiceProvider.overrideWithValue(FakeSocialSignInService()),
    ],
  );
  return (fb, router);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  for (final bool on in <bool>[false, true]) {
    testWidgets('/app/config Google ${on ? 'on' : 'off'}: login and Settings '
        'follow it, role choice has no button; Apple stays disabled', (
      tester,
    ) async {
      final (FakeBackend fb, GoRouter router) = await _boot(
        tester,
        on ? const <String>['GOOGLE'] : const <String>[],
      );
      final Matcher google = on ? findsOneWidget : findsNothing;

      expect(fb.appConfigCalls, greaterThan(0));
      expect(find.byKey(_loginGoogle), google);
      expect(find.byKey(_appleSoon), findsOneWidget);

      router.go(RouteNames.registerRole);
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.registerRole);
      expect(find.byKey(const ValueKey<String>('role_client')), findsOneWidget);
      expect(find.byType(SocialSignInButton), findsNothing);
      expect(find.byType(OrDivider), findsNothing);

      router.go(RouteNames.login);
      await AppHarness.settle(tester);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      await openSignInSecurity(tester, router);

      expect(find.byKey(kSignInGoogleLink), google);
      expect(
        tester
            .widget<SettingsRow>(find.byKey(const Key('signin-methods-apple')))
            .enabled,
        isFalse,
      );
    });
  }
}
