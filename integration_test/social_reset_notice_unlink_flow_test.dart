// Phase 677 (D11, DEV-3, AUTH-118) — E2E: the password-reset notice offers a
// one-tap «Це не я — відключити».
//
//   1. SIGNED OUT: a push tap (cold-start launch message) is DROPPED
//      (notifications.md § 10) — signing in lands on plain home: no unlink
//      confirmation, no step-up, the notice stays unread.
//   3. M678 (AUTH-118): TWO providers still linked → one action per provider on
//      the tile; the body tap opens «Вхід і безпека» with NO sheet; the Apple
//      action opens ITS unlink confirmation → password step-up → Apple unlinked
//      (Google stays). Reachable on Android once an Apple identity exists.
//   2. SIGNED IN: bell → feed → the SECURITY_PASSWORD_RESET notice (a provider
//      still linked) → tap → «Вхід і безпека» with the Google unlink
//      confirmation open → confirm → step-up (password) → unlinked. Nothing is
//      unlinked before confirmation AND proof.
//
// What is REAL: the Dio stack, the real feed + notification mapper + `routeFor`,
// the real router and sheets. FAKE: FirebaseMessaging and the Google service.
// NO PATROL FLOW: no native surface (tray delivery is a manual release check).

import 'dart:async';

import 'package:beautica_mobile/core/push/firebase_messaging_provider.dart';
import 'package:beautica_mobile/core/push/push_available_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../test/helpers/fakes/fake_secure_storage.dart';
import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';
import 'support/notification_flow_support.dart';
import 'support/sign_in_methods_flow_support.dart';

class _MockMessaging extends Mock implements FirebaseMessaging {}

final AppLocalizationsUk _l10n = AppLocalizationsUk();
const Key _clientBell = Key('home_hub_bell_button');
const ValueKey<String> _confirmSheet = ValueKey<String>('unlink_confirm_sheet');
const ValueKey<String> _confirmSheetApple = ValueKey<String>(
  'unlink_confirm_sheet_apple',
);

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'signed-out push tap is NOT replayed after sign-in; the in-app reset '
    'notice leads to the unlink confirmation → step-up → Google unlinked',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..seedIdentity('GOOGLE');
      final String id = fb.seedNotification(
        type: 'SECURITY_PASSWORD_RESET',
        targetKind: 'NONE',
        unlinkProviders: const <String>['GOOGLE'],
      );
      final _MockMessaging messaging = _MockMessaging();
      when(() => messaging.getInitialMessage()).thenAnswer(
        (_) async => RemoteMessage(
          data: <String, dynamic>{
            'v': '1',
            'notificationId': id,
            'type': 'SECURITY_PASSWORD_RESET',
            'targetKind': 'NONE',
          },
        ),
      );
      final StreamController<RemoteMessage> opened =
          StreamController<RemoteMessage>.broadcast();
      addTearDown(opened.close);
      final sheet = FakeSocialSignInService();

      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        storage: FakeSecureStorage(),
        mountPushTapDispatcher: true,
        extraOverrides: <Object>[
          pushAvailableProvider.overrideWith((_) async => true),
          firebaseMessagingProvider.overrideWithValue(messaging),
          firebaseOpenedAppMessagesProvider.overrideWithValue(
            () => opened.stream,
          ),
          ...AppHarness.googleOverrides(sheet),
        ],
      );

      // ── 1. Signed-out tap: dropped, never replayed after sign-in ─────────
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await AppHarness.settle(tester);
      expect(find.byKey(_clientBell), findsOneWidget, reason: 'plain home');
      expect(find.byKey(_confirmSheet), findsNothing);
      expect(find.byKey(kStepUpPassword), findsNothing);
      expect(fb.notificationMarkedReadIds, isEmpty);
      expect(fb.identityUnlinkCalls, isEmpty);

      // ── 2. In-app: the notice → the unlink confirmation ──────────────────
      await openFeed(tester, router, _clientBell);
      expect(notificationTile(id), findsOneWidget);
      await tester.tap(notificationTile(id));
      await AppHarness.pumpUntilFound(tester, find.byKey(_confirmSheet));
      await AppHarness.settle(tester);
      expect(
        AppHarness.location(router),
        startsWith(RouteNames.settingsSignInMethods),
      );
      expect(
        find.text(_l10n.signInUnlinkTitle(_l10n.socialProviderGoogle)),
        findsOneWidget,
      );
      expect(fb.identityUnlinkCalls, isEmpty, reason: 'no call unconfirmed');

      // Confirm → step-up: still nothing unlinked until the proof is sent.
      await tester.tap(find.byKey(const Key('unlink-confirm')));
      await AppHarness.settle(tester);
      expect(find.byKey(kStepUpPassword), findsOneWidget);
      expect(fb.identityUnlinkCalls, isEmpty, reason: 'no call before proof');

      await submitStepUpPassword(tester, FakeBackend.kCurrentPassword);
      await AppHarness.pumpUntilFound(
        tester,
        find.text(_l10n.signInUnlinkedSnack(_l10n.socialProviderGoogle)),
      );
      expect(fb.identityUnlinkCalls, hasLength(1));
      expect(fb.identityUnlinkCalls.single.$1, 'GOOGLE');
      await pumpPastVelvetSnack(tester);
      expect(find.byKey(kSignInGoogleLink), findsOneWidget);
      expect(find.byKey(kSignInGoogleUnlink), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
  testWidgets(
    'two providers linked: one action per provider, body tap opens no sheet, '
    'the Apple action → Apple unlink confirmation → step-up → only Apple unlinked',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..seedIdentity('GOOGLE')
        ..seedIdentity('APPLE', maskedEmail: 'a***@privaterelay.appleid.com');
      final String id = fb.seedNotification(
        type: 'SECURITY_PASSWORD_RESET',
        targetKind: 'NONE',
        unlinkProviders: const <String>['GOOGLE', 'APPLE'],
      );
      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        extraOverrides: AppHarness.googleOverrides(FakeSocialSignInService()),
      );
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await AppHarness.settle(tester);
      await openFeed(tester, router, _clientBell);

      // One action per provider, labels from the l10n.
      final Finder google = find.byKey(Key('notification-unlink-google-$id'));
      final Finder apple = find.byKey(Key('notification-unlink-apple-$id'));
      expect(google, findsOneWidget);
      expect(apple, findsOneWidget);
      expect(
        find.descendant(
          of: apple,
          matching: find.text(_l10n.notificationResetUnlinkApple),
        ),
        findsOneWidget,
      );

      // Body tap (title area, clear of the actions): the section, no sheet.
      final Finder tile = notificationTile(id);
      await tester.tapAt(tester.getTopLeft(tile) + const Offset(120, 16));
      await AppHarness.settle(tester);
      expect(
        AppHarness.location(router),
        startsWith(RouteNames.settingsSignInMethods),
      );
      expect(find.byKey(_confirmSheetApple), findsNothing);
      expect(fb.identityUnlinkCalls, isEmpty);

      // Back to the feed; the Apple action opens the APPLE confirmation.
      router.pop();
      await AppHarness.settle(tester);
      await tester.tap(apple);
      await AppHarness.pumpUntilFound(tester, find.byKey(_confirmSheetApple));
      await AppHarness.settle(tester);
      expect(
        find.text(_l10n.signInUnlinkTitle(_l10n.socialProviderApple)),
        findsOneWidget,
      );
      expect(fb.identityUnlinkCalls, isEmpty, reason: 'no call unconfirmed');

      await tester.tap(find.byKey(const Key('unlink-confirm')));
      await AppHarness.settle(tester);
      expect(find.byKey(kStepUpPassword), findsOneWidget);
      expect(fb.identityUnlinkCalls, isEmpty, reason: 'no call before proof');

      await submitStepUpPassword(tester, FakeBackend.kCurrentPassword);
      await AppHarness.pumpUntilFound(
        tester,
        find.text(_l10n.signInUnlinkedSnack(_l10n.socialProviderApple)),
      );
      expect(fb.identityUnlinkCalls, hasLength(1));
      expect(fb.identityUnlinkCalls.single.$1, 'APPLE');
      expect(
        fb.linkedIdentities.map((Map<String, dynamic> i) => i['provider']),
        <Object?>['GOOGLE'],
        reason: 'Google stays linked',
      );
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
