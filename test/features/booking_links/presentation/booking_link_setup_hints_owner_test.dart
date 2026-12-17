// Phase 669 (D3) — the falsifiable gate: the master branch of
// `bookingLinkSetupHintsProvider` answers the SALON_OWNER's OWN MAS-02
// predicate (own schedule AND >= 1 own active service), never the salon-wide
// one.
//
// REAL providers end to end (`ownScheduleScopeProvider` is NOT overridden —
// it REFUSES SALON_OWNER, which is exactly what the gate probes); only the
// data sources are faked: the own master row, the effective-schedule window
// (an `OwnScheduleScope('')` fails closed like the real repository, a
// `salonMaster` scope reads the world) and the own service catalogue.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/services/data/master_service_catalog_provider.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_notification_repository.dart'
    show FixedRoleAuth;

class _OwnerProfile extends MasterProfile {
  @override
  Future<Master> build() async {
    ref.watch(authProvider.select(authUserIdOrNull));
    return const Master(
      id: 'm-owner',
      salonId: 'salon-a',
      firstName: 'Олена',
      lastName: 'Т',
      reviewCount: 0,
      type: MasterType.salonMaster,
    );
  }
}

class _FakeEffective extends EffectiveScheduleNotifier {
  _FakeEffective(this._working, {this.onlyMasterId});
  final bool _working;

  /// When set, ONLY this master has a working day; every other master (a
  /// colleague in the same salon) reads as `noSchedule`.
  final String? onlyMasterId;

  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async {
    // The real repository fails closed on an empty id.
    if (scope.masterId.isEmpty) throw const UnauthorizedFailure();
    final bool working =
        _working && (onlyMasterId == null || scope.masterId == onlyMasterId);
    return <EffectiveDay>[
      EffectiveDay(
        date: DateTime(2026, 6, 15),
        source: working ? EffectiveSource.template : EffectiveSource.noSchedule,
        intervals: working
            ? <WorkInterval>[
                WorkInterval(
                  start: const TimeOfDay(hour: 9, minute: 0),
                  end: const TimeOfDay(hour: 18, minute: 0),
                ),
              ]
            : const <WorkInterval>[],
      ),
    ];
  }
}

const MasterService _service = MasterService(
  id: 'ms-1',
  serviceDefId: 'sd-1',
  name: 'Манікюр',
  durationMinutes: 60,
);

Future<BookingLinkSetupHints> _hintsFor({
  required bool hasSchedule,
  required bool hasService,
  String? onlyMasterId,
}) async {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      authProvider.overrideWith(
        () => FixedRoleAuth(UserRole.salonOwner, salonId: 'salon-a'),
      ),
      masterProfileProvider.overrideWith(_OwnerProfile.new),
      effectiveScheduleProvider.overrideWith2(
        (_) => _FakeEffective(hasSchedule, onlyMasterId: onlyMasterId),
      ),
      masterServiceCatalogProvider.overrideWith(
        (ref) async => hasService ? <MasterService>[_service] : const [],
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(authProvider.future);
  final ProviderListenable<BookingLinkSetupHints> hints =
      bookingLinkSetupHintsProvider(BookingLinkKind.master, '', 'u1');
  // Keep it alive and let every source settle, re-reading until stable.
  container.listen(hints, (_, _) {});
  for (int i = 0; i < 6; i++) {
    await container.read(masterProfileProvider.future);
    await container.read(masterServiceCatalogProvider.future);
    await Future<void>.delayed(Duration.zero);
  }
  return container.read(hints);
}

void main() {
  test('owner: no own schedule + one own service -> {schedule}', () async {
    final BookingLinkSetupHints h = await _hintsFor(
      hasSchedule: false,
      hasService: true,
    );
    expect((h.schedule, h.services), (true, false));
  });

  test('owner: own schedule + zero own services -> {services}', () async {
    final BookingLinkSetupHints h = await _hintsFor(
      hasSchedule: true,
      hasService: false,
    );
    expect((h.schedule, h.services), (false, true));
  });

  test('owner: both set -> {}', () async {
    final BookingLinkSetupHints h = await _hintsFor(
      hasSchedule: true,
      hasService: true,
    );
    expect(h.isEmpty, isTrue);
  });

  test('owner: neither set -> {schedule, services}', () async {
    final BookingLinkSetupHints h = await _hintsFor(
      hasSchedule: false,
      hasService: false,
    );
    expect((h.schedule, h.services), (true, true));
  });

  // D3 — the verdict is the owner's OWN row, never a colleague's schedule in
  // the same salon (the salon-wide question the salon branch answers).
  test(
    'owner: only a colleague has a schedule -> {schedule} still flagged',
    () async {
      final BookingLinkSetupHints h = await _hintsFor(
        hasSchedule: true,
        hasService: true,
        onlyMasterId: 'm-colleague',
      );
      expect((h.schedule, h.services), (true, false));
    },
  );

  test('owner: only the owner\'s own row has a schedule -> {}', () async {
    final BookingLinkSetupHints h = await _hintsFor(
      hasSchedule: true,
      hasService: true,
      onlyMasterId: 'm-owner',
    );
    expect(h.isEmpty, isTrue);
  });
}
