// Phase 2.5 — Widget tests for LoginScreen (VelvetTouch neumorphic redesign).
//
// Tests use a minimal GoRouter (initial route = /login → LoginScreen) so that
// context.go / context.push work inside the widget under test. Auth state is
// controlled via ProviderScope overrides.
//
// Design change notes (glassmorphism → VelvetTouch):
//   - Keys renamed: field-email→login_email, field-password→login_password,
//     btn-submit-login→login_submit, btn-forgot-password→login_forgot,
//     btn-go-to-register→login_signup.
//   - No Form wrapper — validation uses inline errorText on NeumorphicTextField.
//   - No BackdropFilter / GlassCard — no glassmorphism tests.
//   - NeumorphicButton owns its own disabled state (onPressed=null).
//   - AuthBanner shown when auth returns EMAIL_NOT_VERIFIED UnauthorizedFailure.
//
// Covered scenarios:
//   1. Valid email + password → submit → login(email, password) is called.
//   2. Invalid email → inline errorText shown on email field, login NOT called.
//   3. While loading (AsyncLoading state) → NeumorphicButton shows spinner,
//      label text is not visible.
//   4. login() results in AsyncError(UnauthorizedFailure) → VelvetSnack shown.
//   5. login_signup key is present in the widget tree.
//   6. Tapping login_signup navigates to /register/role.
//   7. Tapping login_forgot navigates to /forgot-password.
//   8. EMAIL_NOT_VERIFIED error → AuthBanner shown, no VelvetSnack.

import 'dart:async';

import 'package:flutter/services.dart';

import '../../../helpers/fakes/fake_social_ticket_clock.dart';

import 'package:beautica_mobile/core/time/social_ticket_clock.dart';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/error_mapper_interceptor.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/http_auth_repository.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/social_buttons_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/login_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/auth_scaffold.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import '../../../helpers/fakes/fake_social_providers.dart';
import 'package:beautica_mobile/core/diagnostics/crash_reporting_enabled_provider.dart';
import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/features/auth/data/apple_name_cache.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/presentation/social_flow_provider.dart';
import 'package:beautica_mobile/features/auth/state/register_draft_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:flutter/semantics.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';
import 'package:go_router/go_router.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

import 'package:beautica_mobile/features/auth/state/login_notice_notifier.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/velvet_snack_matchers.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Builds a minimal test router with LoginScreen at /login.
GoRouter _makeRouter() => GoRouter(
  initialLocation: RouteNames.login,
  redirect: (context, state) => null,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.login,
      builder: (context, state) => const LoginScreen(),
    ),
    GoRoute(
      path: RouteNames.registerRole,
      builder: (context, state) =>
          const Scaffold(body: Center(child: Text('role-selection'))),
    ),
    GoRoute(
      path: RouteNames.home,
      builder: (context, state) =>
          const Scaffold(body: Center(child: Text('home'))),
    ),
    // Phase 13.1 — CLIENT post-login landing (the 5-tab client shell root).
    GoRoute(
      path: RouteNames.clientHome,
      builder: (context, state) =>
          const Scaffold(body: Center(child: Text('client-home'))),
    ),
    GoRoute(
      path: RouteNames.forgotPassword,
      builder: (context, state) =>
          const Scaffold(body: Center(child: Text('forgot-password'))),
    ),
    GoRoute(
      path: RouteNames.verification,
      builder: (context, state) =>
          const Scaffold(body: Center(child: Text('verification'))),
    ),
  ],
);

/// Invite-accept post-success failure design (2026-09-01) — seeds
/// [loginNoticeProvider] with a fixed initial state instead of `null`.
///
/// Unlike a pure stub, this is a REAL [LoginNotice] with a non-null starting
/// value — its inherited `show`/`clear` methods run unchanged, so
/// `LoginScreen`'s real post-frame `clear()` call genuinely mutates this
/// notifier's state (see test 18, which relies on that).
class _SeededLoginNotice extends LoginNotice {
  _SeededLoginNotice(this._seed);

  final LoginNoticeState? _seed;

  @override
  LoginNoticeState? build() => _seed;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// Records every value written to secure storage.
final class _RecordingStorage extends FakeSecureStorage {
  final List<String> written = <String>[];

  @override
  Future<void> writeRefreshToken(String token) {
    written.add(token);
    return super.writeRefreshToken(token);
  }

  @override
  Future<void> writeUserJson(String json) {
    written.add(json);
    return super.writeUserJson(json);
  }

  @override
  Future<void> writePendingLocality(String json) {
    written.add(json);
    return super.writePendingLocality(json);
  }

  @override
  Future<void> writeLastSalon(String json) {
    written.add(json);
    return super.writeLastSalon(json);
  }

  @override
  Future<void> writePendingPick(String json) {
    written.add(json);
    return super.writePendingPick(json);
  }
}

final class _RecordingDiagnostics implements DiagnosticsStore {
  final List<String> written = <String>[];
  final Map<String, String> _data = <String, String>{};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    written.add(value);
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async => _data.remove(key);
}

void main() {
  group('LoginScreen', () {
    // -----------------------------------------------------------------------
    // Test 1 — Valid form submits login(email, password)
    // -----------------------------------------------------------------------
    testWidgets('1. valid email + password → login(email, password) called', (
      tester,
    ) async {
      final repo = FakeAuthRepository();
      final storage = FakeSecureStorage();
      final router = _makeRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: [
            socialProvidersProvider.overrideWith(FakeSocialProviders.new),
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => storage),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // M515 (AUTH-46) — one «Телефон або email» field.
      final l10n = lookupAppLocalizations(const Locale('uk'));
      expect(find.text(l10n.loginIdentifierHint), findsOneWidget);
      expect(find.text(l10n.loginIdentifierLabel), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('login_email')),
        'test@example.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('login_password')),
        'secret123',
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('login_submit')),
      );
      // NeumorphicButton is a GestureDetector at its root — tap it.
      await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
      await tester.pumpAndSettle();

      expect(repo.loginCalls, hasLength(1));
      expect(repo.loginCalls.first.email, equals('test@example.com'));
      expect(repo.loginCalls.first.password, equals('secret123'));
    });

    // -----------------------------------------------------------------------
    // Test 2 — Invalid email → inline errorText shown, login NOT called
    // -----------------------------------------------------------------------
    testWidgets(
      '2. junk without «@» → «Потрібен український мобільний номер», login '
      'not called (M515 classifier)',
      (tester) async {
        final repo = FakeAuthRepository();
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => repo),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter a clearly invalid email (no @ sign).
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          'not-an-email',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_password')),
          'password',
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_submit')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
        await tester.pump();

        // NeumorphicTextField renders inline errorText below the field.
        final l10n = AppLocalizations.of(
          tester.element(find.byKey(const ValueKey<String>('login_email'))),
        );
        expect(find.text(l10n.errPhoneNotUaMobile), findsOneWidget);

        // No login call should have been made.
        expect(repo.loginCalls, isEmpty);

        // A malformed email («@», no domain) still gets the email error.
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          'anna@',
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
        await tester.pump();
        expect(find.text(l10n.errEmailInvalid), findsOneWidget);
        expect(repo.loginCalls, isEmpty);

        // A UA mobile in local form is normalised to +380 on the wire.
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          '067 123 45 67',
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
        await tester.pumpAndSettle();
        expect(repo.loginCalls.single.email, '+380671234567');
      },
    );

    // -----------------------------------------------------------------------
    // Test 3 — While loading → NeumorphicButton shows spinner, label hidden
    // -----------------------------------------------------------------------
    testWidgets(
      '3. while AsyncLoading → NeumorphicButton shows CircularProgressIndicator '
      'and label text is not visible',
      (tester) async {
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authProvider.overrideWith(() => _LoadingAuthNotifier()),
              authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        // pumpAndSettle would hang — the Completer never completes.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          find.byType(CircularProgressIndicator),
          findsOneWidget,
          reason:
              'NeumorphicButton must show a CircularProgressIndicator when '
              'loading == true',
        );

        // The label text must NOT be visible — the spinner replaces it.
        final l10n = lookupAppLocalizations(const Locale('uk'));
        expect(
          find.text(l10n.loginSubmit),
          findsNothing,
          reason:
              'NeumorphicButton label must be hidden while loading == true; '
              'only the CircularProgressIndicator is shown',
        );
      },
    );

    // -----------------------------------------------------------------------
    // Test 4 — wrong-password 401 → VelvetSnack shows InvalidCredentialsFailure
    //          message, NOT the session-expiry message (critical bug fix)
    //
    // The repository remaps plain UnauthorizedFailure (emailNotVerified=false)
    // to InvalidCredentialsFailure so the login screen shows "Incorrect email
    // or password" rather than "Session expired. Sign in again."
    // -----------------------------------------------------------------------
    testWidgets(
      '4. wrong-password 401 → VelvetSnack shows errInvalidCredentials, '
      'NOT errUnauthorized (session-expiry copy)',
      (tester) async {
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authProvider.overrideWith(
                () => _InvalidCredentialsAuthNotifier(),
              ),
              authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter a syntactically valid email + password so local validation passes.
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          'user@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_password')),
          'wrongpassword',
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_submit')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
        await pumpVelvetSnackIn(tester);

        // l10n resolved from a still-mounted widget — the VelvetSnack overlay
        // entry is a sibling of the routed screen subtree (root Overlay), not
        // a descendant, so it cannot supply its own BuildContext for lookup.
        final l10n = AppLocalizations.of(
          tester.element(find.byKey(const ValueKey<String>('login_email'))),
        );

        // Must show the specific wrong-credentials message, as an error snack.
        expectVelvetSnack(
          l10n.errInvalidCredentials,
          variant: VelvetSnackVariant.error,
        );

        // Must NOT show the misleading session-expiry message.
        expect(
          find.text(l10n.errUnauthorized),
          findsNothing,
          reason:
              'errUnauthorized (session-expiry copy) must NOT appear for '
              'wrong-password 401s on the login screen',
        );

        // Drain the dwell Timer so it does not leak past the test.
        await pumpPastVelvetSnack(tester);
      },
    );

    // -----------------------------------------------------------------------
    // Test 5 — login_signup key exists
    // -----------------------------------------------------------------------
    testWidgets('5. login_signup key is present in the widget tree', (
      tester,
    ) async {
      final repo = FakeAuthRepository();
      final storage = FakeSecureStorage();
      final router = _makeRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: [
            socialProvidersProvider.overrideWith(FakeSocialProviders.new),
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => storage),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('login_signup')),
        findsOneWidget,
      );
    });

    // -----------------------------------------------------------------------
    // Test 6 — Tapping login_signup navigates to /register/role
    // -----------------------------------------------------------------------
    testWidgets(
      '6. tapping login_signup navigates to /register/role placeholder',
      (tester) async {
        final repo = FakeAuthRepository();
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => repo),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_signup')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('login_signup')));
        await tester.pumpAndSettle();

        expect(find.text('role-selection'), findsOneWidget);
      },
    );

    // -----------------------------------------------------------------------
    // Test 7 — Tapping login_forgot navigates to /forgot-password
    // -----------------------------------------------------------------------
    testWidgets('7. login_forgot navigates to /forgot-password', (
      tester,
    ) async {
      final repo = FakeAuthRepository();
      final storage = FakeSecureStorage();
      final router = _makeRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: [
            socialProvidersProvider.overrideWith(FakeSocialProviders.new),
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => storage),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('login_forgot')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('login_forgot')));
      await tester.pumpAndSettle();

      expect(find.text('forgot-password'), findsOneWidget);
      // No login attempt was made by tapping the link.
      expect(repo.loginCalls, isEmpty);
    });

    // -----------------------------------------------------------------------
    // Test 9 — Successful login as CLIENT → navigates to /home (client shell)
    //
    // FakeAuthRepository._defaultUser has role=independentMaster, so we must
    // override meResult to return a client-role user — otherwise the screen
    // dispatches to /master/profile (not /home) and the test router has no
    // such route. Phase 13.1: CLIENT now lands on the 5-tab client shell at
    // RouteNames.clientHome ('/home'), not RouteNames.home ('/').
    // -----------------------------------------------------------------------
    testWidgets(
      '9. successful login (CLIENT role) → navigates to client home shell',
      (tester) async {
        const clientUser = User(
          id: 'u-client',
          email: 'client@example.com',
          role: UserRole.client,
          firstName: 'Test',
          lastName: 'Client',
        );
        final repo = FakeAuthRepository()..meResult = clientUser;
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => repo),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          'client@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_password')),
          'secret123',
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_submit')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
        await tester.pumpAndSettle();

        // CLIENT role → LoginScreen must call context.go(RouteNames.clientHome).
        expect(
          find.text('client-home'),
          findsOneWidget,
          reason:
              'LoginScreen must navigate to /home (client shell) for a CLIENT '
              'role; the test router renders "client-home" text on that route',
        );
      },
    );

    // -----------------------------------------------------------------------
    // Test 9b — Successful login as INDEPENDENT_MASTER → navigates to
    //           /master/profile
    //
    // LoginScreen dispatches post-login navigation based on role:
    //   - INDEPENDENT_MASTER → RouteNames.masterProfile (/master/profile)
    //   - CLIENT             → RouteNames.clientHome (/home, 5-tab shell)
    //   - all other roles    → RouteNames.home (/)
    //
    // A dedicated router is used here because the shared _makeRouter() does
    // not register /master/profile; adding it there would make other tests
    // that assert "home" fragile if the default user role ever changes.
    // -----------------------------------------------------------------------
    testWidgets('9b. successful login (INDEPENDENT_MASTER role) → navigates to '
        '/master/profile', (tester) async {
      const masterUser = User(
        id: 'u-master',
        email: 'master@example.com',
        role: UserRole.independentMaster,
        firstName: 'Test',
        lastName: 'Master',
      );
      final repo = FakeAuthRepository()..meResult = masterUser;
      final storage = FakeSecureStorage();

      // Local router that adds /master/profile to the standard routes.
      final router = GoRouter(
        initialLocation: RouteNames.login,
        redirect: (context, state) => null,
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.login,
            builder: (context, state) => const LoginScreen(),
          ),
          GoRoute(
            path: RouteNames.registerRole,
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('role-selection'))),
          ),
          GoRoute(
            path: RouteNames.home,
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('home'))),
          ),
          GoRoute(
            path: RouteNames.forgotPassword,
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('forgot-password'))),
          ),
          GoRoute(
            path: RouteNames.verification,
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('verification'))),
          ),
          GoRoute(
            path: RouteNames.masterProfile,
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('master-profile'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: [
            socialProvidersProvider.overrideWith(FakeSocialProviders.new),
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => storage),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('login_email')),
        'master@example.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('login_password')),
        'secret123',
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('login_submit')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
      await tester.pumpAndSettle();

      // INDEPENDENT_MASTER → LoginScreen must call
      // context.go(RouteNames.masterProfile).
      expect(
        find.text('master-profile'),
        findsOneWidget,
        reason:
            'LoginScreen must navigate to /master/profile for an '
            'INDEPENDENT_MASTER role; the test router renders '
            '"master-profile" text on that route',
      );

      // Confirm home screen was NOT rendered.
      expect(
        find.text('home'),
        findsNothing,
        reason:
            'INDEPENDENT_MASTER must not land on the home screen — '
            'only CLIENT and other non-master roles go there',
      );
    });

    // -----------------------------------------------------------------------
    // Test 10 — Empty password → inline errorText shown, login NOT called
    // -----------------------------------------------------------------------
    testWidgets(
      '10. empty password → errPasswordRequired shown on field, login not called',
      (tester) async {
        final repo = FakeAuthRepository();
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => repo),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Valid email, but password field left empty.
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          'valid@example.com',
        );
        // Explicitly clear the password field (default is empty, but be explicit).
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_password')),
          '',
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_submit')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
        await tester.pump();

        // NeumorphicTextField renders inline errorText for the password field.
        final l10n = AppLocalizations.of(
          tester.element(find.byKey(const ValueKey<String>('login_password'))),
        );
        expect(
          find.text(l10n.errPasswordRequired),
          findsOneWidget,
          reason:
              'validatePassword must return errPasswordRequired for empty input '
              'and LoginScreen must surface it as inline errorText',
        );

        // No network call should have been made.
        expect(repo.loginCalls, isEmpty);
      },
    );

    // -----------------------------------------------------------------------
    // Test 11 — AuthBanner action tap → navigates to /verification
    // -----------------------------------------------------------------------
    testWidgets(
      '11. tapping AuthBanner action after EMAIL_NOT_VERIFIED navigates to '
      '/verification',
      (tester) async {
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authProvider.overrideWith(() => _UnverifiedAuthNotifier()),
              authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Trigger the EMAIL_NOT_VERIFIED state.
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          'unverified@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_password')),
          'password',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_submit')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
        await tester.pumpAndSettle();

        // AuthBanner must be present before we tap its action.
        expect(find.byType(AuthBanner), findsOneWidget);

        // Tap the action GestureDetector by its stable ValueKey — locale-
        // independent and survives copy changes.
        await tester.tap(
          find.byKey(const ValueKey<String>('auth_banner_action')),
        );
        await tester.pumpAndSettle();

        // The test router renders "verification" text at /verification.
        expect(
          find.text('verification'),
          findsOneWidget,
          reason:
              'Tapping the AuthBanner action must navigate to /verification '
              'so the user can complete email verification without re-entering '
              'their address',
        );
      },
    );

    // -----------------------------------------------------------------------
    // Test 8 — EMAIL_NOT_VERIFIED → AuthBanner shown, no VelvetSnack
    // -----------------------------------------------------------------------
    testWidgets(
      '8. EMAIL_NOT_VERIFIED error → AuthBanner shown instead of VelvetSnack',
      (tester) async {
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authProvider.overrideWith(() => _UnverifiedAuthNotifier()),
              authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          'unverified@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_password')),
          'password',
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_submit')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));
        await tester.pumpAndSettle();

        // AuthBanner must be visible (rendered as a NeumorphicCard inside the
        // auth_scaffold.dart AuthBanner widget).
        expect(
          find.byType(AuthBanner),
          findsOneWidget,
          reason:
              'AuthBanner must appear when login returns EMAIL_NOT_VERIFIED; '
              'no VelvetSnack should be shown',
        );

        // No VelvetSnack should appear for the unverified case.
        expect(
          find.byType(VelvetSnack),
          findsNothing,
          reason:
              'VelvetSnack must NOT appear for EMAIL_NOT_VERIFIED — '
              'the AuthBanner is the inline feedback for this state',
        );
      },
    );

    // -----------------------------------------------------------------------
    // Test 12 — VelvetLogo present; VelvetHeader absent (layout regression)
    //
    // Phase 2.x replaced `VelvetHeader()` on the login screen with
    // `Center(child: VelvetLogo(compact: true))` so the logo sits at the same
    // vertical position as the icon tiles on the register/wizard screens.
    // -----------------------------------------------------------------------
    testWidgets('12. VelvetLogo(compact) is present and VelvetHeader is absent '
        '(layout parity with wizard icon tiles)', (tester) async {
      final repo = FakeAuthRepository();
      final storage = FakeSecureStorage();
      final router = _makeRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: [
            socialProvidersProvider.overrideWith(FakeSocialProviders.new),
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => storage),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The compact VelvetLogo must be rendered exactly once.
      expect(
        find.byType(VelvetLogo),
        findsOneWidget,
        reason:
            'LoginScreen must render VelvetLogo(compact: true) after '
            'VelvetHeader was replaced in the Phase 2.x layout alignment.',
      );

      // VelvetHeader must NOT be in the tree — it carries extra topSpacing
      // (VelvetSpacing.sm) that offset the logo below the wizard icon tiles.
      expect(
        find.byType(VelvetHeader),
        findsNothing,
        reason:
            'VelvetHeader must be absent — it was replaced with '
            'Center(child: VelvetLogo(compact: true)) + SizedBox(lg) '
            'so the logo aligns with icon tiles on all other auth screens.',
      );

      // VelvetLogo must render the wordmark text.
      expect(
        find.text('beautica'),
        findsOneWidget,
        reason: 'VelvetLogo must render the "beautica" wordmark text.',
      );
    });

    // -----------------------------------------------------------------------
    // Test 14 — ScreenProtector guard: kDebugMode skips preventScreenshotOn/Off
    //
    // LoginScreen does NOT call ScreenProtector directly. It captures the
    // app-wide ref-counted ScreenProtectionManager in initState
    // (`ref.read(screenProtectionProvider)..acquire()`) and calls `release()`
    // in dispose; the manager is the single owner that talks to the
    // screen_protector plugin, and it is internally `!kDebugMode`-guarded. In
    // the test runner kDebugMode == true, so the platform-channel calls are
    // intentionally suppressed.
    //
    // This test exists to catch the regression where the guard is removed (e.g.
    // the `!kDebugMode` condition is accidentally deleted).  Without the guard,
    // the un-mocked `screen_protector` MethodChannel throws a
    // MissingPluginException and the test fails — proving the guard is gone.
    //
    // STALE-COMMENT CORRECTION 2026-08-20: this block used to say the manager
    // mirrored MainActivity's `if (!BuildConfig.DEBUG) { setFlags(FLAG_SECURE) }`.
    // That FLAG_SECURE baseline is GONE — screenshots, screen recording and
    // casting are now allowed by explicit product decision (see the header of
    // `lib/core/security/screen_protection.dart`). The manager's only remaining
    // native call is the iOS app-switcher blur, still `!kDebugMode`-guarded, so
    // the assertions below are unchanged and still valid: they only prove the
    // screen mounts and disposes without hitting an unmocked platform channel.
    // The test NAME and the `reason:` strings still say
    // `preventScreenshotOn/Off`; nothing calls those any more, so those
    // mentions are stale too — left untouched because they are assertion
    // arguments, not comments. Read them as "the guarded native call".
    //
    // Cannot verify Android window attributes from flutter_test —
    // that is a native platform concern only verifiable via manual device testing
    // or an instrumented Espresso test.  See: manual verification checklist in
    // the QA audit report for this fix.
    // -----------------------------------------------------------------------
    testWidgets(
      '14. ScreenProtector guard: LoginScreen mounts and disposes without a '
      'platform-channel exception (kDebugMode skips preventScreenshotOn/Off)',
      (tester) async {
        final repo = FakeAuthRepository();
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => repo),
              secureStorageProvider.overrideWith((_) => storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Mounted cleanly — initState ran, no platform-channel exception.
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason:
              'LoginScreen must mount cleanly — ScreenProtector.preventScreenshotOn() '
              'is guarded by !kDebugMode and must not hit the platform channel '
              'in the test runner.',
        );

        // Dispose the screen by replacing the widget tree.
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
        );
        await tester.pump();

        expect(find.byType(LoginScreen), findsNothing);
        expect(
          tester.takeException(),
          isNull,
          reason:
              'LoginScreen must dispose cleanly — ScreenProtector.preventScreenshotOff() '
              'is guarded by !kDebugMode and must not hit the platform channel '
              'in the test runner.',
        );
      },
    );
  });

  // =========================================================================
  // Invite-accept post-success failure design (2026-09-01) — items 17-18 of
  // the mobile-qa test plan: the one-shot hand-off notice from a spent/
  // unreachable invite (or verify) flow into LoginScreen.
  // =========================================================================
  group('LoginScreen — invite-accept hand-off notice', () {
    // -----------------------------------------------------------------------
    // item 17a — notice seeded → AuthBanner shows the reason's copy AND the
    // email field is prefilled.
    // -----------------------------------------------------------------------
    testWidgets(
      '17a. loginNoticeProvider seeded with inviteNoLongerValid + email → '
      'AuthBanner shows the matching ARB copy, login_email is prefilled',
      (tester) async {
        final repo = FakeAuthRepository();
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => repo),
              secureStorageProvider.overrideWith((_) => storage),
              loginNoticeProvider.overrideWith(
                () => _SeededLoginNotice((
                  reason: InviteHandoffReason.inviteNoLongerValid,
                  email: 'masha@salon.ua',
                )),
              ),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pump(); // build
        await tester.pump(); // post-frame callback fires (clears the notice)

        final l10n = lookupAppLocalizations(const Locale('uk'));
        expect(find.byType(AuthBanner), findsOneWidget);
        expect(
          find.text(l10n.inviteHandoffNoLongerValid),
          findsOneWidget,
          reason:
              'the banner copy must come from the reason-specific ARB key, '
              'not the generic errUnknown/errValidation fallback',
        );

        final emailField = tester.widget<NeumorphicTextField>(
          find.byKey(const ValueKey<String>('login_email')),
        );
        expect(
          emailField.controller.text,
          'masha@salon.ua',
          reason: 'the invited email must prefill login_email on first mount',
        );
      },
    );

    // -----------------------------------------------------------------------
    // item 17b — no notice → screen renders exactly as today (no banner).
    // -----------------------------------------------------------------------
    testWidgets(
      '17b. loginNoticeProvider null (the ordinary case) → no AuthBanner, '
      'login_email stays empty',
      (tester) async {
        final repo = FakeAuthRepository();
        final storage = FakeSecureStorage();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => repo),
              secureStorageProvider.overrideWith((_) => storage),
              // loginNoticeProvider left at its real default (null) —
              // exercises the REAL LoginNotice, not a seeded stub.
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AuthBanner), findsNothing);
        final emailField = tester.widget<NeumorphicTextField>(
          find.byKey(const ValueKey<String>('login_email')),
        );
        expect(emailField.controller.text, isEmpty);
      },
    );

    // -----------------------------------------------------------------------
    // item 18 — notice cleared after the first frame: a SECOND mount on the
    // SAME provider container (so the real notifier's cleared state
    // survives across mounts) must show no banner.
    // -----------------------------------------------------------------------
    testWidgets(
      '18. notice cleared after the first frame — a second LoginScreen '
      'mount on the same container shows no banner',
      (tester) async {
        final repo = FakeAuthRepository();
        final storage = FakeSecureStorage();

        final container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: [
            socialProvidersProvider.overrideWith(FakeSocialProviders.new),
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => storage),
            loginNoticeProvider.overrideWith(
              () => _SeededLoginNotice((
                reason: InviteHandoffReason.accountReady,
                email: null,
              )),
            ),
          ],
        );
        addTearDown(container.dispose);

        Widget buildApp() => UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: LoginScreen(),
          ),
        );

        // First mount: the seeded notice is visible on the first frame...
        await tester.pumpWidget(buildApp());
        await tester.pump(); // build (initState reads the seeded notice)
        expect(find.byType(AuthBanner), findsOneWidget);

        // ...then the post-frame callback clears it on the REAL notifier.
        await tester.pumpAndSettle();
        expect(
          container.read(loginNoticeProvider),
          isNull,
          reason:
              'LoginScreen must clear loginNoticeProvider after its first '
              'frame so a later, unrelated login never re-shows it',
        );

        // Unmount, then remount a FRESH LoginScreen State on the SAME
        // container — proves the clear was durable, not merely local to the
        // first State instance.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: SizedBox.shrink()),
          ),
        );
        await tester.pump();

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(
          find.byType(AuthBanner),
          findsNothing,
          reason: 'a second mount must not resurrect an already-cleared notice',
        );
      },
    );

    // -----------------------------------------------------------------------
    // Keyboard Enter + same-frame CTA tap → exactly ONE login.
    // -----------------------------------------------------------------------
    // The password field's `onSubmitted` calls `_submit` directly, outside
    // the CTA's `onPressedAsync` busy flag; only the screen's synchronous
    // `_submitInFlight` guard stops the second concurrent login (which would
    // overwrite the refresh token and orphan the first session). No pump
    // between the Enter and the tap: a pump lets `isLoading` disable both.
    // Anti-vacuity: drop the `_submitInFlight` early-return and this goes RED
    // with 2 calls (verified when written).
    testWidgets(
      'Enter + same-frame tap on login_submit → exactly 1 login call',
      (tester) async {
        final _GatedAuthNotifier notifier = _GatedAuthNotifier();
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
              secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
              authProvider.overrideWith(() => notifier),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('login_email')),
          'test@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('login_password')),
          'Secret123',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_submit')),
        );
        await tester.pump();

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.tap(find.byKey(const ValueKey<String>('login_submit')));

        expect(notifier.loginCalls, 1);

        notifier.gate.complete();
        await tester.pumpAndSettle();
        expect(notifier.loginCalls, 1);
      },
    );
  });

  group('LoginScreen — real auth stack (fix/login-unverified-403)', () {
    // -----------------------------------------------------------------------
    // Test 19 — regression (fix/login-unverified-403): the REAL prod 403
    // EMAIL_NOT_VERIFIED body, driven through the real ErrorMapperInterceptor
    // + HttpAuthRepository + AuthNotifier (only the socket is faked), shows
    // the verify banner — and its action carries the email to /verification.
    // Tests 8/11 stub the notifier with a hand-built UnauthorizedFailure,
    // which is exactly why CI stayed green while prod showed a generic error.
    // -----------------------------------------------------------------------
    testWidgets(
      '19. real 403 EMAIL_NOT_VERIFIED through the interceptor → verify '
      'banner, no snack; action pushes /verification with the email',
      (tester) async {
        const String email = 'unverified@example.com';
        final h = _RealAuthStackHarness()..stubLogin403EmailNotVerified(email);
        addTearDown(h.router.dispose);

        await tester.pumpWidget(h.app());
        await tester.pumpAndSettle();
        await h.submit(tester, email);

        final l10n = lookupAppLocalizations(const Locale('uk'));
        final Finder banner = find.byKey(
          const Key('login-email-not-verified-banner'),
        );
        expect(banner, findsOneWidget, reason: '403 must surface the banner');
        expect(
          tester.widget<AuthBanner>(banner).message,
          l10n.loginUnverifiedMessage,
        );
        expect(find.byType(VelvetSnack), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('auth_banner_action')),
        );
        await tester.pumpAndSettle();
        expect(h.verificationExtra, email);
      },
    );
  });

  // =========================================================================
  // Phase 678 (D4) — the Apple cells of the visibility table on the login screen
  // =========================================================================
  group('LoginScreen — Apple (phase 678, D4 table)', () {
    const Key google = ValueKey<String>('login-google');
    const Key apple = ValueKey<String>('login-apple');
    const Key appleSoon = ValueKey<String>('social_apple_soon');

    late FakeAuthRepository repo;
    late FakeSocialSignInService googleService;
    late FakeSocialSignInService appleService;

    Future<void> pumpLogin(
      WidgetTester tester, {
      required TargetPlatform platform,
      required Set<SocialProvider> enabled,
    }) async {
      debugDefaultTargetPlatformOverride = platform;
      repo = FakeAuthRepository();
      googleService = FakeSocialSignInService();
      appleService = FakeSocialSignInService()
        ..fallback = const SocialCredential(
          provider: SocialProvider.apple,
          token: 'apple-id-token',
          authorizationCode: 'code',
          rawNonce: 'raw',
        );
      final GoRouter r = _makeRouter();
      addTearDown(r.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: [
            socialProvidersProvider.overrideWith(
              FakeSocialProviders.with_(enabled),
            ),
            socialSignInServiceProvider.overrideWithValue(googleService),
            // M688 (M-A1): an iOS build with the Google iOS client id baked in.
            googleIosConfiguredProvider.overrideWithValue(true),
            appleSocialSignInServiceProvider.overrideWithValue(appleService),
            // No platform channel in a widget test: an in-memory name cache.
            appleNameCacheProvider.overrideWithValue(
              AppleNameCache(
                store: _MemDiagnosticsStore(),
                clock: () => DateTime.utc(2026, 12, 21, 12),
              ),
            ),
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
          ],
          child: MaterialApp.router(
            routerConfig: r,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Android + GOOGLE only: Google + the disabled Apple', (
      tester,
    ) async {
      await pumpLogin(
        tester,
        platform: TargetPlatform.android,
        enabled: const <SocialProvider>{SocialProvider.google},
      );

      expect(find.byKey(google), findsOneWidget);
      expect(find.byKey(appleSoon), findsOneWidget);
      expect(find.byKey(apple), findsNothing);
      // Reset INSIDE the body: the foundation-var invariant runs before
      // tearDowns.
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Android + both: Google only, no Apple widget at all', (
      tester,
    ) async {
      await pumpLogin(
        tester,
        platform: TargetPlatform.android,
        enabled: const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        },
      );

      expect(find.byKey(google), findsOneWidget);
      expect(find.byKey(appleSoon), findsNothing);
      expect(find.byKey(apple), findsNothing);
      expect(find.byKey(const ValueKey<String>('social_apple')), findsNothing);
      // Reset INSIDE the body: the foundation-var invariant runs before
      // tearDowns.
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iOS + GOOGLE only: only the disabled Apple (AUTH-113)', (
      tester,
    ) async {
      await pumpLogin(
        tester,
        platform: TargetPlatform.iOS,
        enabled: const <SocialProvider>{SocialProvider.google},
      );

      expect(find.byKey(appleSoon), findsOneWidget);
      expect(find.byKey(google), findsNothing);
      expect(find.byKey(apple), findsNothing);
      // Reset INSIDE the body: the foundation-var invariant runs before
      // tearDowns.
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iOS + both: Apple first, then Google, both live', (
      tester,
    ) async {
      await pumpLogin(
        tester,
        platform: TargetPlatform.iOS,
        enabled: const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        },
      );

      expect(find.byKey(apple), findsOneWidget);
      expect(find.byKey(google), findsOneWidget);
      expect(find.byKey(appleSoon), findsNothing);
      expect(
        tester.getTopLeft(find.byKey(apple)).dx,
        lessThan(tester.getTopLeft(find.byKey(google)).dx),
      );
      // Reset INSIDE the body: the foundation-var invariant runs before
      // tearDowns.
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      'the disabled Apple: exact semantics label, tap makes no call',
      (tester) async {
        final SemanticsHandle h = tester.ensureSemantics();
        await pumpLogin(
          tester,
          platform: TargetPlatform.android,
          enabled: const <SocialProvider>{SocialProvider.google},
        );
        final l10n = lookupAppLocalizations(const Locale('uk'));

        expect(
          tester.getSemantics(find.byKey(appleSoon)).label,
          l10n.socialButtonSoonSemantics(l10n.socialContinueWithApple),
        );
        expect(
          l10n.socialButtonSoonSemantics(l10n.socialContinueWithApple),
          'Продовжити з Apple, незабаром',
        );

        await tester.ensureVisible(find.byKey(appleSoon));
        await tester.tap(find.byKey(appleSoon), warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(appleService.authenticateCalls, 0);
        expect(googleService.authenticateCalls, 0);
        expect(repo.socialSignInCalls, isEmpty);
        expect(repo.appleNonceCalls, 0);
        h.dispose();
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets('iOS: the live Apple tap sends the identity token + the raw '
        'nonce through the Apple service only', (tester) async {
      await pumpLogin(
        tester,
        platform: TargetPlatform.iOS,
        enabled: const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        },
      );
      repo.socialSignInResult = const SocialSignInResult.signupRequired(
        ticket: 't-apple',
        firstName: '',
        lastName: '',
        maskedEmail: 'x@privaterelay.appleid.com',
      );

      await tester.ensureVisible(find.byKey(apple));
      await tester.tap(find.byKey(apple));
      await tester.pumpAndSettle();

      expect(appleService.authenticateCalls, 1);
      expect(googleService.authenticateCalls, 0);
      expect(repo.socialSignInCalls.single.provider, SocialProvider.apple);
      expect(repo.socialSignInCalls.single.idToken, 'apple-id-token');
      expect(repo.appleSignInExtras.single.rawNonce, 'raw');
      expect(repo.appleSignInExtras.single.authorizationCode, 'code');
      // M691 (D7) — the sign-up continues on the role screen, as Apple.
      final SocialFlowState flowState = ProviderScope.containerOf(
        tester.element(find.text('role-selection')),
      ).read(socialFlowProvider);
      expect(flowState.provider, SocialProvider.apple);
      expect(flowState.isSignup, isTrue);
      // Reset INSIDE the body: the foundation-var invariant runs before
      // tearDowns.
      debugDefaultTargetPlatformOverride = null;
    });

    // L1 (architect ruling): the ACCOUNT_EXISTS dialog + link-mode banner are
    // provider-aware — an Apple exchange never shows Google copy.
    testWidgets('iOS: an Apple ACCOUNT_EXISTS shows the Apple dialog, then the '
        'Apple link-mode banner; no Google copy in either', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('uk'));
      await pumpLogin(
        tester,
        platform: TargetPlatform.iOS,
        enabled: const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        },
      );
      repo.socialSignInResult = const SocialSignInResult.accountExists(
        ticket: 't-apple-link',
        maskedEmail: 'x***@privaterelay.appleid.com',
      );

      await tester.ensureVisible(find.byKey(apple));
      await tester.tap(find.byKey(apple));
      await tester.pumpAndSettle();

      const Key dialog = ValueKey<String>('social-exists-dialog');
      expect(find.byKey(dialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(dialog),
          matching: find.text(
            l10n.socialExistsBodyEmail(
              'x***@privaterelay.appleid.com',
              'Apple',
            ),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(dialog),
          matching: find.textContaining('Google'),
        ),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('social-exists-login')),
      );
      await tester.pumpAndSettle();

      const Key banner = ValueKey<String>('login-link-banner');
      expect(find.byKey(banner), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(banner),
          matching: find.text(l10n.socialLinkBannerTitle('Apple')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(banner),
          matching: find.byType(AppleMark),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(banner),
          matching: find.byType(GoogleGMark),
        ),
        findsNothing,
      );
      expect(find.text(l10n.socialLinkSubmit('Apple')), findsOneWidget);
      expect(
        find.text(
          l10n.socialLinkIdentifierHelperEmail(
            'x***@privaterelay.appleid.com',
            'Apple',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(l10n.socialLinkBannerTitle('Google')), findsNothing);
      expect(find.text(l10n.socialLinkSubmit('Google')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(banner),
          matching: find.textContaining('Google'),
        ),
        findsNothing,
      );
      debugDefaultTargetPlatformOverride = null;
    });
  });

  // =========================================================================
  // Phase 676 — Google sign-in + link mode
  // =========================================================================
  group('LoginScreen — Google (phase 676)', () {
    const Key google = ValueKey<String>('login-google');
    const Key banner = ValueKey<String>('login-link-banner');
    const Key linkCancel = ValueKey<String>('login-link-cancel');
    const Key errBanner = ValueKey<String>('social_error_banner');
    const Key email = ValueKey<String>('login_email');
    const Key password = ValueKey<String>('login_password');
    const Key submit = ValueKey<String>('login_submit');
    final l10n = lookupAppLocalizations(const Locale('uk'));

    late FakeAuthRepository repo;
    late FakeSocialSignInService service;
    late ProviderContainer container;

    GoRouter router() => GoRouter(
      initialLocation: RouteNames.login,
      routes: <RouteBase>[
        GoRoute(path: RouteNames.login, builder: (_, _) => const LoginScreen()),
        GoRoute(
          path: RouteNames.registerRole,
          builder: (_, _) => const Scaffold(
            body: SizedBox(key: ValueKey<String>('page-role')),
          ),
        ),
        GoRoute(
          path: RouteNames.clientHome,
          builder: (_, _) => const Scaffold(
            body: SizedBox(key: ValueKey<String>('page-client-home')),
          ),
        ),
        GoRoute(
          path: RouteNames.masterProfile,
          builder: (_, _) => const Scaffold(
            body: SizedBox(key: ValueKey<String>('page-master-home')),
          ),
        ),
        GoRoute(
          path: RouteNames.forgotPassword,
          builder: (_, _) => const Scaffold(
            body: SizedBox(key: ValueKey<String>('page-forgot')),
          ),
        ),
      ],
    );

    Future<void> pumpLogin(
      WidgetTester tester, {
      SocialProviders Function()? providers,
      Set<SocialProvider> enabled = const <SocialProvider>{
        SocialProvider.google,
      },
      SocialTicketClock? ticketClock,
      FakeSecureStorage? storage,
      DiagnosticsStore? diagnostics,
      LoginNoticeState? notice,
    }) async {
      repo = FakeAuthRepository();
      service = FakeSocialSignInService();
      final GoRouter r = router();
      addTearDown(r.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: [
            socialProvidersProvider.overrideWith(
              providers ?? FakeSocialProviders.with_(enabled),
            ),
            socialSignInServiceProvider.overrideWithValue(service),
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith(
              (_) => storage ?? FakeSecureStorage(),
            ),
            if (ticketClock != null)
              socialTicketClockProvider.overrideWithValue(ticketClock),
            if (diagnostics != null)
              diagnosticsStoreProvider.overrideWithValue(diagnostics),
            if (notice != null)
              loginNoticeProvider.overrideWith(
                () => _SeededLoginNotice(notice),
              ),
          ],
          child: MaterialApp.router(
            routerConfig: r,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey<String>('login_submit'))),
      );
    }

    SocialFlow flow() => container.read(socialFlowProvider.notifier);

    Future<void> tapGoogle(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(google));
      await tester.tap(find.byKey(google));
      await tester.pumpAndSettle();
    }

    group('visibility', () {
      testWidgets(
        'empty list: no Google, the disabled Apple stays (AUTH-113)',
        (tester) async {
          await pumpLogin(tester, enabled: const <SocialProvider>{});

          expect(find.byKey(google), findsNothing);
          expect(
            find.byKey(const ValueKey<String>('social_apple_soon')),
            findsOneWidget,
          );
          expect(find.byType(OrDivider), findsOneWidget);
        },
      );

      testWidgets('hidden while the config has not loaded', (tester) async {
        await pumpLogin(tester, providers: _PendingSocialProviders.new);

        expect(find.byKey(google), findsNothing);
      });

      testWidgets('hidden when only APPLE is enabled (Android)', (
        tester,
      ) async {
        await pumpLogin(
          tester,
          enabled: const <SocialProvider>{SocialProvider.apple},
        );

        expect(find.byKey(google), findsNothing);
      });

      testWidgets('shown with GOOGLE, beside the disabled Apple chip', (
        tester,
      ) async {
        await pumpLogin(tester);

        expect(find.byKey(google), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('social_apple_soon')),
          findsOneWidget,
        );
      });

      testWidgets('regression: without link mode the form is the password '
          'login (submit label, no banner, no helper)', (tester) async {
        await pumpLogin(tester);

        expect(find.byKey(banner), findsNothing);
        expect(find.text(l10n.loginSubmit), findsOneWidget);
        expect(
          find.text(l10n.socialLinkIdentifierHelper('Google')),
          findsNothing,
        );
      });
    });

    group('outcomes', () {
      testWidgets('tap → signedIn → the role home; the flow ends', (
        tester,
      ) async {
        await pumpLogin(tester);
        service.enqueue(googleCredential('tok-signed-in'));
        const User client = User(
          id: 'u9',
          email: 'a@b.com',
          role: UserRole.client,
          firstName: 'О',
          lastName: 'К',
        );
        repo.meResult = client;
        repo.socialSignInResult = const SocialSignInResult.signedIn(
          user: client,
          tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
        );

        await tapGoogle(tester);

        expect(repo.socialSignInCalls.single.idToken, 'tok-signed-in');
        expect(
          find.byKey(const ValueKey<String>('page-client-home')),
          findsOneWidget,
        );
        expect(container.read(socialFlowProvider).isIdle, isTrue);
      });

      testWidgets('signupRequired → the register role step in social mode', (
        tester,
      ) async {
        await pumpLogin(tester);
        repo.socialSignInResult = const SocialSignInResult.signupRequired(
          ticket: 't-up',
          firstName: 'Олена',
          lastName: 'Коваль',
          maskedEmail: 'o***@gmail.com',
        );

        await tapGoogle(tester);

        expect(find.byKey(const ValueKey<String>('page-role')), findsOneWidget);
        expect(container.read(socialFlowProvider).isSignup, isTrue);
        expect(container.read(socialFlowProvider).ticket, 't-up');
      });

      testWidgets('accountExists → the dialog, the flow is in link mode', (
        tester,
      ) async {
        await pumpLogin(tester);
        repo.socialSignInResult = const SocialSignInResult.accountExists(
          ticket: 't-link',
          maskedEmail: 'o***@gmail.com',
        );

        await tapGoogle(tester);

        expect(
          find.byKey(const ValueKey<String>('social-exists-dialog')),
          findsOneWidget,
        );
        expect(container.read(socialFlowProvider).isLink, isTrue);
      });

      testWidgets('dialog «Увійти паролем» → link mode with the banner', (
        tester,
      ) async {
        await pumpLogin(tester);
        repo.socialSignInResult = const SocialSignInResult.accountExists(
          ticket: 't-link',
          maskedEmail: 'o***@gmail.com',
        );
        await tapGoogle(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('social-exists-login')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(banner), findsOneWidget);
        expect(
          find.byKey(google),
          findsNothing,
          reason: 'Google is hidden while the user is mid-link',
        );
        expect(service.signOutCalls, 0);
      });

      testWidgets('dialog «Скасувати» → ticket gone, signOut once, password '
          'login again', (tester) async {
        await pumpLogin(tester);
        repo.socialSignInResult = const SocialSignInResult.accountExists(
          ticket: 't-link',
          maskedEmail: 'o***@gmail.com',
        );
        await tapGoogle(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('social-exists-cancel')),
        );
        await tester.pumpAndSettle();

        expect(container.read(socialFlowProvider).isIdle, isTrue);
        expect(container.read(socialFlowProvider).ticket, isNull);
        expect(service.signOutCalls, 1);
        expect(find.byKey(banner), findsNothing);
      });

      testWidgets('dialog «Забули пароль?» → forgot-password opens, still in '
          'link mode', (tester) async {
        await pumpLogin(tester);
        repo.socialSignInResult = const SocialSignInResult.accountExists(
          ticket: 't-link',
          maskedEmail: 'o***@gmail.com',
        );
        await tapGoogle(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('social-exists-forgot')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('page-forgot')),
          findsOneWidget,
        );
        expect(container.read(socialFlowProvider).isLink, isTrue);
      });
    });

    testWidgets('M-P1: while the Google exchange runs, neither the keyboard '
        'done action nor the CTA signs in, and the links are dead', (
      tester,
    ) async {
      await pumpLogin(tester);
      await tester.enterText(find.byKey(email), 'a@b.com');
      await tester.enterText(find.byKey(password), 'Passw0rd!');
      service.hold = Completer<void>();
      service.fallback = const SocialSignInCancelled();
      await tester.ensureVisible(find.byKey(google));
      await tester.tap(find.byKey(google));
      await tester.pump();

      await tester.showKeyboard(find.byKey(password));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.ensureVisible(find.byKey(submit));
      await tester.tap(find.byKey(submit), warnIfMissed: false);
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('login_forgot')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('login_forgot')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(repo.loginCalls, isEmpty);
      expect(find.byKey(const ValueKey<String>('page-forgot')), findsNothing);
      service.hold!.complete();
      await tester.pumpAndSettle();
    });

    group('errors', () {
      testWidgets('cancel → nothing: no banner, no backend call', (
        tester,
      ) async {
        await pumpLogin(tester);
        service.enqueue(const SocialSignInCancelled());

        await tapGoogle(tester);

        expect(find.byKey(errBanner), findsNothing);
        expect(repo.socialSignInCalls, isEmpty);
        expect(find.byKey(google), findsOneWidget);
      });

      testWidgets('double tap → ONE authenticate (single flight, D14)', (
        tester,
      ) async {
        await pumpLogin(tester);
        service.hold = Completer<void>();
        await tester.ensureVisible(find.byKey(google));

        await tester.tap(find.byKey(google));
        await tester.pump();
        await tester.tap(find.byKey(google), warnIfMissed: false);
        await tester.pump();
        service.hold!.complete();
        repo.socialSignInResult = const SocialSignInResult.signupRequired(
          ticket: 't',
          firstName: '',
          lastName: '',
          maskedEmail: '',
        );
        await tester.pumpAndSettle();

        expect(service.authenticateCalls, 1);
        expect(repo.socialSignInCalls, hasLength(1));
      });

      testWidgets('a network error shows the banner; a re-tap re-runs '
          'authenticate and never resends the old token', (tester) async {
        await pumpLogin(tester);
        service
          ..enqueue(googleCredential('tok-1'))
          ..enqueue(googleCredential('tok-2'));
        repo.socialSignInResult = const NetworkFailure();

        await tapGoogle(tester);
        expect(find.byKey(errBanner), findsOneWidget);
        expect(service.authenticateCalls, 1);

        repo.socialSignInResult = const SocialSignInResult.signupRequired(
          ticket: 't',
          firstName: '',
          lastName: '',
          maskedEmail: '',
        );
        await tapGoogle(tester);

        expect(service.authenticateCalls, 2);
        expect(repo.socialSignInCalls.map((c) => c.idToken).toList(), <String>[
          'tok-1',
          'tok-2',
        ]);
      });

      for (final (String name, Failure f, String Function() copy) c
          in <(String, Failure, String Function())>[
            (
              'SOCIAL_TOKEN_INVALID',
              const SocialAuthFailure(code: SocialAuthErrorCode.tokenInvalid),
              () => l10n.socialErrFailed('Google'),
            ),
            (
              '429 rate limited',
              const SocialAuthFailure(code: SocialAuthErrorCode.rateLimited),
              () => l10n.authResetErrRateLimited,
            ),
            (
              'SOCIAL_PROVIDER_UNAVAILABLE',
              const SocialAuthFailure(
                code: SocialAuthErrorCode.providerUnavailable,
              ),
              () => l10n.errServer,
            ),
          ]) {
        testWidgets('${c.$1} → the D10 copy, never raw text', (tester) async {
          await pumpLogin(tester);
          repo.socialSignInResult = c.$2;

          await tapGoogle(tester);

          expect(find.byKey(errBanner), findsOneWidget);
          expect(find.text(c.$3()), findsOneWidget);
        });
      }

      testWidgets('SOCIAL_PROVIDER_DISABLED → copy, providers re-fetched, '
          'the button hides', (tester) async {
        await pumpLogin(tester, providers: _FlippingSocialProviders.new);
        repo.socialSignInResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.providerDisabled,
        );

        await tapGoogle(tester);

        final _FlippingSocialProviders p =
            container.read(socialProvidersProvider.notifier)
                as _FlippingSocialProviders;
        expect(p.refreshCalls, 1);
        expect(
          find.text(l10n.socialErrProviderDisabled('Google')),
          findsOneWidget,
        );
        expect(find.byKey(google), findsNothing);
      });

      testWidgets('no Play Services → the unavailable-device copy', (
        tester,
      ) async {
        await pumpLogin(tester);
        service.enqueue(const SocialSignInUnavailable());

        await tapGoogle(tester);

        expect(
          find.text(l10n.socialErrUnavailableDevice('Google')),
          findsOneWidget,
        );
        expect(repo.socialSignInCalls, isEmpty);
      });

      testWidgets('a sheet failure → generic copy, no plugin text', (
        tester,
      ) async {
        await pumpLogin(tester);
        service.enqueue(const SocialSignInFailed('interrupted'));

        await tapGoogle(tester);

        expect(find.text(l10n.socialErrFailed('Google')), findsOneWidget);
        expect(find.textContaining('interrupted'), findsNothing);
      });

      testWidgets('the error banner is a live region (INFO-a)', (tester) async {
        final SemanticsHandle h = tester.ensureSemantics();
        await pumpLogin(tester);
        service.enqueue(const SocialSignInFailed('x'));

        await tapGoogle(tester);

        expect(
          tester
              .getSemantics(find.byKey(errBanner))
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        h.dispose();
      });
    });

    group('link mode', () {
      testWidgets('banner shows the masked email; «Скасувати» clears the '
          'ticket and signs out once', (tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-link',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(banner), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(banner),
            matching: find.text('o***@gmail.com'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(linkCancel));
        await tester.pumpAndSettle();

        expect(container.read(socialFlowProvider).ticket, isNull);
        expect(container.read(socialFlowProvider).isIdle, isTrue);
        expect(service.signOutCalls, 1);
        expect(find.byKey(banner), findsNothing);
      });

      testWidgets('the link banner is a live region', (tester) async {
        final SemanticsHandle h = tester.ensureSemantics();
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(ticket: 't', maskedEmail: 'o***@gmail.com'),
        );
        await tester.pumpAndSettle();

        expect(
          tester.getSemantics(find.byKey(banner)).flagsCollection.isLiveRegion,
          isTrue,
        );
        h.dispose();
      });

      testWidgets('E08 phone ticket → identifier pre-filled with the phone '
          'and LOCKED', (tester) async {
        await pumpLogin(tester);
        flow().beginSignup(
          const SocialSignupRequired(
            ticket: 't',
            firstName: '',
            lastName: '',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        flow().promoteToLink(phone: '+380501234567');
        await tester.pumpAndSettle();

        final TextField field = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(email),
            matching: find.byType(TextField),
          ),
        );
        expect(field.controller!.text, '+380501234567');
        expect(field.enabled, isFalse);
        expect(
          find.descendant(
            of: find.byKey(email),
            matching: find.byIcon(Icons.lock_outline_rounded),
          ),
          findsOneWidget,
        );
      });

      testWidgets('email-match ticket → identifier EMPTY and EDITABLE, no lock '
          'icon, helper present, masked email on screen (Q2)', (tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(ticket: 't', maskedEmail: 'o***@gmail.com'),
        );
        await tester.pumpAndSettle();

        final TextField field = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(email),
            matching: find.byType(TextField),
          ),
        );
        expect(field.controller!.text, isEmpty);
        expect(field.enabled, isTrue);
        expect(
          find.descendant(
            of: find.byKey(email),
            matching: find.byIcon(Icons.lock_outline_rounded),
          ),
          findsNothing,
        );
        expect(
          find.text(
            l10n.socialLinkIdentifierHelperEmail('o***@gmail.com', 'Google'),
          ),
          findsOneWidget,
        );
        expect(find.text('o***@gmail.com'), findsWidgets);
      });

      testWidgets('submit calls link-login with the ticket + credentials, '
          'lands home with the linked snack', (tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-link',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(l10n.socialLinkSubmit('Google')), findsOneWidget);

        await tester.enterText(find.byKey(email), '+380501234567');
        await tester.enterText(find.byKey(password), 'Passw0rd!');
        await tester.ensureVisible(find.byKey(submit));
        await tester.tap(find.byKey(submit));
        await pumpVelvetSnackIn(tester);

        expect(repo.socialLinkLoginCalls.single, <String, Object?>{
          'socialTicket': 't-link',
          'identifier': '+380501234567',
          'password': 'Passw0rd!',
        });
        expect(repo.loginCalls, isEmpty);
        expectVelvetSnack(
          l10n.socialLinkedSnack('Google'),
          variant: VelvetSnackVariant.success,
        );
        await pumpPastVelvetSnack(tester);
        expect(container.read(socialFlowProvider).isIdle, isTrue);
      });

      for (final (UserRole role, double gap) in <(UserRole, double)>[
        (
          UserRole.client,
          VelvetSpacing.md + VelvetSizes.bottomNavClearanceClient,
        ),
        (UserRole.salonMaster, VelvetSpacing.md),
      ]) {
        testWidgets('link snack for ${role.name} sits $gap dp above the screen '
            'edge (clears the CLIENT bottom nav only)', (tester) async {
          await pumpLogin(tester);
          final User user = User(
            id: 'u-link',
            email: 'link@beautica.ua',
            role: role,
            firstName: 'Test',
            lastName: 'Link',
          );
          repo.socialLinkLoginResult = (
            user,
            const AuthTokens(accessToken: 'a', refreshToken: 'r'),
          );
          // The session user is the post-link profile load.
          repo.meResult = user;
          flow().beginLink(
            const SocialAccountExists(
              ticket: 't-link',
              maskedEmail: 'o***@gmail.com',
            ),
          );
          await tester.pumpAndSettle();
          await tester.enterText(find.byKey(email), 'a@b.com');
          await tester.enterText(find.byKey(password), 'Passw0rd!');
          await tester.ensureVisible(find.byKey(submit));
          await tester.tap(find.byKey(submit));
          await pumpVelvetSnackIn(tester);

          expect(velvetSnackGapBelow(tester), moreOrLessEquals(gap));
          await pumpPastVelvetSnack(tester);
        });
      }

      testWidgets('a wrong password shows the error, does NOT sign out of '
          'Google, keeps the ticket and never refreshes', (tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-link',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();
        repo.socialLinkLoginResult = const InvalidCredentialsFailure();
        // A refresh would be the 401-on-public-route bug; make it observable.
        repo.refreshResult = const UnauthorizedFailure();

        await tester.enterText(find.byKey(email), 'a@b.com');
        await tester.enterText(find.byKey(password), 'wrong-pass');
        await tester.ensureVisible(find.byKey(submit));
        await tester.tap(find.byKey(submit));
        await pumpVelvetSnackIn(tester);

        expectVelvetSnack(
          l10n.errInvalidCredentials,
          variant: VelvetSnackVariant.error,
        );
        await pumpPastVelvetSnack(tester);
        expect(service.signOutCalls, 0);
        expect(container.read(socialFlowProvider).isLink, isTrue);
        expect(container.read(socialFlowProvider).ticket, 't-link');
        expect(find.byKey(banner), findsOneWidget);
        expect(container.read(authProvider).value, isA<Unauthenticated>());
      });

      testWidgets('«Забули пароль?» opens forgot-password', (tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(ticket: 't', maskedEmail: 'o***@gmail.com'),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_forgot')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_forgot')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('page-forgot')),
          findsOneWidget,
        );
      });

      // ── M688 (D2 / D1 / M-P1) ─────────────────────────────────────────
      Future<void> startLink(WidgetTester tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-link',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(email), 'a@b.com');
        await tester.enterText(find.byKey(password), 'Passw0rd!');
      }

      Future<void> send(WidgetTester tester) async {
        await tester.ensureVisible(find.byKey(submit));
        await tester.tap(find.byKey(submit));
        await pumpVelvetSnackIn(tester);
      }

      for (final (
            String name,
            SocialAuthErrorCode code,
            bool linkedRow,
            String Function() copy,
          )
          in <(String, SocialAuthErrorCode, bool, String Function())>[
            (
              'IDENTITY_ALREADY_LINKED, not listed',
              SocialAuthErrorCode.identityAlreadyLinked,
              false,
              () => l10n.socialSignedInNotLinked('Google'),
            ),
            (
              'IDENTITY_ALREADY_LINKED, listed (lost response)',
              SocialAuthErrorCode.identityAlreadyLinked,
              true,
              () => l10n.socialLinkedSnack('Google'),
            ),
            (
              'IDENTITY_IN_USE',
              SocialAuthErrorCode.identityInUse,
              true,
              () => l10n.socialSignedInProviderInUse('Google'),
            ),
            (
              'ticket invalid (400)',
              SocialAuthErrorCode.ticketInvalid,
              false,
              () => l10n.socialSignedInNotLinked('Google'),
            ),
            (
              'provider disabled (403)',
              SocialAuthErrorCode.providerDisabled,
              false,
              () => l10n.socialSignedInNotLinked('Google'),
            ),
          ]) {
        testWidgets('fallback on $name → ONE plain login + the right snack', (
          tester,
        ) async {
          await startLink(tester);
          repo.socialLinkLoginResult = SocialAuthFailure(code: code);
          if (linkedRow) {
            repo.identitiesList = <LinkedIdentity>[
              LinkedIdentity(
                provider: SocialProvider.google,
                maskedEmail: 'o***@gmail.com',
                linkedAt: DateTime.utc(2026),
              ),
            ];
          }

          await send(tester);

          expect(repo.socialLinkLoginCalls, hasLength(1));
          expect(repo.loginCalls, hasLength(1));
          expectVelvetSnack(
            copy(),
            variant: copy() == l10n.socialLinkedSnack('Google')
                ? VelvetSnackVariant.success
                : VelvetSnackVariant.info,
          );
          await pumpPastVelvetSnack(tester);
        });
      }

      for (final (String name, Failure failure) in <(String, Failure)>[
        ('a network error', const NetworkFailure()),
        ('a 503', const ServerFailure(statusCode: 503)),
        (
          'PASSWORD_NOT_SET',
          const SocialAuthFailure(code: SocialAuthErrorCode.passwordNotSet),
        ),
      ]) {
        testWidgets('$name keeps the ticket, no plain login', (tester) async {
          await startLink(tester);
          repo.socialLinkLoginResult = failure;

          await send(tester);
          await pumpPastVelvetSnack(tester);

          expect(repo.loginCalls, isEmpty);
          expect(container.read(socialFlowProvider).ticket, 't-link');
          expect(find.byKey(banner), findsOneWidget);
          if (failure is SocialAuthFailure) {
            expect(
              find.text(l10n.socialPasswordNotSet('Google')),
              findsOneWidget,
            );
          }
        });
      }

      testWidgets('background and resume keep the ticket for link-login', (
        tester,
      ) async {
        await startLink(tester);
        final binding = tester.binding;
        for (final AppLifecycleState s in <AppLifecycleState>[
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          binding.handleAppLifecycleStateChanged(s);
        }
        await tester.pumpAndSettle();

        await send(tester);
        await pumpPastVelvetSnack(tester);

        expect(repo.socialLinkLoginCalls.single['socialTicket'], 't-link');
      });

      // ── M688 (second pass) ───────────────────────────────────────────
      Iterable<Object?> autofillSaves(WidgetTester tester) => tester
          .testTextInput
          .log
          .where(
            (MethodCall c) => c.method == 'TextInput.finishAutofillContext',
          )
          .map((MethodCall c) => c.arguments);

      testWidgets('a wrong password on link-login (401) keeps link mode and '
          'the ticket; no plain login', (tester) async {
        await startLink(tester);
        repo.socialLinkLoginResult = const InvalidCredentialsFailure();

        await send(tester);
        await pumpPastVelvetSnack(tester);

        expect(repo.loginCalls, isEmpty);
        expect(container.read(socialFlowProvider).ticket, 't-link');
        expect(find.byKey(banner), findsOneWidget);
      });

      testWidgets('the fallback login failing shows its error — no second '
          'fallback, no loop', (tester) async {
        await startLink(tester);
        repo.socialLinkLoginResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.ticketInvalid,
        );
        repo.loginResult = const NetworkFailure();

        await send(tester);
        await pumpPastVelvetSnack(tester);

        expect(repo.socialLinkLoginCalls, hasLength(1));
        expect(repo.loginCalls, hasLength(1));
        expect(repo.identitiesCalls, 0, reason: 'nothing to check');
      });

      testWidgets('403 on link-login re-reads the flags once', (tester) async {
        late FlippingSocialProviders flags;
        await pumpLogin(
          tester,
          providers: () => flags = FlippingSocialProviders(
            const <SocialProvider>{SocialProvider.google},
          ),
        );
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-link',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(email), 'a@b.com');
        await tester.enterText(find.byKey(password), 'Passw0rd!');
        repo.socialLinkLoginResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.providerDisabled,
        );

        await send(tester);
        await pumpPastVelvetSnack(tester);

        expect(flags.refreshCalls, 1);
        expect(repo.loginCalls, hasLength(1));
      });

      testWidgets('a second submit while the link-login runs is ignored', (
        tester,
      ) async {
        final Completer<void> gate = Completer<void>();
        await startLink(tester);
        repo.socialLinkLoginResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.ticketInvalid,
        );
        repo.meDelay = gate.future;

        await tester.ensureVisible(find.byKey(submit));
        await tester.tap(find.byKey(submit));
        await tester.pump();
        await tester.showKeyboard(find.byKey(password));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.tap(find.byKey(submit), warnIfMissed: false);
        await tester.pump();
        gate.complete();
        await pumpVelvetSnackIn(tester);
        await pumpPastVelvetSnack(tester);

        expect(repo.socialLinkLoginCalls, hasLength(1));
        expect(repo.loginCalls, hasLength(1));
      });

      for (final (String name, Duration age, int linkCalls)
          in <(String, Duration, int)>[
            ('14:59', kSocialTicketTtl - const Duration(seconds: 1), 1),
            ('15:00', kSocialTicketTtl, 0),
          ]) {
        testWidgets('a ticket aged $name → $linkCalls link-login call(s)', (
          tester,
        ) async {
          final FakeSocialTicketClock clock = FakeSocialTicketClock();
          await pumpLogin(tester, ticketClock: clock);
          flow().beginLink(
            const SocialAccountExists(
              ticket: 't-link',
              maskedEmail: 'o***@gmail.com',
            ),
          );
          await tester.pumpAndSettle();
          await tester.enterText(find.byKey(email), 'a@b.com');
          await tester.enterText(find.byKey(password), 'Passw0rd!');
          clock.advance(age);

          await send(tester);
          await pumpPastVelvetSnack(tester);

          expect(repo.socialLinkLoginCalls, hasLength(linkCalls));
          expect(repo.loginCalls, hasLength(1 - linkCalls));
        });
      }

      testWidgets('«Забули пароль?» → reset → back to login keeps the ticket', (
        tester,
      ) async {
        await startLink(tester);
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_forgot')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('login_forgot')));
        await tester.pumpAndSettle();
        final BuildContext forgot = tester.element(
          find.byKey(const ValueKey<String>('page-forgot')),
        );
        // What the reset screens do when they finish.
        GoRouter.of(forgot).go(RouteNames.login);
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(email), 'a@b.com');
        await tester.enterText(find.byKey(password), 'NewPassw0rd!');

        await send(tester);
        await pumpPastVelvetSnack(tester);

        expect(repo.socialLinkLoginCalls.single['socialTicket'], 't-link');
      });

      testWidgets('the ticket is never written to secure storage or the '
          'diagnostics store', (tester) async {
        final _RecordingStorage storage = _RecordingStorage();
        final _RecordingDiagnostics diagnostics = _RecordingDiagnostics();
        await pumpLogin(tester, storage: storage, diagnostics: diagnostics);
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-secret-ticket',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(email), 'a@b.com');
        await tester.enterText(find.byKey(password), 'Passw0rd!');
        repo.socialLinkLoginResult = (
          const User(id: 'u', role: UserRole.client),
          const AuthTokens(accessToken: 'a', refreshToken: 'r'),
        );

        await send(tester);
        await pumpPastVelvetSnack(tester);

        expect(storage.written, isNotEmpty, reason: 'the session WAS stored');
        for (final String v in <String>[
          ...storage.written,
          ...diagnostics.written,
        ]) {
          expect(v, isNot(contains('t-secret-ticket')));
        }
        expect(container.read(socialFlowProvider).ticket, isNull);
      });

      testWidgets('autofill saves after a password login', (tester) async {
        await pumpLogin(tester);
        await tester.enterText(find.byKey(email), 'a@b.com');
        await tester.enterText(find.byKey(password), 'Passw0rd!');
        tester.testTextInput.log.clear();

        await tester.ensureVisible(find.byKey(submit));
        await tester.tap(find.byKey(submit));
        await tester.pumpAndSettle();

        expect(autofillSaves(tester).first, isTrue);
      });

      testWidgets('autofill does NOT save after a Google sign-in', (
        tester,
      ) async {
        await pumpLogin(tester);
        repo.socialSignInResult = const SocialSignInResult.signedIn(
          user: User(id: 'u', role: UserRole.client),
          tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
        );
        tester.testTextInput.log.clear();

        await tapGoogle(tester);

        expect(autofillSaves(tester).first, isFalse);
      });

      testWidgets('the sign-up link is dead while the Google exchange runs', (
        tester,
      ) async {
        await pumpLogin(tester);
        service
          ..hold = Completer<void>()
          ..fallback = const SocialSignInCancelled();
        await tester.ensureVisible(find.byKey(google));
        await tester.tap(find.byKey(google));
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('login_signup')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('login_signup')),
          warnIfMissed: false,
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byKey(const ValueKey<String>('page-role')), findsNothing);
        service.hold!.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('SOCIAL_TICKET_INVALID on link-login → flow abandoned, '
          'signOut once, banner gone', (tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-link',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();
        repo.socialLinkLoginResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.ticketInvalid,
        );

        await tester.enterText(find.byKey(email), 'a@b.com');
        await tester.enterText(find.byKey(password), 'Passw0rd!');
        await tester.ensureVisible(find.byKey(submit));
        await tester.tap(find.byKey(submit));
        await pumpVelvetSnackIn(tester);
        await pumpPastVelvetSnack(tester);

        expect(container.read(socialFlowProvider).isIdle, isTrue);
        expect(service.signOutCalls, 1);
        expect(find.byKey(banner), findsNothing);
      });
    });

    // ── M691 — Google / Apple first (D1, D2, D5, D11) ──────────────────
    group('M691', () {
      const Key appleSoon = ValueKey<String>('social_apple_soon');
      const Key signup = ValueKey<String>('login_signup');
      const Key forgot = ValueKey<String>('login_forgot');
      const Key rolePage = ValueKey<String>('page-role');

      double top(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

      void surface(WidgetTester tester, Size size, {double textScale = 1}) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }

      void expectOrder(WidgetTester tester, List<Finder> finders) {
        for (int i = 1; i < finders.length; i++) {
          expect(
            top(tester, finders[i - 1]),
            lessThan(top(tester, finders[i])),
            reason: '${finders[i - 1]} must sit above ${finders[i]}',
          );
        }
      }

      Future<void> fill(WidgetTester tester) async {
        await tester.enterText(find.byKey(email), 'a@b.com');
        await tester.enterText(find.byKey(password), 'Passw0rd!');
      }

      Future<void> tapVisible(WidgetTester tester, Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      RegisterDraftNotifier draft() =>
          container.read(registerDraftProvider.notifier);

      void startSignupFlow() {
        flow().beginSignup(
          const SocialSignupRequired(
            ticket: 't-up',
            firstName: 'a',
            lastName: 'b',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        draft().start(UserRole.client);
      }

      Future<void> startLinkWithPasswordNotSet(WidgetTester tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-link',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();
        repo.socialLinkLoginResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.passwordNotSet,
        );
        await fill(tester);
        await tapVisible(tester, find.byKey(submit));
        expect(find.byKey(errBanner), findsOneWidget);
      }

      for (final Size size in const <Size>[Size(360, 640), Size(390, 844)]) {
        testWidgets('order at $size: Google, «або», identifier, «Увійти», '
            'sign-up link', (tester) async {
          surface(tester, size);
          await pumpLogin(tester);

          expectOrder(tester, <Finder>[
            find.byKey(google),
            find.byType(OrDivider),
            find.byKey(email),
            find.byKey(submit),
            find.byKey(signup),
          ]);
        });
      }

      testWidgets('360x640 at text 1.3 with the error banner: no overflow, '
          'order holds, «Увійти» reachable', (tester) async {
        surface(tester, const Size(360, 640), textScale: 1.3);
        await pumpLogin(tester);
        service.enqueue(const SocialSignInUnavailable());
        await tapGoogle(tester);

        expect(tester.takeException(), isNull);
        expectOrder(tester, <Finder>[
          find.byKey(google),
          find.byKey(errBanner),
          find.byType(OrDivider),
          find.byKey(email),
          find.byKey(submit),
        ]);
        await fill(tester);
        await tapVisible(tester, find.byKey(submit));
        expect(repo.loginCalls, hasLength(1));
      });

      testWidgets('keyboard open: «Увійти» scrolls into reach and submits '
          'once', (tester) async {
        surface(tester, const Size(360, 640));
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await pumpLogin(tester);
        await fill(tester);
        await tester.showKeyboard(find.byKey(password));

        await tester.ensureVisible(find.byKey(submit));
        await tester.pumpAndSettle();
        expect(find.byKey(submit).hitTestable(), findsOneWidget);
        await tester.tap(find.byKey(submit));
        await tester.pumpAndSettle();

        expect(repo.loginCalls, hasLength(1));
      });

      testWidgets('an error with buttons sits between them and «або»; the '
          'tapped button does not move', (tester) async {
        await pumpLogin(tester);
        await tester.ensureVisible(find.byKey(google));
        final Offset before = tester.getTopLeft(find.byKey(google));
        service.enqueue(const SocialSignInUnavailable());

        await tapGoogle(tester);

        expect(tester.getTopLeft(find.byKey(google)), before);
        expectOrder(tester, <Finder>[
          find.byKey(google),
          find.byKey(errBanner),
          find.byType(OrDivider),
          find.byKey(email),
        ]);
      });

      testWidgets('Android, Apple on, Google switched off by a 403: banner '
          'stays, no button and no «або»', (tester) async {
        await pumpLogin(
          tester,
          providers: () => FlippingSocialProviders(
            const <SocialProvider>{SocialProvider.google, SocialProvider.apple},
            after: const <SocialProvider>{SocialProvider.apple},
          ),
        );
        repo.socialSignInResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.providerDisabled,
        );

        await tapGoogle(tester);

        expect(find.byKey(errBanner), findsOneWidget);
        expect(find.byType(SocialSignInButton), findsNothing);
        expect(find.byType(OrDivider), findsNothing);
        expectOrder(tester, <Finder>[find.byKey(errBanner), find.byKey(email)]);
      });

      testWidgets('Android, Apple on, Google off, no error: no row, no «або», '
          'no banner', (tester) async {
        await pumpLogin(
          tester,
          enabled: const <SocialProvider>{SocialProvider.apple},
        );

        expect(find.byKey(email), findsOneWidget);
        expect(find.byType(SocialSignInButton), findsNothing);
        expect(find.byKey(appleSoon), findsNothing);
        expect(find.byType(OrDivider), findsNothing);
        expect(find.byKey(errBanner), findsNothing);
      });

      testWidgets('D5: the disabled Apple holds the height while the list '
          'loads, so the form does not move', (tester) async {
        final GatedSocialProviders gated = GatedSocialProviders();
        await pumpLogin(tester, providers: () => gated);
        expect(find.byKey(appleSoon), findsOneWidget);
        expect(find.byKey(google), findsNothing);
        final double before = top(tester, find.byKey(email));

        gated.complete(const <SocialProvider>{SocialProvider.google});
        await tester.pumpAndSettle();

        expect(find.byKey(google), findsOneWidget);
        expect(top(tester, find.byKey(email)), before);
      });

      testWidgets('the invite hand-off and the unverified banners sit between '
          '«або» and the form', (tester) async {
        await pumpLogin(
          tester,
          notice: (reason: InviteHandoffReason.accountReady, email: null),
        );
        repo.loginResult = const UnauthorizedFailure(emailNotVerified: true);
        await fill(tester);
        await tapVisible(tester, find.byKey(submit));

        const Key unverified = Key('login-email-not-verified-banner');
        expect(find.byKey(unverified), findsOneWidget);
        expectOrder(tester, <Finder>[
          find.byType(OrDivider),
          find.byType(AuthBanner).first,
          find.byKey(unverified),
          find.byKey(email),
        ]);
      });

      testWidgets('link mode: no row, no «або»; PASSWORD_NOT_SET stays under '
          '«Увійти»', (tester) async {
        await startLinkWithPasswordNotSet(tester);

        expect(find.byType(SocialSignInButton), findsNothing);
        expect(find.byType(OrDivider), findsNothing);
        expectOrder(tester, <Finder>[
          find.byKey(submit),
          find.byKey(errBanner),
        ]);
      });

      // ── Audit F1 / F3 ──────────────────────────────────────────────
      void passwordDraft() {
        draft()
          ..start(UserRole.client)
          ..updatePhone(phone: '+380501112233', termsAccepted: true)
          ..updateStep1(
            email: '',
            password: 'Passw0rd!',
            confirmPassword: 'Passw0rd!',
          );
      }

      for (final (String name, SocialSignInResult answer)
          in <(String, SocialSignInResult)>[
            (
              'signed in',
              const SocialSignInResult.signedIn(
                user: User(id: 'u1', role: UserRole.client),
                tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
              ),
            ),
            (
              'sign-up required',
              const SocialSignInResult.signupRequired(
                ticket: 't-up',
                firstName: 'a',
                lastName: 'b',
                maskedEmail: 'o***@gmail.com',
              ),
            ),
            (
              'account exists',
              const SocialSignInResult.accountExists(
                ticket: 't-link',
                maskedEmail: 'o***@gmail.com',
              ),
            ),
          ]) {
        testWidgets('F1: a provider answer «$name» wipes a password sign-up '
            'draft', (tester) async {
          await pumpLogin(tester);
          passwordDraft();
          repo.socialSignInResult = answer;

          await tapGoogle(tester);

          expect(repo.socialSignInCalls, hasLength(1));
          expect(container.read(registerDraftProvider), isNull);
        });
      }

      for (final (String name, bool dismissed) in <(String, bool)>[
        ('a dismissed sheet', true),
        ('a provider error', false),
      ]) {
        testWidgets('F1: $name keeps the draft', (tester) async {
          await pumpLogin(tester);
          passwordDraft();
          service.enqueue(
            dismissed
                ? const SocialSignInCancelled()
                : const SocialSignInUnavailable(),
          );

          await tapGoogle(tester);

          expect(container.read(registerDraftProvider), isNotNull);
        });
      }

      const String lockedPhone = '+380501112233';

      String text(WidgetTester tester, Key field) =>
          tester.widget<NeumorphicTextField>(find.byKey(field)).controller.text;

      Future<void> startLockedLink(WidgetTester tester) async {
        await pumpLogin(tester);
        flow().beginSignup(
          const SocialSignupRequired(
            ticket: 't-up',
            firstName: 'a',
            lastName: 'b',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        expect(flow().promoteToLink(phone: lockedPhone), isTrue);
        await tester.pumpAndSettle();
        expect(text(tester, email), lockedPhone);
        await tester.enterText(find.byKey(password), 'Passw0rd!');
      }

      void expectEmptyEditableForm(WidgetTester tester) {
        expect(text(tester, email), isEmpty);
        expect(text(tester, password), isEmpty);
        expect(
          tester.widget<NeumorphicTextField>(find.byKey(email)).enabled,
          isTrue,
        );
      }

      testWidgets('F3: «×» on a locked phone empties both fields', (
        tester,
      ) async {
        await startLockedLink(tester);

        await tapVisible(tester, find.byKey(linkCancel));

        expectEmptyEditableForm(tester);
      });

      testWidgets('F3: «Зареєструватися» from a locked phone, then back: both '
          'fields empty', (tester) async {
        await startLockedLink(tester);

        await tapVisible(tester, find.byKey(signup));
        GoRouter.of(tester.element(find.byKey(rolePage))).pop();
        await tester.pumpAndSettle();

        expectEmptyEditableForm(tester);
      });

      testWidgets('F3: after an email match the typed login stays, the '
          'password goes', (tester) async {
        await pumpLogin(tester);
        flow().beginLink(
          const SocialAccountExists(
            ticket: 't-link',
            maskedEmail: 'o***@gmail.com',
          ),
        );
        await tester.pumpAndSettle();
        await fill(tester);

        await tapVisible(tester, find.byKey(linkCancel));

        expect(text(tester, email), 'a@b.com');
        expect(text(tester, password), isEmpty);
      });

      testWidgets('F3: a failed plain login after a refused ticket keeps both '
          'fields', (tester) async {
        await startLockedLink(tester);
        repo.socialLinkLoginResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.ticketInvalid,
        );
        repo.loginResult = const InvalidCredentialsFailure();

        await tester.ensureVisible(find.byKey(submit));
        await tester.tap(find.byKey(submit));
        await pumpVelvetSnackIn(tester);

        expect(repo.loginCalls, hasLength(1));
        expect(container.read(socialFlowProvider).isIdle, isTrue);
        expect(text(tester, email), lockedPhone);
        expect(text(tester, password), 'Passw0rd!');
        await pumpPastVelvetSnack(tester);
      });

      /// A Google sign-in whose session adoption is held at the token write.
      Future<_GatedRefreshStorage> pumpGatedAdoption(
        WidgetTester tester,
      ) async {
        final _GatedRefreshStorage storage = _GatedRefreshStorage();
        await pumpLogin(tester, storage: storage);
        repo.socialSignInResult = const SocialSignInResult.signedIn(
          user: User(id: 'u1', role: UserRole.client),
          tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
        );
        await fill(tester);
        await tester.showKeyboard(find.byKey(password));
        await tester.ensureVisible(find.byKey(google));
        await tester.pump();
        await tester.tap(find.byKey(google));
        return storage;
      }

      testWidgets('M-P2 case 1: same frame as the finished exchange, neither a '
          'second Google tap nor the done key starts anything', (tester) async {
        final _GatedRefreshStorage storage = await pumpGatedAdoption(tester);
        await tester.idle();
        expect(container.read(authProvider).isLoading, isTrue);

        await tester.tap(find.byKey(google));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.idle();

        expect(service.authenticateCalls, 1);
        expect(repo.socialSignInCalls, hasLength(1));
        expect(repo.loginCalls, isEmpty);
        storage.gate.complete();
        // fixed-wait-ok: lets the gated adoption and the redirect run.
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('M-P2 case 2: the next frame disables the Google button', (
        tester,
      ) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        final _GatedRefreshStorage storage = await pumpGatedAdoption(tester);
        await tester.idle();
        await tester.pump();

        expect(
          tester.getSemantics(find.byKey(google)),
          isSemantics(hasEnabledState: true, isEnabled: false),
        );
        storage.gate.complete();
        // fixed-wait-ok: lets the gated adoption and the redirect run.
        await tester.pump(const Duration(seconds: 1));
        handle.dispose();
      });

      for (final bool link in <bool>[true, false]) {
        testWidgets('D11: «Зареєструватися» with a live '
            '${link ? 'link' : 'sign-up'} flow drops flow and draft', (
          tester,
        ) async {
          await pumpLogin(tester);
          if (link) {
            flow().beginLink(
              const SocialAccountExists(
                ticket: 't-link',
                maskedEmail: 'o***@gmail.com',
              ),
            );
            draft().start(UserRole.client);
          } else {
            startSignupFlow();
          }
          await tester.pumpAndSettle();

          await tapVisible(tester, find.byKey(signup));

          expect(find.byKey(rolePage), findsOneWidget);
          expect(container.read(socialFlowProvider).isIdle, isTrue);
          expect(service.signOutCalls, 1);
          expect(container.read(registerDraftProvider), isNull);
        });
      }

      testWidgets('D11: a password login with a live sign-up flow drops it and '
          'makes one plain login', (tester) async {
        await pumpLogin(tester);
        startSignupFlow();
        await tester.pumpAndSettle();
        await fill(tester);

        await tapVisible(tester, find.byKey(submit));

        expect(container.read(socialFlowProvider).isIdle, isTrue);
        expect(service.signOutCalls, 1);
        expect(container.read(registerDraftProvider), isNull);
        expect(repo.loginCalls, hasLength(1));
        expect(repo.socialLinkLoginCalls, isEmpty);
      });

      testWidgets('D11: a password login with no flow keeps the draft', (
        tester,
      ) async {
        await pumpLogin(tester);
        draft().start(UserRole.client);
        await fill(tester);

        await tapVisible(tester, find.byKey(submit));

        expect(repo.loginCalls, hasLength(1));
        expect(container.read(registerDraftProvider), isNotNull);
      });

      testWidgets('D11: «×» clears the inline error at once, though the '
          'provider signOut hangs', (tester) async {
        await startLinkWithPasswordNotSet(tester);
        service.signOutHangs = true;

        await tester.ensureVisible(find.byKey(linkCancel));
        await tester.tap(find.byKey(linkCancel));
        await tester.pump();

        expect(find.byKey(banner), findsNothing);
        expect(find.byKey(errBanner), findsNothing);
        // fixed-wait-ok: drains the D13 sign-out limit.
        await tester.pump(const Duration(seconds: 3));
      });

      testWidgets('D11: the inline error is gone after «Зареєструватися» and '
          'back', (tester) async {
        await startLinkWithPasswordNotSet(tester);
        service.signOutHangs = true;
        await tester.ensureVisible(find.byKey(signup));
        await tester.tap(find.byKey(signup));
        await tester.pumpAndSettle();
        expect(find.byKey(rolePage), findsOneWidget);

        GoRouter.of(tester.element(find.byKey(rolePage))).pop();
        await tester.pumpAndSettle();

        expect(find.byKey(email), findsOneWidget);
        expect(find.byKey(errBanner), findsNothing);
        expect(find.byKey(forgot), findsOneWidget);
        // fixed-wait-ok: drains the D13 sign-out limit.
        await tester.pump(const Duration(seconds: 3));
      });
    });
  });
}

/// M691 — holds a session adoption open at the refresh-token write.
final class _GatedRefreshStorage extends FakeSecureStorage {
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> writeRefreshToken(String token) async {
    await gate.future;
    await super.writeRefreshToken(token);
  }
}

/// Wires the REAL auth stack under [LoginScreen]: Dio + production
/// [ErrorMapperInterceptor] + generated API + [HttpAuthRepository]; the
/// [DioAdapter] is the only fake. `authProvider` is NOT overridden.
class _RealAuthStackHarness {
  _RealAuthStackHarness() {
    dio.interceptors.add(ErrorMapperInterceptor());
    adapter = DioAdapter(dio: dio);
  }

  final Dio dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080'));
  late final DioAdapter adapter;
  Object? verificationExtra;

  late final GoRouter router = GoRouter(
    initialLocation: RouteNames.login,
    routes: <RouteBase>[
      GoRoute(
        path: RouteNames.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: RouteNames.verification,
        builder: (context, state) {
          verificationExtra = state.extra;
          return const Scaffold(body: SizedBox.shrink());
        },
      ),
    ],
  );

  void stubLogin403EmailNotVerified(String email) => adapter.onPost(
    '/api/v1/auth/login',
    (s) => s.reply(403, <String, dynamic>{
      'success': false,
      'message': 'Email not verified',
      'data': <String, dynamic>{'code': 'EMAIL_NOT_VERIFIED', 'email': email},
    }),
    data: Matchers.any,
  );

  Widget app() => ProviderScope(
    retry: beauticaProviderRetry,
    overrides: [
      socialProvidersProvider.overrideWith(FakeSocialProviders.new),
      authRepositoryProvider.overrideWith(
        (_) => HttpAuthRepository(
          AuthControllerApi(dio, standardSerializers),
          UserControllerApi(dio, standardSerializers),
        ),
      ),
      secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('uk'),
    ),
  );

  Future<void> submit(WidgetTester tester, String email) async {
    await tester.enterText(
      find.byKey(const ValueKey<String>('login_email')),
      email,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('login_password')),
      'Secret1234',
    );
    final Finder submit = find.byKey(const ValueKey<String>('login_submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
  }
}

/// Counts [login] calls and keeps each one pending until [gate] completes —
/// so the first login is still in flight when the second trigger lands.
class _GatedAuthNotifier extends AuthNotifier {
  final Completer<void> gate = Completer<void>();
  int loginCalls = 0;

  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();

  @override
  Future<void> login(String email, String password) async {
    loginCalls++;
    await gate.future;
    state = const AsyncError(InvalidCredentialsFailure(), StackTrace.empty);
  }
}

// ---------------------------------------------------------------------------
// AuthNotifier stubs
// ---------------------------------------------------------------------------

/// Returns [InvalidCredentialsFailure] on login — simulates the repository's
/// remap of a plain 401 (wrong email/password) to the typed failure.
///
/// This is what [HttpAuthRepository.login] throws after the Phase 2.x fix:
/// plain [UnauthorizedFailure] (emailNotVerified=false) is remapped to
/// [InvalidCredentialsFailure] so the screen shows "Incorrect email or
/// password" instead of "Session expired. Sign in again."
class _InvalidCredentialsAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();

  @override
  Future<void> login(String email, String password) async {
    state = const AsyncError(InvalidCredentialsFailure(), StackTrace.empty);
  }
}

/// Stays in [AsyncLoading] indefinitely — tests the spinner + disabled state.
class _LoadingAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async {
    final completer = Completer<AuthSession>();
    ref.onDispose(() {
      if (!completer.isCompleted) {
        completer.complete(const AuthSession.unauthenticated());
      }
    });
    return completer.future;
  }
}

/// Returns [UnauthorizedFailure] with [emailNotVerified] = true — triggers
/// the inline [AuthBanner] path instead of the VelvetSnack.
///
/// MEDIUM-2 (mobile-security 2026-05-24): the screen now checks
/// `e.emailNotVerified` (a typed field set by ErrorMapperInterceptor) instead
/// of the fragile `e.cause?.toString().contains('EMAIL_NOT_VERIFIED')` probe.
/// The test must therefore set `emailNotVerified: true`, not put the string in
/// `cause`.
class _UnverifiedAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();

  @override
  Future<void> login(String email, String password) async {
    state = const AsyncError(
      UnauthorizedFailure(emailNotVerified: true),
      StackTrace.empty,
    );
  }
}

/// Phase 676 — the config never loads (the Google button must stay hidden).
class _PendingSocialProviders extends SocialProviders {
  @override
  Future<Set<SocialProvider>> build() =>
      Completer<Set<SocialProvider>>().future;

  @override
  Future<void> refresh() async {}
}

/// Phase 676 — GOOGLE on until `refresh()` (the kill-switch flipped).
class _FlippingSocialProviders extends SocialProviders {
  int refreshCalls = 0;

  @override
  Future<Set<SocialProvider>> build() async => <SocialProvider>{
    SocialProvider.google,
  };

  @override
  Future<void> refresh() async {
    refreshCalls++;
    state = const AsyncData<Set<SocialProvider>>(<SocialProvider>{});
  }
}

/// M678 — an in-memory [DiagnosticsStore] (no platform channel).
final class _MemDiagnosticsStore implements DiagnosticsStore {
  final Map<String, String> _data = <String, String>{};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<void> delete(String key) async => _data.remove(key);
}
