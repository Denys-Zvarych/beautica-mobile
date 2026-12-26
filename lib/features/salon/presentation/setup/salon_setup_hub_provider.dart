// Phase 669 (D4) — the ONE derived provider behind the SALON_OWNER setup hub.
//
// No server flag (SAL-57): every verdict is read from data the app already
// holds.
//   • Графік / Послуги — the MAS-02 readiness hints
//     (`bookingLinkSetupHintsProvider`, master kind), REUSED as-is: for a
//     SALON_OWNER they answer the owner's OWN predicate (D3, additive owner
//     path in the hints notifier) — never the salon-wide hints.
//   • Фото / Про салон / Команда — the salon management profile (logo, cover,
//     description, staff) and the salon invites; both OPTIONAL: bounded by
//     [salonSetupHubOptionalTimeout], a failure counts as «not done».
//
// Keyed by [userId] (account isolation, like the hints family it reads).
//
// Same contract as the master hub (663 R1 / 665 R14): the hints notifier reads
// a loading/errored source as «nothing missing», so the hub first AWAITS the
// very sources the hints read (own master row, readiness window, service
// catalogue), then watches the hints once. The own master row is read with
// `selectAsync`, never `.future` (`.future` re-enters the profile's resume
// bookkeeping and trips the Riverpod debug assert on resume — M665 R14).
// A required-source failure → `AsyncError`.
//
// The hub screen mounts this inside the owner's `serviceTargetProvider` scope
// (app_router `_SalonSetupHubRoute`), so `masterServiceCatalogProvider` here
// is the OWNER'S OWN catalogue (`GET /salons/{s}/masters/{m}/services`), not
// the INDEPENDENT_MASTER endpoint (which would 403).
//
// Result `null` = the owner has no primary salon (registration's POST /salons
// failed): the screen redirects to the salon home (D2).

import 'dart:developer';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';

import '../../../booking_links/domain/booking_link.dart';
import '../../../booking_links/presentation/booking_link_setup_hints_provider.dart';
import '../../../master/domain/master.dart';
import '../../../master/domain/setup_hub.dart';
import '../../../master/presentation/master_profile_notifier.dart';
import '../../../schedule/domain/schedule_scope.dart';
import '../../../schedule/domain/weekly_schedule.dart';
import '../../../schedule/presentation/effective_schedule_notifier.dart';
import '../../../schedule/presentation/weekly_schedule_notifier.dart';
import '../../../services/data/master_service_catalog_provider.dart';
import '../../../services/domain/master_service.dart';
import '../../application/my_salons_notifier.dart';
import '../../application/salon_invites_notifier.dart';
import '../../application/salon_management_profile_notifier.dart';
import '../../domain/salon.dart';
import '../../domain/primary_salon.dart';
import '../../domain/salon_setup_hub.dart';
import '../../domain/salon_staff_member.dart';

part 'salon_setup_hub_provider.g.dart';

const String _tag = 'feature.salon.setup_hub';

/// How long an OPTIONAL source (management profile, invites, weekly template)
/// may take before the hub gives up on it and treats the task as «not done».
@visibleForTesting
Duration salonSetupHubOptionalTimeout = const Duration(seconds: 3);

/// How long a REQUIRED source (salons, master row, catalogue, readiness) may
/// take before the hub fails with a retryable [NetworkFailure] instead of
/// spinning forever.
@visibleForTesting
Duration salonSetupHubRequiredTimeout = const Duration(seconds: 15);

/// Starts a budget clock and returns its «elapsed since start» reader. Tests
/// swap it for a virtual (`fakeAsync`) clock so the budget is deterministic.
@visibleForTesting
Duration Function() Function() salonSetupHubElapsedSource = () {
  final Stopwatch sw = Stopwatch()..start();
  return () => sw.elapsed;
};

/// One shared budget for the whole REQUIRED phase: each await gets what is LEFT
/// of [salonSetupHubRequiredTimeout], so the awaits that run one after another
/// can never add up (4 x 15 s) — the error shows within ONE budget.
final class _RequiredBudget {
  _RequiredBudget() : _elapsed = salonSetupHubElapsedSource();

  final Duration Function() _elapsed;

  /// Bounds [source]; a hang becomes the hub's error state (with retry).
  Future<T> call<T>(Future<T> source) {
    final Duration left = salonSetupHubRequiredTimeout - _elapsed();
    return source.timeout(
      left.isNegative ? Duration.zero : left,
      onTimeout: () =>
          throw const NetworkFailure(cause: 'required source timeout'),
    );
  }
}

@Riverpod(dependencies: [BookingLinkSetupHintsNotifier, masterServiceCatalog])
Future<SalonSetupHubState?> salonSetupHub(Ref ref, String userId) async {
  final _RequiredBudget required = _RequiredBudget();
  final List<Salon> salons = await required(
    ref.watch(mySalonsProvider.selectAsync((List<Salon> s) => s)),
  );
  if (!ref.mounted) return null;
  final Salon? salon = primarySalonOf(salons);
  if (salon == null) return null;

  // The catalogue does not depend on the master row: start it now. `..ignore()`
  // is upgrade insurance for the abandoned future's error (as the master hub).
  final Future<List<MasterService>> catalogFuture = ref.watch(
    masterServiceCatalogProvider.future,
  )..ignore();

  // `selectAsync`, NOT `.future` — see the header (M665 R14).
  final Master master = await required(
    ref.watch(masterProfileProvider.selectAsync((Master m) => m)),
  );
  if (!ref.mounted) return null;
  final String masterSalonId = master.salonId ?? '';
  if (masterSalonId.isEmpty) throw const NotFoundFailure();

  final ScheduleScope scope = ScheduleScope.salonMaster(
    salonId: masterSalonId,
    masterId: master.id,
  );
  final DateTime today = kyivToday(ref.watch(clockProvider));
  final Future<Object?> readinessFuture = ref.watch(
    effectiveScheduleProvider(scope, masterReadinessRange(today)).future,
  )..ignore();

  // OPTIONAL sources start now, in parallel with the required ones.
  final Future<SalonManagementProfileData?> profileFuture =
      _optional<SalonManagementProfileData?>(
        _tagged('profile'),
        () => ref.watch(salonManagementProfileProvider(salon.id).future),
        null,
      );
  final Future<int> invitesFuture = _optional<int>(
    _tagged('invites'),
    () async =>
        (await ref.watch(salonInvitesProvider(salon.id).future)).pending.length,
    0,
  );
  final Future<ScheduleSummary?> summaryFuture = _optional<ScheduleSummary?>(
    _tagged('weekly'),
    () async {
      final List<WeeklySchedule> templates = await ref.watch(
        weeklyScheduleProvider(scope).future,
      );
      final WeeklySchedule? picked = pickSummaryTemplate(templates, today);
      return picked == null ? null : summarizeSchedule(picked.days);
    },
    null,
  );

  // R1 (663): wait for the very sources the hints read BEFORE watching them —
  // the hints notifier reports a loading/failed source as «nothing missing»,
  // which would flash «bookable» on a cold hub. Hints are watched once, after.
  final List<MasterService> catalog = await required(catalogFuture);
  await required(readinessFuture);
  if (!ref.mounted) return null;

  final BookingLinkSetupHints hints = ref.watch(
    bookingLinkSetupHintsProvider(BookingLinkKind.master, '', userId),
  );

  final SalonManagementProfileData? profile = await profileFuture;
  final int pendingInvites = await invitesFuture;
  final ScheduleSummary? scheduleSummary = await summaryFuture;
  if (!ref.mounted) return null;

  final Salon fresh = profile?.$1 ?? salon;
  final int staffCount = profile == null
      ? 0
      : joinedStaffCount(profile.$2, userId);

  return SalonSetupHubState.derive(
    scheduleDone: !hints.schedule,
    servicesDone: !hints.services,
    hasLogo: _has(fresh.avatarUrl),
    hasCover: _has(fresh.coverImageUrl),
    ownerHasAvatar: _has(master.avatarUrl),
    ownerTitle: master.professionalTitle,
    description: fresh.description,
    staffCount: staffCount,
    pendingInvites: pendingInvites,
    schedule: scheduleSummary,
    services: summarizeServices(catalog),
    salonId: salon.id,
  );
}

/// Colleagues who joined the salon: the roster minus the owner's own row
/// (phase 672 — the hub's «Команда» card and the task page's «Уже в команді»
/// line count the same people).
int joinedStaffCount(List<SalonStaffMember> staff, String ownerUserId) => staff
    .where(
      (SalonStaffMember m) =>
          m.userId != ownerUserId && m.masterType != MasterType.salonOwner,
    )
    .length;

bool _has(String? url) => url != null && url.trim().isNotEmpty;

String _tagged(String source) => '$_tag.$source';

/// Runs an OPTIONAL source: any failure yields [fallback] ("not done").
Future<T> _optional<T>(
  String tag,
  Future<T> Function() read,
  T fallback,
) async {
  try {
    return await read().timeout(salonSetupHubOptionalTimeout);
  } on Object catch (e) {
    log('optional source failed: ${e.runtimeType}', name: tag, level: 900);
    return fallback;
  }
}
