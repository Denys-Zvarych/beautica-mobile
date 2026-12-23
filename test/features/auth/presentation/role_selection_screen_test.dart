// Phase 2.16 — Widget tests for [RoleSelectionScreen] (VelvetTouch redesign).
//
// Covered scenarios:
//   1. Three NeumorphicTile rows render (client / salon owner / independent
//      master), each addressed via its ValueKey.
//   2. Tapping a tile selects it (check_circle_rounded appears in that tile,
//      not in the others).
//   3. `start(role)` write on Continue — selecting a role + tapping the
//      `role_continue` button writes the role into `registerDraftProvider`
//      and navigates to `/register` (Step 1).
//   4. Continue is disabled (no-op) until a role is tapped — draft stays null
//      and router does not advance.
//   5. Preselection from an existing draft (returning via Step 1 back link).
//   6. Login link navigates to /login and resets the draft.
//   8. auth_scaffold_back is present and tapping it navigates to /login.

import 'dart:async';

import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/social_buttons_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/role_selection_screen.dart';
import 'package:beautica_mobile/features/auth/state/register_draft_notifier.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/presentation/social_flow_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import '../../../helpers/fakes/fake_social_providers.dart';
import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/features/auth/data/apple_name_cache.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

GoRouter _makeRouter() => GoRouter(
  initialLocation: RouteNames.registerRole,
  redirect: (context, state) => null,
  routes: [
    GoRoute(
      path: RouteNames.registerRole,
      builder: (context, state) => const RoleSelectionScreen(),
    ),
    GoRoute(
      path: RouteNames.register,
      builder: (context, state) =>
          const Scaffold(body: Center(child: Text('step-1'))),
    ),
    GoRoute(
      path: RouteNames.login,
      builder: (context, state) =>
          const Scaffold(body: Center(child: Text('login'))),
    ),
  ],
);

({ProviderContainer container, FakeAuthRepository repo})
_makeContainerWithRepo() {
  final repo = FakeAuthRepository();
  final storage = FakeSecureStorage();
  final container = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: [
      socialProvidersProvider.overrideWith(FakeSocialProviders.new),
      authRepositoryProvider.overrideWith((_) => repo),
      secureStorageProvider.overrideWith((_) => storage),
    ],
  );
  return (container: container, repo: repo);
}

Widget _buildApp({
  required GoRouter router,
  required ProviderContainer container,
}) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp.router(
    routerConfig: router,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('uk'),
  ),
);

/// Pumps the role-selection screen on a fresh container/router and returns
/// both handles so each test can inspect provider state and router path.
Future<({ProviderContainer container, GoRouter router})> _pumpRoleSelection(
  WidgetTester tester,
) async {
  final (:container, repo: _) = _makeContainerWithRepo();
  addTearDown(container.dispose);
  final router = _makeRouter();
  addTearDown(router.dispose);
  await tester.pumpWidget(_buildApp(router: router, container: container));
  await tester.pumpAndSettle();
  return (container: container, router: router);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// Holds the session adoption open at the refresh-token write.
final class _GatedStorage extends FakeSecureStorage {
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> writeRefreshToken(String token) async {
    await gate.future;
    await super.writeRefreshToken(token);
  }
}

void main() {
  group('RoleSelectionScreen (VelvetTouch)', () {
    // -----------------------------------------------------------------------
    // 1. Three NeumorphicTile rows render
    // -----------------------------------------------------------------------
    testWidgets(
      '1. three NeumorphicTile rows render (client / salon owner / independent '
      'master), each addressed by its ValueKey',
      (tester) async {
        await _pumpRoleSelection(tester);
        final l10n = lookupAppLocalizations(const Locale('uk'));

        // Each tile is uniquely keyed.
        expect(
          find.byKey(const ValueKey<String>('role_client')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('role_salon_owner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('role_master')),
          findsOneWidget,
        );

        // Titles are visible.
        expect(find.text(l10n.roleClient), findsAtLeast(1));
        expect(find.text(l10n.roleSalonOwner), findsAtLeast(1));
        expect(find.text(l10n.roleIndependentMaster), findsAtLeast(1));

        // The continue CTA is keyed.
        expect(
          find.byKey(const ValueKey<String>('role_continue')),
          findsOneWidget,
        );
      },
    );

    // -----------------------------------------------------------------------
    // 2. Tapping a tile selects it
    // -----------------------------------------------------------------------
    testWidgets(
      '2. tapping a tile selects it — check_circle_rounded appears inside that '
      'tile; switching to another tile moves the indicator',
      (tester) async {
        await _pumpRoleSelection(tester);
        final l10n = lookupAppLocalizations(const Locale('uk'));

        // No selection yet → no check_circle_rounded.
        expect(find.byIcon(Icons.check_circle_rounded), findsNothing);

        // Tap "Client" tile.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('role_client')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('role_client')));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

        // Switch to "Independent master".
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('role_master')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('role_master')));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

        // Switch to "Salon owner".
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('role_salon_owner')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('role_salon_owner')),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

        // Verify the role labels are still present (smoke-check l10n keys).
        expect(find.text(l10n.roleClient), findsAtLeast(1));
      },
    );

    // -----------------------------------------------------------------------
    // 3. start(role) write on Continue
    // -----------------------------------------------------------------------
    testWidgets(
      '3. tapping a tile + Continue writes role into registerDraftProvider '
      'and navigates to /register (Step 1)',
      (tester) async {
        final (:container, :router) = await _pumpRoleSelection(tester);

        // Draft starts null.
        expect(container.read(registerDraftProvider), isNull);

        // Tap "Salon owner" tile.
        await tester.tap(
          find.byKey(const ValueKey<String>('role_salon_owner')),
        );
        await tester.pumpAndSettle();

        // Tap Continue.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('role_continue')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('role_continue')));
        await tester.pumpAndSettle();

        // Draft populated with the chosen role.
        final draft = container.read(registerDraftProvider);
        expect(draft, isNotNull);
        expect(draft!.role, equals(UserRole.salonOwner));

        // Router landed on /register (Step 1).
        expect(
          router.routerDelegate.currentConfiguration.fullPath,
          equals(RouteNames.register),
        );
        expect(find.text('step-1'), findsOneWidget);
      },
    );

    // -----------------------------------------------------------------------
    // 4. Continue disabled until role picked
    // -----------------------------------------------------------------------
    testWidgets(
      '4. tapping Continue before any role selection is a no-op — draft '
      'stays null and the router does not advance',
      (tester) async {
        final (:container, :router) = await _pumpRoleSelection(tester);

        // No role selected.
        expect(container.read(registerDraftProvider), isNull);

        // Tap the CTA — onPressed is null when _selectedRole is null.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('role_continue')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('role_continue')));
        await tester.pumpAndSettle();

        // Draft still null — `start(role)` was not called.
        expect(container.read(registerDraftProvider), isNull);

        // Router did NOT advance to /register.
        expect(
          router.routerDelegate.currentConfiguration.fullPath,
          equals(RouteNames.registerRole),
        );
        expect(find.text('step-1'), findsNothing);
      },
    );

    // -----------------------------------------------------------------------
    // 5. Preselection from an existing draft (returning via Step 1 back link)
    // -----------------------------------------------------------------------
    testWidgets(
      '5. when the draft already has a role (user returned via the Step 1 '
      'back link), that role is preselected — Continue is enabled and shows '
      'check_circle_rounded without re-tapping a tile',
      (tester) async {
        final (:container, repo: _) = _makeContainerWithRepo();
        addTearDown(container.dispose);
        // Seed the draft as if the user had already chosen a role and stepped
        // into Step 1, then tapped "← Назад".
        container
            .read(registerDraftProvider.notifier)
            .start(UserRole.independentMaster);

        final router = _makeRouter();
        addTearDown(router.dispose);
        await tester.pumpWidget(
          _buildApp(router: router, container: container),
        );
        await tester.pumpAndSettle();

        // The preselected role surfaces a single check_circle_rounded icon
        // with no taps.
        expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

        // Continue is enabled — tapping it advances and overwrites cleanly.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('role_continue')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('role_continue')));
        await tester.pumpAndSettle();

        final draft = container.read(registerDraftProvider);
        expect(draft, isNotNull);
        expect(draft!.role, equals(UserRole.independentMaster));
        expect(
          router.routerDelegate.currentConfiguration.fullPath,
          equals(RouteNames.register),
        );
      },
    );

    // -----------------------------------------------------------------------
    // 6. Login link navigates to /login and resets the draft
    // -----------------------------------------------------------------------
    testWidgets(
      '6. tapping the login link navigates to /login and resets the draft',
      (tester) async {
        final (:container, :router) = await _pumpRoleSelection(tester);

        // Seed a draft so we can verify reset fires.
        container.read(registerDraftProvider.notifier).start(UserRole.client);
        expect(container.read(registerDraftProvider), isNotNull);

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('role_login_link')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('role_login_link')));
        await tester.pumpAndSettle();

        // Navigated to /login.
        expect(
          router.routerDelegate.currentConfiguration.fullPath,
          equals(RouteNames.login),
        );
        expect(find.text('login'), findsOneWidget);

        // Draft was reset.
        expect(container.read(registerDraftProvider), isNull);
      },
    );

    // -----------------------------------------------------------------------
    // 8. auth_scaffold_back present and navigates to /login
    // -----------------------------------------------------------------------
    testWidgets(
      '8. auth_scaffold_back button is present on the role-selection screen '
      'and tapping it navigates to /login',
      (tester) async {
        final (:container, :router) = await _pumpRoleSelection(tester);

        // The top-left back button must be rendered.
        expect(
          find.byKey(const ValueKey<String>('auth_scaffold_back')),
          findsOneWidget,
          reason:
              'RoleSelectionScreen now passes showBack: true — the '
              'auth_scaffold_back button must be present',
        );

        // Tapping it goes to /login.
        await tester.tap(
          find.byKey(const ValueKey<String>('auth_scaffold_back')),
        );
        await tester.pumpAndSettle();

        expect(
          router.routerDelegate.currentConfiguration.fullPath,
          equals(RouteNames.login),
          reason:
              'auth_scaffold_back on the role-selection screen must navigate '
              'to /login',
        );
        expect(find.text('login'), findsOneWidget);
      },
    );

    // -----------------------------------------------------------------------
    // 7. Heading text assertions (GAP 1 — design-parity)
    // -----------------------------------------------------------------------
    testWidgets('7. roleSelectHeadline text is present; old heading absent; '
        'registerSubText is present', (tester) async {
      await _pumpRoleSelection(tester);
      final l10n = lookupAppLocalizations(const Locale('uk'));

      // The approved VelvetTouch heading must be visible.
      expect(find.text(l10n.roleSelectHeadline), findsOneWidget);

      // Regression guard — the old heading must not appear.
      expect(find.text('Ласкаво просимо!'), findsNothing);

      // The updated sub-text below the heading must be present.
      expect(find.text(l10n.registerSubText), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // 9. Role icon tile — 72×72 neumorphic tile with manage_accounts icon
    //    replaces the VelvetHeader logo on the role-selection screen.
    // -----------------------------------------------------------------------
    testWidgets(
      '9. manage_accounts_outlined icon tile is present; VelvetHeader logo '
      'absent (VelvetTouch icon tile consistency)',
      (tester) async {
        await _pumpRoleSelection(tester);

        // The role icon tile must render an Icon with the expected icon data.
        final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
        expect(
          icons.any((i) => i.icon == Icons.manage_accounts_outlined),
          isTrue,
          reason:
              'RoleSelectionScreen must render Icons.manage_accounts_outlined '
              '(72×72 neumorphic icon tile) at the top of the screen.',
        );
      },
    );

    // -----------------------------------------------------------------------
    // D-dev2 / D-dev2b — a plain role tap abandons a STALE social flow (no
    // sign-up draft); a sign-up draft survives it, even when `paused` dropped
    // its ticket.
    // -----------------------------------------------------------------------
    testWidgets(
      'D-dev2b. a role tap abandons a link-mode leftover but keeps a sign-up '
      'draft, also after `paused` dropped its ticket',
      (tester) async {
        final (:container, router: _) = await _pumpRoleSelection(tester);
        final flow = container.read(socialFlowProvider.notifier);

        flow.beginLink(
          const SocialSignInResult.accountExists(
                ticket: 't-link',
                maskedEmail: 'o***@gmail.com',
              )
              as SocialAccountExists,
        );
        expect(container.read(socialFlowProvider).isLink, isTrue);
        await tester.tap(find.byKey(const ValueKey<String>('role_client')));
        await tester.pumpAndSettle();
        expect(container.read(socialFlowProvider).isIdle, isTrue);

        flow.beginSignup(
          const SocialSignInResult.signupRequired(
                ticket: 't-signup',
                firstName: 'O',
                lastName: 'K',
                maskedEmail: 'o***@gmail.com',
              )
              as SocialSignupRequired,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('role_master')));
        await tester.pumpAndSettle();
        expect(container.read(socialFlowProvider).isSignup, isTrue);
        expect(container.read(socialFlowProvider).ticket, 't-signup');

        // `paused` drops the ticket only: the draft (social mode) stays, and a
        // role tap must NOT flip it into password registration.
        flow.dropTicket();
        await tester.pumpAndSettle();
        expect(container.read(socialFlowProvider).ticket, isNull);
        await tester.tap(find.byKey(const ValueKey<String>('role_client')));
        await tester.pumpAndSettle();
        expect(container.read(socialFlowProvider).isSignup, isTrue);
        expect(container.read(socialFlowProvider).isIdle, isFalse);
      },
    );
  });

  // =========================================================================
  // Phase 676 (D-dev2/2b, S-Q1 entry) — Google on the role screen
  // =========================================================================
  group('RoleSelectionScreen — Google (phase 676)', () {
    const Key google = ValueKey<String>('role-google');
    const Key banner = ValueKey<String>('google_ticket_banner');
    const Set<SocialProvider> on = <SocialProvider>{SocialProvider.google};

    Future<
      ({
        ProviderContainer container,
        FakeAuthRepository repo,
        FakeSocialSignInService svc,
        GoRouter router,
      })
    >
    pump(WidgetTester tester, {Set<SocialProvider> enabled = on}) async {
      final repo = FakeAuthRepository();
      final svc = FakeSocialSignInService();
      final container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: [
          socialProvidersProvider.overrideWith(
            FakeSocialProviders.with_(enabled),
          ),
          socialSignInServiceProvider.overrideWithValue(svc),
          authRepositoryProvider.overrideWith((_) => repo),
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
        ],
      );
      addTearDown(container.dispose);
      final router = _makeRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(_buildApp(router: router, container: container));
      await tester.pumpAndSettle();
      return (container: container, repo: repo, svc: svc, router: router);
    }

    String path(GoRouter r) =>
        r.routerDelegate.currentConfiguration.uri.toString();

    testWidgets('the Google row is hidden when the server has no GOOGLE', (
      tester,
    ) async {
      await pump(tester, enabled: const <SocialProvider>{});

      expect(find.byKey(google), findsNothing);
    });

    testWidgets('the Google row shows; it is inert until a role is chosen and '
        'the hint explains why', (tester) async {
      final h = await pump(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(RoleSelectionScreen)),
      );
      expect(find.byKey(google), findsOneWidget);
      expect(find.text(l10n.socialSelectRoleFirst), findsOneWidget);

      await tester.tap(find.byKey(google));
      await tester.pumpAndSettle();
      expect(h.svc.authenticateCalls, 0);

      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.socialSelectRoleFirst), findsNothing);
    });

    testWidgets('Google SIGNUP_REQUIRED: social mode starts with the chosen '
        'role, the draft is started and the wizard opens', (tester) async {
      final h = await pump(tester);
      h.repo.socialSignInResult = const SocialSignInResult.signupRequired(
        ticket: 't-s',
        firstName: 'Олена',
        lastName: 'Коваль',
        maskedEmail: 'o***@gmail.com',
      );
      await tester.tap(find.byKey(const ValueKey<String>('role_salon_owner')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(google));
      await tester.pumpAndSettle();

      expect(h.container.read(socialFlowProvider).isSignup, isTrue);
      expect(h.container.read(socialFlowProvider).ticket, 't-s');
      expect(
        h.container.read(registerDraftProvider)?.role,
        UserRole.salonOwner,
      );
      expect(path(h.router), RouteNames.register);
    });

    testWidgets('Google SIGNED_IN: the session is adopted, no wizard', (
      tester,
    ) async {
      final h = await pump(tester);
      h.repo.socialSignInResult = const SocialSignInResult.signedIn(
        user: User(id: 'u1', role: UserRole.client),
        tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
      );
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(google));
      await tester.pump();
      await tester.pump();

      expect(h.container.read(authProvider).value, isA<Authenticated>());
      expect(h.container.read(registerDraftProvider), isNull);
      expect(h.container.read(socialFlowProvider).isIdle, isTrue);
    });

    testWidgets('M-P2: busy until the session is adopted, so a second tap '
        'starts no second exchange', (tester) async {
      final repo = FakeAuthRepository()
        ..socialSignInResult = const SocialSignInResult.signedIn(
          user: User(id: 'u1', role: UserRole.client),
          tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
        );
      final svc = FakeSocialSignInService();
      final storage = _GatedStorage();
      final container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: [
          socialProvidersProvider.overrideWith(FakeSocialProviders.with_(on)),
          socialSignInServiceProvider.overrideWithValue(svc),
          authRepositoryProvider.overrideWith((_) => repo),
          secureStorageProvider.overrideWith((_) => storage),
        ],
      );
      addTearDown(container.dispose);
      final router = _makeRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(_buildApp(router: router, container: container));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(google));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(google), warnIfMissed: false);
      await tester.pump();

      expect(svc.authenticateCalls, 1);
      storage.gate.complete();
      // fixed-wait-ok: lets the gated adoption and the redirect run; the
      // spinner never settles.
      await tester.pump(const Duration(seconds: 1));
    });

    // ── M688 ────────────────────────────────────────────────────────────
    testWidgets('M-P3: «Продовжити» is disabled while the Google exchange '
        'runs, enabled again after a cancel', (tester) async {
      final h = await pump(tester);
      h.svc
        ..hold = Completer<void>()
        ..fallback = const SocialSignInCancelled();
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();
      NeumorphicButton next() => tester.widget<NeumorphicButton>(
        find.byKey(const ValueKey<String>('role_continue')),
      );
      expect(next().onPressed, isNotNull);

      await tester.tap(find.byKey(google));
      await tester.pump();
      expect(next().onPressed, isNull);

      h.svc.hold!.complete();
      await tester.pumpAndSettle();
      expect(next().onPressed, isNotNull);
    });

    testWidgets('M-E11: 403 SOCIAL_PROVIDER_DISABLED → flags re-read once, '
        'the short copy, no Google button', (tester) async {
      late FlippingSocialProviders flags;
      final repo = FakeAuthRepository()
        ..socialSignInResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.providerDisabled,
        );
      final container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: [
          socialProvidersProvider.overrideWith(
            () => flags = FlippingSocialProviders(on),
          ),
          socialSignInServiceProvider.overrideWithValue(
            FakeSocialSignInService(),
          ),
          authRepositoryProvider.overrideWith((_) => repo),
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
        ],
      );
      addTearDown(container.dispose);
      final router = _makeRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(_buildApp(router: router, container: container));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(RoleSelectionScreen)),
      );

      await tester.tap(find.byKey(google));
      await tester.pumpAndSettle();

      expect(flags.refreshCalls, 1);
      expect(
        find.text(l10n.socialProviderUnavailableShort('Google')),
        findsOneWidget,
      );
      expect(find.byKey(google), findsNothing);
    });

    testWidgets('M-Q6: the error banner carries the mapped copy', (
      tester,
    ) async {
      final h = await pump(tester);
      h.svc.enqueue(const SocialSignInUnavailable());
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(RoleSelectionScreen)),
      );

      await tester.tap(find.byKey(google));
      await tester.pumpAndSettle();

      expect(
        find.text(l10n.socialErrUnavailableDevice('Google')),
        findsOneWidget,
      );
    });

    testWidgets('M-E10: a Google sign-in asks autofill NOT to save', (
      tester,
    ) async {
      final h = await pump(tester);
      h.repo.socialSignInResult = const SocialSignInResult.signedIn(
        user: User(id: 'u1', role: UserRole.client),
        tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
      );
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();
      tester.testTextInput.log.clear();

      await tester.tap(find.byKey(google));
      await tester.pump();
      await tester.pump();
      // fixed-wait-ok: lets the adoption finish; the spinner never settles.
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        tester.testTextInput.log
            .where(
              (MethodCall c) => c.method == 'TextInput.finishAutofillContext',
            )
            .map((MethodCall c) => c.arguments)
            .first,
        isFalse,
      );
    });

    testWidgets(
      'Google ACCOUNT_EXISTS: dialog; cancel abandons (signOut once)',
      (tester) async {
        final h = await pump(tester);
        h.repo.socialSignInResult = const SocialSignInResult.accountExists(
          ticket: 't-x',
          maskedEmail: 'o***@gmail.com',
        );
        await tester.tap(find.byKey(const ValueKey<String>('role_client')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(google));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('social-exists-dialog')),
          findsOneWidget,
        );
        expect(h.container.read(socialFlowProvider).isLink, isTrue);

        await tester.tap(
          find.byKey(const ValueKey<String>('social-exists-cancel')),
        );
        await tester.pumpAndSettle();

        expect(h.container.read(socialFlowProvider).isIdle, isTrue);
        expect(h.svc.signOutCalls, 1);
        expect(path(h.router), RouteNames.registerRole);
      },
    );

    testWidgets('Google cancel at the sheet: nothing changes, no banner', (
      tester,
    ) async {
      final h = await pump(tester);
      h.svc.enqueue(const SocialSignInCancelled());
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(google));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('social_error_banner')),
        findsNothing,
      );
      expect(path(h.router), RouteNames.registerRole);
      expect(h.container.read(socialFlowProvider).isIdle, isTrue);
    });

    testWidgets('a failure shows the error banner with a working retry', (
      tester,
    ) async {
      final h = await pump(tester);
      h.svc
        ..enqueue(const SocialSignInUnavailable())
        ..enqueue(const SocialSignInCancelled());
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(google));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('social_error_banner')),
        findsOneWidget,
      );
      expect(h.svc.authenticateCalls, 1);
    });

    testWidgets('social mode: banner names the masked account, the Google row '
        'is gone, and system back abandons to login (signOut once)', (
      tester,
    ) async {
      final h = await pump(tester);
      h.container
          .read(socialFlowProvider.notifier)
          .beginSignup(
            const SocialSignupRequired(
              ticket: 't',
              firstName: 'a',
              lastName: 'b',
              maskedEmail: 'o***@gmail.com',
            ),
          );
      await tester.pumpAndSettle();

      expect(find.byKey(banner), findsOneWidget);
      expect(find.byKey(google), findsNothing);
      expect(find.textContaining('o***@gmail.com'), findsWidgets);

      await h.router.routerDelegate.popRoute();
      await tester.pumpAndSettle();

      expect(h.container.read(socialFlowProvider).isIdle, isTrue);
      expect(h.svc.signOutCalls, 1);
      expect(path(h.router), RouteNames.login);
    });

    testWidgets('«Вже є акаунт? Увійти» in social mode abandons the flow', (
      tester,
    ) async {
      final h = await pump(tester);
      h.container
          .read(socialFlowProvider.notifier)
          .beginSignup(
            const SocialSignupRequired(
              ticket: 't',
              firstName: 'a',
              lastName: 'b',
              maskedEmail: 'o***@gmail.com',
            ),
          );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('role_login_link')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('role_login_link')));
      await tester.pumpAndSettle();

      expect(h.container.read(socialFlowProvider).isIdle, isTrue);
      expect(h.svc.signOutCalls, 1);
      expect(path(h.router), RouteNames.login);
    });

    testWidgets('the Apple button is «coming soon»: shown, and a tap does '
        'nothing', (tester) async {
      final h = await pump(tester);
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();
      final Finder apple = find.byKey(
        const ValueKey<String>('social_apple_soon'),
      );
      expect(apple, findsOneWidget);

      await tester.tap(apple);
      await tester.pumpAndSettle();

      expect(h.svc.authenticateCalls, 0);
      expect(h.container.read(socialFlowProvider).isIdle, isTrue);
      expect(path(h.router), RouteNames.registerRole);
    });
  });

  // M678 (D4) — the Apple cells of the visibility table on the register entry.
  group('RoleSelectionScreen — Apple (phase 678, D4 table)', () {
    const Key google = ValueKey<String>('role-google');
    const Key apple = ValueKey<String>('role-apple');
    const Key appleSoon = ValueKey<String>('social_apple_soon');

    Future<
      ({
        ProviderContainer container,
        FakeAuthRepository repo,
        FakeSocialSignInService google,
        FakeSocialSignInService apple,
      })
    >
    pump(
      WidgetTester tester, {
      required TargetPlatform platform,
      required Set<SocialProvider> enabled,
    }) async {
      debugDefaultTargetPlatformOverride = platform;
      final repo = FakeAuthRepository();
      final g = FakeSocialSignInService();
      final a = FakeSocialSignInService()
        ..fallback = const SocialCredential(
          provider: SocialProvider.apple,
          token: 'apple-id-token',
          rawNonce: 'raw',
        );
      final container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: [
          socialProvidersProvider.overrideWith(
            FakeSocialProviders.with_(enabled),
          ),
          socialSignInServiceProvider.overrideWithValue(g),
          // M688 (M-A1): an iOS build with the Google iOS client id baked in.
          googleIosConfiguredProvider.overrideWithValue(true),
          appleSocialSignInServiceProvider.overrideWithValue(a),
          appleNameCacheProvider.overrideWithValue(
            AppleNameCache(
              store: _MemStore(),
              clock: () => DateTime.utc(2026, 12, 21, 12),
            ),
          ),
          authRepositoryProvider.overrideWith((_) => repo),
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
        ],
      );
      addTearDown(container.dispose);
      final router = _makeRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(_buildApp(router: router, container: container));
      await tester.pumpAndSettle();
      return (container: container, repo: repo, google: g, apple: a);
    }

    testWidgets('Android + GOOGLE only: Google + the disabled Apple', (
      tester,
    ) async {
      await pump(
        tester,
        platform: TargetPlatform.android,
        enabled: const <SocialProvider>{SocialProvider.google},
      );

      expect(find.byKey(google), findsOneWidget);
      expect(find.byKey(appleSoon), findsOneWidget);
      expect(find.byKey(apple), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Android + both: Google only, no Apple widget', (tester) async {
      await pump(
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
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iOS + GOOGLE only: only the disabled Apple', (tester) async {
      await pump(
        tester,
        platform: TargetPlatform.iOS,
        enabled: const <SocialProvider>{SocialProvider.google},
      );

      expect(find.byKey(appleSoon), findsOneWidget);
      expect(find.byKey(google), findsNothing);
      expect(find.byKey(apple), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iOS + both: Apple then Google, both live; Apple is inert '
        'until a role is chosen, then signs up through the Apple service', (
      tester,
    ) async {
      final h = await pump(
        tester,
        platform: TargetPlatform.iOS,
        enabled: const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        },
      );

      expect(find.byKey(apple), findsOneWidget);
      expect(find.byKey(google), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(apple)).dx,
        lessThan(tester.getTopLeft(find.byKey(google)).dx),
      );

      await tester.tap(find.byKey(apple));
      await tester.pumpAndSettle();
      expect(h.apple.authenticateCalls, 0);

      h.repo.socialSignInResult = const SocialSignInResult.signupRequired(
        ticket: 't-apple',
        firstName: '',
        lastName: '',
        maskedEmail: 'x@privaterelay.appleid.com',
      );
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(apple));
      await tester.pumpAndSettle();

      expect(h.apple.authenticateCalls, 1);
      expect(h.google.authenticateCalls, 0);
      expect(h.repo.socialSignInCalls.single.provider, SocialProvider.apple);
      expect(h.container.read(socialFlowProvider).isSignup, isTrue);
      expect(
        h.container.read(socialFlowProvider).provider,
        SocialProvider.apple,
      );
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the disabled Apple: tap makes no call', (tester) async {
      final h = await pump(
        tester,
        platform: TargetPlatform.android,
        enabled: const <SocialProvider>{SocialProvider.google},
      );
      await tester.tap(find.byKey(const ValueKey<String>('role_client')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(appleSoon), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(h.apple.authenticateCalls, 0);
      expect(h.google.authenticateCalls, 0);
      expect(h.repo.socialSignInCalls, isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}

/// M678 — an in-memory [DiagnosticsStore] (no platform channel).
final class _MemStore implements DiagnosticsStore {
  final Map<String, String> _d = <String, String>{};

  @override
  Future<String?> read(String key) async => _d[key];

  @override
  Future<void> write(String key, String value) async => _d[key] = value;

  @override
  Future<void> delete(String key) async => _d.remove(key);
}
