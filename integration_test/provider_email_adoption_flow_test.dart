// Phase 690 — E2E: the Google / Apple address IS the notifications email while
// that provider is linked (B689). The real app over the fake backend:
//
//   (a) Google sign-up with a Gmail → the «Email» row shows it, managed.
//   (b) an account with no email links Google → snack names it → managed.
//   (c) an account with its own email links Google → replaced, no sheet/dialog.
//   (d) UNCHANGED (Workspace) → plain snack, the own email stays, editable.
//   (e) managed row tap → snack, still on «Вхід і безпека».
//   (f) unlink Google → the own email is back, editable.
//   (g) Apple-managed, unlink Google (not the managing one) → still managed.
//   (h) another device links while the code screen is open → 409 → back.
//
// An Apple LINK has no integration row (MQA4-M3): widget level covers it.
// NO PATROL FLOW: the only native surface is the provider sheet, faked here.
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';
import 'support/sign_in_methods_flow_support.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();

const Key _emailRow = Key('row-notification-email');

const String _own = 'olena@salon.ua';
const String _gmail = 'olena.new@gmail.com';
const String _relay = 'abc123@privaterelay.appleid.com';

Finder _key(String k) => find.byKey(ValueKey<String>(k));

/// An account whose own confirmed notifications email is [_own].
FakeBackend _withOwnEmail() => FakeBackend()
  ..currentRole = UserRole.client
  ..meConfirmedEmail = _own
  ..meEmailVerified = true;

Future<void> _openSecurity(WidgetTester tester, GoRouter router) async {
  router.go(RouteNames.settingsSignInMethods);
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
  await AppHarness.pumpUntilFound(tester, find.byKey(_emailRow));
}

Future<GoRouter> _signedIn(
  WidgetTester tester,
  FakeBackend fb, {
  FakeSocialSignInService? sheet,
}) async {
  final GoRouter router = await AppHarness.bootWithGoogle(
    tester,
    fb,
    sheet ?? (FakeSocialSignInService()..enqueue(googleCredential('g-link'))),
  );
  await AppHarness.loginAs(tester, fb, UserRole.client);
  await _openSecurity(tester, router);
  return router;
}

void _expectRow(WidgetTester tester, String value, {required bool managed}) {
  final SettingsRow row = tester.widget<SettingsRow>(find.byKey(_emailRow));
  expect(row.value, value);
  expect(row.showChevron, !managed);
}

Future<void> _linkGoogle(WidgetTester tester) async {
  await AppHarness.tapVisible(tester, find.byKey(kSignInGoogleLink));
  await AppHarness.settle(tester);
  await submitStepUpPassword(tester, FakeBackend.kCurrentPassword);
  await AppHarness.pumpUntilFound(tester, find.byKey(kSignInGoogleUnlink));
  await AppHarness.settle(tester);
}

Future<void> _unlinkGoogle(WidgetTester tester) async {
  await AppHarness.tapVisible(tester, find.byKey(kSignInGoogleUnlink));
  await AppHarness.settle(tester);
  await tester.tap(_key('unlink-confirm'));
  await AppHarness.settle(tester);
  await submitStepUpPassword(tester, FakeBackend.kCurrentPassword);
  await AppHarness.pumpUntilFound(tester, find.byKey(kSignInGoogleLink));
  await AppHarness.settle(tester);
}

Future<void> _enter(WidgetTester tester, Finder f, String text) async {
  await AppHarness.pumpUntilFound(tester, f);
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String key) async {
  await AppHarness.tapVisible(tester, _key(key));
  await AppHarness.settle(tester);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    '(a) Google sign-up with a Gmail → the «Email» row shows it, managed',
    (tester) async {
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.client
        ..meHasPassword = false
        ..linkEmailOutcome = 'ADOPTED';
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        FakeSocialSignInService()..enqueue(googleCredential('g-signup')),
      );

      await AppHarness.tapLoginGoogle(tester);
      AppHarness.expectLocation(router, RouteNames.registerRole);
      await AppHarness.walkSocialClientToAddress(tester, router);
      await _tap(tester, 'address_skip');
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.done,
        description: 'social register → /done',
      );
      expect(fb.socialRegisterCalls, 1);

      await _openSecurity(tester, router);

      _expectRow(tester, _gmail, managed: true);
    },
  );

  testWidgets(
    '(b) no email yet: linking Google names the address in the snack and the '
    'row turns managed',
    (tester) async {
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.client
        ..meEmailVerified = false
        ..linkEmailOutcome = 'ADOPTED';
      await _signedIn(tester, fb);
      _expectRow(tester, _l10n.emailPromptAdd, managed: false);

      await _linkGoogle(tester);

      expectVelvetSnack(
        _l10n.signInLinkedEmailSnack(
          _l10n.socialProviderGoogle,
          FakeBackend.kLinkedGoogleMaskedEmail,
        ),
      );
      _expectRow(tester, _gmail, managed: true);
      await pumpPastVelvetSnack(tester);
    },
  );

  testWidgets(
    '(c) own email replaced by the Gmail on link, with no sheet or dialog',
    (tester) async {
      final FakeBackend fb = _withOwnEmail()..linkEmailOutcome = 'ADOPTED';
      await _signedIn(tester, fb);
      _expectRow(tester, _own, managed: false);

      await _linkGoogle(tester);

      _expectRow(tester, _gmail, managed: true);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      await pumpPastVelvetSnack(tester);
    },
  );

  testWidgets(
    '(d) UNCHANGED: the plain snack, the own email stays and is editable',
    (tester) async {
      final FakeBackend fb = _withOwnEmail()..linkEmailOutcome = 'UNCHANGED';
      await _signedIn(tester, fb);

      await _linkGoogle(tester);

      expectVelvetSnack(_l10n.signInLinkedSnack(_l10n.socialProviderGoogle));
      _expectRow(tester, _own, managed: false);
      await pumpPastVelvetSnack(tester);
    },
  );

  testWidgets('(e) managed row tap: the snack, still on «Вхід і безпека»', (
    tester,
  ) async {
    final FakeBackend fb = _withOwnEmail()
      ..seedIdentity('GOOGLE')
      ..adoptProviderEmail('GOOGLE', _gmail);
    final GoRouter router = await _signedIn(tester, fb);
    _expectRow(tester, _gmail, managed: true);

    await AppHarness.tapVisible(tester, find.byKey(_emailRow));
    await AppHarness.settle(tester);

    expectVelvetSnack(_l10n.emailManagedBySnack(_l10n.socialProviderGoogle));
    AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('(f) unlinking Google brings the own email back, editable', (
    tester,
  ) async {
    final FakeBackend fb = _withOwnEmail()
      ..seedIdentity('GOOGLE')
      ..adoptProviderEmail('GOOGLE', _gmail);
    final GoRouter router = await _signedIn(tester, fb);
    _expectRow(tester, _gmail, managed: true);

    await _unlinkGoogle(tester);
    await pumpPastVelvetSnack(tester);

    _expectRow(tester, _own, managed: false);
    await AppHarness.tapVisible(tester, find.byKey(_emailRow));
    await AppHarness.settle(tester);
    AppHarness.expectLocation(router, RouteNames.notificationEmail);
  });

  testWidgets(
    '(g) Apple manages: unlinking Google leaves the relay address, managed',
    (tester) async {
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.client
        ..seedIdentity('GOOGLE')
        ..seedIdentity('APPLE', maskedEmail: 'a***@privaterelay.appleid.com')
        ..adoptProviderEmail('APPLE', _relay);
      await _signedIn(tester, fb);
      _expectRow(tester, _relay, managed: true);

      await _unlinkGoogle(tester);

      expect(fb.identityUnlinkCalls, hasLength(1));
      _expectRow(tester, _relay, managed: true);
      await pumpPastVelvetSnack(tester);
    },
  );

  testWidgets(
    '(h) another device links while the code screen is open: verify answers '
    '409 → back on «Вхід і безпека» with the managed row',
    (tester) async {
      const String fresh = 'new@salon.ua';
      final FakeBackend fb = _withOwnEmail();
      final GoRouter router = await _signedIn(tester, fb);

      await AppHarness.tapVisible(tester, find.byKey(_emailRow));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.notificationEmail);
      await _enter(
        tester,
        find.byKey(const Key('field-notification-email')),
        fresh,
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('btn-email-send-code')),
      );
      await AppHarness.settle(tester);
      expect(fb.notificationEmailRequestCalls, <String>[fresh]);
      await AppHarness.pumpUntilFound(tester, _key('phone_code_input'));

      fb
        ..seedIdentity('GOOGLE')
        ..adoptProviderEmail('GOOGLE', _gmail);
      await _enter(tester, _key('phone_code_input'), '123456');
      await _enter(
        tester,
        _key('phone_code_current_password'),
        FakeBackend.kCurrentPassword,
      );
      await AppHarness.tapVisible(tester, _key('phone_code_submit'));
      await AppHarness.pumpUntilFound(tester, find.byKey(_emailRow));
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
      expectVelvetSnack(_l10n.emailManagedBySnack(_l10n.socialProviderGoogle));
      _expectRow(tester, _gmail, managed: true);
      expect(fb.notificationEmailVerifyBodies, isEmpty, reason: 'refused');
      await pumpPastVelvetSnack(tester);
    },
  );
}
