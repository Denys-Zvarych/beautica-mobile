// Phase M586 — E2E (Step 2.7 Rule 3b): a rejected weekly-schedule save shows
// ITS OWN copy, keyed on the 400 envelope's `data.code` (B582 / SCH-54).
//
// Drives the REAL Dio stack (`ErrorMapperInterceptor` → `ValidationFailure.code`
// → `scheduleSaveErrorMessage`) against `FakeBackend`, whose weekly-schedule
// POST/PUT can be forced to answer 400 `{success:false, data:{code}}`
// (`forceWeeklyScheduleSaveRejection`) while persisting nothing.
//
// File name: the phase doc says "extend `schedule_template_range_save_flow_test`
// (M585)" — M585 is not built yet (own future branch), so this is a standalone
// file; M585 may fold it in later.
//
// Journeys:
//   1. «Застосувати» (apply-range sheet, existing template) + 400
//      SCHEDULE_RANGE_END_TOO_FAR → its copy inline, the overlap copy NOT
//      shown, sheet stays open, nothing saved.
//   2. Editor Save + 400 SCHEDULE_WINDOW_OVERLAP → the overlap copy snack.
//   3. Editor Save + 400 with an UNKNOWN code → generic `errUnknown` (never the
//      overlap copy).
//
// KEY POLICY: widgets are found by Key; the expected copy comes from l10n
// lookups, never re-typed literals.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  // The harness pins the app to uk_UA.
  final AppLocalizations l10n = AppLocalizationsUk();

  /// Boots into the weekly editor on the seeded existing template
  /// (`schedule-1`, Mon+Tue active) with the backend's save forced to 400.
  Future<GoRouter> bootIntoEditor(
    WidgetTester tester,
    FakeBackend fb, {
    required String? rejectionCode,
  }) async {
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
    router.go(RouteNames.scheduleWeeklyEditor);
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('weekly-toggle-1')),
    );
    await AppHarness.settle(tester);
    AppHarness.expectLocation(router, RouteNames.scheduleWeeklyEditor);
    fb.forceWeeklyScheduleSaveRejection(rejectionCode);
    return router;
  }

  /// Toggles Monday off (a real diff vs the baseline) and presses Save.
  Future<void> toggleMondayAndSave(WidgetTester tester) async {
    final Finder toggle = find.byKey(const Key('weekly-toggle-1'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await AppHarness.settle(tester);

    final Finder save = find.byKey(const Key('btn-save-weekly-template'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await pumpVelvetSnackIn(tester);
  }

  testWidgets(
    '«Застосувати» + 400 SCHEDULE_RANGE_END_TOO_FAR shows the too-far copy, '
    'NOT the overlap copy, keeps the sheet open and saves nothing',
    (tester) async {
      final fb = FakeBackend();
      await bootIntoEditor(
        tester,
        fb,
        rejectionCode: 'SCHEDULE_RANGE_END_TOO_FAR',
      );

      final Finder windowCard = find.byKey(
        const Key('weekly-active-window-card'),
      );
      await tester.scrollUntilVisible(
        windowCard,
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(windowCard);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preset-whole-year')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-apply-schedule')));
      await tester.pumpAndSettle();

      expect(
        fb.rejectedWeeklySaveCalls,
        1,
        reason: 'the apply must have reached the wire and been rejected',
      );
      expect(find.byKey(const Key('apply-schedule-error')), findsOneWidget);
      expect(find.text(l10n.scheduleRangeEndTooFarError), findsOneWidget);
      expect(
        find.text(l10n.applyScheduleOverlapError),
        findsNothing,
        reason: 'the overlap copy is reserved for SCHEDULE_WINDOW_OVERLAP',
      );
      // Sheet still open (CTA mounted) and nothing persisted.
      expect(find.byKey(const Key('btn-apply-schedule')), findsOneWidget);
      expect(fb.putScheduleCalls + fb.postScheduleCalls, 0);
      expect(
        fb.lastWeeklyValidTo,
        isNull,
        reason: 'a rejected window must not be recorded as saved',
      );
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  testWidgets(
    'editor Save + 400 SCHEDULE_WINDOW_OVERLAP shows the overlap copy and '
    'stays on the editor',
    (tester) async {
      final fb = FakeBackend();
      final GoRouter router = await bootIntoEditor(
        tester,
        fb,
        rejectionCode: 'SCHEDULE_WINDOW_OVERLAP',
      );

      await toggleMondayAndSave(tester);

      expect(fb.rejectedWeeklySaveCalls, 1);
      expectVelvetSnack(
        l10n.applyScheduleOverlapError,
        variant: VelvetSnackVariant.error,
      );
      AppHarness.expectLocation(router, RouteNames.scheduleWeeklyEditor);
      expect(fb.putScheduleCalls + fb.postScheduleCalls, 0);
      await pumpPastVelvetSnack(tester);
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  testWidgets(
    'editor Save + 400 with an UNKNOWN code shows the generic error, never '
    'the overlap copy',
    (tester) async {
      final fb = FakeBackend();
      await bootIntoEditor(tester, fb, rejectionCode: 'SCHEDULE_SOMETHING_NEW');

      await toggleMondayAndSave(tester);

      expect(fb.rejectedWeeklySaveCalls, 1);
      expectVelvetSnack(l10n.errUnknown, variant: VelvetSnackVariant.error);
      expect(find.text(l10n.applyScheduleOverlapError), findsNothing);
      expect(fb.putScheduleCalls + fb.postScheduleCalls, 0);
      await pumpPastVelvetSnack(tester);
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );
}
