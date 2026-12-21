// Phase 679 (R-a, R-c, R-e, D3, AUTH-44, AUTH-50, AUTH-126) — E2E: the account
// contacts live in «Вхід і безпека» → «Контакти» for EVERY role.
//
// One pass per role (CLIENT, INDEPENDENT_MASTER, SALON_OWNER, SALON_ADMIN,
// SALON_MASTER), through the REAL router and the fake backend:
//
//   settings hub (no «Контакти» row, no email card) → «Акаунт» → «Вхід і
//   безпека» → «Контакти» (phone row, «Email» row reading «Додати», caption)
//   → phone row → new number → SMS code + current password → the phone row
//   shows the new number and the screen stays on «Вхід і безпека»
//   → email row → «Email для сповіщень» screen → address → code + wrong then
//   right current password → the «Email» row shows the confirmed address.
//
// The CLIENT Google step-up for a no-password phone change is
// `social_phone_change_reauth_flow_test.dart`; the last test here covers the
// same Google-only step-up for a staff role (INDEPENDENT_MASTER), entered from
// «Вхід і безпека» → «Контакти». The Instagram move is
// `master_settings_instagram_flow_test.dart`. Copy is asserted through the
// l10n bundle, never re-typed.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/ua_phone_input_formatter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/sign_in_methods_flow_support.dart';

AppLocalizations get _l10n => lookupAppLocalizations(const Locale('uk'));

const Key _kPhoneRow = Key('row-contact-phone');
const Key _kEmailRow = Key('row-notification-email');
const Key _kCaption = Key('contacts-caption');

const String _kNewPhone = '+380671112233';
const String _kNewEmail = 'olena@beautica.ua';

Finder _key(String k) => find.byKey(ValueKey<String>(k));

/// Where each role's settings hub lives (the SAME `SettingsHubScreen` /
/// `ClientSettingsHubScreen` widgets the burger / tune icons open).
String _hubRoute(UserRole role) => switch (role) {
  UserRole.client => RouteNames.clientMenu,
  UserRole.independentMaster => RouteNames.masterMenu,
  UserRole.salonOwner => RouteNames.ownerSettings,
  UserRole.salonAdmin => RouteNames.adminSettings,
  UserRole.salonMaster => RouteNames.salonMasterSettings,
};

Future<void> _enter(WidgetTester tester, Finder f, String text) async {
  await AppHarness.pumpUntilFound(tester, f);
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

Future<void> _submitCode(
  WidgetTester tester, {
  required String password,
}) async {
  await _enter(tester, _key('phone_code_input'), '123456');
  await _enter(tester, _key('phone_code_current_password'), password);
  await AppHarness.tapVisible(tester, _key('phone_code_submit'));
  await AppHarness.settle(tester);
}

String? _rowValue(WidgetTester tester, Key key) =>
    tester.widget<SettingsRow>(find.byKey(key)).value;

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  for (final UserRole role in UserRole.values) {
    testWidgets(
      '${role.name}: hub has no contacts entries → «Вхід і безпека» → '
      '«Контакти»: phone change, then email add → the confirmed «Email» row',
      (tester) async {
        await mockNetworkImagesFor(() async {
          final FakeBackend fb = FakeBackend(checkCurrentPassword: true)
            ..currentRole = role
            ..mePhoneVerified = true
            ..meEmailVerified = false;
          final GoRouter router = await AppHarness.boot(tester, fb);
          await AppHarness.loginAs(tester, fb, role);
          await AppHarness.settle(tester);

          // ── Hub: the contacts entries are gone (R-a) ────────────────────
          router.go(_hubRoute(role));
          await AppHarness.settle(tester);
          AppHarness.expectLocation(router, _hubRoute(role));
          expect(find.byKey(const Key('row-contacts')), findsNothing);
          expect(find.byKey(_kEmailRow), findsNothing);

          // ── «Вхід і безпека» → «Контакти» group ─────────────────────────
          await openSignInSecurityFromHub(tester, router);
          expect(find.byKey(_kPhoneRow), findsOneWidget);
          expect(find.byKey(_kEmailRow), findsOneWidget);
          expect(find.byKey(_kCaption), findsOneWidget);
          expect(
            tester.widget<Text>(find.byKey(_kCaption)).data,
            _l10n.settingsContactsCaption,
          );
          expect(
            tester.widget<SettingsRow>(find.byKey(_kEmailRow)).label,
            _l10n.settingsContactsEmailLabel,
            reason: 'R-e — the row label is the plain «Email»',
          );
          expect(_rowValue(tester, _kEmailRow), _l10n.emailPromptAdd);

          // ── Phone change from the «Контакти» group (AUTH-44, AUTH-D19) ──
          final int patchesBefore = fb.patchMeCalls;
          await startPhoneChange(tester, '+380 67 111 22 33');
          await AppHarness.pumpUntilFound(
            tester,
            _key('phone_code_current_password'),
          );
          expect(fb.userPhoneSendCalls, <String>[_kNewPhone]);
          expect(fb.userPhoneVerifyBodies, isEmpty, reason: 'nothing written');
          await _submitCode(tester, password: FakeBackend.kCurrentPassword);

          expect(fb.userPhoneVerifyBodies, hasLength(1));
          expect(fb.userPhoneVerifyBodies.single['phone'], _kNewPhone);
          expect(fb.patchMeCalls, patchesBefore, reason: 'no PATCH /users/me');
          AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
          expect(
            _rowValue(tester, _kPhoneRow),
            UaPhoneInputFormatter.display(_kNewPhone),
            reason: 'the phone row shows the confirmed number',
          );

          // ── Email add from the «Контакти» group (AUTH-50) ───────────────
          await AppHarness.tapVisible(tester, find.byKey(_kEmailRow));
          await AppHarness.settle(tester);
          AppHarness.expectLocation(router, RouteNames.notificationEmail);
          await _enter(
            tester,
            find.byKey(const Key('field-notification-email')),
            _kNewEmail,
          );
          await AppHarness.tapVisible(
            tester,
            find.byKey(const Key('btn-email-send-code')),
          );
          await AppHarness.settle(tester);
          expect(fb.notificationEmailRequestCalls, <String>[_kNewEmail]);
          await AppHarness.pumpUntilFound(
            tester,
            _key('phone_code_current_password'),
          );

          // A wrong current password is refused and nothing is confirmed.
          await _submitCode(tester, password: 'wrong-password');
          expect(find.text(_l10n.errCurrentPasswordInvalid), findsOneWidget);
          expect(fb.meEmailVerified, isFalse);

          await _submitCode(tester, password: FakeBackend.kCurrentPassword);
          await AppHarness.pumpUntilFound(tester, find.byKey(_kEmailRow));
          await AppHarness.settle(tester);

          AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
          expect(fb.meEmailVerified, isTrue);
          expect(fb.notificationEmailVerifyBodies.last['email'], _kNewEmail);
          expect(
            _rowValue(tester, _kEmailRow),
            _kNewEmail,
            reason: 'the «Email» row shows the confirmed address',
          );
        });
      },
      timeout: const Timeout(Duration(seconds: 120)),
    );
  }

  testWidgets(
    'independentMaster, Google-only (no password): «Вхід і безпека» → '
    '«Контакти» phone change → code (no password field) → Google confirm → '
    'verify carries reauthToken, no currentPassword',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend()
          ..currentRole = UserRole.independentMaster
          ..meHasPassword = false
          ..seedIdentity('GOOGLE')
          ..mePhoneVerified = true;
        final FakeSocialSignInService sheet = FakeSocialSignInService()
          ..enqueue(googleCredential('google-reauth-master-phone'));
        final GoRouter router = await AppHarness.bootWithGoogle(
          tester,
          fb,
          sheet,
        );
        await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
        await AppHarness.settle(tester);

        router.go(_hubRoute(UserRole.independentMaster));
        await AppHarness.settle(tester);
        await openSignInSecurityFromHub(tester, router);
        expect(find.byKey(_kPhoneRow), findsOneWidget);

        await startPhoneChange(tester, '+380 67 111 22 33');
        final Finder codeInput = _key('phone_code_input');
        await AppHarness.pumpUntilFound(tester, codeInput);
        expect(fb.userPhoneSendCalls, <String>[_kNewPhone]);
        expect(
          _key('phone_code_current_password'),
          findsNothing,
          reason: 'confirmation goes through Google, not a typed password',
        );
        expect(sheet.authenticateCalls, 0, reason: 'never at screen open');

        await tester.enterText(codeInput, '123456');
        await tester.pump();
        await AppHarness.tapVisible(tester, _key('phone_code_submit'));
        // The submit spinner never settles while the sheet is open: wait for
        // the sheet itself, then for it to be tappable (slide-in finished).
        await AppHarness.pumpUntilFound(tester, _key('reauth-google'));
        expect(_key('step_up_password'), findsNothing);
        expect(sheet.authenticateCalls, 0, reason: 'AT SUBMIT of the sheet');
        expect(fb.userPhoneVerifyBodies, isEmpty, reason: 'nothing written');
        await AppHarness.pumpUntilFound(
          tester,
          _key('reauth-google').hitTestable(),
        );
        await tester.tap(_key('reauth-google'));
        await AppHarness.settle(tester);

        expect(sheet.authenticateCalls, 1);
        expect(fb.userPhoneVerifyBodies, hasLength(1));
        final Map<String, dynamic> body = fb.userPhoneVerifyBodies.single;
        expect(body['phone'], _kNewPhone);
        expect(body['code'], '123456');
        expect(body['currentPassword'], isNull);
        final Map<String, dynamic> reauth =
            body['reauthToken'] as Map<String, dynamic>;
        expect(reauth['provider'], 'GOOGLE');
        expect(reauth['token'], 'google-reauth-master-phone');

        AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
        expect(
          _rowValue(tester, _kPhoneRow),
          UaPhoneInputFormatter.display(_kNewPhone),
          reason: 'the phone row shows the confirmed number',
        );
      });
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
