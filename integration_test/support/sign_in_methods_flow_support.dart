// Phase 677 — shared helpers for the «Вхід і безпека» E2E flows (one home, so
// no flow grows a private copy — REUSE-FIRST).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/routing/route_names.dart';

import 'app_harness.dart';

/// Rows of the section (the keys the production widgets define).
const Key kSignInGoogleLink = Key('signin-methods-google-link');
const Key kSignInGoogleUnlink = Key('signin-methods-google-unlink');
const Key kSignInPasswordRow = Key('signin-methods-password');

/// The step-up sheet's password field and submit.
const ValueKey<String> kStepUpPassword = ValueKey<String>('step_up_password');
const ValueKey<String> kStepUpSubmit = ValueKey<String>('reauth-submit');

/// Master menu → Account → «Вхід і безпека», for a session that is ALREADY
/// signed in as an INDEPENDENT_MASTER.
Future<void> openSignInSecurity(WidgetTester tester, GoRouter router) async {
  await tester.tap(find.byKey(const Key('btn-menu-master')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('row-account')));
  await tester.pumpAndSettle();
  AppHarness.expectLocation(router, RouteNames.settings);
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('row-sign-in-security')),
  );
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
}

/// Types [password] into the step-up sheet and submits it.
Future<void> submitStepUpPassword(WidgetTester tester, String password) async {
  await tester.enterText(find.byKey(kStepUpPassword), password);
  await tester.pump();
  await tester.tap(find.byKey(kStepUpSubmit));
}

/// M679 — from a settings hub that is ALREADY on screen (any role): hub →
/// «Акаунт» → «Вхід і безпека» (which hosts the «Контакти» group).
Future<void> openSignInSecurityFromHub(
  WidgetTester tester,
  GoRouter router,
) async {
  await AppHarness.tapVisible(tester, find.byKey(const Key('row-account')));
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.settings);
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('row-sign-in-security')),
  );
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
}

/// M679 — «Контакти» → phone row → the «new number» sheet: types [typed] and
/// taps «Змінити номер» (sends the SMS code and opens the code step).
Future<void> startPhoneChange(WidgetTester tester, String typed) async {
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('row-contact-phone')),
  );
  await AppHarness.settle(tester);
  await tester.enterText(find.byKey(const Key('field-phone')), typed);
  await tester.pump();
  await tester.tap(find.byKey(const Key('btn-phone-change-submit')));
}
