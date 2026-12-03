// END-TO-END regression for M585 rev. 2 (SCH-57) — template editor Save vs the
// range.
//
// PROD REPRO (rev. 1 → rev. 2): the master opens the weekly editor for an
// EXISTING template, opens «Період дії графіка», changes the dates and taps
// «Застосувати». The range must NOT be written by the sheet: it is only STAGED,
// Save becomes enabled (a staged range that differs from the saved one is a
// change), and Save writes days + range in one PUT. The retired «Діапазон уже
// застосовано» hint never shows.
//
// Journey 1 (existing template): stage a range → no PUT yet, Save enabled, no
//   hint of either kind, the card shows the staged range → Save → exactly one
//   PUT carrying the new range, back on the schedule screen.
// Journey 2 (first-create, no server template): stage a range + a working day →
//   Save enabled, no hint of either kind, nothing persisted until Save.
//
// Journey 3 (M585 rev. 3, SCH-65): a BOUNDED saved template → the period sheet
//   shows the end-date warning → «Постійно» hides it → «Застосувати» stages →
//   Save → exactly one PUT with `validTo: null`; the card reads «Графік діє з …».
//
// Copy is read from the live `AppLocalizations` (never retyped Ukrainian); the
// dates come from the wire (`fb.lastWeeklyValidFrom/To`), not from a guess.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_template_editor_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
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

  String ddmm(DateTime d) {
    return '${d.day.toString().padLeft(2, '0')}.'
        '${d.month.toString().padLeft(2, '0')}';
  }

  testWidgets(
    'existing template: stage a range → NO request, Save enabled, no hint; '
    'Save → one PUT with the new range, back on the schedule screen',
    (tester) async {
      final fb = FakeBackend();
      final GoRouter router = await bootIntoEditor(tester, fb);
      final int putsBefore = fb.putScheduleCalls;
      final String? validToBefore = fb.lastWeeklyValidTo;

      await applyThisMonthRange(tester);

      // Staging only: nothing reached the wire, Save is enabled, no hint.
      expect(fb.putScheduleCalls, putsBefore);
      expect(fb.lastWeeklyValidTo, validToBefore);
      expect(find.byKey(const Key('weekly-range-applied-hint')), findsNothing);
      expect(find.byKey(const Key('weekly-no-changes-hint')), findsNothing);
      expect(saveButton(tester).onPressedAsync, isNotNull);

      // The active-window card reads the staged range.
      final AppLocalizations l10n = l10nOf(tester);
      final Finder windowCard = find.byKey(
        const Key('weekly-active-window-card'),
      );
      await tester.scrollUntilVisible(
        windowCard,
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      final DateTime today = kyivToday(() => kFixedNow);
      final DateTime monthEnd = DateTime(today.year, today.month + 1, 0);
      expect(
        find.descendant(
          of: windowCard,
          matching: find.text(
            l10n.weeklyEditorActiveWindowRange(ddmm(today), ddmm(monthEnd)),
          ),
        ),
        findsOneWidget,
      );

      // Save writes the staged range: one PUT, back on the schedule screen.
      final Finder saveBtn = find.byKey(const Key('btn-save-weekly-template'));
      await tester.ensureVisible(saveBtn);
      await AppHarness.settle(tester);
      await tester.tap(saveBtn);
      await AppHarness.settle(tester);
      expect(fb.putScheduleCalls, putsBefore + 1);
      expect(fb.lastWeeklyValidFrom, isNotNull);
      expect(fb.lastWeeklyValidTo, isNotNull);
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

  testWidgets(
    'bounded template: the sheet warns about the end date; «Постійно» hides '
    'it; Save sends exactly one PUT with validTo null; the card reads '
    '«Графік діє з …»',
    (tester) async {
      final fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      // After boot: the Kyiv zone is initialised there (`kyivToday`). The saved
      // end is Dec 31 of the injected "today"'s year.
      final int year = kyivToday(() => kFixedNow).year;
      fb.seedUniformWeeklyTemplate(
        start: '09:00:00',
        end: '18:00:00',
        validTo: '$year-12-31',
      );
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      router.go(RouteNames.scheduleWeeklyEditor);
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('weekly-toggle-1')),
      );
      final int putsBefore = fb.putScheduleCalls;

      // Open the sheet: «Постійно» is not selected, the warning names the saved
      // end.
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
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byKey(const Key('btn-apply-schedule'))),
      );
      final Finder warning = find.byKey(
        const Key('apply-schedule-end-warning'),
      );
      expect(warning, findsOneWidget);
      expect(
        tester.widget<Text>(warning).data,
        l10n.applyScheduleEndWarning('31.12.$year'),
      );

      // «Постійно»: the warning goes; «Застосувати» only stages (no request).
      await tester.tap(find.byKey(const Key('preset-open-ended')));
      await AppHarness.settle(tester);
      expect(warning, findsNothing);
      await tester.tap(find.byKey(const Key('btn-apply-schedule')));
      await AppHarness.settle(tester);
      expect(fb.putScheduleCalls, putsBefore);

      // Save is enabled (bounded → open-ended is a change); the card reads the
      // open-ended copy.
      expect(saveButton(tester).onPressedAsync, isNotNull);
      final DateTime today = kyivToday(() => kFixedNow);
      await tester.scrollUntilVisible(
        windowCard,
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(
          of: windowCard,
          matching: find.text(
            AppLocalizations.of(
              tester.element(find.byType(WeeklyTemplateEditorScreen)),
            ).weeklyEditorActiveWindowOpenEnded(ddmm(today)),
          ),
        ),
        findsOneWidget,
      );

      final Finder saveBtn = find.byKey(const Key('btn-save-weekly-template'));
      await tester.ensureVisible(saveBtn);
      await AppHarness.settle(tester);
      await tester.tap(saveBtn);
      await AppHarness.settle(tester);

      expect(fb.putScheduleCalls, putsBefore + 1);
      expect(fb.lastWeeklyValidTo, isNull);
      AppHarness.expectLocation(router, RouteNames.masterSchedule);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
