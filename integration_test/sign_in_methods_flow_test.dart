// Phase 677 — E2E: «Вхід і безпека» (the sign-in methods section).
//
//   1. PASSWORD ACCOUNT: Account → «Вхід і безпека» → «Підключити» Google →
//      step-up sheet (password) → a WRONG password keeps the sheet open → the
//      right one links (the Google token is fetched AT SUBMIT) → the row flips
//      to «Відключити» → the unlink confirmation (Cancel changes nothing) →
//      confirm → step-up → unlinked, `disconnect()` recorded, row back to
//      «Підключити».
//   2. GOOGLE-ONLY ACCOUNT (no password, one identity): «Відключити» is
//      disabled (no note) and opens nothing; the password row
//      offers «Створити».
//
// The Google account picker is the scripted [FakeSocialSignInService]; the
// backend is the fake (`FakeBackend` identities routes). NO PATROL FLOW: no
// native surface is crossed (the picker is faked, manual release check).
//
// All taps are key-based; copy assertions read the generated l10n.

import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';
import 'support/sign_in_methods_flow_support.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();

const Key _google = kSignInGoogleLink;
const Key _googleUnlink = kSignInGoogleUnlink;
const Key _password = kStepUpPassword;

Future<GoRouter> _boot(
  WidgetTester tester,
  FakeBackend fb,
  FakeSocialSignInService sheet,
) async {
  final GoRouter router = await AppHarness.bootWithGoogle(tester, fb, sheet);
  await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
  await openSignInSecurity(tester, router);
  return router;
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'password account: link Google (wrong password retried) → unlink with '
    'confirmation + step-up → disconnect recorded',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.independentMaster;
      final sheet = FakeSocialSignInService()
        ..enqueue(googleCredential('google-link-1'))
        ..enqueue(googleCredential('google-link-2'));
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet,
      );
      // M688 (M-Q8): Apple off → the disabled button on login; role choice
      // has no provider button (M691).
      const Key appleSoon = ValueKey<String>('social_apple_soon');
      expect(find.byKey(appleSoon), findsOneWidget);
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

      expect(find.byKey(_google), findsOneWidget);
      expect(find.byKey(_googleUnlink), findsNothing);
      expect(
        find.byKey(const Key('signin-methods-apple')),
        findsOneWidget,
        reason: 'Apple is shown but disabled («Незабаром»)',
      );
      expect(fb.identitiesListCalls, greaterThan(0));

      // ── Link: the sheet opens in PASSWORD mode and does NOT call Google ──
      await AppHarness.tapVisible(tester, find.byKey(_google));
      await AppHarness.settle(tester);
      expect(find.byKey(_password), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('reauth-google')),
        findsNothing,
        reason: 'a password account never gets Google step-up',
      );
      expect(sheet.authenticateCalls, 0, reason: 'AT SUBMIT, not at open');

      // A wrong password: the sheet stays open and says so; nothing linked.
      await submitStepUpPassword(tester, 'WrongPass1');
      await AppHarness.settle(tester);
      expect(find.byKey(_password), findsOneWidget);
      expect(find.text(_l10n.errCurrentPasswordInvalid), findsOneWidget);
      expect(fb.identityLinkBodies, isEmpty);

      // The right one links.
      await submitStepUpPassword(tester, FakeBackend.kCurrentPassword);
      await AppHarness.pumpUntilFound(
        tester,
        find.text(_l10n.signInLinkedSnack(_l10n.socialProviderGoogle)),
      );
      expect(fb.identityLinkBodies, hasLength(1));
      expect(fb.identityLinkBodies.single['idToken'], 'google-link-2');
      expect(
        fb.identityLinkBodies.single['currentPassword'],
        FakeBackend.kCurrentPassword,
      );
      expect(sheet.authenticateCalls, 2, reason: 'one fresh token per submit');
      await pumpPastVelvetSnack(tester);
      expect(find.byKey(_googleUnlink), findsOneWidget);
      expect(find.byKey(_google), findsNothing);

      // ── Unlink: Cancel on the confirmation changes nothing ───────────────
      await AppHarness.tapVisible(tester, find.byKey(_googleUnlink));
      await AppHarness.settle(tester);
      expect(
        find.byKey(const ValueKey<String>('unlink_confirm_sheet')),
        findsOneWidget,
      );
      expect(
        find.text(_l10n.signInUnlinkSubtitle('Google', 'o***@gmail.com')),
        findsOneWidget,
        reason: 'the masked address shows ONLY in the confirmation',
      );
      await tester.tap(find.byKey(const ValueKey<String>('unlink_cancel')));
      await AppHarness.settle(tester);
      expect(fb.identityUnlinkCalls, isEmpty);
      expect(find.byKey(_googleUnlink), findsOneWidget);

      // ── Confirm → step-up → unlinked ─────────────────────────────────────
      await AppHarness.tapVisible(tester, find.byKey(_googleUnlink));
      await AppHarness.settle(tester);
      await tester.tap(find.byKey(const Key('unlink-confirm')));
      await AppHarness.settle(tester);
      expect(find.byKey(_password), findsOneWidget, reason: 'step-up follows');
      expect(fb.identityUnlinkCalls, isEmpty, reason: 'no call before proof');
      await submitStepUpPassword(tester, FakeBackend.kCurrentPassword);
      await AppHarness.pumpUntilFound(
        tester,
        find.text(_l10n.signInUnlinkedSnack('Google')),
      );
      expect(fb.identityUnlinkCalls, hasLength(1));
      expect(fb.identityUnlinkCalls.single.$1, 'GOOGLE');
      expect(
        fb.identityUnlinkCalls.single.$2['currentPassword'],
        FakeBackend.kCurrentPassword,
      );
      expect(
        sheet.events.where((String e) => e == 'disconnect'),
        hasLength(1),
        reason: 'AUTH-112: the device sign-in state is cleared once',
      );
      await pumpPastVelvetSnack(tester);
      expect(find.byKey(_google), findsOneWidget);
      expect(find.byKey(_googleUnlink), findsNothing);
    },
  );

  testWidgets('Google-only account: «Відключити» is disabled, shows no '
      'note, opens nothing, and the password row offers «Створити»', (
    tester,
  ) async {
    final fb = FakeBackend()
      ..currentRole = UserRole.independentMaster
      ..meHasPassword = false
      ..seedIdentity('GOOGLE');
    final sheet = FakeSocialSignInService();
    await _boot(tester, fb, sheet);

    expect(find.byKey(_googleUnlink), findsOneWidget);
    expect(find.textContaining('єдиний спосіб входу'), findsNothing);
    expect(
      tester.widget<SettingsRow>(find.byKey(_googleUnlink)).enabled,
      isFalse,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('signin-methods-password')),
        matching: find.text(_l10n.signInMethodsPasswordCreate),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(_googleUnlink), warnIfMissed: false);
    await AppHarness.settle(tester);
    expect(
      find.byKey(const ValueKey<String>('unlink_confirm_sheet')),
      findsNothing,
      reason: 'the disabled row opens no confirmation',
    );
    expect(fb.identityUnlinkCalls, isEmpty);
    expect(sheet.authenticateCalls, 0);
  });

  testWidgets('a stale list: the unlink answers 409 LAST_SIGN_IN_METHOD → the '
      'row reloads disabled, the identity stays', (tester) async {
    final fb = FakeBackend()
      ..currentRole = UserRole.independentMaster
      ..seedIdentity('GOOGLE');
    final sheet = FakeSocialSignInService();
    await _boot(tester, fb, sheet);
    await AppHarness.pumpUntilFound(tester, find.byKey(_googleUnlink));
    expect(
      tester.widget<SettingsRow>(find.byKey(_googleUnlink)).enabled,
      isTrue,
    );

    // Another device removed the password meanwhile.
    fb.unlinkAnswersLastMethod = true;
    await AppHarness.tapVisible(tester, find.byKey(_googleUnlink));
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('unlink-confirm')));
    await AppHarness.settle(tester);
    await submitStepUpPassword(tester, FakeBackend.kCurrentPassword);
    await AppHarness.settle(tester);

    // Refused before the route: the fake records accepted unlinks only.
    expect(fb.identityUnlinkCalls, isEmpty);
    expect(fb.linkedIdentities, hasLength(1));
    expect(
      tester.widget<SettingsRow>(find.byKey(_googleUnlink)).enabled,
      isFalse,
    );
    expect(sheet.events, isNot(contains('disconnect')));
  });

  testWidgets('the tenth wrong password ends the session → sign-in and the '
      '«too many attempts» notice (AUTH-143)', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.independentMaster;
    final GoRouter router = await _boot(tester, fb, FakeSocialSignInService());
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byKey(_google)),
    );
    // The backend answers the tenth like the other nine, then the session is
    // dead: `me()` is 401 and (as `RefreshInterceptor` does) it signs out.
    int refusals = 0;
    fb.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (RequestOptions o, RequestInterceptorHandler h) async {
          if (o.method == 'POST' &&
              o.path.endsWith('/users/me/identities/google')) {
            refusals++;
          }
          if (refusals < 10 ||
              o.method != 'GET' ||
              !o.path.endsWith('/users/me')) {
            return h.next(o);
          }
          await container.read(authProvider.notifier).logoutForced();
          h.reject(
            DioException(
              requestOptions: o,
              type: DioExceptionType.badResponse,
              response: Response<void>(requestOptions: o, statusCode: 401),
            ),
            true,
          );
        },
      ),
    );

    await AppHarness.tapVisible(tester, find.byKey(_google));
    await AppHarness.settle(tester);
    for (int i = 0; i < 9; i++) {
      await submitStepUpPassword(tester, 'WrongPass1');
      await AppHarness.settle(tester);
    }
    expect(find.byKey(_password), findsOneWidget, reason: 'nine: still open');
    expect(find.text(_l10n.reauthTooManyAttempts), findsNothing);

    await submitStepUpPassword(tester, 'WrongPass1');
    await AppHarness.pumpUntilFound(
      tester,
      find.text(_l10n.reauthTooManyAttempts),
    );
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('login_email')),
    );
    await pumpPastVelvetSnack(tester);
    AppHarness.expectLocation(router, RouteNames.login);
    expect(find.byKey(_password), findsNothing);
  });
}
