// E2E — Phase 665: setup-hub re-entry — the compact card on the master home
// (MAS-52) and the «Заповнення профілю» menu row (MAS-53).
//
// One flow (fake backend, real router + real providers + real secure-storage
// fake), phase doc § Integration steps 1–8:
//   1. A not-bookable master signs in → /master/profile shows
//      `setup-hub-compact` («Далі: графік», «Виконано 0 з 5») and no «Сховати».
//   2. Tap → hub (back arrow, no «Пізніше») → back.
//   3. Menu → «Заповнення профілю» «0 з 5» → hub.
//   4. The master becomes bookable (fake) → pull-to-refresh → the card shows
//      «Сховати» → tap → the card is gone.
//   5. Log out and in as the same master → still hidden.
//   6. Log in as ANOTHER master → the card is shown.
//   7. The first master «deactivates all services» → the card is back without
//      «Сховати» (D2: a hidden master that loses bookability sees it again).
//   8. The menu row is present throughout.
//
// Step 7 is driven through the FAKE BACKEND (`clearServices()` empties the
// catalogue the app reads), then a pull-to-refresh on the home — the 663 flow
// has no UI deactivate path either, and the service-delete UI is covered by its
// own flows. Same for step 4's «becomes bookable» (`seedUniformWeeklyTemplate`
// + `seedOwnedNamedCopy`), where the 663 flow already pins the UI path.
//
// Headless: `flutter test integration_test/master_setup_reentry_flow_test.dart
// -d flutter-tester`.
//
// KEY POLICY: every finder is a source Key (or a type scoped to a Key); copy
// is read from AppLocalizations, never re-typed. Scroll first; settled end
// states only — no animation-timing asserts (integration_test/ rule 2026-12-04).

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/setup/widgets/hub_task_card.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/pump_app.dart';
import 'support/app_harness.dart';
import 'support/fake_backend.dart' show masterUserIdOverride;
import 'support/pull_to_refresh.dart';

const Key _card = Key('setup-hub-compact');
const Key _hide = Key('setup-hub-hide');
const Key _menuRow = Key('row-setup-profile');

/// A master with NO schedule and NO services — not bookable (2 required open).
FakeBackend _notBookableMaster() => FakeBackend()
  ..deriveEffectiveScheduleFromWeekly = true
  ..masterBio = ''
  ..seedNoWeeklySchedule()
  ..clearServices();

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first));

Finder _cardLine(WidgetTester tester, HubTask next) {
  final AppLocalizations l10n = _l10n(tester);
  return find.descendant(
    of: find.byKey(_card),
    matching: find.text(
      l10n.setupHubCardNext(hubTaskTitle(l10n, next).toLowerCase()),
    ),
  );
}

/// Signs in and waits for the master home (/master/profile) to settle.
Future<void> _signIn(
  WidgetTester tester,
  GoRouter router,
  FakeBackend fb,
) async {
  await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
  AppHarness.expectLocation(router, RouteNames.masterProfile);
  await AppHarness.settle(tester);
}

/// Logs out from the master menu and waits for /login.
Future<void> _logout(WidgetTester tester, GoRouter router) async {
  router.go(RouteNames.masterMenu);
  await AppHarness.settle(tester);
  final Finder logoutRow = find.byKey(const Key('row-logout'));
  await tester.ensureVisible(logoutRow);
  await tester.pumpAndSettle();
  await tester.tap(logoutRow);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('btn-logout-confirm')));
  await AppHarness.pumpUntilCondition(
    tester,
    () => AppHarness.location(router) == RouteNames.login,
    description: 'logout to land on /login',
  );
  await AppHarness.settle(tester);
}

/// Pull-to-refresh on the master home (D6: re-reads the hub sources).
Future<void> _refreshHome(WidgetTester tester, FakeBackend fb) => pullToRefresh(
  tester,
  () => fb.getMasterCalls,
  scrollable: find.byType(Scrollable).first,
  description: 'master home re-reads /masters/me',
);

/// Step 8 — the menu row is present with [done] «з 5» (any hidden state), then
/// returns to the home.
Future<void> _expectMenuRow(
  WidgetTester tester,
  GoRouter router,
  int done,
) async {
  router.go(RouteNames.masterMenu);
  await AppHarness.settle(tester);
  final Finder row = find.byKey(_menuRow);
  await tester.scrollUntilVisible(
    row,
    -200,
    scrollable: find.byType(Scrollable).first,
  );
  expect(row, findsOneWidget);
  final Finder count = find.descendant(
    of: row,
    matching: find.text(_l10n(tester).setupHubRingCount(done, 5)),
  );
  await tester.pumpUntilFound(count);
  router.go(RouteNames.masterProfile);
  await AppHarness.settle(tester);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'compact setup card + menu row: shown while not bookable → hide when '
    'bookable → per-user across logout → returns when bookability is lost',
    (tester) async {
      addTearDown(() => masterUserIdOverride = null);
      final FakeBackend fb = _notBookableMaster();
      final GoRouter router = await AppHarness.boot(tester, fb);
      await _signIn(tester, router, fb);

      // ── 1. Not bookable: card with «Далі: графік», no «Сховати» ────────────
      await tester.pumpUntilFound(find.byKey(_card));
      expect(_cardLine(tester, HubTask.schedule), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(_card),
          matching: find.text(_l10n(tester).setupHubCardDone(0, 5)),
        ),
        findsOneWidget,
        reason: 'footer «Виконано 0 з 5»',
      );
      expect(find.byKey(_hide), findsNothing);

      // ── 2. Tap → hub with a back arrow (pushed, not the registration hub) ──
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('setup-hub-compact-open')),
      );
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.masterSetup);
      final Finder back = find.descendant(
        of: find.byType(VelvetTopBar),
        matching: find.byType(NeumorphicIconButton),
      );
      expect(back, findsOneWidget, reason: 'pushed hub renders a back arrow');
      expect(find.byKey(const Key('hub-later')), findsNothing);
      await tester.tap(back);
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.masterProfile,
        description: 'back arrow to return to the master home',
      );
      await AppHarness.settle(tester);
      expect(find.byKey(_card), findsOneWidget);

      // ── 3. Menu → «Заповнення профілю» «0 з 5» → hub ───────────────────────
      router.go(RouteNames.masterMenu);
      await AppHarness.settle(tester);
      final Finder row = find.byKey(_menuRow);
      await tester.scrollUntilVisible(
        row,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.text(_l10n(tester).settingsHubSetupProfile),
        ),
        findsOneWidget,
      );
      await tester.pumpUntilFound(
        find.descendant(
          of: row,
          matching: find.text(_l10n(tester).setupHubRingCount(0, 5)),
        ),
      );
      await AppHarness.tapVisible(tester, row);
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      AppHarness.expectLocation(router, RouteNames.masterSetup);
      router.go(RouteNames.masterProfile);
      await AppHarness.settle(tester);

      // ── 4. Bookable (fake) → refresh → «Сховати» → tap → card gone ─────────
      fb
        ..seedUniformWeeklyTemplate(start: '09:00:00', end: '18:00:00')
        ..seedOwnedNamedCopy(name: 'Манікюр', durationMinutes: 60);
      // The user's gesture: pull-to-refresh re-reads every hub source (R11),
      // the cached readiness window included.
      await _refreshHome(tester, fb);
      await tester.pumpUntilFound(find.byKey(_hide));
      expect(find.byKey(_card), findsOneWidget);
      await AppHarness.tapVisible(tester, find.byKey(_hide));
      await AppHarness.pumpUntilGone(tester, find.byKey(_card));
      await AppHarness.settle(tester);
      expect(find.byKey(_card), findsNothing);

      // ── 8a. The menu row survives hiding (2 required done → «2 з 5») ───────
      await _expectMenuRow(tester, router, 2);
      expect(find.byKey(_card), findsNothing);

      // ── 5. Same master, fresh session → still hidden ───────────────────────
      await _logout(tester, router);
      await _signIn(tester, router, fb);
      await _expectMenuRow(tester, router, 2);
      expect(
        find.byKey(_card),
        findsNothing,
        reason: 'the hidden flag is device-scoped and survives logout',
      );

      // ── 6. ANOTHER master → the card is shown (per-user flag) ──────────────
      await _logout(tester, router);
      masterUserIdOverride = 'user-master-2';
      await _signIn(tester, router, fb);
      await tester.pumpUntilFound(find.byKey(_card));
      expect(
        find.byKey(_hide),
        findsOneWidget,
        reason: 'bookable and not hidden for THIS user → «Сховати» offered',
      );
      await _expectMenuRow(tester, router, 2);

      // ── 7. First master loses every service → card back, no «Сховати» ──────
      await _logout(tester, router);
      masterUserIdOverride = null;
      await _signIn(tester, router, fb);
      expect(find.byKey(_card), findsNothing, reason: 'still hidden');
      fb.clearServices();
      await _refreshHome(tester, fb);
      await tester.pumpUntilFound(find.byKey(_card));
      expect(
        find.byKey(_hide),
        findsNothing,
        reason: 'not bookable: no «Сховати»',
      );
      expect(_cardLine(tester, HubTask.services), findsOneWidget);

      // ── 8b. The menu row is still there, «1 з 5» (schedule only) ───────────
      await _expectMenuRow(tester, router, 1);
    },
    timeout: const Timeout(Duration(seconds: 240)),
  );
}
