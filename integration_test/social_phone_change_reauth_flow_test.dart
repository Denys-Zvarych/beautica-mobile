// Phase 677 (D4, D5, R-MS12, AUTH-108) — E2E: a Google-only account changes its
// phone by confirming through Google instead of a password.
//
//   CLIENT (no password, Google linked) → settings hub → «Контакти» → a new
//   phone → Save → SMS code (NO current-password field) → submit → the step-up
//   sheet in GOOGLE mode → «Підтвердити через Google» → the verify call carries
//   `reauthToken` (and no `currentPassword`) → home with the new phone.
//
// Timing (R-MS12): Google `authenticate()` runs AT SUBMIT of the step-up sheet,
// i.e. AFTER the SMS code was entered — never when the code screen opens.
//
// NO PATROL FLOW: the Google picker is faked (manual release check).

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

  testWidgets(
    'Google-only phone change: code → Google confirm at submit → verify '
    'carries reauthToken, no password',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..meHasPassword = false
        ..seedIdentity('GOOGLE')
        ..clientPhone = '+380 50 000 00 00';
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('google-reauth-phone'));
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await AppHarness.settle(tester);

      await tester.tap(find.byKey(const Key('btn-menu-client')));
      await AppHarness.settle(tester);
      await tester.tap(find.byKey(const Key('row-contacts')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.clientEditContacts);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('field-phone')),
          matching: find.byType(TextField),
        ),
        '+380 67 111 22 33',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('btn-save-contacts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-save-contacts')));

      // ── The SMS code step: no password field for a no-password account ───
      final Finder codeInput = find.byKey(
        const ValueKey<String>('phone_code_input'),
      );
      await AppHarness.pumpUntilFound(tester, codeInput);
      expect(fb.userPhoneSendCalls, <String>['+380671112233']);
      expect(
        find.byKey(const ValueKey<String>('phone_code_current_password')),
        findsNothing,
        reason: 'confirmation goes through Google, not a typed password',
      );
      expect(sheet.authenticateCalls, 0, reason: 'never at screen open');

      await tester.enterText(codeInput, '123456');
      await tester.pump();
      await AppHarness.tapVisible(
        tester,
        find.byKey(const ValueKey<String>('phone_code_submit')),
      );
      // The submit button keeps its spinner while the sheet is open, so the
      // tree never settles: wait for the sheet itself.
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('reauth-google')),
      );

      // ── The step-up sheet in Google mode; still no Google call ───────────
      expect(
        find.byKey(const ValueKey<String>('reauth-google')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('step_up_password')),
        findsNothing,
      );
      expect(sheet.authenticateCalls, 0, reason: 'AT SUBMIT of the sheet');
      expect(fb.userPhoneVerifyBodies, isEmpty, reason: 'nothing written yet');

      // .hitTestable() waits for the sheet slide-in (tapVisible/settle can't
      // be used: the submit spinner never settles).
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('reauth-google')).hitTestable(),
      );
      await tester.tap(find.byKey(const ValueKey<String>('reauth-google')));
      await AppHarness.settle(tester);

      expect(sheet.authenticateCalls, 1);
      expect(fb.userPhoneVerifyBodies, hasLength(1));
      final Map<String, dynamic> body = fb.userPhoneVerifyBodies.single;
      expect(body['phone'], '+380671112233');
      expect(body['code'], '123456');
      expect(body['currentPassword'], isNull);
      final Map<String, dynamic> reauth =
          body['reauthToken'] as Map<String, dynamic>;
      expect(reauth['provider'], 'GOOGLE');
      expect(reauth['token'], 'google-reauth-phone');

      AppHarness.expectLocation(router, RouteNames.clientHome);
      expect(fb.clientPhone, '+380671112233');
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
