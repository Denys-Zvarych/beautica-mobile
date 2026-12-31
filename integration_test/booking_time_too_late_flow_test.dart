// Phase 780 (Step 2.7 Rule 3b) — the chosen time becomes too close while the
// client sits on the confirm page. The server refuses it with the plain 409;
// the app says so, and «back» leads to a fresh list with nothing selected.
//
// Clock: 15:00 Kyiv (kFixedNow), moved by the test. Free times 15:30 and
// 17:00. The fake server decides by the SAME 15 minute rule in both places:
// the slot list leaves a closer start out, and the create refuses it.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/data/appointment_repository.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/domain/appointment.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot_picker_args.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/create_appointment_request.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_confirm_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_success_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/slot_picker_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_summary_bar.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/slot_chip.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/pump_app.dart';
import 'support/app_harness.dart';

const Duration _kLead = Duration(minutes: 15);

const MasterService _kService = MasterService(
  id: 'pub-assign-1',
  serviceDefId: 'def-pub-assign-1',
  name: 'Манікюр з покриттям',
  durationMinutes: 30,
  priceMin: 500,
  priceDisplay: '500 ₴',
);

const Master _kMaster = Master(
  id: 'master-aaa',
  firstName: 'Софія',
  lastName: 'Бондар',
  city: 'Київ',
  street: 'вул. Хрещатик',
  buildingNo: '22',
  avgRating: 4.9,
  reviewCount: 120,
  type: MasterType.independentMaster,
);

/// The create path of the fake server: the 15 minute rule, nothing else.
class _LeadRuleAppointments implements AppointmentRepository {
  _LeadRuleAppointments(this.now);

  final DateTime Function() now;
  final List<CreateAppointmentRequest> requests = <CreateAppointmentRequest>[];
  int booked = 0;

  @override
  Future<Appointment> createAppointment(CreateAppointmentRequest req) async {
    requests.add(req);
    if (req.startAt.difference(now()) < _kLead) throw const ConflictFailure();
    booked++;
    final DateTime end = req.startAt.add(const Duration(minutes: 30));
    return Appointment(
      id: 'appt-1',
      status: BookingStatus.confirmed,
      masterId: req.masterId,
      masterFirstName: 'Софія',
      masterLastName: 'Бондар',
      masterType: 'INDEPENDENT_MASTER',
      startAt: req.startAt,
      endAt: end,
      totalDurationMinutes: 30,
      totalPrice: 500,
      items: const <AppointmentItem>[],
    );
  }

  @override
  Future<Appointment> getAppointment(String id) => throw UnimplementedError();

  @override
  Future<Appointment> rescheduleAppointmentItem(
    String appointmentId,
    String bookingId,
    DateTime newStartAt, {
    bool allowClientOverlap = false,
  }) => throw UnimplementedError();

  @override
  Future<void> completeAppointmentService(
    String appointmentId,
    String bookingId,
  ) => throw UnimplementedError();

  @override
  Future<void> declineAppointmentService(
    String appointmentId,
    String bookingId, {
    String? comment,
  }) => throw UnimplementedError();
}

Finder _chip(String time) =>
    find.byWidgetPredicate((Widget w) => w is SlotChip && w.time == time);

bool _ctaEnabled(WidgetTester tester) =>
    tester.widget<BookingSummaryBar>(find.byType(BookingSummaryBar)).enabled;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await AppHarness.settle(tester);
  await tester.tap(finder);
  await AppHarness.settle(tester);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  /// Client, the time step, 15:30 picked, on the confirm page.
  Future<
    (GoRouter, FakeBackend, _LeadRuleAppointments, void Function(Duration))
  >
  openConfirm(WidgetTester tester) async {
    DateTime now = kFixedNow; // 15:00 Kyiv.
    final FakeBackend fb = FakeBackend()
      ..currentRole = UserRole.client
      ..availableSlotUtcStarts = const <(int, int)>[(12, 30), (14, 0)]
      ..slotLeadTime = _kLead;
    final _LeadRuleAppointments repo = _LeadRuleAppointments(() => now);
    final GoRouter router = await AppHarness.boot(
      tester,
      fb,
      clock: () => now,
      extraOverrides: <Object>[
        appointmentRepositoryProvider.overrideWithValue(repo),
      ],
    );
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await AppHarness.settle(tester);

    unawaited(
      router.push(
        RouteNames.bookingSlots,
        extra: const BookingSlotPickerArgs(
          masterId: 'master-aaa',
          services: <MasterService>[_kService],
          master: _kMaster,
        ),
      ),
    );
    await AppHarness.settle(tester);
    await tester.tapCalendarDay(kyivToday(() => kFixedNow).day);
    await AppHarness.settle(tester);
    await _tap(tester, find.byKey(const Key('booking-summary-cta')));
    await _tap(tester, _chip('15:30'));
    await _tap(tester, find.byKey(const Key('booking-summary-cta')));
    expect(find.byType(BookingConfirmScreen), findsOneWidget);

    void advance(Duration by) {
      now = kFixedNow.add(by);
      fb.serverNow = now;
    }

    return (router, fb, repo, advance);
  }

  testWidgets('a time that became too close: message, stay, back to a fresh '
      'list without it, another time is booked', (tester) async {
    final (
      GoRouter router,
      FakeBackend fb,
      _LeadRuleAppointments repo,
      void Function(Duration) advance,
    ) = await openConfirm(
      tester,
    );
    final int listsBefore = fb.getMasterSlotsCalls;

    advance(const Duration(minutes: 15, seconds: 9)); // 15:15:09
    await _tap(tester, find.byKey(const Key('booking-confirm-submit-cta')));

    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(BookingConfirmScreen)),
    );
    // Visible without any scrolling by the test.
    expect(find.text(l10n.errConflict).hitTestable(), findsOneWidget);
    expect(
      tester
          .getRect(find.byKey(const Key('booking-confirm-submit-error')))
          .bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const Key('booking-confirm-submit-cta'))).top,
      ),
      reason: 'the whole box sits above the button',
    );
    expect(repo.booked, 0);

    router.pop();
    await AppHarness.settle(tester);
    expect(find.byType(SlotTimeScreen), findsOneWidget);
    expect(_chip('15:30'), findsNothing, reason: '15:30 gone');
    expect(_chip('17:00'), findsOneWidget);
    expect(_ctaEnabled(tester), isFalse, reason: 'nothing is selected');
    expect(fb.getMasterSlotsCalls, listsBefore + 1);

    await _tap(tester, _chip('17:00'));
    await _tap(tester, find.byKey(const Key('booking-summary-cta')));
    await _tap(tester, find.byKey(const Key('booking-confirm-submit-cta')));

    expect(find.byType(BookingSuccessScreen), findsOneWidget);
    expect(repo.booked, 1);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets(
    'exactly 15 minutes ahead is still booked',
    (tester) async {
      final (
        GoRouter _,
        FakeBackend _,
        _LeadRuleAppointments repo,
        void Function(Duration) advance,
      ) = await openConfirm(
        tester,
      );

      advance(const Duration(minutes: 15)); // 15:15:00
      await _tap(tester, find.byKey(const Key('booking-confirm-submit-cta')));

      expect(find.byType(BookingSuccessScreen), findsOneWidget);
      expect(repo.booked, 1);
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );
}
