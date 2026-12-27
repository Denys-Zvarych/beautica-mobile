// Widget tests for the Account page (SettingsScreen).
//
// The «Акаунт» page is reached from the settings hub's Account row. It carries a
// notifications toggle (Key('row-notifications')); the language placeholder row
// (Key('row-language')) is hidden while Ukrainian is the only language. There is
// NO Save button; controls act inline.
//
// Logout was REMOVED from this page — it now lives ONLY on the settings hub
// (settings_hub_screen.dart, row-logout → runLogoutFlow). The Account page must
// surface no logout control. Coverage:
//   A1 — Account-page controls render (notifications, no language row) and there
//        is NO logout control (regression guard against it being reintroduced).
//   A1b — the language row and its label are hidden; notifications is the first
//        settings row, with no leftover gap under the subheading.
//   A8 — notifications switch never flips locally (push unavailable → OFF);
//        the full "mirror Android" contract is in
//        settings_notifications_toggle_test.dart.
//   A11 — «Правова інформація» group (privacy + terms rows) renders with no
//        authenticated session (no role gate).
//   A12/A13 — privacy / terms rows launch https://beautica.app/{privacy,terms}
//        in the external browser.
//   A14 — a failed launch shows the externalLinkOpenError snack.
//
// The logout confirm/cancel/double-tap/failure/secure-storage-clear flow is
// covered on the hub test (settings_hub_screen_test.dart) — that is the only
// surface that triggers logout now.
//
// ScreenProtector native calls are kDebugMode-suppressed in the test runner.
// Navigation is driven by a minimal GoRouter (initial route = /settings).

import 'dart:async';

import 'package:beautica_mobile/core/diagnostics/crash_reporting_enabled_provider.dart';
import 'package:beautica_mobile/core/storage/storage_keys.dart';
import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/push/push_available_provider.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/features/settings/presentation/settings_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_diagnostics_store.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/pump_app.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

GoRouter _makeRouter() => GoRouter(
  initialLocation: RouteNames.settings,
  redirect: (context, state) => null,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.settings,
      builder: (_, _) => const SettingsScreen(),
    ),
    GoRoute(
      path: RouteNames.login,
      builder: (_, _) => const Scaffold(body: Text('login')),
    ),
    // M677 — «Вхід і безпека» row destination.
    GoRoute(
      path: RouteNames.settingsSignInMethods,
      builder: (_, _) =>
          const Scaffold(body: Center(child: Text('sign-in-methods'))),
    ),
  ],
);

Widget _buildApp({
  required GoRouter router,
  required FakeAuthRepository repo,
  required FakeSecureStorage storage,
  FakeDiagnosticsStore? diagnostics,
}) => ProviderScope(
  retry: beauticaProviderRetry,
  overrides: [
    if (diagnostics != null)
      diagnosticsStoreProvider.overrideWithValue(diagnostics),
    authRepositoryProvider.overrideWith((_) => repo),
    secureStorageProvider.overrideWith((_) => storage),
    // No Firebase in this harness — the «Сповіщення» switch is OFF and inert.
    firebaseInitializerProvider.overrideWithValue(() async => false),
  ],
  child: MaterialApp.router(
    routerConfig: router,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('uk'),
  ),
);

/// Mock [UrlLauncherPlatform] — `launchUrl(uri, mode: ...)` routes through
/// `UrlLauncherPlatform.instance.launchUrl(url, options)`.
class _MockUrlLauncher extends Mock
    with MockPlatformInterfaceMixin
    implements UrlLauncherPlatform {}

/// Seeds an authenticated session for [role] (A15–A17).
class _AuthenticatedAs extends AuthNotifier {
  _AuthenticatedAs(this.role);
  final UserRole role;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(id: 'u-${role.name}', email: '${role.name}@b.ua', role: role),
    accessToken: 'tok',
  );
}

void main() {
  group('SettingsScreen (Account page)', () {
    // A1 -----------------------------------------------------------------------
    testWidgets(
      'A1. account controls render (notifications, no language row) and NO '
      'logout control is present',
      (tester) async {
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          _buildApp(
            router: router,
            repo: FakeAuthRepository(),
            storage: FakeSecureStorage(),
          ),
        );
        await tester.pumpAndSettle();

        // The language row is hidden; notifications remains.
        expect(find.byKey(const Key('row-language')), findsNothing);
        expect(find.byKey(const Key('row-notifications')), findsOneWidget);

        // Regression guard: logout was removed from the Account page — it lives
        // only on the settings hub now. Neither the row nor its label may
        // appear here.
        expect(
          find.byKey(const Key('btn-logout')),
          findsNothing,
          reason:
              'logout was removed from the Account page; reintroducing it here '
              'would resurrect two logout entry points',
        );
        final l10n = lookupAppLocalizations(const Locale('uk'));
        expect(
          find.text(l10n.logout),
          findsNothing,
          reason: 'no logout label may render on the Account page',
        );
      },
    );

    // A1b ----------------------------------------------------------------------
    testWidgets(
      'A1b. the language row is hidden and notifications is the first settings '
      'row, one subheading gap below the subheading',
      (tester) async {
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          _buildApp(
            router: router,
            repo: FakeAuthRepository(),
            storage: FakeSecureStorage(),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = lookupAppLocalizations(const Locale('uk'));
        expect(find.byKey(const Key('row-language')), findsNothing);
        expect(find.text(l10n.accountLanguageLabel), findsNothing);
        expect(find.text(l10n.accountLanguageValue), findsNothing);

        // Exactly the subheading's own bottom padding: no hidden-row slot and
        // no doubled spacer above the first row.
        final double subheadingBottom = tester
            .getBottomLeft(find.text(l10n.accountSubheading))
            .dy;
        final double notificationsTop = tester
            .getTopLeft(find.byKey(const Key('row-notifications')))
            .dy;
        expect(
          notificationsTop - subheadingBottom,
          moreOrLessEquals(VelvetSpacing.lg),
        );
      },
    );

    // A8 -----------------------------------------------------------------------
    // The switch used to be a local-state placeholder (ON, tap flips). It now
    // mirrors the real Android notification permission — full coverage lives
    // in settings_notifications_toggle_test.dart. Here: with push unavailable
    // (no Firebase, as on this test host) it renders OFF and a tap never flips
    // it locally.
    testWidgets(
      'A8. push unavailable → notifications switch OFF, disabled, tap inert',
      (tester) async {
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          _buildApp(
            router: router,
            repo: FakeAuthRepository(),
            storage: FakeSecureStorage(),
          ),
        );
        await tester.pumpAndSettle();

        // Disposed inline at the end of the body, NOT via addTearDown —
        // flutter_test's end-of-test semantics-handle verification runs BEFORE
        // tearDown callbacks and would fail the test.
        final SemanticsHandle handle = tester.ensureSemantics();

        final toggle = find.byKey(const Key('row-notifications'));
        expect(toggle, findsOneWidget);
        // Disabled (not merely OFF): with push unavailable there is nothing to
        // open, so the tap below can never reach the opener or flip anything.
        expect(
          tester.getSemantics(toggle),
          isSemantics(
            isToggled: false,
            hasEnabledState: true,
            isEnabled: false,
          ),
        );

        await tester.tap(find.byKey(const Key('switch-notifications')));
        await tester.pumpAndSettle();

        expect(
          tester.getSemantics(toggle),
          isSemantics(isToggled: false),
          reason:
              'the switch mirrors the OS permission; a tap must never flip it '
              'locally',
        );

        handle.dispose();
      },
    );

    // M677 (D1) — «Вхід і безпека» replaced the old «Змінити пароль» row; the
    // OTP-request behaviour moved to the section's password row (see
    // sign_in_methods_section_test.dart).
    testWidgets('A9. «Вхід і безпека» row opens the sign-in methods screen', (
      tester,
    ) async {
      final router = _makeRouter();
      addTearDown(router.dispose);
      final repo = FakeAuthRepository();

      await tester.pumpWidget(
        _buildApp(router: router, repo: repo, storage: FakeSecureStorage()),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-sign-in-security')), findsOneWidget);
      expect(find.byKey(const Key('row-change-password')), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('row-sign-in-security')));
      await tester.tap(find.byKey(const Key('row-sign-in-security')));
      await tester.pumpAndSettle();

      // No OTP is sent from the hub any more.
      expect(repo.requestChangePasswordOtpCallCount, 0);
      expect(find.text('sign-in-methods'), findsOneWidget);
    });
  });

  // ANB — notification-bell icon swap guard --------------------------------
  //
  // The notifications toggle row's glyph was swapped from a Material
  // Icon(Icons.notifications_none_rounded) to the dotless bell SVG
  // AppIcon(BeauticaAssetIcons.notificationPlain), 19px / accentDeep — the SAME
  // bell the top-bar BellButton renders, so the two sit identically.
  //
  // Red-against-revert: with the old Material icon the notificationPlain
  // predicate finds 0 (Icon is not AppIcon) → ANB1 fails. With the swap it finds
  // the single bell SVG inside row-notifications → passes. Rule 3 (previously
  // unguarded site — the existing A1/A8 tests assert the row by Key only).
  //
  // Finders are robust Key-scoped widget predicates — never localized strings.
  group('SettingsScreen notification-bell icon (swap guard)', () {
    Finder bell() => find.byWidgetPredicate(
      (w) => w is AppIcon && w.asset == BeauticaAssetIcons.notificationPlain,
    );

    testWidgets(
      'ANB1. row-notifications renders the notificationPlain bell SVG and no '
      'Material notifications Icon remains',
      (tester) async {
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          _buildApp(
            router: router,
            repo: FakeAuthRepository(),
            storage: FakeSecureStorage(),
          ),
        );
        await tester.pumpAndSettle();

        // Exactly one bell SVG on the screen, scoped inside the notifications
        // row (red-against-revert: 0 if reverted to the Material bell).
        expect(
          find.descendant(
            of: find.byKey(const Key('row-notifications')),
            matching: bell(),
          ),
          findsOneWidget,
          reason:
              'the notifications row must render the dotless notificationPlain '
              'bell SVG (matching the top-bar BellButton)',
        );

        // The swap is complete, not doubled: the old Material bell must be gone
        // from inside the row.
        expect(
          find.descendant(
            of: find.byKey(const Key('row-notifications')),
            matching: find.byWidgetPredicate(
              (w) => w is Icon && w.icon == Icons.notifications_none_rounded,
            ),
          ),
          findsNothing,
          reason:
              'the old Material Icons.notifications_none_rounded must not remain '
              'alongside the SVG (the swap replaces, not stacks)',
        );
      },
    );

    testWidgets(
      'ANB2. notification bell keeps the 19px / accentDeep tint and size '
      '(parity with the top-bar bell and sibling settings rows)',
      (tester) async {
        final router = _makeRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          _buildApp(
            router: router,
            repo: FakeAuthRepository(),
            storage: FakeSecureStorage(),
          ),
        );
        await tester.pumpAndSettle();

        final icon = tester.widget<AppIcon>(
          find.descendant(
            of: find.byKey(const Key('row-notifications')),
            matching: bell(),
          ),
        );
        expect(
          icon.size,
          19,
          reason: 'settings notification bell must stay 19px',
        );
        expect(
          icon.color,
          BrandColors.accentDeep,
          reason: 'settings notification bell must stay BrandColors.accentDeep',
        );
      },
    );
  });

  group('SettingsScreen — legal rows (every role, no session gate)', () {
    late _MockUrlLauncher launcher;
    late UrlLauncherPlatform originalPlatform;
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));

    setUpAll(() => registerFallbackValue(const LaunchOptions()));

    setUp(() {
      originalPlatform = UrlLauncherPlatform.instance;
      launcher = _MockUrlLauncher();
      UrlLauncherPlatform.instance = launcher;
    });

    tearDown(() => UrlLauncherPlatform.instance = originalPlatform);

    Future<void> pumpScreen(WidgetTester tester) async {
      final router = _makeRouter();
      addTearDown(router.dispose);
      // FakeAuthRepository with no signed-in user → no authenticated session,
      // so the rows below are proven independent of any role.
      await tester.pumpWidget(
        _buildApp(
          router: router,
          repo: FakeAuthRepository(),
          storage: FakeSecureStorage(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapRow(WidgetTester tester, Key key) async {
      final Finder row = find.byKey(key);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    testWidgets('A11. «Правова інформація» section + privacy and terms rows '
        'render as SettingsRows with their l10n labels', (tester) async {
      await pumpScreen(tester);

      expect(find.byKey(const Key('account-legal-section')), findsOneWidget);
      expect(find.text(l10n.accountLegalSection), findsOneWidget);
      for (final (Key key, String label) in <(Key, String)>[
        (const Key('row-privacy-policy'), l10n.accountPrivacyPolicy),
        (const Key('row-terms-of-use'), l10n.accountTermsOfUse),
      ]) {
        final Finder row = find.byKey(key);
        expect(row, findsOneWidget);
        expect(tester.widget(row), isA<SettingsRow>());
        expect(
          find.descendant(of: row, matching: find.text(label)),
          findsOneWidget,
        );
      }
      // Order: sign-in security → privacy → terms.
      final double pw = tester
          .getTopLeft(find.byKey(const Key('row-sign-in-security')))
          .dy;
      final double privacy = tester
          .getTopLeft(find.byKey(const Key('row-privacy-policy')))
          .dy;
      final double terms = tester
          .getTopLeft(find.byKey(const Key('row-terms-of-use')))
          .dy;
      expect(pw < privacy && privacy < terms, isTrue);
    });

    for (final (String name, Key key, String url) in <(String, Key, String)>[
      (
        'A12. privacy row',
        const Key('row-privacy-policy'),
        'https://beautica.app/privacy',
      ),
      (
        'A13. terms row',
        const Key('row-terms-of-use'),
        'https://beautica.app/terms',
      ),
    ]) {
      testWidgets('$name launches $url in the external browser', (
        tester,
      ) async {
        when(
          () => launcher.launchUrl(any(), any()),
        ).thenAnswer((_) async => true);
        await pumpScreen(tester);

        await tapRow(tester, key);

        final List<dynamic> captured = verify(
          () => launcher.launchUrl(captureAny(), captureAny()),
        ).captured;
        expect(captured, hasLength(2), reason: 'exactly one launch');
        expect(captured[0], url);
        expect(
          (captured[1] as LaunchOptions).mode,
          PreferredLaunchMode.externalApplication,
        );
        expect(find.text(l10n.externalLinkOpenError), findsNothing);
      });
    }

    testWidgets('A14. a failed launch shows the externalLinkOpenError snack', (
      tester,
    ) async {
      when(
        () => launcher.launchUrl(any(), any()),
      ).thenThrow(Exception('no browser'));
      await pumpScreen(tester);

      await tapRow(tester, const Key('row-terms-of-use'));

      expect(find.text(l10n.externalLinkOpenError), findsOneWidget);
    });
  });

  // M685 U6 (UD1, user 2026-12-22) — «Вхід і безпека» is on every «Акаунт»
  // path for every role, the SALON_ADMIN's salon path included.
  group('SettingsScreen — «Вхід і безпека» per role and entry path', () {
    final Finder row = find.byKey(const Key('row-sign-in-security'));

    Future<void> pumpAs(
      WidgetTester tester,
      UserRole role, {
      required bool salonPath,
      bool? showDeleteSalon,
    }) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpApp(
        SettingsScreen(
          salonId: salonPath ? 'salon-1' : null,
          showDeleteSalon:
              showDeleteSalon ?? (salonPath && role == UserRole.salonOwner),
        ),
        overrides: <Object>[
          authProvider.overrideWith(() => _AuthenticatedAs(role)),
          authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
        ],
      );
      await tester.pumpAndSettle();
    }

    for (final UserRole role in UserRole.values) {
      testWidgets('A15. ${role.name}: row shown on the personal path', (
        tester,
      ) async {
        await pumpAs(tester, role, salonPath: false);
        expect(row, findsOneWidget);
      });
    }

    for (final UserRole role in <UserRole>[
      UserRole.salonOwner,
      UserRole.salonAdmin,
    ]) {
      testWidgets('A16. ${role.name}: row shown on the salon path', (
        tester,
      ) async {
        await pumpAs(tester, role, salonPath: true);
        expect(row, findsOneWidget);
      });
    }

    testWidgets('A17. SALON_ADMIN with a forced showDeleteSalon: true still '
        'gets the row and no «Видалити салон»', (tester) async {
      await pumpAs(
        tester,
        UserRole.salonAdmin,
        salonPath: true,
        showDeleteSalon: true,
      );
      expect(row, findsOneWidget);
      expect(find.byKey(const Key('row-delete-salon')), findsNothing);
    });
  });

  // Phase 410 (R.3 D8) — «Надсилати звіти про збої» opt-out switch.
  group('SettingsScreen — crash reports switch', () {
    SettingsToggleRow row(WidgetTester tester) => tester
        .widget<SettingsToggleRow>(find.byKey(const Key('row-crash-reports')));

    testWidgets('A18. renders ON by default with label + subtitle', (
      tester,
    ) async {
      final router = _makeRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _buildApp(
          router: router,
          repo: FakeAuthRepository(),
          storage: FakeSecureStorage(),
          diagnostics: FakeDiagnosticsStore(),
        ),
      );
      await tester.pumpAndSettle();

      final Finder rowFinder = find.byKey(const Key('row-crash-reports'));
      expect(rowFinder, findsOneWidget);
      // Copy resolved through the row's own localisation context and scoped
      // to the keyed row — never a raw literal.
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(rowFinder),
      );
      expect(
        find.descendant(
          of: rowFinder,
          matching: find.text(l10n.accountCrashReportsLabel),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: rowFinder,
          matching: find.text(l10n.accountCrashReportsSubtitle),
        ),
        findsOneWidget,
      );
      expect(row(tester).value, isTrue);
    });

    testWidgets('A19. toggling persists diagnostics.enabled off and on', (
      tester,
    ) async {
      final FakeDiagnosticsStore diagnostics = FakeDiagnosticsStore();
      final router = _makeRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _buildApp(
          router: router,
          repo: FakeAuthRepository(),
          storage: FakeSecureStorage(),
          diagnostics: diagnostics,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('switch-crash-reports')));
      await tester.pumpAndSettle();
      expect(diagnostics.values[StorageKeys.diagnosticsEnabled], 'false');
      expect(row(tester).value, isFalse);

      await tester.tap(find.byKey(const Key('switch-crash-reports')));
      await tester.pumpAndSettle();
      expect(diagnostics.values[StorageKeys.diagnosticsEnabled], 'true');
      expect(row(tester).value, isTrue);
    });

    testWidgets('A20. a stored opt-out renders OFF', (tester) async {
      final FakeDiagnosticsStore diagnostics = FakeDiagnosticsStore()
        ..values[StorageKeys.diagnosticsEnabled] = 'false';
      final router = _makeRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _buildApp(
          router: router,
          repo: FakeAuthRepository(),
          storage: FakeSecureStorage(),
          diagnostics: diagnostics,
        ),
      );
      await tester.pumpAndSettle();
      expect(row(tester).value, isFalse);
    });

    testWidgets('A21. before the stored flag is read the row shows ON and a '
        'tap writes nothing', (tester) async {
      final _PendingReadDiagnosticsStore diagnostics =
          _PendingReadDiagnosticsStore();
      final router = _makeRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _buildApp(
          router: router,
          repo: FakeAuthRepository(),
          storage: FakeSecureStorage(),
          diagnostics: diagnostics,
        ),
      );
      await tester.pumpAndSettle();

      expect(row(tester).value, isTrue);
      expect(row(tester).onChanged, isNull, reason: 'inert until read');
      await tester.tap(find.byKey(const Key('switch-crash-reports')));
      await tester.pumpAndSettle();
      expect(diagnostics.writes, 0);
      expect(row(tester).value, isTrue);

      // Release the read so nothing is left pending at teardown.
      diagnostics.pending.complete('false');
      await tester.pumpAndSettle();
      expect(row(tester).value, isFalse);
    });

    testWidgets(
      'A22. a failed write reverts the switch to its previous value',
      (tester) async {
        final FakeDiagnosticsStore diagnostics = FakeDiagnosticsStore()
          ..failWrites = true;
        final router = _makeRouter();
        addTearDown(router.dispose);
        await tester.pumpWidget(
          _buildApp(
            router: router,
            repo: FakeAuthRepository(),
            storage: FakeSecureStorage(),
            diagnostics: diagnostics,
          ),
        );
        await tester.pumpAndSettle();
        expect(row(tester).value, isTrue);

        await tester.tap(find.byKey(const Key('switch-crash-reports')));
        await tester.pumpAndSettle();

        expect(diagnostics.values[StorageKeys.diagnosticsEnabled], isNull);
        expect(
          row(tester).value,
          isTrue,
          reason: 'reverted after write failed',
        );
      },
    );
  });
}

/// A [FakeDiagnosticsStore] whose reads stay pending until [pending]
/// completes — the window before `diagnostics.enabled` is known.
class _PendingReadDiagnosticsStore extends FakeDiagnosticsStore {
  final Completer<String?> pending = Completer<String?>();

  @override
  Future<String?> read(String key) => pending.future;
}
