// END-TO-END for SCH-85 — the weekly editor's «Заповнити Пн–Пт 9:00–18:00»
// quick-fill on a FIRST-CREATE (the master has no template yet).
//
// Journey: open the editor from the empty schedule screen → tap the quick-fill
// (it stages Mon–Fri only, writes NOTHING) → Save without a period shows the
// inline `error-validity-window` and still writes nothing → pick «Постійно»
// via the «Період дії графіка» sheet → Save → exactly ONE weekly-schedule
// write carrying five working days → reopen the editor: the quick-fill is
// gone (a template exists now).
//
// KEY POLICY: every finder is a source `Key`; the only localised value
// (the working-day count) comes from `AppLocalizations`, never a literal.
// Scroll first (`ensureVisible` / `scrollUntilVisible`), settled end states
// only — no animation-timing asserts (integration_test/ rule 2026-12-04).

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  const Key quickFill = Key('weekly-quick-fill');
  const Key saveKey = Key('btn-save-weekly-template');

  /// Boots an INDEPENDENT_MASTER with NO template and opens the editor from the
  /// empty schedule screen's «add hours» CTA.
  Future<GoRouter> bootIntoEditor(WidgetTester tester, FakeBackend fb) async {
    fb.seedNoWeeklySchedule();
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

    router.go(RouteNames.masterSchedule);
    final Finder addHours = find.byKey(const Key('no-schedule-add-hours'));
    await AppHarness.pumpUntilFound(tester, addHours);
    AppHarness.expectLocation(router, RouteNames.masterSchedule);

    await tester.ensureVisible(addHours);
    await tester.pumpAndSettle();
    await tester.tap(addHours);
    await AppHarness.pumpUntilFound(tester, find.byKey(quickFill));
    AppHarness.expectLocation(router, RouteNames.scheduleWeeklyEditor);
    return router;
  }

  Future<void> tapSave(WidgetTester tester) async {
    final Finder save = find.byKey(saveKey);
    await tester.scrollUntilVisible(
      save,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pump();
    await tester.pump();
    await AppHarness.settle(tester);
  }

  Future<void> scrollToTop(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'first-create quick-fill: stage Mon–Fri, Save w/o period is refused, '
    'pick «Постійно», Save → ONE write with 5 working days; reopen hides it',
    (tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await bootIntoEditor(tester, fb);

      // (1) Shown on a first-create with every day off.
      expect(find.byKey(quickFill), findsOneWidget);

      // (2) Tap stages the week and writes nothing; the action hides.
      await tester.tap(find.byKey(quickFill));
      await tester.pumpAndSettle();
      expect(find.byKey(quickFill), findsNothing);
      expect(fb.postScheduleCalls + fb.putScheduleCalls, 0);

      // (3) Save without a period → inline error, still nothing written.
      await tapSave(tester);
      AppHarness.expectLocation(router, RouteNames.scheduleWeeklyEditor);
      expect(fb.postScheduleCalls + fb.putScheduleCalls, 0);
      final Finder windowCard = find.byKey(
        const Key('weekly-active-window-card'),
      );
      await scrollToTop(tester, windowCard);
      expect(find.byKey(const Key('error-validity-window')), findsOneWidget);

      // (4) «Період дії графіка» → «Постійно» → «Застосувати».
      await tester.tap(windowCard);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preset-open-ended')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-apply-schedule')));
      await tester.pumpAndSettle();
      expect(
        fb.postScheduleCalls + fb.putScheduleCalls,
        0,
        reason: 'staging the period must not persist',
      );

      // (5) Save → exactly one create carrying five working days, open-ended.
      await tapSave(tester);
      expect(fb.postScheduleCalls, 1);
      expect(fb.putScheduleCalls, 0);
      expect(fb.lastWeeklyValidTo, isNull);
      final List<dynamic> days = fb.lastWeeklyDays!;
      final List<int> working = <int>[
        for (final dynamic d in days)
          if (((d as Map<String, dynamic>)['intervals'] as List<dynamic>?)
                  ?.isNotEmpty ??
              false)
            d['dayOfWeek'] as int,
      ]..sort();
      expect(working, <int>[1, 2, 3, 4, 5]);
      AppHarness.expectLocation(router, RouteNames.masterSchedule);

      // (6) Reopen the editor: a template exists now → no quick-fill.
      // router.go, not push: push is unreliable in headless flutter-tester
      // (same pattern as schedule_first_create_flow_test.dart).
      router.go(RouteNames.scheduleWeeklyEditor);
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('weekly-active-window-card')),
      );
      AppHarness.expectLocation(router, RouteNames.scheduleWeeklyEditor);
      expect(find.byKey(quickFill), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
