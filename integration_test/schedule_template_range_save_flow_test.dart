// END-TO-END regression for M585 (SCH-57) — template editor Save vs the range.
//
// PROD REPRO: the master opens the weekly editor for an EXISTING template,
// opens «Період дії графіка», changes the dates and taps «Застосувати». The
// sheet persists the range ITSELF (PUT) and the editor re-seeds, so the draft
// equals the server. Before M585 the editor then read «Немає змін для
// збереження» — a dead Save right after a successful apply. Now it shows
// «Діапазон уже застосовано: {from}–{to}» (`weekly-range-applied-hint`).
//
// Journey 1 (existing template): apply range → applied-hint with the dates the
//   wire carried, no-changes hint absent, Save disabled; edit one day → Save
//   enabled, hint gone → Save → one more PUT, back on the schedule screen.
// Journey 2 (first-create, no server template): stage a range + a working day →
//   Save enabled, no hint of either kind, nothing persisted until Save.
//
// Copy is read from the live `AppLocalizations` (never retyped Ukrainian); the
// dates come from the wire (`fb.lastWeeklyValidFrom/To`), not from a guess.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_template_editor_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  Future<GoRouter> bootIntoEditor(WidgetTester tester, FakeBackend fb) async {
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
    router.go(RouteNames.masterSchedule);
    await AppHarness.settle(tester);
    router.go(RouteNames.scheduleWeeklyEditor);
    await AppHarness.settle(tester);
    AppHarness.expectLocation(router, RouteNames.scheduleWeeklyEditor);
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('weekly-toggle-1')),
    );
    return router;
  }

  AppLocalizations l10nOf(WidgetTester tester) => AppLocalizations.of(
    tester.element(find.byType(WeeklyTemplateEditorScreen)),
  );

  /// Opens the period sheet, picks the this-month preset and taps «Застосувати».
  Future<void> applyThisMonthRange(WidgetTester tester) async {
    final Finder windowCard = find.byKey(
      const Key('weekly-active-window-card'),
    );
    await tester.scrollUntilVisible(
      windowCard,
      -120,
      scrollable: find.byType(Scrollable).first,
    );
    await AppHarness.settle(tester);
    await tester.tap(windowCard);
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('preset-this-month')));
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('btn-apply-schedule')));
    await AppHarness.settle(tester);
  }

  NeumorphicButton saveButton(WidgetTester tester) =>
      tester.widget<NeumorphicButton>(
        find.byKey(const Key('btn-save-weekly-template')),
      );

  String ddmm(String apiDate) {
    final DateTime d = DateTime.parse(apiDate);
    return '${d.day.toString().padLeft(2, '0')}.'
        '${d.month.toString().padLeft(2, '0')}';
  }

  testWidgets(
    'existing template: apply a range → applied-hint with the new dates, NO '
    '"no changes" hint, Save disabled; then edit a day → Save enabled, hint '
    'gone → Save persists',
    (tester) async {
      final fb = FakeBackend();
      final GoRouter router = await bootIntoEditor(tester, fb);
      final int putsBeforeApply = fb.putScheduleCalls;

      await applyThisMonthRange(tester);

      // The sheet persisted the range itself.
      expect(fb.putScheduleCalls, putsBeforeApply + 1);
      expect(fb.lastWeeklyValidFrom, isNotNull);
      expect(fb.lastWeeklyValidTo, isNotNull);

      // Applied-hint shows the dates that reached the wire.
      final AppLocalizations l10n = l10nOf(tester);
      final Finder applied = find.byKey(const Key('weekly-range-applied-hint'));
      await tester.scrollUntilVisible(
        applied,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester.widget<Text>(applied).data,
        l10n.weeklyEditorRangeAppliedHint(
          ddmm(fb.lastWeeklyValidFrom!),
          ddmm(fb.lastWeeklyValidTo!),
        ),
      );
      expect(find.byKey(const Key('weekly-no-changes-hint')), findsNothing);
      expect(saveButton(tester).onPressedAsync, isNull);

      // Edit one day → Save enabled, applied-hint gone.
      final Finder mondayToggle = find.byKey(const Key('weekly-toggle-1'));
      await tester.scrollUntilVisible(
        mondayToggle,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(mondayToggle);
      await AppHarness.settle(tester);
      expect(find.byKey(const Key('weekly-range-applied-hint')), findsNothing);
      expect(find.byKey(const Key('weekly-no-changes-hint')), findsNothing);
      expect(saveButton(tester).onPressedAsync, isNotNull);

      // Save succeeds: one more PUT, back on the schedule screen.
      final int putsBeforeSave = fb.putScheduleCalls;
      final Finder saveBtn = find.byKey(const Key('btn-save-weekly-template'));
      await tester.ensureVisible(saveBtn);
      await AppHarness.settle(tester);
      await tester.tap(saveBtn);
      await AppHarness.settle(tester);
      expect(fb.putScheduleCalls, putsBeforeSave + 1);
      AppHarness.expectLocation(router, RouteNames.masterSchedule);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'first-create: a staged range + a working day → Save enabled, no hint of '
    'either kind, nothing persisted before Save',
    (tester) async {
      final fb = FakeBackend()..seedNoWeeklySchedule();
      await bootIntoEditor(tester, fb);

      await tester.tap(find.byKey(const Key('weekly-toggle-1')));
      await AppHarness.settle(tester);
      await applyThisMonthRange(tester);

      expect(fb.postScheduleCalls + fb.putScheduleCalls, 0);
      expect(saveButton(tester).onPressedAsync, isNotNull);
      expect(find.byKey(const Key('weekly-range-applied-hint')), findsNothing);
      expect(find.byKey(const Key('weekly-no-changes-hint')), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
