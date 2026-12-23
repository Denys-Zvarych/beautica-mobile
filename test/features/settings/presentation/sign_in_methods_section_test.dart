// Phase 677 — SignInMethodsSection («Способи входу»): the row states, the
// last-method refusal (D6), link / unlink flows with the step-up sheet, the
// D8 errors, single flight (D9) and token-store ordering (D7).
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/step_up.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/features/settings/presentation/identities_provider.dart';
import 'package:beautica_mobile/features/settings/presentation/sign_in_methods_section.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/fakes/fake_social_providers.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/velvet_snack_matchers.dart';

class _Auth extends AuthNotifier {
  _Auth({required this.hasPassword});
  final bool hasPassword;
  int refreshUserCalls = 0;

  /// The server's view after the reload: the password is gone.
  @override
  Future<void> refreshUser() async {
    refreshUserCalls++;
    final Authenticated s = state.value! as Authenticated;
    state = AsyncData<AuthSession>(
      AuthSession.authenticated(
        user: s.user.copyWith(hasPassword: false),
        accessToken: s.accessToken,
      ),
    );
  }

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(
      id: 'u1',
      email: 'a@b.ua',
      role: UserRole.client,
      hasPassword: hasPassword,
    ),
    accessToken: 'old-access',
  );
}

const LinkedIdentity _google = LinkedIdentity(
  provider: SocialProvider.google,
  maskedEmail: 'o***@gmail.com',
);

/// Records the call, then never completes.
final class _HangingDisconnect implements SocialSignInService {
  final List<String> events = <String>[];

  @override
  Future<SocialAuthAttempt> authenticate() async => googleCredential();

  @override
  Future<SocialAuthAttempt> authenticateForReauth() async => googleCredential();

  @override
  Future<void> signOut() async {}

  @override
  Future<void> disconnect() {
    events.add('disconnect');
    return Completer<void>().future;
  }
}

class _Harness {
  _Harness({
    this.hasPassword = true,
    List<LinkedIdentity> identities = const <LinkedIdentity>[],
    this.enabled = const <SocialProvider>{SocialProvider.google},
    List<SocialAuthAttempt>? script,
  }) : repo = FakeAuthRepository()..identitiesList = identities,
       social = FakeSocialSignInService(script),
       storage = FakeSecureStorage();

  final bool hasPassword;
  final Set<SocialProvider> enabled;
  final FakeAuthRepository repo;
  final FakeSocialSignInService social;
  final FakeSecureStorage storage;
  late final _Auth auth = _Auth(hasPassword: hasPassword);

  /// Flip to `false` to dispose the section while a sheet stays open.
  final ValueNotifier<bool> shown = ValueNotifier<bool>(true);

  Future<void> pump(
    WidgetTester tester, {
    SocialProvider? unlinkProvider,
    List<Object> extra = const <Object>[],
    SocialSignInService? service,
    SocialProviders Function()? providers,
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: ValueListenableBuilder<bool>(
                valueListenable: shown,
                builder: (_, bool show, _) => show
                    ? SignInMethodsSection(unlinkProvider: unlinkProvider)
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.changePassword,
          builder: (_, _) => const Scaffold(body: Text('change-password')),
        ),
        GoRoute(
          path: RouteNames.forgotPassword,
          builder: (_, _) => const Scaffold(body: Text('forgot')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        authProvider.overrideWith(() => auth),
        authRepositoryProvider.overrideWith((_) => repo),
        secureStorageProvider.overrideWith((_) => storage),
        socialSignInServiceProvider.overrideWithValue(service ?? social),
        socialProvidersProvider.overrideWith(
          providers ?? FakeSocialProviders.with_(enabled),
        ),
        ...extra,
      ],
    );
    await tester.pumpAndSettle();
  }
}

Finder _k(String key) => find.byKey(Key(key));

/// A last-method account shows no permanent note (user decision 2026-12-22).
final Finder _noteText = find.textContaining('єдиний спосіб входу');

Future<void> _typePasswordAndSubmit(WidgetTester tester, String pw) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey<String>('step_up_password')),
      matching: find.byType(EditableText),
    ),
    pw,
  );
  await tester.pump();
  await tester.tap(_k('reauth-submit'));
  await tester.pumpAndSettle();
}

final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));

void main() {
  group('row states', () {
    testWidgets('password account, no Google: link row + «Встановлено»', (
      tester,
    ) async {
      await _Harness().pump(tester);
      expect(_k('signin-methods-google-link'), findsOneWidget);
      expect(_k('signin-methods-google-unlink'), findsNothing);
      expect(find.text(l10n.signInMethodsConnect), findsOneWidget);
      expect(find.text(l10n.signInMethodsPasswordSet), findsOneWidget);
      // Apple is off: shown, disabled, «Незабаром».
      final SettingsRow apple = tester.widget(_k('signin-methods-apple'));
      expect(apple.enabled, isFalse);
      expect(find.text(l10n.socialComingSoon), findsOneWidget);
    });

    testWidgets('password account + Google: unlink row, enabled, no note', (
      tester,
    ) async {
      await _Harness(identities: const <LinkedIdentity>[_google]).pump(tester);
      final SettingsRow row = tester.widget(_k('signin-methods-google-unlink'));
      expect(row.enabled, isTrue);
      expect(find.text(l10n.signInMethodsConnected), findsOneWidget);
      expect(_noteText, findsNothing);
    });

    testWidgets('no-password + Google only: unlink disabled, no note, '
        '«Створити» password row', (tester) async {
      await _Harness(
        hasPassword: false,
        identities: const <LinkedIdentity>[_google],
      ).pump(tester);
      final SettingsRow row = tester.widget(_k('signin-methods-google-unlink'));
      expect(row.enabled, isFalse);
      expect(_noteText, findsNothing);
      expect(find.text(l10n.signInMethodsPasswordCreate), findsOneWidget);
    });

    testWidgets('loading shows a skeleton row', (tester) async {
      final Completer<List<LinkedIdentity>> gate =
          Completer<List<LinkedIdentity>>();
      await _Harness().pump(
        tester,
        extra: <Object>[identitiesProvider.overrideWith((_) => gate.future)],
      );
      expect(_k('signin-methods-loading'), findsOneWidget);
      gate.complete(const <LinkedIdentity>[]);
      await tester.pumpAndSettle();
      expect(_k('signin-methods-loading'), findsNothing);
    });

    testWidgets('error shows «Спробувати ще раз» and retry refetches', (
      tester,
    ) async {
      int calls = 0;
      await _Harness().pump(
        tester,
        extra: <Object>[
          identitiesProvider.overrideWith((_) async {
            calls++;
            if (calls == 1) throw const UnknownFailure();
            return const <LinkedIdentity>[_google];
          }),
        ],
      );
      expect(_k('signin-methods-error'), findsOneWidget);
      await tester.tap(_k('signin-methods-retry'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(_k('signin-methods-google-unlink'), findsOneWidget);
    });

    testWidgets('provider disabled: the link row is hidden', (tester) async {
      await _Harness(enabled: const <SocialProvider>{}).pump(tester);
      expect(_k('signin-methods-google-link'), findsNothing);
      expect(_k('signin-methods-google-unlink'), findsNothing);
    });

    testWidgets('provider disabled: an existing identity is still listed', (
      tester,
    ) async {
      await _Harness(
        enabled: const <SocialProvider>{},
        identities: const <LinkedIdentity>[_google],
      ).pump(tester);
      expect(_k('signin-methods-google-unlink'), findsOneWidget);
    });
  });

  group('link', () {
    testWidgets('password sheet -> link -> list refreshes, snack', (
      tester,
    ) async {
      final _Harness h = _Harness();
      await h.pump(tester);
      expect(h.repo.identitiesCalls, 1);
      await tester.tap(_k('signin-methods-google-link'));
      await tester.pumpAndSettle();
      // The Google picker has NOT run at open (R-MS12).
      expect(h.social.authenticateCalls, 0);
      expect(find.byKey(const ValueKey<String>('step_up_password')), findsOne);

      await _typePasswordAndSubmit(tester, 'Beautica1');
      expect(h.social.authenticateCalls, 1);
      expect(h.repo.linkGoogleCalls, hasLength(1));
      expect(h.repo.linkGoogleCalls.single.idToken, 'tok-default');
      final StepUp up = h.repo.linkGoogleCalls.single.stepUp;
      expect(up, isA<PasswordStepUp>());
      expect((up as PasswordStepUp).password, 'Beautica1');
      expect(h.repo.identitiesCalls, 2, reason: 'refreshed after link');
      expect(_k('signin-methods-google-unlink'), findsOneWidget);
      expectVelvetSnack('Google підключено');
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('a cancelled Google picker does nothing', (tester) async {
      final _Harness h = _Harness(
        script: <SocialAuthAttempt>[const SocialSignInCancelled()],
      );
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-link'));
      await tester.pumpAndSettle();
      await _typePasswordAndSubmit(tester, 'Beautica1');
      expect(h.repo.linkGoogleCalls, isEmpty);
      expect(h.repo.identitiesCalls, 1, reason: 'no refresh');
      // The sheet stays open for a retry.
      expect(find.byKey(const ValueKey<String>('step_up_sheet')), findsOne);
    });

    testWidgets('IDENTITY_IN_USE shows the copy', (tester) async {
      final _Harness h = _Harness();
      h.repo.linkGoogleFailure = const SocialAuthFailure(
        code: SocialAuthErrorCode.identityInUse,
      );
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-link'));
      await tester.pumpAndSettle();
      await _typePasswordAndSubmit(tester, 'Beautica1');
      expectVelvetSnack(
        'Цей Google-акаунт уже підключено до іншого акаунта Beautica.',
        variant: VelvetSnackVariant.error,
      );
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('IDENTITY_ALREADY_LINKED refreshes silently', (tester) async {
      final _Harness h = _Harness();
      h.repo.linkGoogleFailure = const SocialAuthFailure(
        code: SocialAuthErrorCode.identityAlreadyLinked,
      );
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-link'));
      await tester.pumpAndSettle();
      await _typePasswordAndSubmit(tester, 'Beautica1');
      expect(h.repo.identitiesCalls, 2);
    });

    testWidgets('double tap opens ONE sheet and makes ONE call (D9)', (
      tester,
    ) async {
      final _Harness h = _Harness();
      await h.pump(tester);
      final VoidCallback onTap = tester
          .widget<SettingsRow>(_k('signin-methods-google-link'))
          .onTap;
      onTap();
      onTap();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('step_up_sheet')), findsOne);
      await _typePasswordAndSubmit(tester, 'Beautica1');
      expect(h.repo.linkGoogleCalls, hasLength(1));
    });
  });

  group('unlink', () {
    testWidgets('M-P4: a disconnect that never completes does not hold the '
        'row busy', (tester) async {
      final _Harness h = _Harness(identities: const <LinkedIdentity>[_google]);
      final _HangingDisconnect service = _HangingDisconnect();
      await h.pump(tester, service: service);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();
      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();

      await _typePasswordAndSubmit(tester, 'Beautica1');

      expect(service.events, contains('disconnect'));
      expectVelvetSnack('Google відключено');
      expect(_k('signin-methods-google-link'), findsOneWidget);
      await pumpPastVelvetSnack(tester);
      // fixed-wait-ok: crosses the 5 s disconnect timeout on the fake clock.
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('confirmation -> step-up -> tokens stored BEFORE the lists '
        'refresh -> disconnect -> snack', (tester) async {
      final _Harness h = _Harness(identities: const <LinkedIdentity>[_google]);
      final List<String?> refreshSeenAtListFetch = <String?>[];
      h.repo.onIdentities = () =>
          h.storage.readRefreshToken().then(refreshSeenAtListFetch.add);
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();
      // The confirmation shows first — nothing was called.
      expect(
        find.byKey(const ValueKey<String>('unlink_confirm_sheet')),
        findsOne,
      );
      expect(find.textContaining('o***@gmail.com'), findsOneWidget);
      expect(h.repo.unlinkCalls, isEmpty);

      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();
      expect(h.repo.unlinkCalls, isEmpty, reason: 'step-up still pending');

      await _typePasswordAndSubmit(tester, 'Beautica1');
      expect(h.repo.unlinkCalls, hasLength(1));
      expect(h.repo.unlinkCalls.single.provider, SocialProvider.google);
      expect(refreshSeenAtListFetch.last, 'unlink-refresh');
      expect(h.social.events, contains('disconnect'));
      expect(_k('signin-methods-google-link'), findsOneWidget);
      expectVelvetSnack('Google відключено');
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('the step-up sheet cannot be dismissed while the unlink is in '
        'flight; on success the section still disconnects, refreshes and '
        'shows the snack', (tester) async {
      final Completer<void> gate = Completer<void>();
      final _Harness h = _Harness(identities: const <LinkedIdentity>[_google]);
      h.repo.unlinkDelay = gate.future;
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();
      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey<String>('step_up_password')),
          matching: find.byType(EditableText),
        ),
        'Beautica1',
      );
      await tester.pump();
      await tester.tap(_k('reauth-submit'));
      await tester.pump();
      expect(h.repo.unlinkCalls, hasLength(1));

      final Finder sheet = find.byKey(const ValueKey<String>('step_up_sheet'));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('step_up_cancel')),
        warnIfMissed: false,
      );
      await tester.pump();
      await tester.fling(sheet, const Offset(0, 500), 2000);
      // fixed-wait-ok: the busy spinner never settles; one bounded frame step proves the sheet stayed
      await tester.pump(const Duration(milliseconds: 500));
      expect(sheet, findsOneWidget);
      expect(h.social.events, isNot(contains('disconnect')));

      gate.complete();
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(h.social.events, contains('disconnect'));
      expect(_k('signin-methods-google-link'), findsOneWidget);
      expectVelvetSnack('Google відключено');
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('«Скасувати» in the confirmation calls nothing', (
      tester,
    ) async {
      final _Harness h = _Harness(identities: const <LinkedIdentity>[_google]);
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('unlink_cancel')));
      await tester.pumpAndSettle();
      expect(h.repo.unlinkCalls, isEmpty);
      expect(h.social.events, isNot(contains('disconnect')));
    });

    testWidgets('a wrong password keeps the sheet open with the error', (
      tester,
    ) async {
      final _Harness h = _Harness(identities: const <LinkedIdentity>[_google]);
      h.repo.unlinkFailure = const CurrentPasswordInvalidFailure();
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();
      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();
      await _typePasswordAndSubmit(tester, 'Wrong1');
      expect(find.text(l10n.errCurrentPasswordInvalid), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('step_up_sheet')), findsOne);
      expect(h.social.events, isNot(contains('disconnect')));
    });

    testWidgets('IDENTITY_NOT_FOUND refreshes the list silently', (
      tester,
    ) async {
      final _Harness h = _Harness(identities: const <LinkedIdentity>[_google]);
      h.repo.unlinkFailure = const SocialAuthFailure(
        code: SocialAuthErrorCode.identityNotFound,
      );
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();
      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();
      await _typePasswordAndSubmit(tester, 'Beautica1');
      expect(h.repo.identitiesCalls, 2);
    });

    testWidgets('stale list: a 409 LAST_SIGN_IN_METHOD reloads the lists and '
        'disables unlink, with no message', (tester) async {
      final _Harness h = _Harness(identities: const <LinkedIdentity>[_google]);
      h.repo.unlinkFailure = const SocialAuthFailure(
        code: SocialAuthErrorCode.lastSignInMethod,
      );
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();
      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();
      await _typePasswordAndSubmit(tester, 'Beautica1');
      expect(find.byType(VelvetSnack), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const ValueKey<String>('step_up_sheet')), findsNothing);
      expect(h.repo.identitiesCalls, 2);
      expect(h.auth.refreshUserCalls, 1);
      expect(_noteText, findsNothing);
      expect(
        tester.widget<SettingsRow>(_k('signin-methods-google-unlink')).enabled,
        isFalse,
      );
    });

    testWidgets('a no-password account steps up with Google at SUBMIT; '
        'REAUTH_INVALID shows «Оберіть Google-акаунт»', (tester) async {
      // Two Google identities is not possible; use Apple + Google so the
      // Google unlink is allowed for a no-password account.
      final _Harness h = _Harness(
        hasPassword: false,
        identities: const <LinkedIdentity>[
          _google,
          LinkedIdentity(provider: SocialProvider.apple),
        ],
      );
      h.repo.unlinkFailure = const SocialAuthFailure(
        code: SocialAuthErrorCode.reauthInvalid,
      );
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();
      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();
      expect(h.social.authenticateCalls, 0, reason: 'not at open');
      await tester.tap(_k('reauth-google'));
      await tester.pumpAndSettle();
      expect(h.social.authenticateCalls, 1);
      final StepUp up = h.repo.unlinkCalls.single.stepUp;
      expect(up, isA<ReauthStepUp>());
      expect(
        find.textContaining('Оберіть Google-акаунт o***@gmail.com'),
        findsOneWidget,
      );
    });
  });

  group('M688 failures (M-Q3 / M-E11)', () {
    final List<(String, Failure, String Function(BuildContext))> failures =
        <(String, Failure, String Function(BuildContext))>[
          (
            'a network error',
            const NetworkFailure(),
            (BuildContext c) => const NetworkFailure().userMessage(c),
          ),
          (
            '429',
            const SocialAuthFailure(code: SocialAuthErrorCode.rateLimited),
            (BuildContext c) => const SocialAuthFailure(
              code: SocialAuthErrorCode.rateLimited,
            ).userMessage(c),
          ),
          (
            'SOCIAL_TOKEN_INVALID',
            const SocialAuthFailure(code: SocialAuthErrorCode.tokenInvalid),
            (BuildContext c) => l10n.socialErrFailed(l10n.socialProviderGoogle),
          ),
        ];
    for (final (
          String name,
          Failure failure,
          String Function(BuildContext) copy,
        )
        in failures) {
      for (final bool unlink in <bool>[false, true]) {
        testWidgets('${unlink ? 'unlink' : 'link'} $name → an error snack, the '
            'row is unchanged and tappable again', (tester) async {
          final _Harness h = _Harness(
            identities: unlink
                ? const <LinkedIdentity>[_google]
                : const <LinkedIdentity>[],
          );
          if (unlink) {
            h.repo.unlinkFailure = failure;
          } else {
            h.repo.linkGoogleFailure = failure;
          }
          await h.pump(tester);
          final Finder row = _k(
            unlink
                ? 'signin-methods-google-unlink'
                : 'signin-methods-google-link',
          );
          await tester.tap(row);
          await tester.pumpAndSettle();
          if (unlink) {
            await tester.tap(_k('unlink-confirm'));
            await tester.pumpAndSettle();
          }
          final BuildContext context = tester.element(
            find.byType(SignInMethodsSection),
          );

          await _typePasswordAndSubmit(tester, 'Beautica1');

          expectVelvetSnack(copy(context), variant: VelvetSnackVariant.error);
          expect(row, findsOneWidget);
          expect(h.social.events, isNot(contains('disconnect')));
          await pumpPastVelvetSnack(tester);
          await tester.tap(row);
          await tester.pumpAndSettle();
          expect(
            find.byKey(
              ValueKey<String>(
                unlink ? 'unlink_confirm_sheet' : 'step_up_sheet',
              ),
            ),
            findsOneWidget,
            reason: 'the busy flag was released',
          );
        });
      }
    }

    for (final (String name, SocialAuthAttempt attempt, bool unavailable)
        in <(String, SocialAuthAttempt, bool)>[
          ('unavailable', const SocialSignInUnavailable(), true),
          ('failed', const SocialSignInFailed('x'), false),
        ]) {
      testWidgets('picker $name on link → its copy, nothing linked', (
        tester,
      ) async {
        final _Harness h = _Harness(script: <SocialAuthAttempt>[attempt]);
        await h.pump(tester);
        await tester.tap(_k('signin-methods-google-link'));
        await tester.pumpAndSettle();

        await _typePasswordAndSubmit(tester, 'Beautica1');

        expectVelvetSnack(
          unavailable
              ? l10n.socialErrUnavailableDevice(l10n.socialProviderGoogle)
              : l10n.socialErrFailed(l10n.socialProviderGoogle),
          variant: VelvetSnackVariant.error,
        );
        expect(h.repo.linkGoogleCalls, isEmpty);
        await pumpPastVelvetSnack(tester);
      });
    }

    testWidgets('M-E11: 403 SOCIAL_PROVIDER_DISABLED on link → flags re-read '
        'once, the short copy, the link row gone', (tester) async {
      late FlippingSocialProviders flags;
      final _Harness h = _Harness();
      h.repo.linkGoogleFailure = const SocialAuthFailure(
        code: SocialAuthErrorCode.providerDisabled,
      );
      await h.pump(
        tester,
        providers: () => flags = FlippingSocialProviders(const <SocialProvider>{
          SocialProvider.google,
        }),
      );
      await tester.tap(_k('signin-methods-google-link'));
      await tester.pumpAndSettle();

      await _typePasswordAndSubmit(tester, 'Beautica1');

      expect(flags.refreshCalls, 1);
      expectVelvetSnack(
        l10n.socialProviderUnavailableShort(l10n.socialProviderGoogle),
        variant: VelvetSnackVariant.error,
      );
      expect(_k('signin-methods-google-link'), findsNothing);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('M-E9: the section disposed while the unlink confirmation is '
        'open → no throw, no unlink', (tester) async {
      final _Harness h = _Harness(identities: const <LinkedIdentity>[_google]);
      await h.pump(tester);
      await tester.tap(_k('signin-methods-google-unlink'));
      await tester.pumpAndSettle();

      h.shown.value = false;
      await tester.pumpAndSettle();
      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(h.repo.unlinkCalls, isEmpty);
      expect(find.byKey(const ValueKey<String>('step_up_sheet')), findsNothing);
    });
  });

  group('password row (D3)', () {
    testWidgets('A9. password row sends the initial OTP then navigates to '
        'RouteNames.changePassword', (tester) async {
      final _Harness h = _Harness();
      await h.pump(tester);
      await tester.tap(_k('signin-methods-password'));
      await tester.pumpAndSettle();
      // The OTP was sent BEFORE navigating — never navigate the user onto an
      // OTP entry screen for a code that was never actually dispatched.
      expect(h.repo.requestChangePasswordOtpCallCount, 1);
      expect(find.text('change-password'), findsOneWidget);
    });

    testWidgets('A10. password row shows an inline error and does NOT navigate '
        'when requestChangePasswordOtp fails (e.g. 429 cooldown)', (
      tester,
    ) async {
      final _Harness h = _Harness();
      h.repo.requestChangePasswordOtpResult = const ResendThrottledFailure(
        retryAfterSeconds: 42,
      );
      await h.pump(tester);
      await tester.tap(_k('signin-methods-password'));
      await tester.pumpAndSettle();
      expect(find.text('change-password'), findsNothing);
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(_k('signin-methods-password')),
      );
      expectVelvetSnack(
        l10n.verificationErrResendThrottled(42),
        variant: VelvetSnackVariant.error,
      );
      await pumpPastVelvetSnack(tester);
    });

    // mobile-perf MEDIUM fix (moved from settings_screen_test.dart, DEV-4) —
    // the row surfaces the in-flight OTP request (dimmed + spinner).
    testWidgets(
      'settings_change_password_row_shows_loading_during_otp_request',
      (tester) async {
        final Completer<void> completer = Completer<void>();
        final _Harness h = _Harness();
        h.repo.requestChangePasswordOtpDelay = completer.future;
        await h.pump(tester);

        expect(
          find.byKey(const ValueKey<String>('settings_row_loading')),
          findsNothing,
        );

        await tester.tap(_k('signin-methods-password'));
        await tester.pump(); // begin the async requestChangePasswordOtp call

        expect(
          find.byKey(const ValueKey<String>('settings_row_loading')),
          findsOneWidget,
        );
        final SettingsRow row = tester.widget(_k('signin-methods-password'));
        expect(row.loading, isTrue);

        // A second tap while loading is visibly absorbed — no second call.
        await tester.tap(_k('signin-methods-password'));
        await tester.pump();
        expect(h.repo.requestChangePasswordOtpCallCount, 1);

        completer.complete();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('settings_row_loading')),
          findsNothing,
        );
        expect(find.text('change-password'), findsOneWidget);
      },
    );

    // A1 (architect 2026-12-21): the OTP send holds the single flight.
    testWidgets('A1. while the code is being sent a Google row tap starts '
        'nothing; after it completes the row works again', (tester) async {
      final Completer<void> gate = Completer<void>();
      final _Harness h = _Harness();
      h.repo.requestChangePasswordOtpDelay = gate.future;
      await h.pump(tester);

      await tester.tap(_k('signin-methods-password'));
      await tester.pump();
      expect(h.repo.requestChangePasswordOtpCallCount, 1);

      await tester.tap(_k('signin-methods-google-link'));
      // fixed-wait-ok: the busy spinner never settles; one bounded frame step proves the sheet stayed
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey<String>('step_up_sheet')), findsNothing);
      expect(h.social.authenticateCalls, 0);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('change-password'), findsOneWidget);
      // Back to the section: the Google row opens the step-up sheet again.
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      await tester.tap(_k('signin-methods-google-link'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('step_up_sheet')),
        findsOneWidget,
      );
    });

    testWidgets('a no-password account sees «Створити» and a single flight', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      final _Harness h = _Harness(
        hasPassword: false,
        identities: const <LinkedIdentity>[_google],
      );
      h.repo.requestChangePasswordOtpDelay = gate.future;
      await h.pump(tester);
      final VoidCallback onTap = tester
          .widget<SettingsRow>(_k('signin-methods-password'))
          .onTap;
      onTap();
      onTap();
      await tester.pump();
      expect(h.repo.requestChangePasswordOtpCallCount, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('change-password'), findsOneWidget);
    });
  });

  // M678 (D5, AUTH-113, AUTH-D33) — the Apple row states and flows.
  group('Apple row (M678 D5)', () {
    const LinkedIdentity apple = LinkedIdentity(
      provider: SocialProvider.apple,
      maskedEmail: 'x***@privaterelay.appleid.com',
    );

    FakeSocialSignInService appleFake() =>
        FakeSocialSignInService()
          ..fallback = const SocialCredential(
            provider: SocialProvider.apple,
            token: 'apple-id-token',
            authorizationCode: 'code',
            rawNonce: 'raw',
          );

    testWidgets('an ANDROID account with an Apple identity (Apple off): the '
        'unlink row only, «Відключити» in the confirmation', (tester) async {
      final FakeSocialSignInService appleSvc = appleFake();
      final _Harness h = _Harness(identities: const <LinkedIdentity>[apple]);
      await h.pump(
        tester,
        extra: <Object>[
          appleSocialSignInServiceProvider.overrideWithValue(appleSvc),
        ],
      );

      expect(_k('signin-methods-apple-unlink'), findsOneWidget);
      expect(_k('signin-methods-apple'), findsNothing);
      expect(_k('signin-methods-apple-link'), findsNothing);
      expect(
        tester.widget<SettingsRow>(_k('signin-methods-apple-unlink')).enabled,
        isTrue,
      );

      await tester.tap(_k('signin-methods-apple-unlink'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('unlink_confirm_sheet_apple')),
        findsOneWidget,
      );
      expect(find.text(l10n.signInUnlinkConfirm('Apple')), findsOneWidget);
      expect(find.textContaining('privaterelay.appleid.com'), findsOneWidget);

      await tester.tap(_k('unlink-confirm'));
      await tester.pumpAndSettle();
      await _typePasswordAndSubmit(tester, 'Beautica1');

      expect(h.repo.unlinkCalls.single.provider, SocialProvider.apple);
      // The UNLINKED provider's device state, never Google's.
      expect(appleSvc.events, contains('disconnect'));
      expect(h.social.events, isNot(contains('disconnect')));
      expectVelvetSnack('Apple відключено');
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('ANDROID, Apple ON, no identity: no Apple row, link is never '
        'offered', (tester) async {
      await _Harness(
        enabled: const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        },
      ).pump(tester);

      expect(_k('signin-methods-apple'), findsNothing);
      expect(_k('signin-methods-apple-link'), findsNothing);
      expect(_k('signin-methods-apple-unlink'), findsNothing);
    });

    testWidgets('Apple OFF, no identity: the disabled «Незабаром» row', (
      tester,
    ) async {
      await _Harness().pump(tester);

      expect(
        tester.widget<SettingsRow>(_k('signin-methods-apple')).enabled,
        isFalse,
      );
      expect(_k('signin-methods-apple-link'), findsNothing);
    });

    testWidgets('iOS, Apple ON, no identity: the link row; the step-up runs '
        'then Apple at submit, and linkApple gets the token', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final FakeSocialSignInService appleSvc = appleFake();
      final _Harness h = _Harness(
        enabled: const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        },
      );
      await h.pump(
        tester,
        extra: <Object>[
          appleSocialSignInServiceProvider.overrideWithValue(appleSvc),
        ],
      );

      expect(_k('signin-methods-apple'), findsNothing);
      expect(
        tester.widget<SettingsRow>(_k('signin-methods-apple-link')).enabled,
        isTrue,
      );

      await tester.tap(_k('signin-methods-apple-link'));
      await tester.pumpAndSettle();
      expect(appleSvc.authenticateCalls, 0, reason: 'not at open (R-MS12)');

      await _typePasswordAndSubmit(tester, 'Beautica1');

      expect(appleSvc.authenticateCalls, 1);
      expect(h.social.authenticateCalls, 0);
      expect(h.repo.linkAppleCalls.single.identityToken, 'apple-id-token');
      expect(h.repo.linkGoogleCalls, isEmpty);
      expect(_k('signin-methods-apple-unlink'), findsOneWidget);
      expectVelvetSnack('Apple підключено');
      await pumpPastVelvetSnack(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
