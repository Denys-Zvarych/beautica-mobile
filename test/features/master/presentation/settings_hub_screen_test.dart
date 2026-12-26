// Widget tests for the master settings hub (SettingsHubScreen).
//
// The hub is the screen the profile's top-right menu icon pushes. It is a
// non-PII screen (it does NOT acquire screenshot protection) and lists the
// navigational rows (personal / location / account / help) plus a terminal
// logout row that raises the confirm dialog. M679 (R-a): it has NO «Контакти»
// row and NO «Email для сповіщень» card for any role — both live in «Вхід і
// безпека» (`sign_in_security_screen_test.dart`).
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
// Finders use widget Keys (row-personal, row-account, …) — never localized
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
import 'package:beautica_mobile/features/master/presentation/settings_hub_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter/material.dart';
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
/// additive-param wiring (`personalInfoRoute`, `fallbackHomeRoute`).
GoRouter _staffHubRouter() => GoRouter(
  initialLocation: RouteNames.salonMasterSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.salonMasterSettings,
      builder: (_, _) => const SettingsHubScreen(
        showLocation: false,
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
/// The exact real `app_router.dart` wiring (`personalInfoRoute:
/// RouteNames.adminEditPersonal`); no «Контакти» row since M679.
GoRouter _adminHubRouter() => GoRouter(
  initialLocation: RouteNames.adminSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.adminSettings,
      builder: (_, _) => const SettingsHubScreen(
        showLocation: false,
        personalInfoRoute: RouteNames.adminEditPersonal,
        fallbackHomeRoute: RouteNames.adminOwnProfile,
      ),
    ),
    GoRoute(
      path: RouteNames.adminEditPersonal,
      builder: (_, _) =>
          const Scaffold(body: SizedBox(key: Key('stub-admin-personal'))),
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
/// `showLocation: false`.
GoRouter _ownerHubRouter() => GoRouter(
  initialLocation: RouteNames.ownerSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.ownerSettings,
      builder: (_, _) => const SettingsHubScreen(
        showLocation: false,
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

/// `showLocation: false` only — the SALON_ADMIN / SALON_MASTER shape, with NO
/// other additive param.
GoRouter _noLocationRouter() => GoRouter(
  initialLocation: RouteNames.ownerSettings,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.ownerSettings,
      builder: (_, _) => const SettingsHubScreen(showLocation: false),
    ),
  ],
);

void main() {
  group('SettingsHubScreen navigation rows', () {
    // (rowKey, destinationSentinelKey)
    const cases = <(String, String)>[
      ('row-personal', 'stub-personal'),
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

    testWidgets('the navigational rows + the logout row render; NO «Контакти» '
        'row and NO «Email для сповіщень» card (M679 R-a)', (tester) async {
      final router = _hubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-personal')), findsOneWidget);
      expect(find.byKey(const Key('row-contacts')), findsNothing);
      expect(find.byKey(const Key('row-notification-email')), findsNothing);
      expect(find.byKey(const Key('row-location')), findsOneWidget);
      expect(find.byKey(const Key('row-account')), findsOneWidget);
      expect(find.byKey(const Key('row-logout')), findsOneWidget);
    });

    // Phase 665 / MAS-54 (DC-Q) — the master hub has no «Заповнення профілю»
    // row; the setup hub lives on the home screen only.
    testWidgets('master config: row-help present, row-setup-profile absent '
        '(MAS-54)', (tester) async {
      final router = _hubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-help')), findsOneWidget);
      expect(find.byKey(const Key('row-setup-profile')), findsNothing);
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

        // Seeded AFTER the cold start: logout only calls the server when there
        // is a refresh token to revoke (M688 D4).
        await storage.writeRefreshToken('stored-refresh');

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
    testWidgets('every row renders with no overflow and logout is reachable on a '
        'short narrow viewport', (tester) async {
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
    });
  });

  // ===========================================================================
  // mobile-qa (2026-09-01) — SALON_MASTER additive-param wiring
  // (`showLocation`, `personalInfoRoute`, `fallbackHomeRoute`). M679: the hub
  // has no «Контакти» row for any role, so the old `contactsEnabled` switch
  // tests (disabled row, live push) are gone with the row.
  // ===========================================================================
  group('SALON_MASTER additive params (showLocation / '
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
      'the SALON_MASTER hub has no «Контакти» row and no email card',
      (tester) async {
        final router = _staffHubRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('row-contacts')), findsNothing);
        expect(find.byKey(const Key('row-notification-email')), findsNothing);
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
  // Phase 356 — «Особисті дані» went LIVE; M679: no «Контакти» row.
  // ===========================================================================
  group('SALON_ADMIN additive params (showLocation / personalInfoRoute / '
      'fallbackHomeRoute)', () {
    testWidgets('showLocation: false omits the «Локація» row; row-personal, '
        'row-account and row-logout are all live; no «Контакти» / email', (
      tester,
    ) async {
      final router = _adminHubRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-location')), findsNothing);
      expect(find.byKey(const Key('row-personal')), findsOneWidget);
      expect(find.byKey(const Key('row-contacts')), findsNothing);
      expect(find.byKey(const Key('row-notification-email')), findsNothing);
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
    // the real reading order (top to bottom): «Особисті дані» → «Акаунт» →
    // «Допомога» → (hairline) → «Вийти». No `row-location`
    // for this role (`showLocation: false`), so it is excluded from the
    // sequence rather than merely skipped.
    testWidgets('the admin hub rows read top-to-bottom in order: personal, '
        'account, help, then logout', (tester) async {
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
        lessThan(yAccount),
        reason: '«Особисті дані» must sit above «Акаунт»',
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
    });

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

  group('SALON_OWNER config (Phase 137)', () {
    testWidgets(
      'omits contacts, email card + location; personal, account, help, logout '
      'render in that order; no toggle',
      (tester) async {
        final router = _ownerHubRouter();
        addTearDown(router.dispose);
        await tester.pumpRoutedApp(router);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('row-contacts')), findsNothing);
        expect(find.byKey(const Key('row-notification-email')), findsNothing);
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
      },
    );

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

    testWidgets('showLocation: false drops location; rows stack with no layout '
        'gap and no «Контакти» / email rows', (tester) async {
      final router = _noLocationRouter();
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-location')), findsNothing);
      expect(find.byKey(const Key('row-contacts')), findsNothing);
      expect(find.byKey(const Key('row-notification-email')), findsNothing);
      final List<String> keys = <String>[
        'row-personal',
        'row-account',
        'row-help',
        'row-logout',
      ];
      for (final String k in keys) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      final List<double> ys = keys
          .map((k) => tester.getTopLeft(find.byKey(Key(k))).dy)
          .toList();
      expect(ys, orderedEquals(<double>[...ys]..sort()));
    });

    testWidgets('default config renders row-location and no «Контакти» row', (
      tester,
    ) async {
      final router = _hubRouter();
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(router);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('row-contacts')), findsNothing);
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

  // M679 — the hub no longer shows PII (the email card moved to «Вхід і
  // безпека», which now holds the app-switcher guard): no protection here.
  testWidgets('does NOT acquire screen protection (non-PII since M679)', (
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

    expect(manager.acquirerCount, 0);
  });
}
