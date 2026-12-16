// Widget tests for the master settings hub (SettingsHubScreen).
//
// The hub is the screen the profile's top-right menu icon pushes. It is a
// non-PII screen (it does NOT acquire screenshot protection) and lists four
// navigational rows (personal / contacts / location / account) plus a terminal
// logout row that raises the confirm dialog.
//
// Coverage:
//   • each navigational row tap pushes the correct route (asserted via a stub
//     destination sentinel keyed per route);
//   • the close button pops / navigates to the profile;
//   • the logout row raises the confirm dialog (cancel + confirm keys present);
//   • cancelling the dialog does NOT log out;
//   • confirming logout calls logout() once and clears the dialog;
//   • confirming logout (with a real repo/storage) navigates to /login AND
//     leaves secure storage empty (M5 — migrated from the Account-page test
//     after logout was removed from the Account page);
//   • the double-tap guard prevents a second concurrent logout (migrated);
//   • a failing logout surfaces the l10n.logoutFailed VelvetSnack (migrated).
//
// Logout now lives ONLY on the hub — the Account page no longer triggers it, so
// the full logout flow coverage was migrated here to avoid any net loss.
//
// Finders use widget Keys (row-personal, row-contacts, …) — never localized
// strings (M2). Layer: Widget.

import 'dart:async';

import 'package:beautica_mobile/core/security/screen_protection.dart';

import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/settings_hub_screen.dart';
import 'package:beautica_mobile/features/master/presentation/setup/setup_hub_provider.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_notification_repository.dart'
    show FixedRoleAuth;
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/fake_package_info.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/velvet_snack_matchers.dart';

/// AuthNotifier whose logout() never resolves — lets a test confirm the dialog
/// without the tree tearing down before assertions run. Tracks invocation.
class _MockBookingLinksRepository extends Mock
    implements BookingLinksRepository {}

class _TrackingAuthNotifier extends AuthNotifier {
  int logoutCalls = 0;

  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();

  @override
  Future<void> logout() async {
    logoutCalls++;
    await Completer<void>().future; // block forever
  }
}

/// AuthNotifier whose logout() throws a non-Failure exception — the only way the
/// failure VelvetSnack in runLogoutFlow is reachable (AuthNotifier.logout
/// swallows Failure internally).
class _ThrowingLogoutAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();

  @override
  Future<void> logout() async {
    throw Exception('simulated unexpected platform failure');
  }
}

/// Builds a router rooted at the hub with stub sentinel destinations for every
/// route the hub can push, so navigation can be asserted by Key.
GoRouter _hubRouter() => GoRouter(
  initialLocation: RouteNames.masterMenu,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.masterMenu,
      builder: (_, _) => const SettingsHubScreen(),
    ),
    GoRoute(
      path: RouteNames.masterEditPersonal,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-personal'))),
    ),
    GoRoute(
      path: RouteNames.masterEditContacts,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-contacts'))),
    ),
    GoRoute(
      path: RouteNames.masterEditLocation,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-location'))),
    ),
    GoRoute(
      path: RouteNames.settings,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-account'))),
    ),
    GoRoute(
      path: RouteNames.masterProfile,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-profile'))),
    ),
    GoRoute(
      path: RouteNames.login,
      builder: (_, _) => const Scaffold(body: SizedBox(key: Key('stub-login'))),
    ),
  ],
);

/// mobile-qa (2026-09-01) — same hub, rooted at the SALON_MASTER `/staff/
/// settings` location and carrying stub destinations for the SALON_MASTER
/// additive-param wiring (`personalInfoRoute`, `contactsRoute`,
/// `fallbackHomeRoute`). `contactsEnabled: true` — the «Контакти» row is a
/// live phone-only push target for this role (2026-09-01).
GoRouter _staffHubRouter() => GoRouter(
  initialLocation: RouteNames.salonMasterSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.salonMasterSettings,
      builder: (_, _) => const SettingsHubScreen(
        showLocation: false,
        contactsEnabled: true,
        contactsRoute: RouteNames.salonMasterEditContacts,
        personalInfoRoute: RouteNames.salonMasterEditPersonal,
        fallbackHomeRoute: RouteNames.salonMasterProfile,
      ),
    ),
    GoRoute(
      path: RouteNames.salonMasterEditPersonal,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-staff-personal'))),
    ),
    GoRoute(
      path: RouteNames.salonMasterEditContacts,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-staff-contacts'))),
    ),
    GoRoute(
      path: RouteNames.salonMasterProfile,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-staff-profile'))),
    ),
  ],
);

/// A `_staffHubRouter` variant that still passes `contactsEnabled: false` —
/// exercises the DISABLED «незабаром» rendering, which no current call site
/// uses but remains a general-purpose, tested capability of the widget (see
/// its class doc).
GoRouter _staffHubRouterContactsDisabled() => GoRouter(
  initialLocation: RouteNames.salonMasterSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.salonMasterSettings,
      builder: (_, _) => const SettingsHubScreen(
        showLocation: false,
        contactsEnabled: false,
        personalInfoRoute: RouteNames.salonMasterEditPersonal,
        fallbackHomeRoute: RouteNames.salonMasterProfile,
      ),
    ),
    GoRoute(
      path: RouteNames.salonMasterEditPersonal,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-staff-personal'))),
    ),
    GoRoute(
      path: RouteNames.salonMasterProfile,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-staff-profile'))),
    ),
  ],
);

/// DEBUG-chain fix (2026-09-26) — the SALON_ADMIN own-profile settings hub
/// (`RouteNames.adminSettings`, `/profile/admin/settings`). Real wiring:
/// `showLocation: false` (an admin has no personal location),
/// `fallbackHomeRoute: RouteNames.adminOwnProfile`.
///
/// Phase 356 — `contactsEnabled` is no longer passed `false` here: both rows
/// went LIVE, wired to `personalInfoRoute: RouteNames.adminEditPersonal` /
/// `contactsRoute: RouteNames.adminEditContacts` — the exact real
/// `app_router.dart` wiring. (`personalInfoEnabled` itself was removed
/// entirely — audit-fix cycle 1, 2026-09-26 — once no caller anywhere passed
/// it `false`; «Особисті дані» is now unconditionally live.)
GoRouter _adminHubRouter() => GoRouter(
  initialLocation: RouteNames.adminSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.adminSettings,
      builder: (_, _) => const SettingsHubScreen(
        showLocation: false,
        personalInfoRoute: RouteNames.adminEditPersonal,
        contactsRoute: RouteNames.adminEditContacts,
        fallbackHomeRoute: RouteNames.adminOwnProfile,
      ),
    ),
    GoRoute(
      path: RouteNames.adminEditPersonal,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-admin-personal'))),
    ),
    GoRoute(
      path: RouteNames.adminEditContacts,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-admin-contacts'))),
    ),
    GoRoute(
      path: RouteNames.settings,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-admin-account'))),
    ),
    GoRoute(
      path: RouteNames.adminOwnProfile,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-admin-profile'))),
    ),
  ],
);

/// Phase 137 (21.15) — the SALON_OWNER own settings hub
/// (`RouteNames.ownerSettings`): the exact real `app_router.dart` wiring —
/// `showLocation: false` + `showContacts: false`.
GoRouter _ownerHubRouter() => GoRouter(
  initialLocation: RouteNames.ownerSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.ownerSettings,
      builder: (_, _) => const SettingsHubScreen(
        showLocation: false,
        showContacts: false,
        personalInfoRoute: RouteNames.ownerEditPersonal,
        fallbackHomeRoute: RouteNames.ownerMasterProfile,
      ),
    ),
    GoRoute(
      path: RouteNames.ownerEditPersonal,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-owner-personal'))),
    ),
    GoRoute(
      path: RouteNames.ownerMasterProfile,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-owner-profile'))),
    ),
  ],
);

/// `showLocation: false` + `showContacts: true` (the default) — the
/// SALON_ADMIN / SALON_MASTER shape, with NO other additive param.
GoRouter _noLocationWithContactsRouter() => GoRouter(
  initialLocation: RouteNames.ownerSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.ownerSettings,
      builder: (_, _) => const SettingsHubScreen(showLocation: false),
    ),
  ],
);

void main() {
  // ── Phase 665 (MAS-53) — «Заповнення профілю» first row ─────────────────

  group('SettingsHubScreen setup row (phase 665)', () {
    final l10n = lookupAppLocalizations(const Locale('uk'));
    GoRouter setupRouter({required bool showSetupRow}) => GoRouter(
      initialLocation: RouteNames.masterMenu,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.masterMenu,
          builder: (_, _) => SettingsHubScreen(showSetupRow: showSetupRow),
        ),
        GoRoute(
          path: RouteNames.masterSetup,
          builder: (_, _) =>
              const Scaffold(body: SizedBox(key: Key('stub-setup-hub'))),
        ),
      ],
    );

    SetupHubState hubState({int done = 3}) => SetupHubState.derive(
      scheduleDone: done > 0,
      servicesDone: done > 1,
      hasAvatar: done > 2,
      bio: done > 3 ? 'bio' : null,
      title: null,
      portfolioCount: done > 4 ? 1 : 0,
    );

    List<Object> overrides(Future<SetupHubState> Function() hub) => <Object>[
      authProvider.overrideWith(
        () => FixedRoleAuth(UserRole.independentMaster),
      ),
      setupHubProvider.overrideWith((Ref ref, String userId) => hub()),
    ];

    final Finder row = find.byKey(const Key('row-setup-profile'));

    testWidgets('showSetupRow: first row «N з 5»; tap opens the hub', (
      tester,
    ) async {
      final GoRouter router = setupRouter(showSetupRow: true);
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: overrides(() async => hubState()),
      );
      await tester.pumpAndSettle();

      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.text(l10n.setupHubRingCount(3, HubTask.values.length)),
        ),
        findsOneWidget,
      );
      // First row: above «Особисті дані».
      expect(
        tester.getTopLeft(row).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('row-personal'))).dy),
      );

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stub-setup-hub')), findsOneWidget);
    });

    testWidgets('loading: «—» trailing, row still tappable', (tester) async {
      final GoRouter router = setupRouter(showSetupRow: true);
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: overrides(() => Completer<SetupHubState>().future),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: row, matching: find.text('—')),
        findsOneWidget,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stub-setup-hub')), findsOneWidget);
    });

    testWidgets('error: no trailing value, row still tappable', (tester) async {
      final GoRouter router = setupRouter(showSetupRow: true);
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: overrides(() async => throw const UnknownFailure()),
      );
      await tester.pumpAndSettle();

      expect(find.descendant(of: row, matching: find.text('—')), findsNothing);
      expect(
        find.descendant(
          of: row,
          matching: find.text(l10n.setupHubRingCount(3, HubTask.values.length)),
        ),
        findsNothing,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stub-setup-hub')), findsOneWidget);
    });

    testWidgets('shown at 5/5 too', (tester) async {
      final GoRouter router = setupRouter(showSetupRow: true);
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: overrides(() async => hubState(done: 5)),
      );
      await tester.pumpAndSettle();

      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.text(l10n.setupHubRingCount(5, HubTask.values.length)),
        ),
        findsOneWidget,
      );
    });

    testWidgets('showSetupRow: false (other callers): row absent, hub never '
        'read', (tester) async {
      int reads = 0;
      final GoRouter router = setupRouter(showSetupRow: false);
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: overrides(() async {
          reads++;
          return hubState();
        }),
      );
      await tester.pumpAndSettle();

      expect(row, findsNothing);
      expect(reads, 0);
      expect(find.byKey(const Key('row-personal')), findsOneWidget);
      expect(find.byKey(const Key('row-logout')), findsOneWidget);
    });
  });

  group('SettingsHubScreen navigation rows', () {
    // (rowKey, destinationSentinelKey)
    const cases = <(String, String)>[
      ('row-personal', 'stub-personal'),
      ('row-contacts', 'stub-contacts'),
      ('row-location', 'stub-location'),
      ('row-account', 'stub-account'),
    ];

    for (final (rowKey, destKey) in cases) {
      testWidgets('tapping $rowKey pushes to $destKey', (tester) async {
        final router = _hubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        expect(find.byKey(Key(rowKey)), findsOneWidget);

        await tester.tap(find.byKey(Key(rowKey)));
        await tester.pumpAndSettle();

        expect(
          find.byKey(Key(destKey)),
          findsOneWidget,
          reason: '$rowKey must push the route whose screen carries $destKey',
        );
      });
    }

    testWidgets('all four navigational rows + the logout row render', (
      tester,
    ) async {
      final router = _hubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-personal')), findsOneWidget);
      expect(find.byKey(const Key('row-contacts')), findsOneWidget);
      expect(find.byKey(const Key('row-location')), findsOneWidget);
      expect(find.byKey(const Key('row-account')), findsOneWidget);
      expect(find.byKey(const Key('row-logout')), findsOneWidget);
    });

    testWidgets(
      'close button navigates back to the profile when canPop false',
      (tester) async {
        final router = _hubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn-close-hub')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('stub-profile')),
          findsOneWidget,
          reason:
              'with no prior history (canPop false) the close button must '
              'go(masterProfile)',
        );
      },
    );
  });

  group('SettingsHubScreen logout row', () {
    testWidgets('tapping the logout row raises the confirm dialog', (
      tester,
    ) async {
      final auth = _TrackingAuthNotifier();
      final router = _hubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[authProvider.overrideWith(() => auth)],
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('row-logout')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('row-logout')));
      // mobile-perf MEDIUM fix (2026-09-08) — `_loggingOut` (the
      // re-entrancy guard) flips synchronously on this tap, but it is no
      // longer bound to `SettingsRow(loading:)`; only `_loggingOutLoading`
      // drives the spinner, and it flips true only AFTER confirm. So
      // nothing is ticking yet here — a real `pumpAndSettle` works again
      // (stronger sync than the bounded pump it replaced).
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byKey(const Key('btn-logout-cancel')), findsOneWidget);
      expect(find.byKey(const Key('btn-logout-confirm')), findsOneWidget);
      // Opening the dialog must not log out.
      expect(auth.logoutCalls, 0);
    });

    testWidgets('cancelling the logout dialog does NOT log out', (
      tester,
    ) async {
      final auth = _TrackingAuthNotifier();
      final router = _hubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[authProvider.overrideWith(() => auth)],
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('row-logout')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('row-logout')));
      // mobile-perf MEDIUM fix (2026-09-08) — see the identical note above:
      // the spinner-driving flag no longer flips until AFTER confirm, so
      // nothing is ticking here — a real `pumpAndSettle` works again.
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-logout-cancel')));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(auth.logoutCalls, 0);
      // Still on the hub.
      expect(find.byKey(const Key('row-logout')), findsOneWidget);
    });

    testWidgets('confirming the logout calls logout() and clears the dialog', (
      tester,
    ) async {
      final auth = _TrackingAuthNotifier();
      final router = _hubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[authProvider.overrideWith(() => auth)],
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('row-logout')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('row-logout')));
      // mobile-perf MEDIUM fix (2026-09-08) — see the identical note above:
      // the spinner-driving flag no longer flips until AFTER confirm, so
      // nothing is ticking here — a real `pumpAndSettle` works again.
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-logout-confirm')));
      // Pump frames to drive the dialog's deterministic dismiss transition.
      // We cannot pumpAndSettle here — confirming flips `_loggingOutLoading`
      // true immediately before `logout()`, which blocks forever by design
      // (the in-flight guard test fixture) and keeps its spinner ticking —
      // so we advance just the pop animation.
      await tester.pump(); // apply ctx.pop(true) + start logout()
      await tester.pump(const Duration(milliseconds: 300)); // dialog dismiss

      expect(
        auth.logoutCalls,
        1,
        reason: 'confirming must invoke authProvider.logout() exactly once',
      );
      expect(find.byType(AlertDialog), findsNothing);
    });

    // Migrated from the Account-page test (A4 + A7 / M5): a real logout (backed
    // by FakeAuthRepository + FakeSecureStorage) calls repo.logout() once,
    // navigates to /login, and leaves secure storage empty.
    testWidgets(
      'confirming logout calls repo.logout() once, navigates to /login and '
      'leaves secure storage empty (M5)',
      (tester) async {
        final repo = FakeAuthRepository();
        // Storage starts empty: pre-seeding would trigger the AuthNotifier
        // cold-start restore, whose write-back of refreshed tokens races the
        // logout deleteAll() at the widget layer. The "wipe a populated token"
        // assertion lives in logout_flow_test.dart Test 1 (unit layer, restore
        // fully awaited). Here we assert the widget-layer logout reaches
        // secureStorage.deleteAll() and leaves it empty (M5).
        final storage = FakeSecureStorage();
        final router = _hubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => storage),
          ],
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.byKey(const Key('row-logout')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('row-logout')));
        // mobile-perf MEDIUM fix (2026-09-08) — see the identical note
        // above: the spinner-driving flag no longer flips until AFTER
        // confirm, so nothing is ticking here — a real `pumpAndSettle`
        // works again.
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn-logout-confirm')));
        await tester.pumpAndSettle();

        expect(repo.logoutCallCount, 1);
        expect(
          find.byKey(const Key('stub-login')),
          findsOneWidget,
          reason: 'a successful logout must go(/login)',
        );
        expect(
          await storage.readRefreshToken(),
          isNull,
          reason: 'M5: logout must clear the refresh token from secure storage',
        );
      },
    );

    // Migrated from the Account-page test (A5): the in-flight guard must block a
    // second concurrent logout while the first is still running.
    testWidgets(
      'double-tap guard: a second confirm while logout is in flight does not '
      'trigger a second logout',
      (tester) async {
        final auth = _TrackingAuthNotifier(); // logout() blocks forever
        final router = _hubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[authProvider.overrideWith(() => auth)],
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.byKey(const Key('row-logout')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('row-logout')));
        // mobile-perf MEDIUM fix (2026-09-08) — the spinner-driving flag
        // (`_loggingOutLoading`) does not flip on this tap (only the
        // re-entrancy guard `_loggingOut` does, and it is unbound), so
        // nothing is ticking yet — a real `pumpAndSettle` works here.
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn-logout-confirm')));
        // From here `_loggingOutLoading` flips true immediately before
        // `logout()`, which blocks forever by design (`_TrackingAuthNotifier`)
        // and neither flag is reset on the (never-reached) success path —
        // so every subsequent step in this test uses bounded pumps, never
        // `pumpAndSettle`.
        await tester.pump(); // logout() now in flight (blocks forever)

        // Re-open + re-confirm: the inFlight guard must short-circuit.
        await tester.tap(find.byKey(const Key('row-logout')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        if (find.byKey(const Key('btn-logout-confirm')).evaluate().isNotEmpty) {
          await tester.tap(find.byKey(const Key('btn-logout-confirm')));
          await tester.pump();
        }

        expect(
          auth.logoutCalls,
          1,
          reason: 'the in-flight guard must prevent a second concurrent logout',
        );
      },
    );

    // Migrated from the Account-page test (A6): a logout failure surfaces the
    // l10n.logoutFailed error VelvetSnack.
    testWidgets('logout failure shows the l10n.logoutFailed VelvetSnack', (
      tester,
    ) async {
      final router = _hubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          authProvider.overrideWith(() => _ThrowingLogoutAuthNotifier()),
        ],
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('row-logout')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('row-logout')));
      // mobile-perf MEDIUM fix (2026-09-08) — see the identical note above:
      // the spinner-driving flag no longer flips until AFTER confirm, so
      // nothing is ticking here — a real `pumpAndSettle` works again.
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-logout-confirm')));
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('uk'));
      expectVelvetSnack(l10n.logoutFailed, variant: VelvetSnackVariant.error);

      // Drain the dwell Timer so it does not leak past the test.
      await pumpPastVelvetSnack(tester);
    });
  });

  // Sanity: l10n is wired so the title is the real localized string, never a
  // raw literal in the source (M11). We assert via the resolved l10n key.
  testWidgets('hub title uses the localized settingsTitle key', (tester) async {
    final router = _hubRouter();
    addTearDown(router.dispose);

    await tester.pumpRoutedApp(router);
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale('uk'));
    expect(find.text(l10n.settingsTitle), findsOneWidget);
  });

  // ── Scroll / overflow regression (from the debugger) ────────────────────────
  //
  // The hub grew a 6th navigational concept (the help / contact-us row) on top
  // of the original four + the logout terminal action — seven rows in total
  // counting the hairline + logout. On a short, narrow viewport that pushes the
  // terminal logout row below the fold. This locks in two invariants so a FUTURE
  // 8th row can't silently reintroduce the off-screen-tap failure:
  //   (a) all seven rows lay out with NO RenderFlex overflow (the Phase 17.2
  //       overflow guard fails the test automatically if one is reported), and
  //   (b) after ensureVisible(row-logout) the logout row is hit-testable — i.e.
  //       the hub body stays scrollable and the terminal action is reachable.
  group('short-viewport scroll regression', () {
    testWidgets(
      'all seven rows render with no overflow and logout is reachable on a '
      'short narrow viewport',
      (tester) async {
        // A short, narrow phone surface that cannot fit all rows + the staggered
        // reveal padding without scrolling.
        tester.view.physicalSize = const Size(320, 520);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final router = _hubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        // (a) Every row is present in the tree (no overflow stripped the column;
        // the overflow guard's tearDown fails the test if any RenderFlex
        // overflowed during layout at this size).
        for (final key in const <String>[
          'row-personal',
          'row-contacts',
          'row-location',
          'row-account',
          'row-help',
          'row-logout',
        ]) {
          expect(
            find.byKey(Key(key)),
            findsOneWidget,
            reason: '$key must be present at the short-viewport size',
          );
        }

        // (b) The terminal logout row stays reachable: scroll it into view and
        // confirm it is hit-testable (a tap lands on the real row, opening the
        // confirm dialog) — proving the hub body remained scrollable.
        await tester.ensureVisible(find.byKey(const Key('row-logout')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('row-logout')));
        // mobile-perf MEDIUM fix (2026-09-08) — see the identical note
        // above: the spinner-driving flag no longer flips until AFTER
        // confirm, so nothing is ticking here — a real `pumpAndSettle`
        // works again.
        await tester.pumpAndSettle();

        expect(
          find.byType(AlertDialog),
          findsOneWidget,
          reason:
              'after ensureVisible the logout row must be hit-testable — a tap '
              'must reach it and raise the confirm dialog',
        );
      },
    );
  });

  // ===========================================================================
  // mobile-qa (2026-09-01) — SALON_MASTER additive-param wiring
  // (`showLocation`, `contactsEnabled`, `contactsRoute`, `personalInfoRoute`,
  // `fallbackHomeRoute`). Debt item 3: `showLocation:`/`contactsEnabled:` had
  // NO consumer outside `settings_hub_screen.dart`/`app_router.dart` before
  // this file. `contactsEnabled: false` is no longer any current call site's
  // wiring — SALON_MASTER's «Контакти» went live (phone-only) the same day —
  // but stays a tested, general-purpose capability via
  // `_staffHubRouterContactsDisabled`.
  // ===========================================================================
  group('SALON_MASTER additive params (showLocation / contactsEnabled / '
      'personalInfoRoute / fallbackHomeRoute)', () {
    testWidgets('showLocation: false omits the «Локація» row entirely', (
      tester,
    ) async {
      final router = _staffHubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-location')), findsNothing);
      // Sanity: this really is the hub, not an empty page.
      expect(find.byKey(const Key('row-personal')), findsOneWidget);
    });

    testWidgets(
      'the default (INDEPENDENT_MASTER) hub is UNCHANGED — showLocation '
      'still defaults to true',
      (tester) async {
        final router = _hubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('row-location')), findsOneWidget);
      },
    );

    testWidgets(
      'contactsEnabled: false renders the «Контакти» row PRESENT but with '
      'Semantics(enabled: false), and absorbs the pointer before it reaches '
      'onTap (general-purpose capability — no current call site passes '
      'false; SALON_MASTER\'s own wiring is contactsEnabled: true, covered '
      'below)',
      (tester) async {
        final router = _staffHubRouterContactsDisabled();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        final Finder row = find.byKey(const Key('row-contacts'));
        expect(row, findsOneWidget, reason: 'present, not dropped');

        final Semantics semantics = tester.widget<Semantics>(
          find.descendant(of: row, matching: find.byType(Semantics)).first,
        );
        expect(
          semantics.properties.enabled,
          isFalse,
          reason:
              'a screen reader must announce this row as unavailable, not '
              'silently let a tap fall on the floor',
        );

        // M14 — a held pointer must never reach the row's GestureDetector.
        // Asserting only "no navigation happened" would pass identically for
        // an ABSORBED pointer and a merely-inert onTap; the AnimatedScale
        // press-depression is the observable that distinguishes them (mirrors
        // `admin_settings_screen_test.dart`'s identical probe).
        final TestGesture gesture = await tester.startGesture(
          tester.getCenter(row),
        );
        await tester.pump();
        final Finder scaleFinder = find.descendant(
          of: row,
          matching: find.byType(AnimatedScale),
        );
        expect(
          tester.widget<AnimatedScale>(scaleFinder).scale,
          1.0,
          reason:
              'AbsorbPointer(absorbing: true) must swallow the pointer '
              'before the row\'s GestureDetector sees onTapDown',
        );
        await gesture.cancel();
        await tester.pumpAndSettle();

        // Still on the hub — no route was pushed.
        expect(find.byKey(const Key('stub-staff-personal')), findsNothing);
        expect(row, findsOneWidget);
      },
    );

    testWidgets(
      'the default (INDEPENDENT_MASTER) hub keeps «Контакти» a live push '
      'target — the additive param leaves every existing call site alone',
      (tester) async {
        final router = _hubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('row-contacts')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('stub-contacts')), findsOneWidget);
      },
    );

    testWidgets(
      '«Особисті дані» pushes personalInfoRoute (salonMasterEditPersonal)',
      (tester) async {
        final router = _staffHubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('row-personal')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('stub-staff-personal')), findsOneWidget);
      },
    );

    testWidgets('close button with no prior history goes(fallbackHomeRoute) = '
        'salonMasterProfile, not masterProfile', (tester) async {
      final router = _staffHubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn-close-hub')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('stub-staff-profile')),
        findsOneWidget,
        reason:
            'canPop is false at the root of this router — the close '
            'button must go(widget.fallbackHomeRoute), which for the '
            'SALON_MASTER hub is /staff/profile, not the INDEPENDENT_'
            'MASTER default /master/profile',
      );
    });
  });

  // ===========================================================================
  // DEBUG-chain fix (2026-09-26) — SALON_ADMIN additive-param wiring
  // (`showLocation: false`, `fallbackHomeRoute: adminOwnProfile`). The
  // reported bug: the admin's tune button used to push «Акаунт» directly, so
  // «Вийти» was unreachable and «Видалити акаунт» read as the terminal
  // action. This group proves the hub, wired the way `RouteNames.
  // adminSettings` actually wires it, renders «Вийти» as the reachable
  // terminal row.
  //
  // Phase 356 — «Особисті дані» and «Контакти» went LIVE (previously
  // PRESENT-BUT-DISABLED); this group now proves they push the real admin
  // edit routes instead.
  // ===========================================================================
  group('SALON_ADMIN additive params (showLocation / personalInfoRoute / '
      'contactsRoute / fallbackHomeRoute)', () {
    testWidgets('showLocation: false omits the «Локація» row; row-personal, '
        'row-contacts, row-account and row-logout are all live', (
      tester,
    ) async {
      final router = _adminHubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-location')), findsNothing);
      expect(find.byKey(const Key('row-personal')), findsOneWidget);
      expect(find.byKey(const Key('row-contacts')), findsOneWidget);
      expect(find.byKey(const Key('row-account')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('row-logout')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('row-logout')),
        findsOneWidget,
        reason:
            'THE FIX: «Вийти» must be a reachable row on the admin '
            'settings hub — it never was before this route existed.',
      );
    });

    // mobile-qa (2026-09-26, C4/Phase 356 QA pass) — the row ORDER itself was
    // never asserted for the admin hub: every test above only checked
    // presence/absence and push targets, which would pass identically if
    // `settings_hub_screen.dart`'s `Column` children were reordered. Pins
    // the real reading order (top to bottom): «Особисті дані» → «Контакти»
    // → «Акаунт» → «Допомога» → (hairline) → «Вийти», matching the task's
    // own row list and `settings_hub_screen.dart:212-330`. No `row-location`
    // for this role (`showLocation: false`), so it is excluded from the
    // sequence rather than merely skipped.
    testWidgets(
      'the admin hub rows read top-to-bottom in order: personal, contacts, '
      'account, help, then logout',
      (tester) async {
        final router = _adminHubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        // Sanity: this role never renders row-location at all — an ordering
        // assertion built only from the OTHER rows would stay green even if
        // a location row silently reappeared out of place.
        expect(find.byKey(const Key('row-location')), findsNothing);

        final double yPersonal = tester
            .getTopLeft(find.byKey(const Key('row-personal')))
            .dy;
        final double yContacts = tester
            .getTopLeft(find.byKey(const Key('row-contacts')))
            .dy;
        final double yAccount = tester
            .getTopLeft(find.byKey(const Key('row-account')))
            .dy;
        final double yHelp = tester
            .getTopLeft(find.byKey(const Key('row-help')))
            .dy;
        final double yLogout = tester
            .getTopLeft(find.byKey(const Key('row-logout')))
            .dy;

        expect(
          yPersonal,
          lessThan(yContacts),
          reason: '«Особисті дані» must sit above «Контакти»',
        );
        expect(
          yContacts,
          lessThan(yAccount),
          reason: '«Контакти» must sit above «Акаунт»',
        );
        expect(
          yAccount,
          lessThan(yHelp),
          reason: '«Акаунт» must sit above «Допомога»',
        );
        expect(
          yHelp,
          lessThan(yLogout),
          reason:
              '«Допомога» must sit above the terminal «Вийти» row, on the '
              'far side of the hairline divider',
        );
      },
    );

    testWidgets(
      '«Особисті дані» pushes personalInfoRoute (adminEditPersonal)',
      (tester) async {
        final router = _adminHubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('row-personal')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('stub-admin-personal')), findsOneWidget);
      },
    );

    testWidgets('«Контакти» pushes contactsRoute (adminEditContacts)', (
      tester,
    ) async {
      final router = _adminHubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('row-contacts')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stub-admin-contacts')), findsOneWidget);
    });

    testWidgets('row-account pushes RouteNames.settings', (tester) async {
      final router = _adminHubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('row-account')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stub-admin-account')), findsOneWidget);
    });

    testWidgets('close button with no prior history goes(fallbackHomeRoute) = '
        'adminOwnProfile', (tester) async {
      final router = _adminHubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn-close-hub')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stub-admin-profile')), findsOneWidget);
    });
  });

  group('SALON_OWNER config (Phase 137 — showContacts: false)', () {
    testWidgets('omits contacts + location; personal, account, help, logout '
        'render in that order; no toggle', (tester) async {
      final router = _ownerHubRouter();
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-contacts')), findsNothing);
      expect(find.byKey(const Key('row-location')), findsNothing);
      expect(find.byType(SettingsToggleRow), findsNothing);

      final List<double> ys = <String>[
        'row-personal',
        'row-account',
        'row-help',
        'row-logout',
      ].map((k) => tester.getTopLeft(find.byKey(Key(k))).dy).toList();
      expect(ys, orderedEquals(<double>[...ys]..sort()));
      expect(ys.toSet().length, 4);
    });

    testWidgets('personal row pushes the owner personal-info route', (
      tester,
    ) async {
      final router = _ownerHubRouter();
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('row-personal')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stub-owner-personal')), findsOneWidget);
    });

    testWidgets('close with no history goes to the master-mode profile', (
      tester,
    ) async {
      final router = _ownerHubRouter();
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn-close-hub')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stub-owner-profile')), findsOneWidget);
    });

    testWidgets('showLocation: false + showContacts: true keeps contacts, '
        'drops location, rows stack with no layout gap', (tester) async {
      final router = _noLocationWithContactsRouter();
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-location')), findsNothing);
      // M517 — «Email для сповіщень» (every role) sits right after contacts.
      final List<String> keys = <String>[
        'row-personal',
        'row-contacts',
        'row-notification-email',
        'row-account',
        'row-help',
        'row-logout',
      ];
      for (final String k in keys) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      // Reveal slots are animation-only (opacity/slide, 1/zero at rest): the
      // layout must be gap-free, i.e. each row sits exactly one row-step
      // below the previous one between personal -> contacts -> email.
      final List<double> ys = keys
          .map((k) => tester.getTopLeft(find.byKey(Key(k))).dy)
          .toList();
      expect(ys, orderedEquals(<double>[...ys]..sort()));
      final double step = ys[1] - ys[0];
      expect(ys[2] - ys[1], moreOrLessEquals(step, epsilon: 0.5));
    });

    testWidgets('default config still renders row-contacts (additive default '
        'pinned)', (tester) async {
      final router = _hubRouter();
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-contacts')), findsOneWidget);
      expect(find.byKey(const Key('row-location')), findsOneWidget);
    });
  });

  // Phase 414 — the «Посилання для запису» row (additive `showBookingLinks`).
  // The row watches the REAL bookingLinksVisibleProvider (role scoping
  // included) over a mocked repository that returns BOTH a MASTER and a
  // SALON link, so the 5-role matrix proves the role rule, not a stub.
  group('booking links row (phase 414)', () {
    late _MockBookingLinksRepository repo;

    const BookingLink masterLink = BookingLink(
      kind: BookingLinkKind.master,
      slug: 'anna-x7k2',
      url: 'https://beautica.app/book/anna-x7k2',
      displayName: 'Anna',
      bookable: true,
    );
    const BookingLink salonLink = BookingLink(
      kind: BookingLinkKind.salon,
      slug: 'lumiere',
      url: 'https://beautica.app/book/s/lumiere',
      displayName: 'Lumière',
      salonId: 'salon-1',
      bookable: true,
    );

    setUp(() {
      repo = _MockBookingLinksRepository();
      when(() => repo.getMine()).thenAnswer(
        (_) async => const BookingLinks(
          shareEnabled: true,
          links: <BookingLink>[masterLink, salonLink],
        ),
      );
    });

    GoRouter linksHubRouter({required bool showBookingLinks}) => GoRouter(
      initialLocation: RouteNames.masterMenu,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.masterMenu,
          builder: (_, _) =>
              SettingsHubScreen(showBookingLinks: showBookingLinks),
        ),
        GoRoute(
          path: RouteNames.bookingLinks,
          builder: (_, _) =>
              const Scaffold(body: SizedBox(key: Key('stub-booking-links'))),
        ),
      ],
    );

    Future<void> pumpHub(
      WidgetTester tester, {
      required bool showBookingLinks,
      required UserRole role,
    }) async {
      final GoRouter router = linksHubRouter(
        showBookingLinks: showBookingLinks,
      );
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          authProvider.overrideWith(() => FixedRoleAuth(role)),
          bookingLinksRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await tester.pumpAndSettle();
    }

    const Key row = Key('row-booking-links');

    testWidgets('default (showBookingLinks: false) → no row and the links '
        'are never fetched', (tester) async {
      await pumpHub(
        tester,
        showBookingLinks: false,
        role: UserRole.independentMaster,
      );

      expect(find.byKey(row), findsNothing);
      verifyNever(() => repo.getMine());
    });

    final Map<UserRole, bool> expected = <UserRole, bool>{
      UserRole.independentMaster: true,
      UserRole.salonOwner: true,
      UserRole.salonAdmin: true,
      UserRole.salonMaster: false,
      UserRole.client: false,
    };
    expected.forEach((UserRole role, bool visible) {
      testWidgets('${role.name} with showBookingLinks: true → row '
          '${visible ? 'shown' : 'hidden'}', (tester) async {
        await pumpHub(tester, showBookingLinks: true, role: role);

        expect(find.byKey(row), visible ? findsOneWidget : findsNothing);
      });
    });

    testWidgets('row sits between «Локація» and «Акаунт»', (tester) async {
      await pumpHub(
        tester,
        showBookingLinks: true,
        role: UserRole.independentMaster,
      );

      final double location = tester
          .getTopLeft(find.byKey(const Key('row-location')))
          .dy;
      final double links = tester.getTopLeft(find.byKey(row)).dy;
      final double account = tester
          .getTopLeft(find.byKey(const Key('row-account')))
          .dy;
      expect(location, lessThan(links));
      expect(links, lessThan(account));
    });

    testWidgets('kill-switch off → hidden', (tester) async {
      when(() => repo.getMine()).thenAnswer(
        (_) async => const BookingLinks(
          shareEnabled: false,
          links: <BookingLink>[masterLink],
        ),
      );
      await pumpHub(
        tester,
        showBookingLinks: true,
        role: UserRole.independentMaster,
      );

      expect(find.byKey(row), findsNothing);
    });

    testWidgets('no links → hidden', (tester) async {
      when(() => repo.getMine()).thenAnswer(
        (_) async =>
            const BookingLinks(shareEnabled: true, links: <BookingLink>[]),
      );
      await pumpHub(
        tester,
        showBookingLinks: true,
        role: UserRole.independentMaster,
      );

      expect(find.byKey(row), findsNothing);
    });

    testWidgets('load error → hidden', (tester) async {
      when(
        () => repo.getMine(),
      ).thenAnswer((_) async => throw const ServerFailure(statusCode: 403));
      await pumpHub(
        tester,
        showBookingLinks: true,
        role: UserRole.independentMaster,
      );

      expect(find.byKey(row), findsNothing);
    });

    testWidgets('tap pushes ${RouteNames.bookingLinks}', (tester) async {
      await pumpHub(
        tester,
        showBookingLinks: true,
        role: UserRole.independentMaster,
      );

      await tester.ensureVisible(find.byKey(row));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(row));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stub-booking-links')), findsOneWidget);
    });
  });

  // Muted app-version caption — the hub's very last line, below «Вийти».
  testWidgets('app-version label renders below the logout row', (tester) async {
    final router = _hubRouter();
    addTearDown(router.dispose);

    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[appPackageInfoOverride()],
    );
    await tester.pumpAndSettle();

    final Finder label = find.byKey(const Key('app-version-label'));
    expect(label, findsOneWidget);
    expect(find.text(fakeAppVersionText()), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(fakeAppVersionText())).dy,
      greaterThan(tester.getBottomLeft(find.byKey(const Key('row-logout'))).dy),
      reason: 'the version line must sit at the very bottom, under «Вийти»',
    );
  });

  // M517 — the hub shows the full confirmed email
  // (NotificationEmailSettingsRow), so it holds the app-switcher guard while
  // mounted and releases it on dispose (contacts_edit_screen pattern).
  testWidgets('holds screen protection while mounted, releases on dispose', (
    tester,
  ) async {
    final ScreenProtectionManager manager = ScreenProtectionManager();
    final router = _hubRouter();
    addTearDown(router.dispose);

    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[screenProtectionProvider.overrideWithValue(manager)],
    );
    await tester.pumpAndSettle();
    expect(manager.acquirerCount, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(
      manager.acquirerCount,
      0,
      reason: 'disposing the hub must release its reference',
    );
  });
}
