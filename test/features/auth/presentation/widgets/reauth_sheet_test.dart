// Phase 677 — the shared step-up sheet (AUTH-108): password mode vs Google
// mode, the forgot-password hand-off, inline wrong-password, the wrong-account
// banner, single flight, and a silent (cancelled) pick keeping the sheet open.
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/pressable_surface.dart';
import 'package:beautica_mobile/features/auth/data/apple_name_cache.dart';
import 'package:beautica_mobile/features/auth/data/apple_sign_in_adapter.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/step_up.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/reauth_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fakes/fake_auth_repository.dart';
import '../../../../helpers/fakes/fake_social_sign_in_service.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/velvet_snack_matchers.dart';

class _Auth extends AuthNotifier {
  int forced = 0;

  /// When set, [refreshUser] stays in flight until it completes.
  Completer<void>? gate;

  /// The server ended the session: the next [refreshUser] signs out.
  bool ended = false;

  void end() =>
      state = const AsyncData<AuthSession>(AuthSession.unauthenticated());

  /// [refreshUser] starts a logout that is still running ([loggingOut]).
  bool startsLogout = false;
  bool loggingOut = false;

  @override
  bool get logoutInFlight => loggingOut;

  @override
  Future<void> refreshUser({bool force = false}) async {
    if (force) forced++;
    if (startsLogout) loggingOut = true;
    await gate?.future;
    if (ended) end();
  }

  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'u1',
      email: 'a@b.ua',
      role: UserRole.client,
      hasPassword: true,
    ),
    accessToken: 'access',
  );
}

class _Out {
  bool? result;
  Object? thrown;
  final List<StepUp> submitted = <StepUp>[];
  Future<void> Function(StepUp)? handler;
  final FakeAuthRepository repo = FakeAuthRepository();
  final _Auth auth = _Auth();
}

Future<_Out> _open(
  WidgetTester tester, {
  required bool hasPassword,
  FakeSocialSignInService? social,
  SocialSignInService? appleSocial,
  String? linkedMaskedEmail,
  _Out? outIn,
  bool settle = true,
}) async {
  final _Out out = outIn ?? _Out();
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              key: const Key('open'),
              onPressed: () async {
                try {
                  out.result = await showReauthSheet(
                    context,
                    hasPassword: hasPassword,
                    purpose: 'щоб відключити Google',
                    linkedMaskedEmail: linkedMaskedEmail,
                    onSubmit: (StepUp s) async {
                      out.submitted.add(s);
                      await out.handler?.call(s);
                    },
                  );
                } on Object catch (e) {
                  out.thrown = e;
                }
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: RouteNames.forgotPassword,
        builder: (_, _) => const Scaffold(body: Text('forgot')),
      ),
      GoRoute(
        path: RouteNames.changePassword,
        builder: (_, GoRouterState st) =>
            Scaffold(body: Text('change-password|${st.uri}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpRoutedApp(
    router,
    overrides: <Object>[
      authProvider.overrideWith(() => out.auth),
      authRepositoryProvider.overrideWith((_) => out.repo),
      socialSignInServiceProvider.overrideWithValue(
        social ?? FakeSocialSignInService(),
      ),
      appleSocialSignInServiceProvider.overrideWithValue(
        appleSocial ?? FakeSocialSignInService(),
      ),
    ],
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('open')));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    // Held read: the spinner animates forever, so settle would hang.
    await tester.pumpUntilFound(find.byType(ActionSpinner));
  }
  return out;
}

Future<void> _type(WidgetTester tester, String pw) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey<String>('step_up_password')),
      matching: find.byType(EditableText),
    ),
    pw,
  );
  await tester.pump();
}

/// A widget test run under a platform override that is reset INSIDE the body
/// (the binding checks foundation debug vars before any teardown).
void _platformTest(
  TargetPlatform platform,
  String name,
  WidgetTesterCallback body,
) {
  testWidgets(name, (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void _iosTest(String name, WidgetTesterCallback body) =>
    _platformTest(TargetPlatform.iOS, name, body);

final Finder _submit = find.byKey(const Key('reauth-submit'));

void main() {
  group('password mode', () {
    testWidgets('submit is disabled until the field is non-empty', (
      tester,
    ) async {
      await _open(tester, hasPassword: true);
      expect(find.byKey(const Key('reauth-google')), findsNothing);
      expect(tester.widget<NeumorphicButton>(_submit).onPressed, isNull);
      await _type(tester, 'x');
      expect(tester.widget<NeumorphicButton>(_submit).onPressed, isNotNull);
      await _type(tester, '');
      expect(tester.widget<NeumorphicButton>(_submit).onPressed, isNull);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      // Still open: an empty submit did nothing.
      expect(find.byKey(const ValueKey<String>('step_up_password')), findsOne);
    });

    testWidgets('a password goes to onSubmit as PasswordStepUp and closes', (
      tester,
    ) async {
      final _Out out = await _open(tester, hasPassword: true);
      await _type(tester, 'Beautica1');
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(out.submitted.single, isA<PasswordStepUp>());
      expect((out.submitted.single as PasswordStepUp).password, 'Beautica1');
      expect(out.result, isTrue);
      expect(
        find.byKey(const ValueKey<String>('step_up_password')),
        findsNothing,
      );
    });

    testWidgets('a wrong password shows the inline error and stays open', (
      tester,
    ) async {
      final _Out out = await _open(tester, hasPassword: true);
      out.handler = (_) async => throw const CurrentPasswordInvalidFailure();
      await _type(tester, 'Wrong1');
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byKey(const ValueKey<String>('step_up_password'))),
      );
      expect(find.text(l10n.errCurrentPasswordInvalid), findsOneWidget);
      expect(out.result, isNull, reason: 'sheet still open');
    });

    testWidgets('A2. «Забули пароль?» sends ONE code and opens the signed-in '
        'change-password flow (not /forgot-password, not ?create=1)', (
      tester,
    ) async {
      final _Out out = await _open(tester, hasPassword: true);
      await tester.tap(find.byKey(const ValueKey<String>('step_up_forgot')));
      await tester.pumpAndSettle();
      expect(out.submitted, isEmpty);
      expect(out.repo.requestChangePasswordOtpCallCount, 1);
      expect(find.text('forgot'), findsNothing);
      expect(
        find.text('change-password|${RouteNames.changePassword}'),
        findsOneWidget,
      );
    });

    testWidgets('A2. a failed code send shows a snackbar and does not '
        'navigate; the sheet result is false', (tester) async {
      final _Out out = _Out();
      out.repo.requestChangePasswordOtpResult = const ResendThrottledFailure(
        retryAfterSeconds: 42,
      );
      await _open(tester, hasPassword: true, outIn: out);
      await tester.tap(find.byKey(const ValueKey<String>('step_up_forgot')));
      await tester.pumpAndSettle();
      expect(out.repo.requestChangePasswordOtpCallCount, 1);
      expect(find.textContaining('change-password|'), findsNothing);
      expect(out.result, isFalse);
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byKey(const Key('open'))),
      );
      expectVelvetSnack(
        l10n.verificationErrResendThrottled(42),
        variant: VelvetSnackVariant.error,
      );
      await pumpPastVelvetSnack(tester);
    });

    // Phase 797 (D3) — App Check refused / unavailable, and offline.
    final AppLocalizations uk = lookupAppLocalizations(const Locale('uk'));
    for (final (String name, Failure failure, String copy)
        in <(String, Failure, String)>[
          (
            '403 APP_CHECK_FAILED',
            const PhoneIdentityFailure(
              code: PhoneIdentityErrorCode.appCheckFailed,
            ),
            uk.errAppCheckFailed,
          ),
          (
            '503 APP_CHECK_UNAVAILABLE',
            const PhoneIdentityFailure(
              code: PhoneIdentityErrorCode.appCheckUnavailable,
            ),
            uk.errAppCheckUnavailable,
          ),
          ('offline', const NetworkFailure(), uk.errNetwork),
        ]) {
      testWidgets('A2. a code send refused with $name shows its copy and does '
          'not navigate', (tester) async {
        final _Out out = _Out();
        out.repo.requestChangePasswordOtpResult = failure;
        await _open(tester, hasPassword: true, outIn: out);
        await tester.tap(find.byKey(const ValueKey<String>('step_up_forgot')));
        await tester.pumpAndSettle();
        expect(find.textContaining('change-password|'), findsNothing);
        expectVelvetSnack(copy, variant: VelvetSnackVariant.error);
        await pumpPastVelvetSnack(tester);
      });
    }

    testWidgets('A2. a double tap on «Забули пароль?» sends one code', (
      tester,
    ) async {
      final _Out out = _Out();
      final Completer<void> gate = Completer<void>();
      out.repo.requestChangePasswordOtpDelay = gate.future;
      await _open(tester, hasPassword: true, outIn: out);
      final Finder forgot = find.byKey(
        const ValueKey<String>('step_up_forgot'),
      );
      await tester.tap(forgot);
      await tester.pump();
      await tester.tap(forgot, warnIfMissed: false);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(out.repo.requestChangePasswordOtpCallCount, 1);
    });

    testWidgets('a non-Failure throw closes the sheet with the generic error '
        'and leaves no spinner', (tester) async {
      final _Out out = await _open(tester, hasPassword: true);
      out.handler = (_) async => throw StateError('secret-token-material');
      await _type(tester, 'Beautica1');
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(out.thrown, isA<UnknownFailure>());
      expect(find.byKey(const ValueKey<String>('step_up_sheet')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('while onSubmit is pending back, swipe and Cancel do not '
        'close the sheet; after success it closes with true', (tester) async {
      final Completer<void> gate = Completer<void>();
      final _Out out = await _open(tester, hasPassword: true);
      out.handler = (_) => gate.future;
      await _type(tester, 'Beautica1');
      await tester.tap(_submit);
      await tester.pump();

      final Finder sheet = find.byKey(const ValueKey<String>('step_up_sheet'));
      // Back.
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(sheet, findsOneWidget);
      // Cancel (disabled).
      await tester.tap(
        find.byKey(const ValueKey<String>('step_up_cancel')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(sheet, findsOneWidget);
      // Swipe the sheet down.
      await tester.fling(sheet, const Offset(0, 500), 2000);
      // fixed-wait-ok: the busy spinner never settles; one bounded frame step proves the sheet stayed
      await tester.pump(const Duration(milliseconds: 500));
      expect(sheet, findsOneWidget);
      // Barrier tap.
      await tester.tapAt(const Offset(400, 10));
      await tester.pump();
      expect(sheet, findsOneWidget);
      expect(out.result, isNull);

      gate.complete();
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(out.result, isTrue);
    });

    testWidgets('an unrenderable failure closes the sheet and is rethrown', (
      tester,
    ) async {
      final _Out out = await _open(tester, hasPassword: true);
      out.handler = (_) async => throw const UnknownFailure();
      await _type(tester, 'Beautica1');
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(out.thrown, isA<UnknownFailure>());
    });

    testWidgets('a double tap submits once (single flight)', (tester) async {
      final Completer<void> gate = Completer<void>();
      final _Out out = await _open(tester, hasPassword: true);
      out.handler = (_) => gate.future;
      await _type(tester, 'Beautica1');
      await tester.tap(_submit);
      await tester.pump();
      await tester.tap(_submit, warnIfMissed: false);
      await tester.pump();
      expect(out.submitted, hasLength(1));
      gate.complete();
      await tester.pumpAndSettle();
      expect(out.result, isTrue);
    });
  });

  group('Google mode', () {
    testWidgets('the picker runs at submit, never at open', (tester) async {
      final FakeSocialSignInService social = FakeSocialSignInService();
      final _Out out = await _open(tester, hasPassword: false, social: social);
      expect(
        find.byKey(const ValueKey<String>('step_up_password')),
        findsNothing,
      );
      expect(social.authenticateCalls, 0);
      await tester.tap(find.byKey(const Key('reauth-google')));
      await tester.pumpAndSettle();
      expect(social.authenticateCalls, 1);
      final StepUp up = out.submitted.single;
      expect(up, isA<ReauthStepUp>());
      expect((up as ReauthStepUp).provider, SocialProvider.google);
      expect(up.token, 'tok-default');
      expect(out.result, isTrue);
    });

    testWidgets('a cancelled pick keeps the sheet open and submits nothing', (
      tester,
    ) async {
      final FakeSocialSignInService social = FakeSocialSignInService(
        <SocialAuthAttempt>[const SocialSignInCancelled()],
      );
      final _Out out = await _open(tester, hasPassword: false, social: social);
      await tester.tap(find.byKey(const Key('reauth-google')));
      await tester.pumpAndSettle();
      expect(out.submitted, isEmpty);
      expect(find.byKey(const Key('reauth-google')), findsOneWidget);
      expect(out.result, isNull);
    });

    // M688 (M-Q2) — the picker's own two failures stay inside the sheet.
    for (final (String name, SocialAuthAttempt attempt, bool unavailable)
        in <(String, SocialAuthAttempt, bool)>[
          ('unavailable', const SocialSignInUnavailable(), true),
          ('failed', const SocialSignInFailed('x'), false),
        ]) {
      testWidgets('a picker $name keeps the sheet open with its copy, submits '
          'nothing, and can be retried', (tester) async {
        final FakeSocialSignInService social = FakeSocialSignInService(
          <SocialAuthAttempt>[attempt],
        );
        final _Out out = await _open(
          tester,
          hasPassword: false,
          social: social,
        );
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byKey(const Key('reauth-google'))),
        );

        await tester.tap(find.byKey(const Key('reauth-google')));
        await tester.pumpAndSettle();

        expect(
          find.text(
            unavailable
                ? l10n.socialErrUnavailableDevice(l10n.socialProviderGoogle)
                : l10n.socialErrFailed(l10n.socialProviderGoogle),
          ),
          findsOneWidget,
        );
        expect(out.submitted, isEmpty);
        expect(out.result, isNull);

        await tester.tap(find.byKey(const Key('reauth-google')));
        await tester.pumpAndSettle();
        expect(out.submitted, hasLength(1));
      });
    }

    testWidgets('REAUTH_INVALID shows the wrong-account banner with the '
        'linked email', (tester) async {
      final _Out out = await _open(
        tester,
        hasPassword: false,
        linkedMaskedEmail: 'o***@gmail.com',
      );
      out.handler = (_) async => throw const SocialAuthFailure(
        code: SocialAuthErrorCode.reauthInvalid,
      );
      await tester.tap(find.byKey(const Key('reauth-google')));
      await tester.pumpAndSettle();
      expect(find.textContaining('o***@gmail.com'), findsOneWidget);
      expect(out.result, isNull, reason: 'sheet stays open for a retry');
    });
  });

  group('a refused password checks the session (AUTH-143)', () {
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));

    Future<_Out> refuse(
      WidgetTester tester,
      void Function(_Out) arrange,
    ) async {
      final _Out out = await _open(tester, hasPassword: true);
      out.handler = (_) async => throw const CurrentPasswordInvalidFailure();
      arrange(out);
      // Keeps the auth provider alive, as the app router does.
      await tester.pump();
      await _type(tester, 'Wrong1');
      await tester.tap(_submit);
      await tester.pump();
      return out;
    }

    NeumorphicButton button(WidgetTester tester) =>
        tester.widget<NeumorphicButton>(_submit);

    testWidgets('a live session: one forced re-read, no notice, usable', (
      tester,
    ) async {
      final _Out out = await refuse(tester, (_) {});
      await tester.pumpAndSettle();
      expect(out.auth.forced, 1);
      expect(find.byType(VelvetSnack), findsNothing);
      expect(button(tester).loading, isFalse);
      expect(button(tester).onPressed, isNotNull);
      expect(find.text(l10n.errCurrentPasswordInvalid), findsOneWidget);
    });

    testWidgets('an ended session: one «too many attempts» notice', (
      tester,
    ) async {
      await refuse(tester, (_Out o) => o.auth.ended = true);
      await pumpVelvetSnackIn(tester);
      expect(find.byType(VelvetSnack), findsOneWidget);
      expect(find.text(l10n.reauthTooManyAttempts), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('a hanging re-read holds the button for 3 s only; a later end '
        'of the session still says why', (tester) async {
      final _Out out = await refuse(
        tester,
        (_Out o) => o.auth.gate = Completer<void>(),
      );
      expect(button(tester).loading, isTrue);
      expect(find.text(l10n.errCurrentPasswordInvalid), findsOneWidget);
      // fixed-wait-ok: the 3 s session-check limit itself.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(button(tester).loading, isFalse);
      expect(find.byType(VelvetSnack), findsNothing);

      out.auth.end();
      await pumpVelvetSnackIn(tester);
      expect(find.text(l10n.reauthTooManyAttempts), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });

    Future<_Out> refuseIntoLogout(WidgetTester tester) async {
      final _Out out = await refuse(tester, (_Out o) {
        o.auth
          ..gate = Completer<void>()
          ..startsLogout = true;
      });
      // fixed-wait-ok: past the 3 s session-check limit.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      return out;
    }

    testWidgets('a logout still running after 3 s: busy, back blocked, no '
        'second submit; then one notice', (tester) async {
      final _Out out = await refuseIntoLogout(tester);
      expect(button(tester).loading, isTrue);
      await tester.tap(_submit, warnIfMissed: false);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_submit, findsOneWidget, reason: 'back is blocked');
      expect(out.submitted, hasLength(1));
      expect(find.byType(VelvetSnack), findsNothing);

      out.auth
        ..loggingOut = false
        ..end();
      out.auth.gate!.complete();
      await pumpVelvetSnackIn(tester);
      expect(find.byType(VelvetSnack), findsOneWidget);
      expect(find.text(l10n.reauthTooManyAttempts), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('a failed logout: the button works again, no notice', (
      tester,
    ) async {
      final _Out out = await refuseIntoLogout(tester);
      expect(button(tester).loading, isTrue);

      out.auth.loggingOut = false;
      out.auth.gate!.complete();
      await tester.pumpAndSettle();
      expect(button(tester).loading, isFalse);
      expect(button(tester).onPressed, isNotNull);
      expect(find.byType(VelvetSnack), findsNothing);
    });

    testWidgets('a logout already running: submit sends nothing', (
      tester,
    ) async {
      final _Out out = await _open(tester, hasPassword: true);
      out.auth.loggingOut = true;
      await _type(tester, 'Wrong1');
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(out.submitted, isEmpty);
    });

    testWidgets('a session ended without a refused password: no notice', (
      tester,
    ) async {
      final _Out out = await _open(tester, hasPassword: true);
      out.auth.end();
      await tester.pumpAndSettle();
      expect(find.byType(VelvetSnack), findsNothing);
    });
  });

  group('the sheet-read identity names the wrong-account banner', () {
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));
    const String google = 'o***@gmail.com';
    const String relay = 'x***@privaterelay.appleid.com';

    Future<void> run(
      WidgetTester tester,
      SocialProvider provider,
      String? masked,
      String expected,
    ) async {
      final _Out out = _Out();
      out.repo.identitiesList = <LinkedIdentity>[
        LinkedIdentity(provider: provider, maskedEmail: masked),
      ];
      out.handler = (_) async => throw const SocialAuthFailure(
        code: SocialAuthErrorCode.reauthInvalid,
      );
      await _open(
        tester,
        hasPassword: false,
        appleSocial: FakeSocialSignInService()
          ..fallback = const SocialCredential(
            provider: SocialProvider.apple,
            token: 'apple-id-token',
          ),
        outIn: out,
      );
      await tester.tap(find.byKey(Key('reauth-${provider.name}')));
      await tester.pumpAndSettle();
      expect(find.text(expected), findsOneWidget);
    }

    testWidgets('Google', (tester) async {
      await run(
        tester,
        SocialProvider.google,
        google,
        l10n.reauthWrongAccount(google),
      );
    });

    _iosTest('Apple', (tester) async {
      await run(
        tester,
        SocialProvider.apple,
        relay,
        l10n.reauthWrongAccountApple(relay),
      );
    });

    testWidgets('an empty address → the general sentence', (tester) async {
      await run(
        tester,
        SocialProvider.google,
        '',
        l10n.reauthWrongAccountNoEmail,
      );
    });
  });

  // M678 (architect ruling Q2, AUTH-108) — the step-up provider comes from the
  // LINKED identities, not from hasPassword alone.
  group('provider picked from the linked identities (M678)', () {
    // Apple step-up runs on iPhone only (MS-Q2); the default test platform is
    // Android.
    const void Function(String, WidgetTesterCallback) testWidgets = _iosTest;

    FakeSocialSignInService appleFake() => FakeSocialSignInService()
      ..fallback = const SocialCredential(
        provider: SocialProvider.apple,
        token: 'apple-id-token',
      );

    testWidgets('an Apple-only, no-password account linking Google steps up '
        'with APPLE, never Google', (tester) async {
      final _Out out = _Out();
      out.repo.identitiesList = const <LinkedIdentity>[
        LinkedIdentity(
          provider: SocialProvider.apple,
          maskedEmail: 'x***@privaterelay.appleid.com',
        ),
      ];
      final FakeSocialSignInService google = FakeSocialSignInService();
      final FakeSocialSignInService apple = appleFake();

      await _open(
        tester,
        hasPassword: false,
        social: google,
        appleSocial: apple,
        outIn: out,
      );

      expect(find.byKey(const Key('reauth-apple')), findsOneWidget);
      expect(find.byKey(const Key('reauth-google')), findsNothing);
      expect(
        find.text(
          lookupAppLocalizations(const Locale('uk')).reauthConfirmWithApple,
        ),
        findsOneWidget,
      );
      expect(apple.authenticateCalls, 0, reason: 'never at open (R-MS12)');

      await tester.tap(find.byKey(const Key('reauth-apple')));
      await tester.pumpAndSettle();

      expect(apple.authenticateCalls, 1);
      expect(google.authenticateCalls, 0);
      final StepUp up = out.submitted.single;
      expect((up as ReauthStepUp).provider, SocialProvider.apple);
      expect(up.token, 'apple-id-token');
      expect(out.result, isTrue);
    });

    testWidgets('Google linked (alone or with Apple): Google', (tester) async {
      final _Out out = _Out();
      out.repo.identitiesList = const <LinkedIdentity>[
        LinkedIdentity(provider: SocialProvider.apple),
        LinkedIdentity(provider: SocialProvider.google),
      ];

      await _open(tester, hasPassword: false, outIn: out);

      expect(find.byKey(const Key('reauth-google')), findsOneWidget);
      expect(find.byKey(const Key('reauth-apple')), findsNothing);
    });

    testWidgets('an explicit provider skips the identities read', (
      tester,
    ) async {
      final _Out out = _Out();
      final FakeSocialSignInService apple = appleFake();
      final int before = out.repo.identitiesCalls;

      await _openPinned(tester, out: out, appleSocial: apple);

      expect(out.repo.identitiesCalls, before);
      expect(find.byKey(const Key('reauth-apple')), findsOneWidget);
    });

    testWidgets('the wrong-account banner names Apple in Apple mode', (
      tester,
    ) async {
      final _Out out = _Out();
      out.repo.identitiesList = const <LinkedIdentity>[
        LinkedIdentity(provider: SocialProvider.apple),
      ];
      await _open(
        tester,
        hasPassword: false,
        appleSocial: appleFake(),
        linkedMaskedEmail: 'x***@privaterelay.appleid.com',
        outIn: out,
      );
      out.handler = (_) async => throw const SocialAuthFailure(
        code: SocialAuthErrorCode.reauthInvalid,
      );

      await tester.tap(find.byKey(const Key('reauth-apple')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Apple ID'), findsOneWidget);
      expect(
        find.textContaining('x***@privaterelay.appleid.com'),
        findsOneWidget,
      );
    });
  });

  group('identities read gates the provider button (audit L1)', () {
    testWidgets('the button is inert until identities() resolves', (
      tester,
    ) async {
      final _Out out = _Out();
      final Completer<void> hold = Completer<void>();
      out.repo.identitiesHold = hold;
      final FakeSocialSignInService google = FakeSocialSignInService();

      await _open(
        tester,
        hasPassword: false,
        social: google,
        outIn: out,
        settle: false,
      );
      // While the read is held NO provider button is on screen.
      expect(find.byKey(const Key('reauth-google')), findsNothing);
      expect(find.byKey(const Key('reauth-apple')), findsNothing);
      expect(find.byType(ActionSpinner), findsOneWidget);
      expect(google.authenticateCalls, 0);
      expect(out.submitted, isEmpty);

      hold.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reauth-google')));
      await tester.pumpAndSettle();

      expect(google.authenticateCalls, 1);
    });

    testWidgets(
      'a failed read shows the error + retry and never calls Google',
      (tester) async {
        final _Out out = _Out();
        out.repo.identitiesResult = const NetworkFailure(cause: 'down');
        final FakeSocialSignInService google = FakeSocialSignInService();

        await _open(tester, hasPassword: false, social: google, outIn: out);

        expect(
          find.byKey(const ValueKey<String>('step_up_google_error')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('step_up_retry')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('reauth-google')));
        await tester.pumpAndSettle();
        expect(google.authenticateCalls, 0);
        expect(out.submitted, isEmpty);

        // Retry succeeds: the button becomes live.
        out.repo.identitiesResult = null;
        await tester.tap(find.byKey(const ValueKey<String>('step_up_retry')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('step_up_retry')),
          findsNothing,
        );
        await tester.tap(find.byKey(const Key('reauth-google')));
        await tester.pumpAndSettle();
        expect(google.authenticateCalls, 1);
      },
    );
  });

  group('Android Apple-only no-password: «Створити пароль» (MS-Q2)', () {
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));
    const List<LinkedIdentity> appleOnly = <LinkedIdentity>[
      LinkedIdentity(provider: SocialProvider.apple),
    ];

    testWidgets('shows the info line + «Створити пароль»; no Apple button, '
        'no password field; adapter never called', (tester) async {
      final _Out out = _Out()..repo.identitiesList = appleOnly;
      final FakeSocialSignInService apple = FakeSocialSignInService();

      await _open(tester, hasPassword: false, appleSocial: apple, outIn: out);

      expect(find.text(l10n.reauthApplePasswordNeeded), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('step_up_create_password')),
        findsOneWidget,
      );
      expect(find.text(l10n.reauthCreatePassword), findsOneWidget);
      expect(find.byKey(const Key('reauth-apple')), findsNothing);
      expect(find.byKey(const Key('reauth-google')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('step_up_password')),
        findsNothing,
      );
      expect(apple.authenticateCalls, 0);
      expect(out.submitted, isEmpty);
    });

    testWidgets('while the read is held: no provider button ever, then the '
        'Apple-only info line', (tester) async {
      final _Out out = _Out()..repo.identitiesList = appleOnly;
      final Completer<void> hold = Completer<void>();
      out.repo.identitiesHold = hold;

      await _open(tester, hasPassword: false, outIn: out, settle: false);

      expect(find.byKey(const Key('reauth-google')), findsNothing);
      expect(find.byKey(const Key('reauth-apple')), findsNothing);
      expect(find.byType(ActionSpinner), findsOneWidget);

      hold.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reauth-google')), findsNothing);
      expect(find.byKey(const Key('reauth-apple')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('step_up_apple_password_needed')),
        findsOneWidget,
      );
    });

    testWidgets('tap pops the sheet cancelled and opens the create-password '
        'code flow (one code sent, no step-up)', (tester) async {
      final _Out out = _Out()..repo.identitiesList = appleOnly;
      await _open(tester, hasPassword: false, outIn: out);

      await tester.tap(
        find.byKey(const ValueKey<String>('step_up_create_password')),
      );
      await tester.pumpAndSettle();

      expect(out.submitted, isEmpty);
      expect(out.repo.requestChangePasswordOtpCallCount, 1);
      expect(find.byKey(const ValueKey<String>('step_up_sheet')), findsNothing);
      expect(
        find.text('change-password|${RouteNames.changePasswordCreate}'),
        findsOneWidget,
      );
      // The sheet resolves cancelled once the code screen is left.
      expect(out.result, isNull);
      Navigator.of(
        tester.element(find.textContaining('change-password|')),
      ).pop();
      await tester.pumpAndSettle();
      expect(out.result, isFalse);
    });

    testWidgets('an account WITH a password is unchanged (password field)', (
      tester,
    ) async {
      await _open(tester, hasPassword: true);
      expect(_submit, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('step_up_password')),
        findsOneWidget,
      );
      expect(find.text(l10n.reauthApplePasswordNeeded), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('step_up_create_password')),
        findsNothing,
      );
    });

    testWidgets('a Google-linked no-password account is unchanged', (
      tester,
    ) async {
      final _Out out = _Out()
        ..repo.identitiesList = const <LinkedIdentity>[
          LinkedIdentity(provider: SocialProvider.google),
        ];
      await _open(tester, hasPassword: false, outIn: out);
      expect(find.byKey(const Key('reauth-google')), findsOneWidget);
      expect(find.text(l10n.reauthApplePasswordNeeded), findsNothing);
    });

    _iosTest('iOS: the same Apple-only account still gets the Apple button', (
      tester,
    ) async {
      final _Out out = _Out()..repo.identitiesList = appleOnly;
      await _open(tester, hasPassword: false, outIn: out);
      expect(find.byKey(const Key('reauth-apple')), findsOneWidget);
      expect(find.text(l10n.reauthApplePasswordNeeded), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('step_up_create_password')),
        findsNothing,
      );
    });

    _iosTest('iOS: a failing nonce fetch never matters — the sheet steps up '
        'locally and submits a ReauthStepUp (APPLE)', (tester) async {
      final _Out out = _Out()..repo.identitiesList = appleOnly;
      int nonceFetches = 0;
      final AppleSocialSignInService real = AppleSocialSignInService(
        adapter: _OkAdapter(),
        fetchNonce: () async {
          nonceFetches++;
          throw StateError('nonce endpoint down');
        },
        nameCache: AppleNameCache(
          store: _MemStore(),
          clock: () => DateTime.utc(2026, 6, 13, 12),
        ),
      );
      await _open(tester, hasPassword: false, appleSocial: real, outIn: out);

      await tester.tap(find.byKey(const Key('reauth-apple')));
      await tester.pumpAndSettle();

      expect(nonceFetches, 0);
      final StepUp up = out.submitted.single;
      expect(up, isA<ReauthStepUp>());
      expect((up as ReauthStepUp).provider, SocialProvider.apple);
      expect(up.token, 'apple-id-token');
      expect(out.result, isTrue);
    });
  });
}

final class _OkAdapter implements AppleSignInAdapter {
  @override
  Future<AppleAdapterCredential> getCredential({
    required String hashedNonce,
  }) async => const AppleAdapterCredential(
    identityToken: 'apple-id-token',
    authorizationCode: 'code',
  );
}

final class _MemStore implements DiagnosticsStore {
  final Map<String, String> data = <String, String>{};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// Opens the sheet with the provider PINNED by the caller (no identities read).
Future<void> _openPinned(
  WidgetTester tester, {
  required _Out out,
  required FakeSocialSignInService appleSocial,
}) async {
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              key: const Key('open'),
              onPressed: () => showReauthSheet(
                context,
                hasPassword: false,
                provider: SocialProvider.apple,
                purpose: 'щоб відключити Google',
                onSubmit: (StepUp s) async => out.submitted.add(s),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpRoutedApp(
    router,
    overrides: <Object>[
      authProvider.overrideWith(_Auth.new),
      authRepositoryProvider.overrideWith((_) => out.repo),
      socialSignInServiceProvider.overrideWithValue(FakeSocialSignInService()),
      appleSocialSignInServiceProvider.overrideWithValue(appleSocial),
    ],
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
}
