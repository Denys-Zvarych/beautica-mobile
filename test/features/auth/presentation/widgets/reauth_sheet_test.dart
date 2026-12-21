// Phase 677 — the shared step-up sheet (AUTH-108): password mode vs Google
// mode, the forgot-password hand-off, inline wrong-password, the wrong-account
// banner, single flight, and a silent (cancelled) pick keeping the sheet open.
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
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
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fakes/fake_auth_repository.dart';
import '../../../../helpers/fakes/fake_social_sign_in_service.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/velvet_snack_matchers.dart';

class _Auth extends AuthNotifier {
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
}

Future<_Out> _open(
  WidgetTester tester, {
  required bool hasPassword,
  FakeSocialSignInService? social,
  String? linkedMaskedEmail,
  _Out? outIn,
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
      authProvider.overrideWith(_Auth.new),
      authRepositoryProvider.overrideWith((_) => out.repo),
      socialSignInServiceProvider.overrideWithValue(
        social ?? FakeSocialSignInService(),
      ),
    ],
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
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
}
