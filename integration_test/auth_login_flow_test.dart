// Phase 17.3 — E2E: Auth Login Flow
//
// Journey: cold-start (no stored token) → /login renders → user fills
// credentials → taps Submit → app navigates to the role-appropriate home.
//
// Three cases:
//   1. CLIENT        → lands on /home (the Phase 13.1 5-tab client shell)
//   2. SALON_OWNER   → lands on /salons/mine (Phase 21.1 My Salons Hub)
//   3. INDEPENDENT_MASTER → lands on /master/profile (Phase 4.2)
//
// SALON_OWNER case UPDATED 2026-08-28 (Phase 21.1 Step 5) — `roleHomePath
// (UserRole.salonOwner)` used to fall through to the `_` wildcard and land on
// the bare `_Placeholder('home')` at `/`; it now points at
// `RouteNames.mySalons`. This test previously pinned the OLD placeholder
// landing and went RED the moment `role_home.dart` shipped the fix (a stale
// assertion, not a regression) — see `integration_test/
// salon_owner_landing_flow_test.dart` for the dedicated regression pin
// (resolved location AND page type) this phase's own Step 7 calls for; this
// file's case 3 is kept in sync so the pre-existing suite does not
// contradict it.
//
// All taps are key-based — no raw Ukrainian find.text() tap drivers.
// See integration_test/support/app_harness.dart for the policy rationale.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/login_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/verification_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/auth_scaffold.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_shell_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/util/mask_email.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  // ── Helper: assert the router landed on [expectedPath] ───────────────────

  // ── Test 1 — INDEPENDENT_MASTER → masterProfile ──────────────────────────

  testWidgets('INDEPENDENT_MASTER login navigates to /master/profile', (
    tester,
  ) async {
    final fb = FakeBackend()..currentRole = UserRole.independentMaster;
    final GoRouter router = await AppHarness.boot(tester, fb);

    // Should be on /login after cold-start (no stored token).
    expect(
      find.byKey(const ValueKey<String>('login_email')),
      findsOneWidget,
      reason: 'Login form must be visible on cold start',
    );

    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

    // Auth succeeded → router should have navigated to master profile.
    AppHarness.expectLocation(router, RouteNames.masterProfile);

    // Confirm the fake backend was called.
    expect(fb.loginCalls, equals(1));
  });

  // ── Test 2 — CLIENT → client home shell ──────────────────────────────────

  testWidgets('CLIENT login navigates to /home (client shell)', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);

    expect(find.byKey(const ValueKey<String>('login_email')), findsOneWidget);

    await AppHarness.loginAs(tester, fb, UserRole.client);

    // Phase 13.1 — a CLIENT lands on the 5-tab client shell at /home (NOT the
    // legacy `/` home placeholder). Assert the exact landing path.
    final String current = AppHarness.location(router);
    expect(
      current,
      equals(RouteNames.clientHome),
      reason:
          'CLIENT must land exactly on ${RouteNames.clientHome}, got $current',
    );
    expect(fb.loginCalls, equals(1));
  });

  // ── Test 3 — SALON_OWNER → Salon Shell (via the /salons/home resolver) ────

  testWidgets(
    'SALON_OWNER login navigates to the Salon Shell (RouteNames.salonHome '
    'forwards to RouteNames.salonShell)',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.salonOwner;
      final GoRouter router = await AppHarness.boot(tester, fb);

      expect(find.byKey(const ValueKey<String>('login_email')), findsOneWidget);

      await AppHarness.loginAs(tester, fb, UserRole.salonOwner);

      // Phase 21.8 — SALON_OWNER now lands on the Salon Shell (via the
      // transient `/salons/home` resolver), not the My Salons hub and not
      // the `/` placeholder. Assert BOTH the exact resolved location AND
      // the mounted page TYPE (not merely "some widget rendered") — the
      // same belt-and-braces shape `salon_owner_landing_flow_test.dart`
      // uses for its dedicated regression pin. `salon-owner-1` is
      // `fake_backend.dart`'s default single-primary `GET /salons/mine`
      // fixture id.
      const String primarySalonId = 'salon-owner-1';
      expect(
        AppHarness.location(router),
        equals(RouteNames.salonShell(primarySalonId)),
        reason:
            'SALON_OWNER must land exactly on '
            '${RouteNames.salonShell(primarySalonId)}',
      );
      expect(find.byType(SalonShellScreen), findsOneWidget);
      expect(fb.loginCalls, equals(1));
    },
  );

  // ── Test 4 — unverified account: real prod 403 → banner → verify → /done ──
  //
  // Regression (fix/login-unverified-403): prod answers an unverified login
  // with HTTP 403 {code:"EMAIL_NOT_VERIFIED", email}. The app only decoded the
  // code on a 401, so the user got the generic error snack instead of the
  // verify banner. FakeBackend(loginEmailNotVerified: true) replies with that
  // exact 403 body and the response travels through the REAL
  // ErrorMapperInterceptor on FakeBackend's Dio — no hand-built failure.
  //
  // Resend is NOT driven: VerificationScreen starts the resend row on a 30 s
  // initial cooldown, and the live integration binding runs real timers.

  testWidgets(
    'unverified account: login 403 EMAIL_NOT_VERIFIED → verify banner → '
    'VerificationScreen for that email → OTP → /done',
    (tester) async {
      const String email = 'master@beautica.ua';
      final fb = FakeBackend(loginEmailNotVerified: true);
      final GoRouter router = await AppHarness.boot(tester, fb);

      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

      // Still on /login, showing the EMAIL_NOT_VERIFIED banner — not a snack.
      AppHarness.expectLocation(router, RouteNames.login);
      expect(fb.loginCalls, equals(1));
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(LoginScreen)),
      );
      final Finder banner = find.byKey(
        const Key('login-email-not-verified-banner'),
      );
      expect(banner, findsOneWidget, reason: '403 must surface the banner');
      expect(
        tester.widget<AuthBanner>(banner).message,
        equals(l10n.loginUnverifiedMessage),
      );
      expect(find.byType(VelvetSnack), findsNothing);

      // Banner action → /verification for the SAME email.
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('auth_banner_action')),
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.verification);
      expect(
        tester
            .widget<VerificationScreen>(find.byType(VerificationScreen))
            .email,
        equals(email),
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is RichText && w.text.toPlainText().contains(maskEmail(email)),
        ),
        findsOneWidget,
        reason: 'VerificationScreen must render the masked login email',
      );

      // OTP → /done; verify-email carried the banner's email.
      await tester.enterText(
        find.byKey(const ValueKey<String>('verify_code_input')),
        '123456',
      );
      await tester.pump();
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('verify_submit')),
      );
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.done);
      expect(fb.verifyEmailCalls, equals(1));
      expect(fb.lastVerifyEmailEmail, equals(email));
    },
  );

  // ── Test 5 — AUTH-113: empty provider set on Android ─────────────────────
  //
  // Regression (fix/social-sign-in-buttons-hidden): Android collapsed a lone
  // disabled Apple button, so a server with no provider enabled (or a config
  // that never loaded) drew no social row at all. No social override here: the
  // REAL `socialProvidersProvider` runs against the fake backend, whose
  // `/app/config` is unwired, i.e. the "not loaded" set.

  testWidgets(
    'Android, empty provider set: login shows the disabled Apple «Незабаром» '
    'button and no Google (tapping it does nothing); role choice has none',
    (tester) async {
      final fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.settle(tester);

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(LoginScreen)),
      );
      expect(
        ProviderScope.containerOf(
          tester.element(find.byType(LoginScreen)),
        ).read(socialProvidersProvider).value,
        isEmpty,
        reason: 'precondition: no provider enabled',
      );

      void expectLoneDisabledApple(Type screen) {
        final Finder buttons = find.descendant(
          of: find.byType(screen),
          matching: find.byType(SocialSignInButton),
        );
        expect(buttons, findsOneWidget, reason: '$screen: one button only');
        final SocialSignInButton button = tester.widget(buttons);
        expect(button.provider, SocialProvider.apple);
        expect(button.comingSoon, isTrue);
        expect(
          find.descendant(
            of: buttons,
            matching: find.text(l10n.socialComingSoon),
          ),
          findsOneWidget,
        );
        expect(find.text(l10n.socialProviderGoogle), findsNothing);
        expect(find.text(l10n.socialOrDivider), findsOneWidget);
      }

      expectLoneDisabledApple(LoginScreen);

      // Disabled: nothing under the button can receive a tap.
      final Finder apple = find.byType(SocialSignInButton);
      expect(
        find.descendant(of: apple, matching: find.byType(GestureDetector)),
        findsNothing,
      );
      await tester.ensureVisible(apple);
      await AppHarness.settle(tester);
      await tester.tap(apple, warnIfMissed: false);
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.login);
      expectLoneDisabledApple(LoginScreen);
      expect(find.byType(VelvetSnack), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(fb.loginCalls, equals(0));

      // The sign-up link is the last thing on the screen: still reachable.
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('login_signup')),
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.registerRole);
      expect(find.byKey(const ValueKey<String>('role_client')), findsOneWidget);
      expect(find.byType(SocialSignInButton), findsNothing);
      expect(find.byType(OrDivider), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
