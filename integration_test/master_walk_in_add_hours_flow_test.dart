// M559 — provider walk-in «add hours to a day that has no schedule», end to
// end through the REAL routed chain, the REAL `ScheduleRepository` +
// generated `MasterExtraHoursControllerApi` wire path and the fake backend:
//
//   «+» → guest → service → date step (NO_SCHEDULE day: faint but tappable)
//   → popup «На цей день графік не налаштовано» → «Додати години»
//   → per-day editor prefilled 10:00–(10:00 + service duration)
//   → «Зберегти» → `POST /masters/{id}/extra-hours/{date}/add`
//   → back on the time step with the first slot >= the prefill start selected
//   → «Підтвердити» → confirm → «Записати» → done screen.
//
// Only this tier proves the whole path together: the popup/prefill/save wiring
// in `add_hours_flow.dart`, the `/add` body, the post-save invalidation (the
// public working-days + slots now answer for the new hours) and the unchanged
// STAFF booking submit.
//
// CLOCKS (M15): the app runs on the harness's injected clock (`kFixedNow`);
// every fixture day is derived from `kyivToday(() => kFixedNow)`, never the
// host clock. `add_hours_flow.dart` threads `clockProvider` into `DayHoursSheet`
// so its submit-time past-day guard agrees with the app clock.
//
// Copy is read from the l10n getters of the live app, never re-typed (the
// `forbid_cyrillic_finder` guard). Standalone run: `flutter test
// integration_test/master_walk_in_add_hours_flow_test.dart -d flutter-tester`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_confirm_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_success_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/slot_picker_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/walk_in_guest_step_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/walk_in_service_step_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/slot_chip.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/pump_app.dart';
import 'support/app_harness.dart';

/// Kyiv "today" as the app under test computes it (injected clock).
final DateTime _kyivToday = kyivToday(() => kFixedNow);

/// The no-schedule day the flow books: three days after the pinned "today",
/// derived from it (never a literal calendar date).
DateTime _bookingDay() =>
    DateTime(_kyivToday.year, _kyivToday.month, _kyivToday.day + 3);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M559: walk-in on a no-schedule day → popup → add hours (10:00 prefill) '
    '→ save → time step with the first slot selected → confirm → done',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.independentMaster;
      fb.seedManyBookingsDataset(const <Map<String, dynamic>>[]);
      // Slots are dated on the REQUESTED day (the booked day is not "today").
      fb.masterOwnSlotsOnRequestedDate = true;

      final router = await AppHarness.boot(tester, fb);

      // `_kyivToday` first reads the tz database, which `boot` primes — never
      // evaluate it (or anything derived from it) before this point.
      final DateTime day = _bookingDay();
      // The landing day keeps published hours (the master timeline gates on
      // them); the booked day is NO_SCHEDULE until hours are added to it.
      fb.seedEffectiveSchedule(<Map<String, dynamic>>[
        FakeBackend.seedEffectiveScheduleDay(
          _kyivToday,
          intervals: const <(String, String)>[('09:00:00', '21:00:00')],
        ),
      ]);
      fb.seedNoScheduleDays(<DateTime>[day]);

      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      await tester.tap(find.byKey(const Key('master-nav-tile-1')));
      await AppHarness.settle(tester);

      // ── «+» → guest → service step ────────────────────────────────────
      await tester.tap(find.byKey(const Key('master-bookings-add')));
      await AppHarness.settle(tester);
      expect(find.byType(WalkInGuestStepScreen), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('master-create-booking-first-name')),
        'Ірина',
      );
      await tester.enterText(
        find.byKey(const Key('master-create-booking-last-name')),
        'Шевченко',
      );
      await tester.enterText(
        find.byKey(const Key('master-create-booking-phone')),
        '0501234567',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('master-create-booking-client-next')),
      );
      await AppHarness.settle(tester);
      expect(find.byType(WalkInServiceStepScreen), findsOneWidget);

      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('mcb_service_card_assign-1')),
      );
      await tester.tap(find.byKey(const Key('mcb_service_card_assign-1')));
      await AppHarness.settle(tester);
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await AppHarness.settle(tester);

      // ── date step: the NO_SCHEDULE day is faint but tappable ──────────
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(Key('booking-calendar-day-${day.day}')),
      );
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(SlotDateScreen)),
      );
      await tester.tapCalendarDay(day.day);
      await AppHarness.settle(tester);

      expect(find.text(l10n.bookingNoSchedulePopupTitle), findsOneWidget);
      expect(find.text(l10n.bookingAddHoursPopupBody), findsOneWidget);
      expect(fb.extraHoursAddCalls, 0, reason: 'nothing is written yet');

      // ── popup → editor ────────────────────────────────────────────────
      await tester.tap(find.byKey(const Key('day-popup-add-hours')));
      await AppHarness.settle(tester);
      expect(find.byKey(const Key('override-save')), findsOneWidget);
      expect(
        find.byKey(const Key('override-mode-dayoff')),
        findsNothing,
        reason: 'adding hours cannot make a day off — no «Вихідний» chip',
      );
      expect(
        find.byKey(const Key('override-work-mode-toggle')),
        findsOneWidget,
        reason: 'a non-working day may pick the mode',
      );
      expect(find.text(l10n.scheduleOverrideBookingNote), findsOneWidget);

      // ── save → /add → back on the time step with a slot selected ──────
      await tester.tap(find.byKey(const Key('override-save')));
      await AppHarness.settle(tester);

      expect(fb.extraHoursAddCalls, 1);
      expect(fb.lastExtraHoursAddDate, _isoDate(day));
      expect(fb.lastExtraHoursAddBody?['mode'], 'INTERVAL');
      final List<dynamic> sent =
          fb.lastExtraHoursAddBody?['intervals'] as List<dynamic>;
      expect(sent, hasLength(1));
      // 10:00 start + the 60-minute service = 11:00 (prefill, no edits).
      expect((sent.single as Map)['startTime'], startsWith('10:00'));
      expect((sent.single as Map)['endTime'], startsWith('11:00'));
      expect(fb.putOverrideCalls, 0, reason: 'never a plain override write');

      expect(find.byType(SlotTimeScreen), findsOneWidget);
      final Finder selectedChip = find.byWidgetPredicate(
        (Widget w) => w is SlotChip && w.selected,
      );
      expect(
        selectedChip,
        findsOneWidget,
        reason: 'the first slot >= the prefill start (10:00) is pre-selected',
      );
      expect(
        tester.widget<SlotChip>(selectedChip).time,
        '10:00',
        reason: 'the new hours opened exactly the 10:00 slot',
      );
      expect(
        fb.masterOwnSlotsDates,
        contains(_isoDate(day)),
        reason: 'the slots were refetched for the booked day after the save',
      );

      // The add-hours path shows no «Збережено» snack (it covered the CTA).
      expect(find.text(l10n.savedSnackbar), findsNothing);

      // ── confirm → submit → done ───────────────────────────────────────
      await tester.tap(find.byKey(const Key('booking-summary-cta')));
      await AppHarness.settle(tester);
      expect(find.byType(BookingConfirmScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('booking-confirm-submit-cta')));
      await AppHarness.settle(tester);

      expect(fb.createStaffBookingCalls, 1);
      expect(fb.lastStaffBookingRequestBody?['masterServiceIds'], <String>[
        'assign-1',
      ]);
      final DateTime startsAt = DateTime.parse(
        fb.lastStaffBookingRequestBody?['startsAt'] as String,
      );
      expect(
        kyivDayOf(startsAt),
        day,
        reason: 'the booking is on the day the hours were added to',
      );

      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('booking-success-visit-card')),
      );
      expect(find.byType(BookingSuccessScreen), findsOneWidget);
      expect(
        router.state.uri.toString(),
        isNot(RouteNames.bookingSlotsTime),
        reason: 'the chain moved on to the done screen',
      );
      expect(tester.takeException(), isNull);
    },
  );
}

String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
