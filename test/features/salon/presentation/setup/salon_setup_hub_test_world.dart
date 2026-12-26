// Phase 669 — shared fake "world" for the SALON_OWNER setup-hub provider,
// screen and golden tests.
//
// REAL providers end to end: the real `salonSetupHubProvider` and the real
// `bookingLinkSetupHintsProvider` (with the additive owner path, D3) over
// fakes for the data sources they read (my salons, own master row, effective
// schedule, weekly template, own service catalogue, salon management profile,
// salon invites). One mutable [SalonHubWorld] per user id.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_invites_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/invite_status.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_invite.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_schedule_notifier.dart';
import 'package:beautica_mobile/features/services/data/master_service_catalog_provider.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../helpers/clock_instant.dart';

/// What the "backend" says for ONE salon owner.
class SalonHubWorld {
  SalonHubWorld({
    this.hasSchedule = false,
    this.hasServices = false,
    this.logoUrl,
    this.coverUrl,
    this.ownerAvatarUrl,
    this.ownerTitle,
    this.description,
    this.staff = 0,
    this.pendingInvites = 0,
    this.hasSalon = true,
    this.servicePrice = 500,
    this.failProfile = false,
    this.failInvites = false,
    this.failWeekly = false,
    this.failCatalog = false,
    this.hangProfile = false,
    this.hangCatalog = false,
    this.hangSalons = false,
    this.salonsDelay,
  });

  bool hasSchedule;
  bool hasServices;
  String? logoUrl;
  String? coverUrl;
  String? ownerAvatarUrl;

  /// The owner's own professional title (master row).
  String? ownerTitle;
  String? description;

  /// Staff members OTHER than the owner (the owner row is always added).
  int staff;
  int pendingInvites;
  bool hasSalon;
  double servicePrice;

  /// The OPTIONAL salon management profile read fails / never completes.
  bool failProfile;
  bool failInvites;
  bool failWeekly;

  /// REQUIRED: the own service catalogue read fails / never completes.
  bool failCatalog;
  bool hangProfile;
  bool hangCatalog;
  bool hangSalons;

  /// The salons read answers only after this long (a slow, not hung, source).
  Duration? salonsDelay;

  /// How many times the own service catalogue was fetched (deterministic,
  /// unlike a provider build count).
  int catalogFetches = 0;

  /// While set, the next catalogue fetch waits on it (a slow refetch).
  Completer<void>? catalogGate;
}

/// The Kyiv "today" every salon-hub test pins.
final DateTime salonHubToday = DateTime(2026, 12, 15);

const String salonHubSalonId = 'salon-a';
String salonHubMasterId(String? userId) => 'm-${userId ?? ''}';

class _FakeMySalons extends MySalons {
  _FakeMySalons(this._worldOf);
  final SalonHubWorld Function(String userId) _worldOf;

  @override
  Future<List<Salon>> build() async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final SalonHubWorld w = _worldOf(userId);
    if (w.hangSalons) return Completer<List<Salon>>().future;
    if (w.salonsDelay != null) await Future<void>.delayed(w.salonsDelay!);
    if (!w.hasSalon) return const <Salon>[];
    return const <Salon>[
      Salon(id: salonHubSalonId, name: 'Studio Lumière', isPrimary: true),
    ];
  }
}

class _FakeProfile extends MasterProfile {
  _FakeProfile(this._worldOf);
  final SalonHubWorld Function(String userId) _worldOf;

  @override
  Future<Master> build() async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final SalonHubWorld w = _worldOf(userId);
    return Master(
      id: salonHubMasterId(userId),
      salonId: salonHubSalonId,
      firstName: 'Олена',
      lastName: 'Т',
      reviewCount: 0,
      type: MasterType.salonOwner,
      avatarUrl: w.ownerAvatarUrl,
      professionalTitle: w.ownerTitle,
    );
  }
}

class _FakeEffective extends EffectiveScheduleNotifier {
  _FakeEffective(this._worldOf);
  final SalonHubWorld Function(String userId) _worldOf;

  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    // The real repository fails closed on an empty id (an `own('')` scope).
    if (scope.masterId.isEmpty) throw const UnauthorizedFailure();
    final bool working = _worldOf(userId).hasSchedule;
    return <EffectiveDay>[
      EffectiveDay(
        date: salonHubToday,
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

class _FakeWeekly extends WeeklyScheduleNotifier {
  _FakeWeekly(this._worldOf);
  final SalonHubWorld Function(String userId) _worldOf;

  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final SalonHubWorld w = _worldOf(userId);
    if (w.failWeekly) throw const NetworkFailure();
    if (!w.hasSchedule) return const <WeeklySchedule>[];
    return <WeeklySchedule>[
      WeeklySchedule(
        validFrom: DateTime(2026),
        validTo: null,
        days: <TemplateDay>[
          for (int d = 1; d <= 7; d++)
            TemplateDay(
              dayOfWeek: d,
              label: 'd$d',
              intervals: d <= 5
                  ? <WorkInterval>[
                      WorkInterval(
                        start: const TimeOfDay(hour: 9, minute: 0),
                        end: const TimeOfDay(hour: 18, minute: 0),
                      ),
                    ]
                  : <WorkInterval>[],
            ),
        ],
      ),
    ];
  }
}

class _FakeManagement extends SalonManagementProfile {
  _FakeManagement(this._worldOf);
  final SalonHubWorld Function(String userId) _worldOf;

  @override
  Future<SalonManagementProfileData> build(String salonId) async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final SalonHubWorld w = _worldOf(userId);
    if (w.failProfile) throw const NetworkFailure();
    if (w.hangProfile) {
      return Completer<SalonManagementProfileData>().future;
    }
    return (
      Salon(
        id: salonId,
        name: 'Studio Lumière',
        description: w.description,
        avatarUrl: w.logoUrl,
        coverImageUrl: w.coverUrl,
        isPrimary: true,
      ),
      <SalonStaffMember>[
        // The owner is auto-enrolled as a master of their own salon.
        SalonStaffMember(
          userId: userId,
          masterId: salonHubMasterId(userId),
          role: SalonStaffRole.master,
          masterType: MasterType.salonOwner,
          firstName: 'Олена',
          lastName: 'Т',
        ),
        for (int i = 0; i < w.staff; i++)
          SalonStaffMember(
            userId: 'staff-$i',
            masterId: 'ms-$i',
            role: SalonStaffRole.master,
            masterType: MasterType.salonMaster,
            firstName: 'Майстер',
            lastName: '$i',
          ),
      ],
    );
  }
}

class _FakeInvites extends SalonInvites {
  _FakeInvites(this._worldOf);
  final SalonHubWorld Function(String userId) _worldOf;

  @override
  Future<SalonInvitesState> build(String salonId) async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final SalonHubWorld w = _worldOf(userId);
    if (w.failInvites) throw const NetworkFailure();
    final List<SalonInvite> pending = <SalonInvite>[
      for (int i = 0; i < w.pendingInvites; i++)
        SalonInvite(
          inviteId: 'inv-$i',
          recipientPhone: '+38050000000$i',
          role: SalonStaffRole.master,
          status: InviteStatus.pending,
          createdAt: DateTime(2026, 12, 15),
          expiresAt: DateTime(2026, 12, 17),
        ),
    ];
    return (
      invites: pending,
      pending: pending,
      truncated: false,
      cancelling: const <String>{},
      failed: const <String>{},
    );
  }
}

/// Overrides that put every source the salon hub reads under [worldOf].
/// `ownScheduleScopeProvider` is deliberately NOT overridden: the real one
/// refuses a SALON_OWNER, which is what the owner path must work around.
List<Object> salonHubWorldOverrides(
  SalonHubWorld Function(String userId) worldOf,
) => <Object>[
  clockProvider.overrideWithValue(() => asClockInstant(salonHubToday)),
  mySalonsProvider.overrideWith(() => _FakeMySalons(worldOf)),
  masterProfileProvider.overrideWith(() => _FakeProfile(worldOf)),
  effectiveScheduleProvider.overrideWith2((_) => _FakeEffective(worldOf)),
  weeklyScheduleProvider.overrideWith2((_) => _FakeWeekly(worldOf)),
  salonManagementProfileProvider.overrideWith2((_) => _FakeManagement(worldOf)),
  salonInvitesProvider.overrideWith2((_) => _FakeInvites(worldOf)),
  masterServiceCatalogProvider.overrideWith((Ref ref) async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final SalonHubWorld w = worldOf(userId);
    w.catalogFetches++;
    final Completer<void>? gate = w.catalogGate;
    if (gate != null) await gate.future;
    if (w.failCatalog) throw const NetworkFailure();
    if (w.hangCatalog) return Completer<List<MasterService>>().future;
    if (!w.hasServices) return const <MasterService>[];
    return <MasterService>[
      MasterService(
        id: 'ms-1',
        serviceDefId: 'sd-1',
        name: 'Манікюр',
        durationMinutes: 60,
        priceMin: w.servicePrice,
        priceDisplay: '${w.servicePrice.round()} ₴',
      ),
    ];
  }),
];
