// Phase 15.1 — WeeklySchedule AsyncNotifier.
//
// Loads and caches the authenticated master's weekly templates (each gap-filled
// to a dense 7-entry ISO week) via [ScheduleRepository.listWeeklySchedules].
// The Phase 15.3 weekly-template editor reads this provider and the calendar
// (15.6) depends on it transitively, so it is [keepAlive: true] — disposing and
// refetching on each navigation would waste bandwidth and flash a loader.
//
// [save] upserts a template atomically (create when [scheduleId] is null, PUT
// otherwise) then re-emits the freshly-loaded list. On success it ALSO
// invalidates every effective-schedule window (see [effectiveScheduleNotifier])
// so the calendar repaints against the new template. A failed save becomes an
// [AsyncError] and performs NO cache invalidation — the calendar keeps showing
// the last good schedule.

import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/errors/failures.dart';
import '../data/schedule_repository_provider.dart';
import '../domain/schedule_model.dart';
import '../domain/schedule_scope.dart';
import '../domain/weekly_schedule.dart';
import 'effective_schedule_notifier.dart';
import 'overrides_revision_provider.dart';
import 'salon_effective_schedule_notifier.dart';
import 'salon_schedule_keep_alive_lru.dart';
import 'schedule_range.dart';

part 'weekly_schedule_notifier.g.dart';

/// Loads and caches the weekly templates for [scope].
///
/// Generated provider name: `weeklyScheduleProvider` (a family — call
/// `weeklyScheduleProvider(scope)`; Phase 312 added [ScheduleScope] as the
/// parameter — was param-less, implicitly "me").
@Riverpod(keepAlive: true)
class WeeklyScheduleNotifier extends _$WeeklyScheduleNotifier {
  static const _tag = 'feature.schedule.weekly';

  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) {
    return ref.watch(scheduleRepositoryProvider(scope)).listWeeklySchedules();
  }

  /// Persists [schedule] (create when [scheduleId] is null, update otherwise),
  /// re-emits the reloaded template list, and invalidates the effective-schedule
  /// cache so the calendar repaints.
  ///
  /// Wraps the work in [AsyncValue.guard] so a thrown [Failure] becomes an
  /// [AsyncError] the screen can render — the notifier never leaks a raw
  /// exception. On failure the effective-schedule cache is left intact.
  Future<void> save(WeeklySchedule schedule, {String? scheduleId}) async {
    if (kDebugMode) {
      log(
        'save: ${scheduleId == null ? 'create' : 'update'} '
        'template scheduleId=$scheduleId',
        name: _tag,
        level: 800,
      );
    }
    state = const AsyncLoading<List<WeeklySchedule>>();
    final result = await AsyncValue.guard(() async {
      // Phase 15.7 — reject an EXPLICIT_TIMES *working* day that carries zero
      // (or misaligned) discrete times BEFORE the network call, so the typed
      // ValidationFailure path is identical whether the client or the backend
      // catches it. INTERVAL days are NOT newly gated here (their validation
      // stays in the editor / DayHours model, unchanged).
      _assertExplicitTimesDaysValid(schedule);
      final repo = ref.read(scheduleRepositoryProvider(scope));
      await repo.upsertWeeklySchedule(schedule, scheduleId: scheduleId);
      // Re-read the authoritative list so the cache reflects exactly what the
      // server now holds (a create may have closed a prior open-ended window).
      return repo.listWeeklySchedules();
    });
    state = result;
    if (result.hasValue) {
      // M584 / B581 — the template changed, so every resolved effective-schedule
      // window is stale (see [_invalidateEffectiveScheduleWindows]'s doc for why
      // this is no longer a bare family invalidate). The server also silently
      // replaces the overrides from max(validFrom, today) to validTo, so the
      // sweep bumps the overrides revision over the template's whole window
      // (open-ended → far future) and every live window refetches. Silent: no
      // snack/dialog.
      final ScheduleRange writtenRange = ScheduleRange.forTemplate(
        validFrom: schedule.validFrom,
        validTo: schedule.validTo,
      );
      _invalidateEffectiveScheduleWindows(bumpRevision: writtenRange);
      _invalidateSalonRosterWindows(writtenRange);
    }
  }

  /// Deletes the template identified by [scheduleId], re-emits the reloaded
  /// list, and invalidates the effective-schedule cache.
  Future<void> delete(String scheduleId) async {
    if (kDebugMode) {
      log('delete: scheduleId=$scheduleId', name: _tag, level: 800);
    }
    // M584 perf — the deleted template's range, read from the CURRENT list
    // before the delete, so the overrides revision can be bumped for it.
    final WeeklySchedule? deleted = _findTemplate(scheduleId);
    state = const AsyncLoading<List<WeeklySchedule>>();
    final result = await AsyncValue.guard(() async {
      final repo = ref.read(scheduleRepositoryProvider(scope));
      await repo.deleteWeeklySchedule(scheduleId);
      return repo.listWeeklySchedules();
    });
    state = result;
    if (result.hasValue) {
      final ScheduleRange? deletedRange = deleted == null
          ? null
          : ScheduleRange.forTemplate(
              validFrom: deleted.validFrom,
              validTo: deleted.validTo,
            );
      // A template delete changes server-side effective days; bump the
      // revision (same path as save) so a surviving EffectiveScheduleNotifier
      // does not short-circuit to stale `_lastDays`. Unknown template → no
      // range to bump, fall back to the bare sweep.
      _invalidateEffectiveScheduleWindows(bumpRevision: deletedRange);
      _invalidateSalonRosterWindows(deletedRange);
    }
  }

  /// The currently-loaded template with [scheduleId], or null when the list is
  /// not loaded / has no such row.
  WeeklySchedule? _findTemplate(String scheduleId) {
    final List<WeeklySchedule>? list = state.value;
    if (list == null) return null;
    for (final WeeklySchedule t in list) {
      if (t.id == scheduleId) return t;
    }
    return null;
  }

  /// M584 / SCH-56 — an open OWNER salon roster view
  /// (`salonEffectiveScheduleProvider(salonId, range)`) is salon-wide and has no
  /// per-master key to watch the revision on, so the template write refreshes it
  /// here. NARROW: only the live windows of THIS scope's salon (read from the
  /// bounded [SalonScheduleKeepAliveLru]) — never another salon, and never a
  /// window nothing has fetched. Only [SalonMasterScheduleScope] has a salon;
  /// an own-master scope touches nothing. When [written] is given, only windows
  /// overlapping it are refreshed (a null range — unknown deleted template —
  /// sweeps every live window of the salon).
  void _invalidateSalonRosterWindows([ScheduleRange? written]) {
    final ScheduleScope s = scope;
    if (s is! SalonMasterScheduleScope) return;
    final SalonScheduleKeepAliveLru lru = ref.read(
      salonScheduleKeepAliveLruProvider,
    );
    for (final SalonScheduleKey key in lru.pinnedKeys) {
      if (key.$1 != s.salonId) continue;
      if (written != null && !written.overlaps(key.$2)) continue;
      // cycle-safe: salonEffectiveScheduleProvider watches only the roster repository — no back-edge into this notifier.
      // keepalive-safe: _invalidateSalonRosterWindows — enumerates the LRU's live pinned keys of this salon only; invalidate on a pinned window re-fetches while it is listened to, else on next mount
      ref.invalidate(salonEffectiveScheduleProvider(key.$1, key.$2));
    }
  }

  /// FIX D (mobile-debugger, this track) — the ONE fan-out point for "the
  /// weekly template changed, every resolved `effectiveScheduleProvider`
  /// window is stale", called from BOTH [save] and [delete].
  ///
  /// Used to be a single bare `ref.invalidate(effectiveScheduleProvider)` —
  /// correct in scope (the template really does invalidate every window, so
  /// this can never become a per-range invalidate the way
  /// `booking_calendar_invalidation.dart`'s callers scope to
  /// `affectedDate`(s)) but exposed to the same `ProviderSubscription`-closed
  /// race that file's FIX A/B fix: `MasterScheduleScreen` re-keys its OWN
  /// `ref.watch(effectiveScheduleProvider(_range))` on local `_weekStart`/
  /// `_visibleMonth` state as the master pages weeks/months, so a range
  /// visited earlier this session and paged away from is
  /// pinned-but-unwatched (alive only via `EffectiveScheduleNotifier`'s own
  /// 5-minute `_pinForTtl()` TTL, zero listeners) — precisely the precondition
  /// `invalidateSelf()`'s queued disposal races a later `ref.watch` on. See
  /// `EffectiveScheduleRangeTracker`'s doc (`effective_schedule_notifier
  /// .dart`) for why enumerating the candidates (rather than scoping to one
  /// known range, as the booking fix does) is the correct generalisation
  /// here: `ScheduleRange` is open-ended, so there is no bounded LRU or fixed
  /// enum to fall back on — the tracker exists purely so this loop has a key
  /// set to gate-and-eager-read over, the exact same idiom
  /// `booking_calendar_invalidation.dart` uses.
  ///
  /// Every candidate key costs a `ref.exists` check regardless; only a key
  /// that WAS pinned pays for the eager `ref.read` — a key this session
  /// never visited (and so was never remembered by the tracker) is never
  /// even a candidate.
  ///
  /// Phase 312 — SCOPE-FILTERED: the tracker now enumerates keys across every
  /// [ScheduleScope] this session has ever viewed a calendar for (an
  /// owner/admin can view several different masters' schedules in one
  /// session), so a template edit for THIS notifier's own `scope` must only
  /// ever touch that same master's pinned windows — never eager-read a
  /// DIFFERENT viewed master's calendar just because it happens to share a
  /// [ScheduleRange].
  ///
  /// M584 perf P1 — [bumpRevision] (save only) folds the overrides-revision
  /// bump INTO this sweep so each live window is fetched exactly ONCE: the
  /// `wasPinned` snapshot is taken BEFORE the bump (a bump marks pinned-but-
  /// unwatched windows dirty, after which `ref.exists` can no longer tell), the
  /// bump then schedules the rebuild, and the invalidate + eager read below
  /// coalesce with it instead of rebuilding the in-flight instance a second
  /// time. (Bump-after-sweep, the original order, was reasoned to refetch twice;
  /// not reproducible by repository call count — Riverpod drops the superseded
  /// build — so this order is kept as the cheaper, pinned one.)
  void _invalidateEffectiveScheduleWindows({ScheduleRange? bumpRevision}) {
    final EffectiveScheduleRangeTracker tracker = ref.read(
      effectiveScheduleRangeTrackerProvider,
    );
    final List<(ScheduleScope, ScheduleRange)> keys =
        <(ScheduleScope, ScheduleRange)>[
          for (final key in tracker.liveKeys)
            if (key.$1 == scope) key,
        ];
    final List<bool> pinned = <bool>[
      for (final key in keys)
        ref.exists(effectiveScheduleProvider(key.$1, key.$2)),
    ];
    if (bumpRevision != null) {
      ref.read(overridesRevisionProvider(scope).notifier).bump(bumpRevision);
    }
    for (int i = 0; i < keys.length; i++) {
      final (ScheduleScope, ScheduleRange) key = keys[i];
      final bool wasPinned = pinned[i];
      // cycle-safe: effectiveScheduleProvider watches overridesProvider + scheduleRepositoryProvider, NOT weeklyScheduleProvider — no back-edge into this notifier, no cycle.
      // Scope-filtered above (phase 312) — only THIS notifier's own `scope`'s
      // pinned windows are ever reached here.
      // keepalive-safe: _invalidateEffectiveScheduleWindows — FIX D (ITEM 4), wasPinned-gated via WidgetRef.exists + EffectiveScheduleRangeTracker enumeration
      ref.invalidate(effectiveScheduleProvider(key.$1, key.$2));
      if (wasPinned) {
        ref.read(effectiveScheduleProvider(key.$1, key.$2));
      }
    }
  }

  /// Throws [ValidationFailure] if any EXPLICIT_TIMES day that is NOT a day-off
  /// has an empty / misaligned discrete-times list. A day-off (empty times)
  /// passes — "off" is valid in either mode. INTERVAL days are ignored here.
  void _assertExplicitTimesDaysValid(WeeklySchedule schedule) {
    for (final d in schedule.days) {
      if (d.mode != WeekdayMode.explicitTimes || d.isDayOff) continue;
      if (!discreteTimesValid(d.times)) {
        throw const ValidationFailure(fieldErrors: <String, String>{});
      }
    }
  }
}
