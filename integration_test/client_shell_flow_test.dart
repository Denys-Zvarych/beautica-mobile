// Phase 13.1 — E2E: CLIENT 5-tab shell flow (StatefulShellRoute.indexedStack).
//
// WHY THIS FILE EXISTS
// --------------------
// The widget tier (test/features/shell/client_shell_test.dart) proves the
// ClientBottomNav surface in isolation, and the pure-fn tier
// (test/routing/auth_redirect_test.dart) proves the role-gate matrix. Neither
// exercises the REAL journey: a CLIENT logging in through the real login form
// against the fake backend, landing on the real StatefulShellRoute, hopping
// every branch via the real goBranch wiring, and being fenced off the MASTER
// shell (and vice-versa) by the live GoRouter redirect.
//
// This flow boots the REAL app via AppHarness (FakeBackend socket,
// FakeSecureStorage, fixed clock, overflow guard) and drives:
//
//   1. CLIENT login → lands on /home (Головна, branch index 0, the real
//      ClientHomePlaceholderScreen body).
//   2. Tapping each of the 5 tabs switches the active IndexedStack branch
//      WITHOUT growing the parent nav stack (goBranch, not push) — asserted by
//      reading the live router location AND confirming the shell + bottom-nav
//      survive every hop (a push would have stacked a new route over the shell).
//   3. Role gate (the live redirect, not the pure fn):
//        • a CLIENT cannot reach /master/profile → bounced to /home;
//        • an INDEPENDENT_MASTER cannot reach a client branch → bounced to
//          /master/profile;
//        • an unauthenticated cold start sits on /login.
//
// KEY POLICY: all taps are key-based (client-nav-tile-N / client-nav-search-
// center). Raw find.text(...) is used for content assertions only. See
// integration_test/support/app_harness.dart for the rationale.
//
// FAKE-BACKEND NOTE (backlog item): POST /auth/verify-email always returns
// INDEPENDENT_MASTER tokens, so a CLIENT session is established via the
// SUPPORTED path — AppHarness.loginAs(tester, fb, UserRole.client) drives the
// real /auth/login form, and FakeBackend.currentRole = client makes /auth/login
// + /users/me return the CLIENT persona. We never touch /auth/verify-email here.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/home/presentation/client_settings_hub_screen.dart';
import 'package:beautica_mobile/features/home/presentation/widgets/beauty_timeline_section.dart';
import 'package:beautica_mobile/features/notifications/presentation/notifications_screen.dart';
import 'package:beautica_mobile/features/notifications/presentation/widgets/notification_tile.dart';
import 'package:beautica_mobile/features/shell/presentation/client_shell.dart';
import 'package:beautica_mobile/features/shell/presentation/widgets/client_bottom_nav.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/edge_to_edge_inset.dart';
import 'support/notification_flow_support.dart';

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  // The 5 branches keyed by their index → (route, branch-body key). Index 2 is
  // the elevated center «Пошук» disc (tapped via client-nav-search-center, not a
  // flanking tile). The branch bodies are the real placeholder screens.
  const branchRoute = <int, String>{
    0: RouteNames.clientHome,
    1: RouteNames.clientFavorites,
    2: RouteNames.clientSearch,
    3: RouteNames.clientBookings,
    4: RouteNames.clientPassport,
  };
  const branchBodyKey = <int, String>{
    0: 'client-branch-home',
    1: 'client-branch-favorites',
    2: 'client-branch-search',
    3: 'client-branch-bookings',
    4: 'client-branch-passport',
  };

  // Tap the affordance for branch [index]: flanking tile for 0/1/3/4, the
  // elevated center disc for 2. Key-based per policy.
  Future<void> tapBranch(WidgetTester tester, int index) async {
    final Finder target = index == 2
        ? find.byKey(const Key('client-nav-search-center'))
        : find.byKey(Key('client-nav-tile-$index'));
    await tester.tap(target);
    // Hop + drain the placeholder's 1s staggered reveal so the body settles.
    await tester.pumpAndSettle(const Duration(seconds: 1));
  }

  // ── Test 1 — CLIENT login lands on the real /home shell ──────────────────

  testWidgets(
    'CLIENT login lands on /home — the client shell, branch index 0',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      // Cold start with no stored token → /login.
      expect(
        find.byKey(const ValueKey<String>('login_email')),
        findsOneWidget,
        reason: 'cold start (no token) must show /login',
      );

      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Landed on the CLIENT shell at /home (branch 0).
      AppHarness.expectLocation(router, RouteNames.clientHome);
      expect(
        find.byType(ClientShell),
        findsOneWidget,
        reason: 'CLIENT must land inside the StatefulShellRoute shell',
      );
      expect(
        find.byType(ClientBottomNav),
        findsOneWidget,
        reason: 'the 5-tab bottom nav must be present on the client shell',
      );
      expect(
        find.byKey(const Key('client-branch-home')),
        findsOneWidget,
        reason: 'branch index 0 (Головна) must be the active body on landing',
      );
      expect(fb.loginCalls, equals(1));
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  // ── Test 2 — tapping each tab hops the branch (goBranch, not push) ───────

  testWidgets('tapping each of the 5 tabs switches the IndexedStack branch '
      'without growing the nav stack (goBranch)', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    AppHarness.expectLocation(router, RouteNames.clientHome);

    // Visit every branch in a non-trivial order (incl. the center disc), then
    // back to home. After EACH hop:
    //   • the router location is the branch route (goBranch changed the active
    //     branch's location);
    //   • the active branch body is mounted;
    //   • the single ClientShell + ClientBottomNav are STILL present — a
    //     context.push would have stacked a new route OVER the shell, so the
    //     shell-still-present assertion is the stack-did-not-grow proof.
    for (final int index in <int>[1, 2, 3, 4, 0]) {
      await tapBranch(tester, index);

      AppHarness.expectLocation(router, branchRoute[index]!);
      expect(
        find.byType(ClientShell),
        findsOneWidget,
        reason:
            'exactly one ClientShell must remain after hopping to branch '
            '$index — a second one means a route was PUSHED over the shell '
            '(goBranch must not grow the parent stack)',
      );
      expect(
        find.byType(ClientBottomNav),
        findsOneWidget,
        reason: 'the bottom nav must persist across branch $index',
      );
      expect(
        find.byKey(Key(branchBodyKey[index]!)),
        findsOneWidget,
        reason: 'branch $index body must be the active IndexedStack child',
      );
    }
  }, timeout: const Timeout(Duration(seconds: 60)));

  // ── Test 3 — role gate: CLIENT cannot reach /master/* ────────────────────

  testWidgets('role gate: a CLIENT navigating to /master/profile is bounced '
      'to /home (the client shell)', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.clientHome);

    // Attempt to deep-link into the MASTER shell. The live redirect must bounce
    // the CLIENT straight back to /home — they never see the master profile.
    router.go(RouteNames.masterProfile);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    AppHarness.expectLocation(router, RouteNames.clientHome);
    expect(
      find.byType(ClientShell),
      findsOneWidget,
      reason: 'a CLIENT bounced off /master/* must be back on the client shell',
    );
    // The bottom bar is the visible proof of the fix: pre-fix the bounce
    // target was '/' (RouteNames.home — the no-bottom-bar "Скоро…"
    // placeholder), so ClientBottomNav was absent. Landing on /home
    // (RouteNames.clientHome) must mount the 5-tab bar.
    expect(
      find.byType(ClientBottomNav),
      findsOneWidget,
      reason:
          'a CLIENT bounced off /master/profile must land on /home WITH the '
          '5-tab bottom nav — the no-bar / placeholder was the routing bug',
    );
    expect(
      find.byKey(const Key('master-profile-name')),
      findsNothing,
      reason: 'the master profile must never render for a CLIENT',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  // ── Test 4 — role gate: INDEPENDENT_MASTER cannot reach a client branch ──

  testWidgets('role gate: an INDEPENDENT_MASTER navigating to a client branch '
      'is bounced to /master/profile', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.independentMaster;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // The master lands on /master/profile after login.
    AppHarness.expectLocation(router, RouteNames.masterProfile);

    // Attempt to deep-link into each CLIENT branch — the inverse gate must
    // bounce the master back to its own profile every time, and the client
    // shell must never mount.
    for (final String clientRoute in <String>[
      RouteNames.clientHome,
      RouteNames.clientFavorites,
      RouteNames.clientSearch,
      RouteNames.clientBookings,
      RouteNames.clientPassport,
    ]) {
      router.go(clientRoute);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      AppHarness.expectLocation(router, RouteNames.masterProfile);
      expect(
        find.byType(ClientShell),
        findsNothing,
        reason:
            'an INDEPENDENT_MASTER must never mount the client shell '
            '(attempted $clientRoute)',
      );
    }
  }, timeout: const Timeout(Duration(seconds: 45)));

  // ── Test 5 — unauthenticated cold start sits on /login ───────────────────

  testWidgets('unauthenticated cold start sits on /login — no client shell, '
      'no master profile', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);

    // No stored token → settled Unauthenticated → /login.
    AppHarness.expectLocation(router, RouteNames.login);
    expect(find.byKey(const ValueKey<String>('login_email')), findsOneWidget);
    expect(
      find.byType(ClientShell),
      findsNothing,
      reason: 'an unauthenticated user must never reach the client shell',
    );
    expect(fb.loginCalls, equals(0));
  }, timeout: const Timeout(Duration(seconds: 30)));

  // ── Test 6 — the OTHER fixed dispatch site: done-screen → /home → bar ────
  //
  // f929caf fixed TWO dispatch sites that hardcoded RouteNames.home for a
  // CLIENT: the auth_redirect role-gate bounce (Test 3 above) AND the
  // registration DoneScreen's "to app" CTA (done_to_app → roleHomePath). Test 3
  // covers the bounce; this covers the done-screen CTA end-to-end through the
  // REAL DoneScreen + the real router redirect. A CLIENT tapping "to the app"
  // must land on /home (ClientShell) WITH the 5-tab bar — pre-fix it landed on
  // "/" (the no-bar "Скоро…" placeholder).
  //
  // /done is a post-register route the redirect deliberately does NOT bounce an
  // authenticated user off (auth_redirect excludes /verification + /done), so we
  // can drive an already-authenticated CLIENT session there via the real router
  // and tap the real CTA — the dispatch path under test is the screen's
  // onPressed (roleHomePath), exactly the f929caf fix.
  testWidgets('registration done-screen CTA sends a CLIENT to /home with the '
      'bottom bar (the second fixed dispatch site)', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.clientHome);

    // Drive the real DoneScreen (the post-registration celebration surface).
    // The authenticated CLIENT is NOT bounced off /done.
    router.go(RouteNames.done);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.done);

    // Tap the real "to the app" CTA — its onPressed resolves the destination
    // through roleHomePath(role), the single source of truth f929caf restored.
    await tester.tap(find.byKey(const ValueKey<String>('done_to_app')));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Must land on /home (the client shell), NOT "/" (the no-bar placeholder).
    AppHarness.expectLocation(router, RouteNames.clientHome);
    expect(
      find.byType(ClientShell),
      findsOneWidget,
      reason: 'the done CTA must deliver a CLIENT to the client shell',
    );
    expect(
      find.byType(ClientBottomNav),
      findsOneWidget,
      reason:
          'a CLIENT finishing registration must land on /home WITH the 5-tab '
          'bar — the done-screen hardcoding RouteNames.home ("/", no bar) was '
          'the second half of the f929caf dispatch bug',
    );
  }, timeout: const Timeout(Duration(seconds: 45)));

  // ── Test 7 — R1: system/predictive back on a non-Home tab → Home ─────────
  //
  // THE FIX UNDER TEST (client_shell.dart PopScope)
  // -----------------------------------------------
  // The CLIENT shell is the only route on the root navigator, so a system back
  // on a non-Home branch root has nothing to pop and pre-fix EXITED the app from
  // Search / Favorites / Bookings / Passport. The shell's PopScope now hops back
  // to the Home branch on a blocked pop from any non-Home tab; only the Home tab
  // lets the back through (standard app-exit).
  //
  // This is the END-TO-END counterpart of the widget-tier guard
  // (test/features/shell/client_shell_back_to_home_test.dart): it drives the
  // REAL app (real router, real shell, real branches) and dispatches the actual
  // platform back via tester.binding.handlePopRoute(), then asserts the router
  // location returned to /home and the shell stayed mounted (the app did NOT
  // exit). Driven from BOTH a flanking tab (Passport, branch 4) and the elevated
  // center disc (Search, branch 2) so the PopScope contract is proven from the
  // two distinct affordance paths.
  testWidgets('system/predictive back on a non-Home CLIENT tab returns to '
      '/home instead of exiting the app (R1)', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.clientHome);

    // Drive the back contract from a flanking tab (Passport, 4) and then from
    // the elevated center disc (Search, 2) — both must land back on Home.
    for (final int nonHomeBranch in <int>[4, 2]) {
      await tapBranch(tester, nonHomeBranch);
      AppHarness.expectLocation(router, branchRoute[nonHomeBranch]!);

      // Dispatch the real platform back button (system / predictive back).
      final bool handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // The back was HANDLED by the shell's PopScope (not bubbled to the OS to
      // exit) and the shell hopped back to the Home branch.
      expect(
        handled,
        isTrue,
        reason:
            'a non-Home back (branch $nonHomeBranch) must be swallowed by the '
            'shell PopScope and hop to Home — not bubble to the OS / exit',
      );
      AppHarness.expectLocation(router, RouteNames.clientHome);
      expect(
        find.byType(ClientShell),
        findsOneWidget,
        reason:
            'the CLIENT shell must remain mounted after a non-Home back from '
            'branch $nonHomeBranch — the app must NOT have exited',
      );
      expect(
        find.byType(ClientBottomNav),
        findsOneWidget,
        reason: 'the 5-tab bar must persist after the back-to-Home hop',
      );
      expect(
        find.byKey(const Key('client-branch-home')),
        findsOneWidget,
        reason:
            'branch 0 (Головна) must be the active IndexedStack child after the '
            'back-to-Home hop from branch $nonHomeBranch',
      );
    }
  }, timeout: const Timeout(Duration(seconds: 60)));
  // ── Test 8 — phase 422: edge-to-edge 48 dp bottom inset ─────────────────
  //
  // targetSdk 36 makes edge-to-edge mandatory, so on a 3-button device the
  // navigation bar arrives as a 48 dp bottom inset. The floating pill must sit
  // `md + inset` above the screen bottom (not stretched under the bar), every
  // tappable tile must clear the bar, and a tap must still hop the branch.
  testWidgets('phase 422 — under a 48 dp system inset the pill floats above '
      'the navigation bar, every tile clears it, and a tap still navigates', (
    tester,
  ) async {
    final double inset = simulateBottomSystemInset(tester);
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.clientHome);

    // The pill is the bar's first ClipRRect (the centre disc comes later).
    final Rect pill = tester.getRect(
      find
          .descendant(
            of: find.byType(ClientBottomNav),
            matching: find.byType(ClipRRect),
          )
          .first,
    );
    expect(
      pill.bottom,
      insetTopEdge(tester, inset) - VelvetSpacing.md,
      reason:
          'the pill floats md above the TOP of the system bar — pre-422 it '
          'stretched down under the bar (bottom = screen - md)',
    );

    for (final String key in <String>[
      'client-nav-tile-0',
      'client-nav-tile-1',
      'client-nav-search-center',
      'client-nav-tile-3',
      'client-nav-tile-4',
    ]) {
      expectAboveBottomInset(
        tester,
        find.byKey(Key(key)),
        inset,
        what: 'bottom-nav affordance $key',
      );
    }

    // Taps land on the tiles (hitTestWarningShouldBeFatal is on in the
    // harness) and hop the branch.
    for (final int index in <int>[3, 2, 0]) {
      await tapBranch(tester, index);
      AppHarness.expectLocation(router, branchRoute[index]!);
      expect(find.byKey(Key(branchBodyKey[index]!)), findsOneWidget);
    }
  }, timeout: const Timeout(Duration(seconds: 60)));

  // ── Test 9 — M690 T6 / T15: screen-reader path + one salon name per row ──
  //
  // The bar sits above the branch's REAL nested Navigator, whose route barrier
  // used to drop it from the accessibility tree. Both controls are activated
  // through their semantics node (what TalkBack does), not by key.
  testWidgets('the bell and the settings button work by their semantics label '
      'on a client tab, and a salon row names the salon once', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final AppLocalizations l10n = AppLocalizationsUk();
    final fb = FakeBackend()..currentRole = UserRole.client;
    // The fake's n-th row has counterpart «Client n»: row 1 IS its salon,
    // row 2 is a master inside another salon.
    final String named = fb.seedNotification(
      type: 'BOOKING_CREATED',
      salonName: 'Client 1',
    );
    final String unnamed = fb.seedNotification(
      type: 'BOOKING_CREATED',
      salonName: 'Studio Two',
      age: const Duration(hours: 2),
    );
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tapBranch(tester, 1);
    AppHarness.expectLocation(router, RouteNames.clientFavorites);

    tester.semantics.tap(
      find.semantics.byLabel(l10n.notificationBellUnreadLabel),
    );
    await AppHarness.settle(tester);
    AppHarness.expectLocation(router, RouteNames.notifications);

    Finder within(String id, Finder matching) =>
        find.descendant(of: notificationTile(id), matching: matching);
    expect(within(named, find.textContaining('Client 1')), findsOneWidget);
    expect(within(named, find.byType(SalonLabel)), findsNothing);
    expect(within(unnamed, find.byType(SalonLabel)), findsOneWidget);
    expect(within(unnamed, find.textContaining('Studio Two')), findsOneWidget);

    await tester.tap(find.byKey(NotificationsScreen.backKey));
    await AppHarness.settle(tester);
    AppHarness.expectLocation(router, RouteNames.clientFavorites);

    tester.semantics.tap(find.semantics.byLabel(l10n.settingsHubMenuButton));
    await AppHarness.settle(tester);
    expect(find.byType(ClientSettingsHubScreen), findsOneWidget);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 60)));

  // ── Test 10 — page content shows beside the centre button ────────────────
  //
  // The page used to end above the nav's whole slot, which left an empty
  // full-width strip on both sides of the raised centre search disc.
  testWidgets('Home content shows beside the centre button, its last section '
      'scrolls clear of the bar, and the top half of the button opens search', (
    tester,
  ) async {
    simulateBottomSystemInset(tester);
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.clientHome);

    final Finder page = find.byKey(const Key('client-branch-home'));
    final Finder scrollable = find
        .descendant(of: page, matching: find.byType(Scrollable))
        .first;
    final Rect disc = tester.getRect(
      find.byKey(const Key('client-nav-search-center')),
    );

    // The page's scroll surface is what a touch beside the disc lands on.
    final RenderObject surface = tester.renderObject(scrollable);
    for (final Offset point in <Offset>[
      Offset(disc.left - 40, disc.top + 8),
      Offset(disc.right + 40, disc.top + 8),
    ]) {
      expect(
        tester.hitTestOnBinding(point).path.map((e) => e.target),
        contains(surface),
        reason: 'no page content at $point, beside the centre button',
      );
    }

    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    expect(state.position.maxScrollExtent, greaterThan(0));
    // Lazy list: the extent is an estimate until the tail is built.
    for (int i = 0; i < 3; i++) {
      state.position.jumpTo(state.position.maxScrollExtent);
      await AppHarness.settle(tester);
    }
    expect(
      tester.getRect(find.byType(BeautyTimelineSection)).bottom,
      lessThanOrEqualTo(disc.top),
      reason: 'the last section must scroll fully clear of the bar',
    );

    await tester.tapAt(Offset(disc.center.dx, disc.top + 4));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.clientSearch);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
