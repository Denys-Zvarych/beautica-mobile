// Phase 258 — unit tests for the walk-in guest seed additions on the three
// freezed args classes that thread the CLIENT booking chain:
// `BookingSlotPickerArgs` -> `BookingConfirmArgs` -> `BookingSuccessArgs`.
//
// D3 of the phase doc: every new field is nullable-or-`false`, so no
// existing constructor invocation anywhere in `lib/`, `test/` or
// `integration_test/` gains an argument. This file pins the two directly
// testable halves of that promise:
//   1. the DEFAULT is `null`/`false` when the new fields are omitted;
//   2. two instances built the OLD way (new fields omitted on both) stay
//      `==` and share a `hashCode` — guards `slotPickerProvider` /
//      `workingDaysProvider` family keys against a silent cache split.
//
// The forwarding half (`SlotTimeScreen._confirm` carries `guest` /
// `hideMasterIdentity` onto the minted `BookingConfirmArgs`) is covered in
// `slot_picker_test.dart` (`should_forwardGuestAndHideFlag_when_
// slotTimeScreenConfirms` / `should_forwardNulls_when_clientPathConfirms`),
// not here — that needs a pumped widget tree, this file stays pure Dart.
//
// Pure Dart: no ProviderScope, no widget tree.

import 'package:beautica_mobile/features/booking/domain/booking_confirm_args.dart';
import 'package:beautica_mobile/features/booking/domain/booking_slot_picker_args.dart';
import 'package:beautica_mobile/features/booking/domain/booking_success_args.dart';
import 'package:beautica_mobile/features/booking/domain/create_master_booking_request.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/domain/working_days_query.dart';
import 'package:beautica_mobile/features/booking/presentation/add_hours_flow.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:flutter_test/flutter_test.dart';

const Master _kMaster = Master(
  id: 'master-1',
  firstName: 'Test',
  lastName: 'Master',
  avgRating: 0,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

const MasterService _kService = MasterService(
  id: 'svc-1',
  serviceDefId: 'def-1',
  name: 'Манікюр з покриттям',
  durationMinutes: 60,
  priceMin: 500,
  priceDisplay: '500 ₴',
  category: 'NAILS',
);

// future-date-ok: fixed args fixture, never compared against isPast/now — only threaded through equality/hashCode/default assertions.
final DateTime _kStartAt = DateTime.utc(2026, 7, 20, 10);

const WalkInGuest _kGuest = WalkInGuest(
  name: 'Іван',
  surname: 'Петренко',
  phone: '+380501234567',
);

void main() {
  group('BookingSlotPickerArgs — allowAddHours invariant (M559)', () {
    test('should_throw_when_allowAddHoursWithoutGuest', () {
      expect(
        () => BookingSlotPickerArgs(
          masterId: 'master-1',
          master: _kMaster,
          services: const <MasterService>[_kService],
          allowAddHours: true,
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('should_build_when_allowAddHoursWithGuest', () {
      const BookingSlotPickerArgs args = BookingSlotPickerArgs(
        masterId: 'master-1',
        master: _kMaster,
        services: <MasterService>[_kService],
        guest: _kGuest,
        allowAddHours: true,
      );
      expect(args.allowAddHours, isTrue);
    });
  });

  group('workingDaysQueryFor — optional serviceIds', () {
    test('should_beValueEqual_when_prebuiltIdsPassedOrDerived', () {
      const BookingSlotPickerArgs args = BookingSlotPickerArgs(
        masterId: 'master-1',
        master: _kMaster,
        services: <MasterService>[_kService],
      );
      final DateTime day = DateTime(2026, 8, 10);
      final WorkingDaysQuery derived = workingDaysQueryFor(args, day);
      final WorkingDaysQuery passed = workingDaysQueryFor(
        args,
        day,
        serviceIds: <String>[_kService.id],
      );
      expect(passed, derived);
      expect(passed.hashCode, derived.hashCode);
    });
  });

  group('addHoursScopeFor — role-driven scope (M559)', () {
    BookingSlotPickerArgs argsFor(String? salonId) => BookingSlotPickerArgs(
      masterId: 'master-1',
      master: _kMaster.copyWith(salonId: salonId),
      services: const <MasterService>[_kService],
      guest: _kGuest,
      allowAddHours: true,
    );

    test('should_useSalonMasterScope_when_ownerWithSalonId', () {
      expect(
        addHoursScopeFor(argsFor('salon-1'), role: UserRole.salonOwner),
        const ScheduleScope.salonMaster(
          salonId: 'salon-1',
          masterId: 'master-1',
        ),
      );
    });

    test('should_useOwnScope_when_independentMasterEvenWithSalonId', () {
      expect(
        addHoursScopeFor(argsFor('salon-1'), role: UserRole.independentMaster),
        const ScheduleScope.own(masterId: 'master-1'),
      );
    });

    test('should_useOwnScope_when_noSalonId', () {
      expect(
        addHoursScopeFor(argsFor(null), role: UserRole.salonOwner),
        const ScheduleScope.own(masterId: 'master-1'),
      );
    });

    test('should_fallBackToSalonId_when_roleUnsettled', () {
      expect(
        addHoursScopeFor(argsFor('salon-1')),
        const ScheduleScope.salonMaster(
          salonId: 'salon-1',
          masterId: 'master-1',
        ),
      );
    });
  });

  group('BookingSlotPickerArgs — walk-in seed defaults', () {
    test('should_defaultGuestToNull_when_slotPickerArgsBuiltWithoutIt', () {
      const BookingSlotPickerArgs args = BookingSlotPickerArgs(
        masterId: 'master-1',
        master: _kMaster,
        services: <MasterService>[_kService],
      );

      expect(args.guest, isNull);
      expect(args.hideMasterIdentity, isFalse);
    });

    test('should_stayValueEqual_when_newFieldsOmitted', () {
      const BookingSlotPickerArgs a = BookingSlotPickerArgs(
        masterId: 'master-1',
        master: _kMaster,
        services: <MasterService>[_kService],
      );
      const BookingSlotPickerArgs b = BookingSlotPickerArgs(
        masterId: 'master-1',
        master: _kMaster,
        services: <MasterService>[_kService],
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('guest is settable and does not disturb other fields', () {
      const BookingSlotPickerArgs args = BookingSlotPickerArgs(
        masterId: 'master-1',
        master: _kMaster,
        services: <MasterService>[_kService],
        guest: _kGuest,
        hideMasterIdentity: true,
      );

      expect(args.guest, _kGuest);
      expect(args.hideMasterIdentity, isTrue);
      expect(args.masterId, 'master-1');
    });
  });

  group('BookingConfirmArgs — walk-in seed defaults', () {
    test('defaults guest to null and hideMasterIdentity to false', () {
      final BookingConfirmArgs args = BookingConfirmArgs(
        masterId: 'master-1',
        master: _kMaster,
        services: const <MasterService>[_kService],
        startAt: _kStartAt,
        idempotencyKey: 'idem-1',
      );

      expect(args.guest, isNull);
      expect(args.hideMasterIdentity, isFalse);
    });

    test('two instances built the old way stay value-equal', () {
      BookingConfirmArgs build() => BookingConfirmArgs(
        masterId: 'master-1',
        master: _kMaster,
        services: const <MasterService>[_kService],
        startAt: _kStartAt,
        idempotencyKey: 'idem-1',
      );

      final BookingConfirmArgs a = build();
      final BookingConfirmArgs b = build();

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });

  group('BookingSuccessArgs — walk-in seed defaults', () {
    test('should_defaultIsWalkInToFalse_when_successArgsBuiltWithoutIt', () {
      final BookingSuccessArgs args = BookingSuccessArgs(
        master: _kMaster,
        services: const <MasterService>[_kService],
        startAt: _kStartAt,
      );

      expect(args.isWalkIn, isFalse);
    });

    test('two instances built the old way stay value-equal', () {
      BookingSuccessArgs build() => BookingSuccessArgs(
        master: _kMaster,
        services: const <MasterService>[_kService],
        startAt: _kStartAt,
      );

      final BookingSuccessArgs a = build();
      final BookingSuccessArgs b = build();

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('isWalkIn is settable independently of isReschedule', () {
      final BookingSuccessArgs args = BookingSuccessArgs(
        master: _kMaster,
        services: const <MasterService>[_kService],
        startAt: _kStartAt,
        isWalkIn: true,
      );

      expect(args.isWalkIn, isTrue);
      expect(args.isReschedule, isFalse);
    });
  });
}
