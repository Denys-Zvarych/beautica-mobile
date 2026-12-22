// Phase 677 (D3, DEV-2, AUTH-107) — E2E: a Google-only account creates a
// password.
//
//   Account → «Вхід і безпека» → the password row offers «Створити» (and
//   «Відключити» is disabled: the last method) → code → «Створіть пароль» →
//   POST /auth/reset-password revokes every session, so the app signs the user
//   out (forced logout, AUTH-13) → sign in again → the section now shows
//   «Пароль · Встановлено» and «Відключити» is ENABLED (confirmation opens).
//
// The re-login step is part of the accepted acceptance (ruling DEV-2): the
// create-password flow returns no token pair.
//
// M678 (AUTH-D33, MS-Q2): an Apple-only no-password account on ANDROID that
// hits a step-up (linking Google) gets the info line + «Створити пароль» — never
// an Apple flow — and the button opens the same create-password code flow.
//
// NO PATROL FLOW: no native surface (the Google picker is faked).

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/sign_in_methods_flow_support.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();

Finder _passwordValue(String text) => find.descendant(
  of: find.byKey(kSignInPasswordRow),
  matching: find.text(text),
);

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'Google-only → «Створити пароль» → code → password → forced logout → '
    'sign back in → «Пароль · Встановлено», «Відключити» enabled',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.independentMaster
        ..meHasPassword = false
        ..seedIdentity('GOOGLE');
      final sheet = FakeSocialSignInService();
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      await openSignInSecurity(tester, router);

      // ── Before: no password, the only method cannot be disconnected ──────
      expect(_passwordValue(_l10n.signInMethodsPasswordCreate), findsOneWidget);
      expect(find.textContaining('єдиний спосіб входу'), findsNothing);
      expect(
        tester.widget<SettingsRow>(find.byKey(kSignInGoogleUnlink)).enabled,
        isFalse,
      );

      // ── Create: the code is sent first, then the CREATE variant opens ────
      await AppHarness.tapVisible(tester, find.byKey(kSignInPasswordRow));
      await AppHarness.settle(tester);
      expect(fb.requestChangePasswordOtpCalls, 1);
      expect(
        AppHarness.location(router),
        RouteNames.changePasswordCreate,
        reason: 'D3: the same route with the create flag',
      );
      expect(find.text(_l10n.resetOtpHeadlineCreate), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('reset_otp_code_input')),
        '654321',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('reset_otp_submit')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.resetPassword);
      expect(find.text(_l10n.resetPasswordHeadlineCreate), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('reset_password')),
        'Br@ndNewPass1',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('reset_confirm')),
        'Br@ndNewPass1',
      );
      await tester.pump();
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset_submit')),
      );
      await AppHarness.settle(tester);

      // ── DEV-2: the reset revoked every session → signed out ──────────────
      expect(fb.resetPasswordCalls, 1);
      expect(fb.lastResetPasswordNewPassword, 'Br@ndNewPass1');
      expect(fb.logoutCalls, 1);
      AppHarness.expectLocation(router, RouteNames.login);

      // ── Sign back in: the account now has a password ─────────────────────
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      await openSignInSecurity(tester, router);

      expect(_passwordValue(_l10n.signInMethodsPasswordSet), findsOneWidget);
      expect(_passwordValue(_l10n.signInMethodsPasswordCreate), findsNothing);
      await AppHarness.tapVisible(tester, find.byKey(kSignInGoogleUnlink));
      await AppHarness.settle(tester);
      expect(
        find.byKey(const ValueKey<String>('unlink_confirm_sheet')),
        findsOneWidget,
        reason: '«Відключити» is enabled once a password exists',
      );
    },
  );
  testWidgets(
    'Android Apple-only, no password: the link step-up offers only «Створити '
    'пароль» (no Apple flow) and opens the create-password code flow',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.independentMaster
        ..meHasPassword = false
        ..seedIdentity('APPLE', maskedEmail: 'a***@privaterelay.appleid.com');
      final sheet = FakeSocialSignInService();
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      await openSignInSecurity(tester, router);

      // Linking Google is the step-up trigger; the Apple row is unlink-only.
      await AppHarness.tapVisible(tester, find.byKey(kSignInGoogleLink));
      await AppHarness.settle(tester);

      expect(
        find.text(_l10n.reauthApplePasswordNeeded),
        findsOneWidget,
        reason: 'the Apple-only info line',
      );
      expect(find.byKey(const Key('reauth-apple')), findsNothing);
      expect(find.byKey(const Key('reauth-google')), findsNothing);
      expect(fb.identityLinkBodies, isEmpty, reason: 'nothing linked');

      await tester.tap(find.byKey(const Key('step_up_create_password')));
      await AppHarness.settle(tester);
      expect(fb.requestChangePasswordOtpCalls, 1);
      expect(AppHarness.location(router), RouteNames.changePasswordCreate);
      expect(find.text(_l10n.resetOtpHeadlineCreate), findsOneWidget);
      expect(fb.identityLinkBodies, isEmpty);
      expect(fb.identityUnlinkCalls, isEmpty);
    },
  );
}
