// Phase 676 — E2E: Google sign-up (new account) from the login screen.
//
// login → «Продовжити з Google» → SIGNUP_REQUIRED → role (CLIENT) → phone +
// consent → SMS code → name (pre-filled from Google) → address «Пропустити»
// → POST /auth/social/register → /done. Only the on-device Google sheet is
// faked; the repository, interceptors, router and screens are production.
//
// NO PATROL FLOW: the provider sheet is the only native surface and is
// replaced here; its OS behaviour is a manual release check (see phase 676).
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final Finder f = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'a new Google user signs up as CLIENT: phone proven by SMS, no password, '
    'the account is created once at the address step',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('google-id-token'));
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );

      await AppHarness.tapLoginGoogle(tester);

      // SIGNUP_REQUIRED → the role step, in social mode (banner names the
      // masked Google account; no provider button).
      AppHarness.expectLocation(router, RouteNames.registerRole);
      expect(
        find.byKey(const ValueKey<String>('google_ticket_banner')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('role_client')), findsOneWidget);
      expect(find.byType(SocialSignInButton), findsNothing);
      expect(find.byType(OrDivider), findsNothing);
      expect(fb.socialGoogleCalls, 1);
      expect(fb.lastSocialGoogleBody!['idToken'], 'google-id-token');

      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('role_client')),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('role_continue')),
      );
      await tester.pumpAndSettle();
      AppHarness.expectLocation(router, RouteNames.register);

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

      await _enter(tester, 'phone_code_input', '123456');
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('phone_code_submit')),
      );
      await tester.pumpAndSettle();

      // Social mode: SMS code → the NAME step directly (no password step).
      AppHarness.expectLocation(router, RouteNames.registerStep2);
      expect(fb.registrationCodeVerifyCalls, 1);
      expect(
        fb.socialRegisterCalls,
        0,
        reason: 'nothing is created before the address step',
      );
      // Names are pre-filled from Google's suggestedName.
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const ValueKey<String>('step2_first_name')),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        'Олена',
      );

      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('step2_submit')),
      );
      await tester.pumpAndSettle();
      AppHarness.expectLocation(router, RouteNames.registerStep3);
      expect(fb.socialRegisterCalls, 0);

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
      final Map<String, dynamic> body = fb.lastSocialRegisterBody!;
      expect(body['socialTicket'], FakeBackend.kFakeSocialTicket);
      expect(body['registrationTicket'], FakeBackend.kFakeTicket);
      expect(body['role'], 'CLIENT');
      expect(body['firstName'], 'Олена');
      expect(body['lastName'], 'Коваль');
      expect(body['termsAccepted'], isTrue);
      expect(body.containsKey('password'), isFalse);
      expect(fb.registerCalls, 0, reason: 'the password endpoint is not used');
      expect(fb.verifyEmailCalls, 0);
    },
  );

  testWidgets(
    'M691: a ticket refused twice at the last step ends the sign-up on the '
    'login screen, and Google there starts it again',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..socialRegisterRefusals = 2;
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('google-1'))
        ..enqueue(googleCredential('google-2'))
        ..enqueue(googleCredential('google-3'));
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );

      await AppHarness.tapLoginGoogle(tester);
      AppHarness.expectLocation(router, RouteNames.registerRole);
      await AppHarness.walkSocialClientToAddress(tester, router);

      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('address_skip')),
      );
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.login,
        description: 'refused twice → /login',
      );
      final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));
      expect(find.text(l10n.socialErrTicketExpired('Google')), findsOneWidget);
      expect(fb.socialRegisterCalls, 2);
      await pumpPastVelvetSnack(tester);

      await AppHarness.tapLoginGoogle(tester);
      AppHarness.expectLocation(router, RouteNames.registerRole);
      expect(
        find.byKey(const ValueKey<String>('google_ticket_banner')),
        findsOneWidget,
      );
      await AppHarness.walkSocialClientToAddress(tester, router);
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('address_skip')),
      );
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.done,
        description: 'social register → /done',
      );
      expect(fb.socialRegisterCalls, 3);
    },
  );
}
