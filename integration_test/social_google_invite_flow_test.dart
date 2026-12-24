// Phase 676 (D7) — E2E: an invited staff member accepts the invite with
// Google instead of a password.
//
// invite link → phone proven by SMS → «Продовжити з Google» → chosen card
// (password block gone, names pre-filled) → consent → accept. The accept body
// carries `socialTicket` and NO password. A Google account that is already in
// use never turns into a session here.
//
// M690: a Gmail invite lands with that email managed; without adoption the
// envelope email is not a confirmed one and the row reads «Додати».
//
// NO PATROL FLOW: the provider sheet is faked; the invite App Link has its own
// patrol coverage (booking_review_app_link / staff invite flows).
import 'package:beautica_mobile/core/network/refresh_dio_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/accept_invite_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/fakes/fake_secure_storage.dart';
import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

const String _kToken = 'invite-token-e2e';

Future<void> _fill(WidgetTester tester, String key, String value) async {
  final Finder f = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(f);
  await tester.enterText(f, value);
  await tester.pump();
}

/// Link → phone step → SMS code → the details step.
Future<void> _toDetails(WidgetTester tester, GoRouter router) async {
  router.go('${RouteNames.acceptInvite}?token=$_kToken');
  await AppHarness.settle(tester);
  expect(find.byType(AcceptInviteScreen), findsOneWidget);
  await _fill(tester, 'invite_phone', '0663334455');
  await tester.tap(find.byKey(const ValueKey<String>('invite_send_code')));
  await AppHarness.settle(tester);
  await _fill(tester, 'phone_code_input', '123456');
  await tester.tap(find.byKey(const ValueKey<String>('phone_code_submit')));
  await AppHarness.settle(tester);
}

/// Accepts the invite with Google, from a cold boot.
Future<GoRouter> _acceptWithGoogle(WidgetTester tester, FakeBackend fb) async {
  final GoRouter router = await AppHarness.bootWithGoogle(
    tester,
    fb,
    FakeSocialSignInService()..enqueue(googleCredential('google-id-token')),
  );
  await _toDetails(tester, router);
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('invite-google')),
  );
  await tester.pumpAndSettle();
  await _fill(tester, 'invite_last_name', 'Адміністратор');
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('invite_terms_checkbox')),
  );
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('invite_accept')),
  );
  await AppHarness.settle(tester);
  expect(fb.acceptInviteCalls, 1);
  return router;
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'accepting an invite with Google sends the socialTicket and no password',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonAdmin;
        final sheet = FakeSocialSignInService()
          ..enqueue(googleCredential('google-id-token'));
        final GoRouter router = await AppHarness.bootWithGoogle(
          tester,
          fb,
          sheet,
        );
        await _toDetails(tester, router);

        await AppHarness.tapVisible(
          tester,
          find.byKey(const ValueKey<String>('invite-google')),
        );
        await tester.pumpAndSettle();

        expect(fb.socialGoogleCalls, 1);
        expect(
          find.byKey(const ValueKey<String>('invite-google-chosen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('invite_password')),
          findsNothing,
          reason: 'the Google card replaces the password block',
        );

        await _fill(tester, 'invite_last_name', 'Адміністратор');
        await AppHarness.tapVisible(
          tester,
          find.byKey(const ValueKey<String>('invite_terms_checkbox')),
        );
        await AppHarness.tapVisible(
          tester,
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await AppHarness.settle(tester);

        expect(fb.acceptInviteCalls, 1);
        final Map<String, dynamic> sent = fb.lastAcceptInviteBody!;
        expect(sent['token'], _kToken);
        expect(sent['socialTicket'], FakeBackend.kFakeSocialTicket);
        expect(sent['registrationTicket'], FakeBackend.kFakeTicket);
        expect(sent.containsKey('password'), isFalse);
        expect(sent['firstName'], 'Олена', reason: 'pre-filled from Google');
        expect(find.byType(AcceptInviteScreen), findsNothing);
      });
    },
  );

  testWidgets(
    'a Google account already in use shows the «already used» message and '
    'keeps the password path — no session, no accept',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()
          ..currentRole = UserRole.salonAdmin
          ..socialGoogleOutcomes.replaceRange(0, 1, <String>['SIGNED_IN']);
        final sheet = FakeSocialSignInService()
          ..enqueue(googleCredential('google-id-token'));
        final FakeSecureStorage storage = FakeSecureStorage();
        final GoRouter router = await AppHarness.boot(
          tester,
          fb,
          storage: storage,
          extraOverrides: <Object>[
            ...AppHarness.googleOverrides(sheet),
            // M688 (D7): the revoke goes through the interceptor-free client.
            refreshDioProvider.overrideWithValue(fb.dio),
          ],
        );
        await _toDetails(tester, router);
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );

        await AppHarness.tapVisible(
          tester,
          find.byKey(const ValueKey<String>('invite-google')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(l10n.socialInviteAccountInUse('Google')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('invite_password')),
          findsOneWidget,
        );
        expect(fb.acceptInviteCalls, 0);
        expect(find.byType(AcceptInviteScreen), findsOneWidget);
        expect(sheet.signOutCalls, 1, reason: 'the provider state is cleared');
        // M688 (M-S1): the issued session is revoked once, never stored.
        expect(fb.logoutRequests, hasLength(1));
        expect(
          fb.logoutRequests.single.body['refreshToken'],
          'fake-refresh-token',
        );
        expect(
          fb.logoutRequests.single.authorization,
          'Bearer fake-access-token',
        );
        expect(await storage.readRefreshToken(), isNull);
      });
    },
  );

  for (final bool adopted in <bool>[true, false]) {
    testWidgets(
      adopted
          ? 'M690: invite with a Gmail → the «Email» row shows it, managed'
          : 'M690: an envelope email without emailVerified still reads «Додати»',
      (tester) async {
        await mockNetworkImagesFor(() async {
          final fb = FakeBackend()
            ..currentRole = UserRole.salonAdmin
            ..meHasPassword = false
            ..linkEmailOutcome = adopted ? 'ADOPTED' : null;
          final GoRouter router = await _acceptWithGoogle(tester, fb);

          router.go(RouteNames.settingsSignInMethods);
          await AppHarness.settle(tester);
          AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);
          const Key emailRow = Key('row-notification-email');
          await AppHarness.pumpUntilFound(tester, find.byKey(emailRow));
          final SettingsRow row = tester.widget<SettingsRow>(
            find.byKey(emailRow),
          );
          final AppLocalizations l10n = AppLocalizations.of(
            tester.element(find.byKey(emailRow)),
          );

          expect(
            row.value,
            adopted ? fb.linkAdoptedEmail : l10n.emailPromptAdd,
          );
          expect(row.showChevron, !adopted);
        });
      },
    );
  }
}
