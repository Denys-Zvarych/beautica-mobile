// Phase 663 (D2) — the ONE derived provider behind the setup hub.
//
// No server flag (MAS-49): every verdict is read from data the app already
// holds.
//   • Графік / Послуги — the MAS-02 readiness hints
//     (`bookingLinkSetupHintsProvider`), REUSED as-is, never re-implemented.
//   • Фото профілю / Про себе — the own master row (`GET /masters/me`).
//   • Портфоліо — the own portfolio list.
//
// Keyed by [userId] like the hints family it reads (account isolation: user
// B never sees user A's state).
//
// The hints notifier reads a loading/errored source as "nothing missing", so
// on its own it would flash «bookable» on a cold hub. The hub therefore first
// AWAITS the very same sources the hints read (own master row, readiness
// window, service catalogue — same provider keys, no extra fetch): a failure
// there is a REQUIRED-source failure → `AsyncError` (the screen shows the
// shared error + retry). Optional sources (portfolio, weekly template for the
// summary line) never block: a failure counts as «not done» / no summary.

import 'dart:developer';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';

import '../../../booking_links/domain/booking_link.dart';
import '../../../booking_links/presentation/booking_link_setup_hints_provider.dart';
import '../../../schedule/application/own_schedule_scope.dart';
import '../../../schedule/domain/schedule_scope.dart';
import '../../../schedule/domain/weekly_schedule.dart';
import '../../../schedule/presentation/effective_schedule_notifier.dart';
import '../../../schedule/presentation/weekly_schedule_notifier.dart';
import '../../../services/data/master_service_catalog_provider.dart';
import '../../../services/domain/master_service.dart';
import '../../domain/master.dart';
import '../../domain/setup_hub.dart';
import '../master_profile_notifier.dart';

part 'setup_hub_provider.g.dart';

const String _tag = 'feature.master.setup_hub';

/// How long an OPTIONAL source (portfolio, weekly template) may take before the
/// hub gives up on it and treats the task as «not done» (D2: optional never
/// blocks).
@visibleForTesting
Duration setupHubOptionalTimeout = const Duration(seconds: 3);

@Riverpod(dependencies: [BookingLinkSetupHintsNotifier, masterServiceCatalog])
Future<SetupHubState> setupHub(Ref ref, String userId) async {
  // The catalogue does not depend on the master row: start it now so it runs in
  // parallel with the master fetch. Both `..ignore()` calls (here and on the
  // readiness future) are upgrade insurance: riverpod 3.2.1 already ignores
  // these error futures internally (element.dart:121-128), so they are not
  // needed today; they keep an abandoned future's error from surfacing as
  // unhandled should a later riverpod stop doing so.
  final Future<List<MasterService>> catalogFuture = ref.watch(
    masterServiceCatalogProvider.future,
  )..ignore();

  // The own master row first: the readiness window is keyed on its id.
  // `selectAsync`, NOT `.future` (Phase 367 precedent:
  // salon/application/owner_own_profile_notifier.dart:123-130,
  // master/application/salon_master_own_profile_notifier.dart:109-122). A
  // `.future` watch re-entered `masterProfileProvider`'s resume bookkeeping and
  // tripped the Riverpod 3.2.1 debug assert `pausedActiveSubscriptionCount`
  // (element.dart:1086) when `/master/profile` resumes after a save;
  // `selectAsync` notifies only after the resume completes. Identity selector,
  // not `masterIgnoringAvatar`, because the hub reads `avatarUrl`.
  final Master master = await ref.watch(
    masterProfileProvider.selectAsync((Master m) => m),
  );
  if (!ref.mounted) return _empty;

  final ScheduleScope scope = ref.watch(ownScheduleScopeProvider);
  final DateTime today = kyivToday(ref.watch(clockProvider));
  final Future<Object?> readinessFuture = ref.watch(
    effectiveScheduleProvider(scope, masterReadinessRange(today)).future,
  )..ignore();
  // OPTIONAL sources start now, in parallel with the required ones, and are
  // joined after them; each is bounded by [setupHubOptionalTimeout].
  final Future<int> portfolioFuture = _optional<int>(
    _tagged('portfolio'),
    () async => (await ref.watch(
      portfolioProvider(PortfolioOwner.masterSelf(master.id)).future,
    )).length,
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

  // R1 (phase 663): wait for the very sources the hints read BEFORE watching
  // them. `BookingLinkSetupHintsNotifier` reports a loading/failed source as
  // «nothing missing» (booking_link_setup_hints_provider.dart:192-273), which
  // would flash «bookable» on a cold hub. Hints are watched once, afterwards.
  final List<MasterService> catalog = await catalogFuture;
  await readinessFuture;
  if (!ref.mounted) return _empty;

  // Same MAS-02 verdict the booking-link card shows (reused, never re-derived).
  final BookingLinkSetupHints hints = ref.watch(
    bookingLinkSetupHintsProvider(BookingLinkKind.master, '', userId),
  );

  final int portfolioCount = await portfolioFuture;
  final ScheduleSummary? scheduleSummary = await summaryFuture;
  if (!ref.mounted) return _empty;

  return SetupHubState.derive(
    scheduleDone: !hints.schedule,
    servicesDone: !hints.services,
    hasAvatar: master.avatarUrl != null,
    bio: master.bio,
    title: master.professionalTitle,
    portfolioCount: portfolioCount,
    scheduleSummary: scheduleSummary,
    servicesSummary: summarizeServices(catalog),
  );
}

/// Pull-to-refresh on the master home (phase 665 R11): re-reads every source
/// the setup card derives from, so a change made on another device or on the
/// server shows after the user's explicit "make it fresh" gesture.
///
/// Invalidates the readiness window (the same key the nav hints read), the
/// hints family (they keep a previous value, 663 D4), the own portfolio (when
/// [masterId] is known) and the hub itself. NOT `weeklyScheduleProvider` (only
/// feeds the hub's summary line; keepAlive, shared with the schedule screens)
/// and NOT the all-windows sweep (too wide).
void invalidateSetupHubSources(
  WidgetRef ref, {
  required String userId,
  String? masterId,
}) {
  refreshEffectiveScheduleWindow(
    ref,
    ref.read(ownScheduleScopeProvider),
    masterReadinessRange(kyivToday(ref.read(clockProvider))),
  );
  ref.invalidate(
    bookingLinkSetupHintsProvider(BookingLinkKind.master, '', userId),
  );
  if (masterId != null) {
    ref.invalidate(portfolioProvider(PortfolioOwner.masterSelf(masterId)));
  }
  ref.invalidate(setupHubProvider(userId));
}

/// The state handed back when the provider was disposed mid-build — never
/// observed (a disposed provider has no listeners).
final SetupHubState _empty = SetupHubState.derive(
  scheduleDone: false,
  servicesDone: false,
  hasAvatar: false,
  bio: null,
  title: null,
  portfolioCount: 0,
);

String _tagged(String source) => '$_tag.$source';

/// Runs an OPTIONAL source: any failure yields [fallback] ("not done"), so
/// optional data never blocks the hub (D2).
Future<T> _optional<T>(
  String tag,
  Future<T> Function() read,
  T fallback,
) async {
  try {
    return await read().timeout(setupHubOptionalTimeout);
  } on Object catch (e) {
    log('optional source failed: ${e.runtimeType}', name: tag, level: 900);
    return fallback;
  }
}
