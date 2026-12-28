// Phase 15.2 — Widget + golden tests for MasterScheduleScreen («Графік роботи»).
//
// Strategy (mobile-qa M1/M2/M3/M5 + Riverpod hygiene):
//   • The screen's only network surface is the `effectiveScheduleProvider`
//     family (an AsyncNotifier) and the role-derived `scheduleEditableProvider`.
//     Both are overridden with fakes inside a `ProviderScope` so NO network,
//     storage, or auth I/O runs. For the role cases we override the REAL
//     `authProvider` with a fixed `Authenticated` session so the genuine
//     capability resolver is exercised end-to-end.
//   • Finders use the source `Key`s (schedule-weekly-card, schedule-day-pencil,
//     schedule-add-hours, schedule-time-off, schedule-copy, no-schedule-banner,
//     no-schedule-add-hours, schedule-retry) — not localised strings.
//   • Goldens use the framework's `matchesGoldenFile` (golden_toolkit was
//     removed from the project; see pubspec note). A fixed device size +
//     disabled fonts keep them deterministic.
//
// Data is anchored on the device "today" (the screen selects today on mount and
// requests today's month), so each fake covers the visible week Mon→Sun with a
// known per-day source. Selecting a specific weekday taps the week strip.

import '../../free_hours/support/free_hours_fakes.dart';
import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_source.dart';
import 'dart:async';

import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_links_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/core/widgets/app_refresh_indicator.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/domain/booking_partition.dart';
import 'package:beautica_mobile/features/booking/domain/booking_sort.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:beautica_mobile/features/calendar/data/working_hours_repository.dart';
import 'package:beautica_mobile/features/calendar/data/working_hours_repository_provider.dart';
import 'package:beautica_mobile/features/calendar/domain/working_hours.dart';
import 'package:beautica_mobile/features/calendar/presentation/working_hours_screen.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/master_schedule_screen.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_editor_stubs.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_template_editor_screen.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository_provider.dart';
import 'package:beautica_mobile/features/schedule/presentation/widgets/schedule_widgets.dart';
import 'package:beautica_mobile/features/schedule/presentation/widgets/slot_colors.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/auth_redirect.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/velvet_bottom_nav_bar.dart';
import 'package:beautica_mobile/features/booking/data/time_block_providers.dart';
import 'package:beautica_mobile/features/booking/data/time_block_repository.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_add_chooser.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/time_block_sheet.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart' show kyivAddDays;

import '../../../helpers/bottom_bar_surface.dart';
import '../../../helpers/clock_instant.dart';
import '../../../helpers/no_pending_booking_actions.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/stub_bookings_day.dart';

// ───────────────────────────────────────────────────────────────────────────
// Date anchoring helpers — every fake is built relative to the device "today"
// so the screen's today-anchored month/week request resolves to known data.
// ───────────────────────────────────────────────────────────────────────────

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Fixed test "today" — injected into the screen via [MasterScheduleScreen.clock]
/// so the rendered calendar (and the date-sensitive goldens) are run-day
/// independent. Previously this read `DateTime.now()`, which made the goldens
/// flip every calendar day (the highlighted day + the date label moved), so the
/// suite passed its logic assertions but its goldens failed on any day other
/// than the one they were captured on. All fakes anchor on this date.
///
/// [_today] itself is a DATE TOKEN (see `lib/shared/time/kyiv_day.dart`), used
/// throughout this file for comparisons/labels/`validFrom` — never pass it
/// directly to a `clock:` param; use [asClockInstant] (test/helpers/
/// clock_instant.dart) for that instead.
final DateTime _today = _dateOnly(DateTime(2026, 6, 13));
DateTime _mondayOf(DateTime d) =>
    _dateOnly(d).subtract(Duration(days: d.weekday - 1));
final DateTime _weekStart = _mondayOf(_today);

WorkInterval _interval(int sh, int sm, int eh, int em) => WorkInterval(
  start: TimeOfDay(hour: sh, minute: sm),
  end: TimeOfDay(hour: eh, minute: em),
);

EffectiveDay _working(DateTime date) => EffectiveDay(
  date: _dateOnly(date),
  source: EffectiveSource.template,
  intervals: <WorkInterval>[_interval(9, 0, 13, 0), _interval(14, 0, 18, 0)],
);

EffectiveDay _dayOff(DateTime date) => EffectiveDay(
  date: _dateOnly(date),
  source: EffectiveSource.overrideDayOff,
  intervals: const <WorkInterval>[],
);

EffectiveDay _custom(DateTime date) => EffectiveDay(
  date: _dateOnly(date),
  source: EffectiveSource.overrideCustom,
  intervals: <WorkInterval>[_interval(10, 0, 15, 0)],
);

EffectiveDay _noSchedule(DateTime date) => EffectiveDay(
  date: _dateOnly(date),
  source: EffectiveSource.noSchedule,
  intervals: const <WorkInterval>[],
);

/// A solid 09:00–18:00 template working day for [date] (Mon/Wed recurring days).
EffectiveDay _templateWorking(DateTime date) => EffectiveDay(
  date: _dateOnly(date),
  source: EffectiveSource.template,
  intervals: <WorkInterval>[_interval(9, 0, 18, 0)],
);

/// Phase 15.9 — an EXPLICIT_TIMES working day for [date]: NO continuous
/// [intervals] (the wire response for a discrete day returns an empty
/// intervals list), only the discrete start [times]. `isExplicitTimes` is
/// derived from the non-empty `times`, so this is the exact projection the
/// calendar reads to choose the discrete-chip body over the interval grid.
/// The default times (09:00 · 13:00 · 15:00) match the phase-doc example so
/// the keyed chip finders are stable.
EffectiveDay _discrete(
  DateTime date, {
  EffectiveSource source = EffectiveSource.template,
  List<TimeOfDay>? times,
}) => EffectiveDay(
  date: _dateOnly(date),
  source: source,
  intervals: const <WorkInterval>[],
  times:
      times ??
      const <TimeOfDay>[
        TimeOfDay(hour: 9, minute: 0),
        TimeOfDay(hour: 13, minute: 0),
        TimeOfDay(hour: 15, minute: 0),
      ],
);

/// `HH:MM` zero-padded — mirrors `_DiscreteTimesView._fmt` so chip keys built
/// in the test (`schedule-discrete-chip-HH:MM`) match the rendered keys.
String _hhmm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:'
    '${t.minute.toString().padLeft(2, '0')}';

/// The single-date Friday override under test, resolved exactly as the backend
/// would resolve a `ScheduleOverride.custom(start: friday, end: friday)`: a
/// CUSTOM_HOURS [EffectiveDay] carrying the override's intervals. Built FROM a
/// real single-date override so the fixture is honest — the same projection the
/// screen's `_DayIndex`/`_templatePattern` consumes (mobile-qa: keep mocks
/// honest so the test would FAIL against the old month-aggregate behaviour).
EffectiveDay _fridayOverrideDay(DateTime friday) {
  final ScheduleOverride override = ScheduleOverride.custom(
    start: _dateOnly(friday),
    end: _dateOnly(friday),
    intervals: <WorkInterval>[_interval(10, 0, 16, 0)],
  );
  return EffectiveDay(
    date: _dateOnly(override.start),
    source: EffectiveSource.overrideCustom,
    intervals: override.intervals
        .map((WorkInterval w) => w.clone())
        .toList(growable: false),
  );
}

/// Three consecutive weeks (previous, current, next) of a recurring Mon+Wed
/// template, PLUS a one-off Friday override that exists ONLY in the current week
/// (`_weekStart + 4`). Every other Friday — including the previous/next week's —
/// is left out (resolves to NO_SCHEDULE via `_DayIndex`), so only the displayed
/// week's pills light Friday. Returned as the family-wide effective list (the
/// screen rebuilds its date-keyed `_DayIndex` from whatever range it reads, and
/// every relevant date is present here).
List<EffectiveDay> _monWedTemplateWithThisWeekFriday() {
  final List<EffectiveDay> out = <EffectiveDay>[];
  // weekOffset -1 (prev), 0 (current), +1 (next).
  for (final int weekOffset in <int>[-1, 0, 1]) {
    final DateTime weekMonday = _weekStart.add(Duration(days: weekOffset * 7));
    // ISO Monday = +0, Wednesday = +2 → recurring template working days.
    out.add(_templateWorking(weekMonday));
    out.add(_templateWorking(weekMonday.add(const Duration(days: 2))));
  }
  // The one-off Friday override — current week ONLY (`_weekStart + 4`).
  out.add(_fridayOverrideDay(_weekStart.add(const Duration(days: 4))));
  return out;
}

/// A full Monday→Sunday week of resolved days for the current visible week,
/// with [today] resolving to [todayDay] and the other six days [filler].
List<EffectiveDay> _weekWith({
  required EffectiveDay Function(DateTime) todayDay,
  required EffectiveDay Function(DateTime) filler,
}) {
  return <EffectiveDay>[
    for (int i = 0; i < 7; i++)
      if (_dateOnly(_weekStart.add(Duration(days: i))) == _today)
        todayDay(_today)
      else
        filler(_weekStart.add(Duration(days: i))),
  ];
}

// ───────────────────────────────────────────────────────────────────────────
// Fake EffectiveSchedule notifiers (family override → applies to every range).
// ───────────────────────────────────────────────────────────────────────────

class _DataSchedule extends EffectiveScheduleNotifier {
  _DataSchedule(this._days);
  final List<EffectiveDay> _days;
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async => _days;
}

/// RANGE-AWARE fake for the month-boundary spillover regression.
///
/// Unlike [_DataSchedule] (which ignores `range` and returns the same list for
/// every family key), this fake serves an [EffectiveDay] for a date ONLY when
/// that date falls inside the [range] the screen actually requested — exactly
/// like the real repository, which can only return what it was asked to fetch.
/// A working day is produced for every Monday and Tuesday in range; every other
/// in-range date is NO_SCHEDULE. Dates OUTSIDE the requested range are simply
/// absent from the result, so the screen's `_DayIndex.lookup` falls back to a
/// NO_SCHEDULE day for them — the precise failure mode of the bug.
///
/// This is what makes the regression honest: under the OLD
/// `ScheduleRange.month(_visibleMonth)` key, a week straddling a boundary fetched
/// only the majority month, so the previous-month spillover Monday/Tuesday were
/// out of range → rendered day-off. Under the union range they are in range →
/// rendered working. [observedRanges] records every key the family was built
/// with so the test can assert the union `from` reaches the spillover days.
class _PerWeekdayRangeSchedule extends EffectiveScheduleNotifier {
  /// Every [ScheduleRange] the screen has keyed this family on (one per visible
  /// month+week view). Shared across instances via the static sink so the test
  /// can inspect the range AFTER navigation regardless of which family instance
  /// served the final view.
  static final List<ScheduleRange> observedRanges = <ScheduleRange>[];

  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async {
    observedRanges.add(range);
    final List<EffectiveDay> out = <EffectiveDay>[];
    DateTime cursor = _dateOnly(range.from);
    final DateTime end = _dateOnly(range.to);
    while (!cursor.isAfter(end)) {
      // ISO Monday = 1, Tuesday = 2 → recurring template working days.
      if (cursor.weekday == DateTime.monday ||
          cursor.weekday == DateTime.tuesday) {
        out.add(_templateWorking(cursor));
      } else {
        out.add(_noSchedule(cursor));
      }
      // DST-safe: `+24h` then truncate never advances on a fall-back day.
      cursor = kyivAddDays(cursor, 1);
    }
    return out;
  }
}

/// Loading-window fake for the week-step flash regression. Resolves the FIRST
/// observed range (the initial visible month+week) with weekday-aware template
/// data, but PARKS every subsequent distinct range on a [Completer] the test
/// controls. This holds the post-step `AsyncLoading` window open across an
/// intermediate `pump()` — exactly the in-flight frame the existing
/// `pumpAndSettle`-based week-step test fast-forwards past, where the
/// re-anchored selection's coverage is genuinely unknown and the pre-fix code
/// flashed the NO_SCHEDULE day-off banner. Mon/Tue are working days (matching
/// `_PerWeekdayRangeSchedule`), so the column the test selects re-anchors onto a
/// working weekday once the parked range eventually resolves.
class _PendingNewRangeSchedule extends EffectiveScheduleNotifier {
  // `effectiveScheduleProvider` is a FAMILY: each distinct range key builds its
  // OWN notifier instance. The pending state must therefore be STATIC (shared
  // across instances, like `_PerWeekdayRangeSchedule.observedRanges`) so the
  // test can resolve the parked range regardless of which instance owns it.
  static ScheduleRange? _initialRange;
  static ScheduleRange? _pendingRange;
  static Completer<List<EffectiveDay>>? _pending;

  /// Resets the shared state — call in `setUp`/`addTearDown` so the static
  /// fields never leak across tests (mobile-qa M1: no shared mutable state).
  static void reset() {
    _initialRange = null;
    _pendingRange = null;
    _pending = null;
  }

  static List<EffectiveDay> _resolveDays(ScheduleRange range) {
    final List<EffectiveDay> out = <EffectiveDay>[];
    DateTime cursor = _dateOnly(range.from);
    final DateTime end = _dateOnly(range.to);
    while (!cursor.isAfter(end)) {
      if (cursor.weekday == DateTime.monday ||
          cursor.weekday == DateTime.tuesday) {
        out.add(_templateWorking(cursor));
      } else {
        out.add(_noSchedule(cursor));
      }
      // DST-safe: `+24h` then truncate never advances on a fall-back day.
      cursor = kyivAddDays(cursor, 1);
    }
    return out;
  }

  /// Completes the parked new-range future with weekday-aware data for that
  /// range, so the in-flight reload settles onto fresh content.
  static void resolvePending() {
    final Completer<List<EffectiveDay>>? c = _pending;
    final ScheduleRange? r = _pendingRange;
    if (c != null && r != null && !c.isCompleted) {
      c.complete(_resolveDays(r));
    }
  }

  @override
  Future<List<EffectiveDay>> build(ScheduleScope scope, ScheduleRange range) {
    _initialRange ??= range;
    if (range == _initialRange) {
      return Future<List<EffectiveDay>>.value(_resolveDays(range));
    }
    // First distinct new range → park it on the controllable Completer. Any
    // further range (multi-step navigation) maps to the same pending future, so
    // the window stays open until the test explicitly resolves it.
    _pendingRange = range;
    _pending ??= Completer<List<EffectiveDay>>();
    return _pending!.future;
  }
}

class _LoadingSchedule extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(ScheduleScope scope, ScheduleRange range) {
    return Completer<List<EffectiveDay>>().future; // never completes
  }
}

class _ErrorSchedule extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async => throw Exception('boom');
}

/// Month-change fake for the loading-flash regression: resolves [_days] for the
/// INITIAL visible month's range key and never completes for any OTHER range.
///
/// The screen keys `effectiveScheduleProvider` on `ScheduleRange.month(visible)`
/// and steps `visible` by one month when the `>` arrow is tapped. A single
/// family fake branching on `range` therefore reproduces exactly what happens in
/// production: the current month resolves (and is cached into `_lastDays`),
/// while the next month's freshly-keyed instance sits in `AsyncLoading` with
/// `value == null`. This is the precise condition that used to trip the
/// full-screen spinner gate (`days == null`) before the cache fix.
class _MonthAwareSchedule extends EffectiveScheduleNotifier {
  _MonthAwareSchedule(this._initialMonth, this._days);

  /// The range key the INITIAL visible month resolves to (today's month).
  final ScheduleRange _initialMonth;
  final List<EffectiveDay> _days;

  @override
  Future<List<EffectiveDay>> build(ScheduleScope scope, ScheduleRange range) {
    if (range == _initialMonth) return Future<List<EffectiveDay>>.value(_days);
    // Any other month (e.g. after tapping `>`) stays loading forever.
    return Completer<List<EffectiveDay>>().future;
  }
}

// ───────────────────────────────────────────────────────────────────────────
// Stateful fake ScheduleRepository — drives the REAL notifiers end-to-end.
//
// The jump-to-changed-day + show-changes-immediately fix lives in
// `_openDayOverride` + the `_lastDaysRange` guard in `_body`, and only fires
// when the GENUINE `OverridesNotifier` + `EffectiveScheduleNotifier` run (the
// override save → `ref.invalidate(effectiveScheduleProvider)` → same-range
// refetch chain). Overriding the notifiers with static fakes would short the
// very wiring under test, so these tests override ONLY
// `scheduleRepositoryProvider` and let the real providers resolve against this
// mutable repo. `putOverride` mutates the per-date effective data (adds an
// interior pause), so the post-save refetch returns the FRESH override — the
// exact condition the stale `_lastDays` snapshot used to mask.
// ───────────────────────────────────────────────────────────────────────────
class _StatefulFakeScheduleRepository implements ScheduleRepository {
  // M559 — the add-hours write is never exercised by this fake.
  @override
  Future<EffectiveDay> addExtraHours(
    DateTime date, {
    required bool explicitTimes,
    List<WorkInterval> intervals = const <WorkInterval>[],
    List<TimeOfDay> times = const <TimeOfDay>[],
  }) => throw UnimplementedError('addExtraHours');

  _StatefulFakeScheduleRepository(this._effective);

  /// date-only → the effective day the calendar reads. Mutated by [putOverride]
  /// / [clearOverride].
  final Map<DateTime, EffectiveDay> _effective;

  int putCount = 0;

  @override
  Future<List<EffectiveDay>> effectiveSchedule(
    DateTime from,
    DateTime to,
  ) async {
    final List<EffectiveDay> out = <EffectiveDay>[];
    DateTime cursor = _dateOnly(from);
    final DateTime end = _dateOnly(to);
    while (!cursor.isAfter(end)) {
      out.add(_effective[cursor] ?? _noSchedule(cursor));
      // DST-safe: `+24h` then truncate never advances on a fall-back day.
      cursor = kyivAddDays(cursor, 1);
    }
    return out;
  }

  @override
  Future<List<ScheduleOverride>> listOverrides(
    DateTime from,
    DateTime to,
  ) async => const <ScheduleOverride>[];

  @override
  Future<ScheduleOverride> putOverride(
    ScheduleOverride override, {
    bool cancelOverlapping = false,
  }) async {
    putCount++;
    final DateTime key = _dateOnly(override.start);
    // Reflect the saved override in the effective data so the next
    // `effectiveSchedule` read (after the provider invalidation) is FRESH.
    _effective[key] = EffectiveDay(
      date: key,
      source: EffectiveSource.overrideCustom,
      intervals: override.intervals
          .map((WorkInterval w) => w.clone())
          .toList(growable: false),
    );
    return override;
  }

  @override
  Future<void> clearOverride(
    DateTime date, {
    bool cancelOverlapping = false,
  }) async {
    _effective.remove(_dateOnly(date));
  }

  @override
  Future<OverrideConflictCheck> previewClearConflicts(DateTime date) async =>
      const OverrideConflictCheck(
        conflicts: <OverrideConflict>[],
        totalCount: 0,
        truncated: false,
        scanTruncated: false,
      );

  @override
  Future<OverrideConflictCheck> previewConflicts(ScheduleOverride span) async =>
      const OverrideConflictCheck(
        conflicts: <OverrideConflict>[],
        totalCount: 0,
        truncated: false,
        scanTruncated: false,
      );

  // ── Unused by these tests (weekly template path) ──────────────────────────
  @override
  Future<List<WeeklySchedule>> listWeeklySchedules() async => <WeeklySchedule>[
    _template(),
  ];

  @override
  Future<WeeklySchedule> upsertWeeklySchedule(
    WeeklySchedule schedule, {
    String? scheduleId,
  }) async => schedule;

  @override
  Future<void> deleteWeeklySchedule(String scheduleId) async {}
}

// ───────────────────────────────────────────────────────────────────────────
// _CountingRangeScheduleRepository — drives the BOUNDED-CACHE (keepAlive TTL)
// revisit regression. Serves weekday-aware template data for any requested
// range (Mon/Tue working, every other day NO_SCHEDULE — matching
// `_PerWeekdayRangeSchedule`) AND counts how many times `effectiveSchedule` /
// `listOverrides` were fetched per range-`from` date.
//
// The caching feature under test keeps a successfully-fetched range pinned via
// `ref.keepAlive()` for a 5-min TTL, so paging away from a month and BACK within
// the TTL must serve the cached data WITHOUT a second repository fetch and
// WITHOUT re-entering loading. Once the TTL elapses while the range is unwatched
// the keepAlive link closes and a revisit re-fetches. These counters let the
// test prove both halves: count stays 1 on a within-TTL revisit (cache hit),
// then grows after the TTL elapses (cache released — the bound is real, not a
// permanent leak). Only `scheduleRepositoryProvider` is overridden, so the
// GENUINE OverridesNotifier + EffectiveScheduleNotifier (with their keepAlive
// timers) run end-to-end — overriding the notifiers would short the very cache
// wiring under test.
// ───────────────────────────────────────────────────────────────────────────
class _CountingRangeScheduleRepository implements ScheduleRepository {
  // M559 — the add-hours write is never exercised by this fake.
  @override
  Future<EffectiveDay> addExtraHours(
    DateTime date, {
    required bool explicitTimes,
    List<WorkInterval> intervals = const <WorkInterval>[],
    List<TimeOfDay> times = const <TimeOfDay>[],
  }) => throw UnimplementedError('addExtraHours');

  /// effective-schedule fetch count keyed by the range's `from` (date-only).
  final Map<DateTime, int> effectiveFetchByFrom = <DateTime, int>{};

  int effectiveFetchCountFor(DateTime from) =>
      effectiveFetchByFrom[_dateOnly(from)] ?? 0;

  @override
  Future<List<EffectiveDay>> effectiveSchedule(
    DateTime from,
    DateTime to,
  ) async {
    final DateTime key = _dateOnly(from);
    effectiveFetchByFrom[key] = (effectiveFetchByFrom[key] ?? 0) + 1;
    final List<EffectiveDay> out = <EffectiveDay>[];
    DateTime cursor = _dateOnly(from);
    final DateTime end = _dateOnly(to);
    while (!cursor.isAfter(end)) {
      if (cursor.weekday == DateTime.monday ||
          cursor.weekday == DateTime.tuesday) {
        out.add(_templateWorking(cursor));
      } else {
        out.add(_noSchedule(cursor));
      }
      // DST-safe: `+24h` then truncate never advances on a fall-back day.
      cursor = kyivAddDays(cursor, 1);
    }
    return out;
  }

  @override
  Future<List<ScheduleOverride>> listOverrides(
    DateTime from,
    DateTime to,
  ) async => const <ScheduleOverride>[];

  // ── Unused by the cache revisit test ───────────────────────────────────────
  @override
  Future<ScheduleOverride> putOverride(
    ScheduleOverride override, {
    bool cancelOverlapping = false,
  }) async => override;

  @override
  Future<void> clearOverride(
    DateTime date, {
    bool cancelOverlapping = false,
  }) async {}

  @override
  Future<OverrideConflictCheck> previewClearConflicts(DateTime date) async =>
      const OverrideConflictCheck(
        conflicts: <OverrideConflict>[],
        totalCount: 0,
        truncated: false,
        scanTruncated: false,
      );

  @override
  Future<OverrideConflictCheck> previewConflicts(ScheduleOverride span) async =>
      const OverrideConflictCheck(
        conflicts: <OverrideConflict>[],
        totalCount: 0,
        truncated: false,
        scanTruncated: false,
      );

  @override
  Future<List<WeeklySchedule>> listWeeklySchedules() async => <WeeklySchedule>[
    _template(),
  ];

  @override
  Future<WeeklySchedule> upsertWeeklySchedule(
    WeeklySchedule schedule, {
    String? scheduleId,
  }) async => schedule;

  @override
  Future<void> deleteWeeklySchedule(String scheduleId) async {}
}

// ───────────────────────────────────────────────────────────────────────────
// _CompleterScheduleRepository — drives the SEAMLESS-RETENTION + READ-AFTER-WRITE
// regression tests (the exact on-device bug the previous green tests were blind
// to).
//
// Unlike `_StatefulFakeScheduleRepository` (synchronous zero-latency
// read-your-writes that hid the in-flight window), this fake:
//   • serves a fixed PRE-SAVE effective day until a put lands;
//   • after the put, the next `effectiveSchedule` read does NOT resolve
//     immediately — it parks on a [Completer] the TEST controls, so the post-save
//     reload is observably IN FLIGHT across an intermediate `pump()`. The test
//     asserts what the screen renders DURING that window (the exact frame the
//     seamless-retained pre-save value used to leak through), then completes the
//     Completer and asserts the FRESH composition lands.
//   • the post-save read returns the new composition ONLY because `putOverride`
//     flipped `_saved` — i.e. the effective fetch reflects the write strictly
//     after it persisted. This proves the screen issued a GENUINE refetch driven
//     by the reactive `overridesProvider` watch (read-after-write coherence),
//     not a `copyWithPrevious`-retained snapshot.
//
// `listOverrides` returns a list whose IDENTITY changes after the put so the
// `overridesProvider` reload genuinely emits a new value (driving the reactive
// `effectiveScheduleProvider` rebuild even though the screen never reads the
// override list's contents directly).
// ───────────────────────────────────────────────────────────────────────────
class _CompleterScheduleRepository implements ScheduleRepository {
  // M559 — the add-hours write is never exercised by this fake.
  @override
  Future<EffectiveDay> addExtraHours(
    DateTime date, {
    required bool explicitTimes,
    List<WorkInterval> intervals = const <WorkInterval>[],
    List<TimeOfDay> times = const <TimeOfDay>[],
  }) => throw UnimplementedError('addExtraHours');

  _CompleterScheduleRepository({
    required this.targetDate,
    required this.preSave,
    required this.postSave,
  });

  /// The date the test edits (and the only date whose composition changes).
  final DateTime targetDate;

  /// The effective day served for [targetDate] BEFORE any put (solid working).
  final EffectiveDay preSave;

  /// The effective day served for [targetDate] AFTER the put resolves (a day
  /// with an interior pause — the freshly-saved override).
  final EffectiveDay postSave;

  bool _saved = false;
  int putCount = 0;
  int effectiveFetchCount = 0;

  /// The bounds of the most recent effective fetch — captured so the test can
  /// complete the parked refetch with a composition over the SAME window the
  /// screen requested (today's month).
  DateTime _rangeFrom = _today;
  DateTime _rangeTo = _today;

  /// Set on the FIRST post-save effective fetch; the test completes it to let
  /// the in-flight reload resolve. Until then that fetch is parked (the
  /// observable in-flight window).
  Completer<List<EffectiveDay>>? pendingPostSaveFetch;

  EffectiveDay _dayFor(DateTime date) {
    if (_dateOnly(date) == _dateOnly(targetDate)) {
      return _saved ? postSave : preSave;
    }
    return _solidWorking(date);
  }

  List<EffectiveDay> _composeRange(DateTime from, DateTime to) {
    final List<EffectiveDay> out = <EffectiveDay>[];
    DateTime cursor = _dateOnly(from);
    final DateTime end = _dateOnly(to);
    while (!cursor.isAfter(end)) {
      out.add(_dayFor(cursor));
      // DST-safe: `+24h` then truncate never advances on a fall-back day.
      cursor = kyivAddDays(cursor, 1);
    }
    return out;
  }

  @override
  Future<List<EffectiveDay>> effectiveSchedule(
    DateTime from,
    DateTime to,
  ) async {
    effectiveFetchCount++;
    _rangeFrom = _dateOnly(from);
    _rangeTo = _dateOnly(to);
    if (_saved && pendingPostSaveFetch == null) {
      // First post-save fetch: park it so the reload is observably in flight.
      pendingPostSaveFetch = Completer<List<EffectiveDay>>();
      return pendingPostSaveFetch!.future;
    }
    return _composeRange(from, to);
  }

  @override
  Future<List<ScheduleOverride>> listOverrides(
    DateTime from,
    DateTime to,
  ) async {
    // A fresh-identity list each call so the post-put reload genuinely emits a
    // new value (driving the reactive effective-schedule rebuild).
    if (!_saved) return const <ScheduleOverride>[];
    return <ScheduleOverride>[
      ScheduleOverride.custom(
        start: _dateOnly(targetDate),
        end: _dateOnly(targetDate),
        intervals: postSave.intervals
            .map((WorkInterval w) => w.clone())
            .toList(growable: false),
      ),
    ];
  }

  @override
  Future<ScheduleOverride> putOverride(
    ScheduleOverride override, {
    bool cancelOverlapping = false,
  }) async {
    putCount++;
    _saved = true;
    return override;
  }

  @override
  Future<void> clearOverride(
    DateTime date, {
    bool cancelOverlapping = false,
  }) async {
    _saved = false;
  }

  @override
  Future<OverrideConflictCheck> previewClearConflicts(DateTime date) async =>
      const OverrideConflictCheck(
        conflicts: <OverrideConflict>[],
        totalCount: 0,
        truncated: false,
        scanTruncated: false,
      );

  @override
  Future<OverrideConflictCheck> previewConflicts(ScheduleOverride span) async =>
      const OverrideConflictCheck(
        conflicts: <OverrideConflict>[],
        totalCount: 0,
        truncated: false,
        scanTruncated: false,
      );

  @override
  Future<List<WeeklySchedule>> listWeeklySchedules() async => <WeeklySchedule>[
    _template(),
  ];

  @override
  Future<WeeklySchedule> upsertWeeklySchedule(
    WeeklySchedule schedule, {
    String? scheduleId,
  }) async => schedule;

  @override
  Future<void> deleteWeeklySchedule(String scheduleId) async {}
}

// ───────────────────────────────────────────────────────────────────────────
// Fake WeeklySchedule notifier — the global "has any schedule" signal that
// gates the focused empty state. Every full-layout case must stub this
// NON-EMPTY so the screen renders the calendar (not the empty state).
// ───────────────────────────────────────────────────────────────────────────

/// One non-empty template (all seven ISO days closed is fine — its mere
/// presence means "the master HAS a schedule", so the full layout renders).
WeeklySchedule _template() => WeeklySchedule(
  validFrom: _today,
  validTo: null,
  days: <TemplateDay>[
    for (int dow = 1; dow <= 7; dow++)
      TemplateDay(
        dayOfWeek: dow,
        label: 'd$dow',
        intervals: <WorkInterval>[_interval(9, 0, 18, 0)],
      ),
  ],
);

class _WeeklyData extends WeeklyScheduleNotifier {
  _WeeklyData(this._templates);
  final List<WeeklySchedule> _templates;
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async => _templates;
}

/// Phase 312 (D8) — the SALON_OWNER edit-affordances test's membership
/// fixtures: `scheduleEditable`'s owner arm reads `mySalonsProvider` (fact 1
/// — does the caller manage the viewed scope's salon) and
/// `salonManagementProfileProvider` (fact 2 — is the viewed master actually
/// on that salon's roster, scanned by `masterId`).
class _SettledMySalonsOwning extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[
    Salon(id: 'salon-owner-test', name: 'Test Salon'),
  ];
}

class _SettledSalonRosterWithMaster extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async => (
    const Salon(id: 'salon-owner-test', name: 'Test Salon'),
    const <SalonStaffMember>[
      SalonStaffMember(
        userId: 'user-for-msst-test-master',
        masterId: 'msst-test-master',
        role: SalonStaffRole.master,
        firstName: 'Майстер',
        lastName: 'Тестовий',
      ),
    ],
  );
}

/// Never-completing weekly signal — used to assert the empty-state verdict is
/// deferred until BOTH sources resolve (no premature empty state flash).
class _LoadingWeekly extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) {
    return Completer<List<WeeklySchedule>>().future; // never completes
  }
}

/// Erroring weekly signal — used to assert weekly-error precedence over the
/// empty-state verdict (the second error branch in `_body`).
class _ErrorWeekly extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async =>
      throw Exception('weekly boom');
}

// ───────────────────────────────────────────────────────────────────────────
// Auth session fixtures for the role-gating cases.
// ───────────────────────────────────────────────────────────────────────────

class _FixedAuth extends AuthNotifier {
  _FixedAuth(this._role);
  final UserRole _role;
  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(id: 'u1', email: 'm@b.c', role: _role),
    accessToken: 'tkn',
  );
}

// ───────────────────────────────────────────────────────────────────────────
// Fake WorkingHoursRepository — the CTA destination (the REAL WorkingHoursScreen
// at RouteNames.workingHours) watches `workingHoursProvider`, which builds from
// `workingHoursRepositoryProvider.list()`. We override the repository with this
// fake so navigating to the destination resolves a full 7-day week with NO
// network / storage I/O (mobile-qa M1 isolation). It is included in EVERY pump's
// override set so any test that happens to push the editor stays hermetic.
// ───────────────────────────────────────────────────────────────────────────
class _FakeWorkingHoursRepository implements WorkingHoursRepository {
  @override
  Future<List<WorkingHours>> list() async => <WorkingHours>[
    for (int dow = 1; dow <= 7; dow++)
      WorkingHours(
        dayOfWeek: dow,
        startTime: '09:00:00',
        endTime: '18:00:00',
        isActive: dow <= 5,
      ),
  ];

  @override
  Future<List<WorkingHours>> replaceAll(List<WorkingHours> hours) async =>
      hours;
}

/// Bridges the test [ProviderContainer] to a [Listenable] so the redirect-bearing
/// router re-evaluates [authRedirect] whenever the auth session changes — the
/// same wiring the production [appRouter] uses (mirrors navigation_links_test).
class _ContainerListenable extends ChangeNotifier {
  _ContainerListenable(ProviderContainer container) {
    container.listen<AsyncValue<AuthSession>>(
      authProvider,
      (_, _) => notifyListeners(),
    );
  }
}

// ───────────────────────────────────────────────────────────────────────────
// Harness — pumps the screen inside a GoRouter that wires the PRODUCTION
// `authRedirect` guard (so a CTA pointing at the wrong screen is caught by the
// real auth matrix, not silently honoured). Phase 15.5: the weekly-template CTA
// now lands on the REAL `WeeklyTemplateEditorScreen` at
// RouteNames.scheduleWeeklyEditor (`/schedule/weekly`) — it graduated from the
// `WeeklyTemplateEditorStubScreen` exactly like `/done` graduated to DoneScreen.
// The legacy `/master/working-hours` editor (WorkingHoursScreen) is deprecated
// and is NO LONGER a CTA destination; its route is kept here only so the auth
// matrix stays exercised. The per-date and propagate stub routes remain (the
// day-pencil / copy affordances still target them).
// ───────────────────────────────────────────────────────────────────────────

List<RouteBase> _routes() => <RouteBase>[
  GoRoute(
    path: RouteNames.masterSchedule,
    builder: (context, state) =>
        MasterScheduleScreen(clock: () => asClockInstant(_today)),
  ),
  // The REAL weekly-template editor the CTA now routes to (Phase 15.5).
  // It reads `weeklyScheduleProvider` (overridden per-test) and saves via
  // `WeeklyScheduleNotifier`, so navigating here stays hermetic.
  GoRoute(
    path: RouteNames.scheduleWeeklyEditor,
    builder: (context, state) =>
        WeeklyTemplateEditorScreen(clock: () => asClockInstant(_today)),
  ),
  // Deprecated legacy editor — kept routable so the auth guard stays exercised,
  // but it is no longer a CTA destination.
  GoRoute(
    path: RouteNames.workingHours,
    builder: (context, state) => const WorkingHoursScreen(),
  ),
  GoRoute(
    path: RouteNames.scheduleDayOverride,
    builder: (context, state) => const PerDateOverrideStubScreen(),
  ),
  // Phase 15.5: `RouteNames.schedulePropagate` (`/schedule/copy`) now lands on
  // the real `WeeklyTemplateEditorScreen` (which opens the ApplyScheduleSheet),
  // so the retired `SchedulePropagateStubScreen` is no longer wired here.
  GoRoute(
    path: RouteNames.schedulePropagate,
    builder: (context, state) =>
        WeeklyTemplateEditorScreen(clock: () => asClockInstant(_today)),
  ),
  GoRoute(
    path: RouteNames.masterProfile,
    builder: (context, state) =>
        const Scaffold(key: Key('master-profile-stub')),
  ),
  // Phase 309 — the SALON_MASTER read-only landing, reusing this same
  // MasterScheduleScreen (see route_names.dart's [RouteNames
  // .salonMasterSchedule] doc). Registered here too so the back-fallback
  // tests (Phase 309 D4) can pump this screen at its OWN `/staff/schedule`
  // location, mirroring production's second GoRoute registration.
  GoRoute(
    path: RouteNames.salonMasterSchedule,
    builder: (context, state) =>
        MasterScheduleScreen(clock: () => asClockInstant(_today)),
  ),
  // Phase 309 D4 — the SALON_MASTER role-home stub, distinct from the
  // INDEPENDENT_MASTER master-profile-stub above so a back-fallback test can
  // tell the two apart.
  GoRoute(
    path: RouteNames.salonMasterProfile,
    builder: (context, state) => const Scaffold(key: Key('staff-profile-stub')),
  ),
  GoRoute(
    path: RouteNames.home,
    builder: (context, state) => const Scaffold(key: Key('home-stub')),
  ),
  GoRoute(
    path: RouteNames.login,
    builder: (context, state) => const Scaffold(key: Key('login-stub')),
  ),
];

/// A redirect-free router (used by the non-navigation render/golden/state cases
/// where the auth guard is irrelevant and would only add a settle hop).
GoRouter _router() =>
    GoRouter(initialLocation: RouteNames.masterSchedule, routes: _routes());

/// A router that wires the PRODUCTION [authRedirect] over [container]'s
/// [authProvider]. Used by the CTA-navigation tests so a CTA aimed at the wrong
/// screen (e.g. a non-`/master/*` dead stub, or a screen the role can't reach)
/// is rejected by the real guard — the exact gap that let BUG #1 ship.
///
/// [initialLocation] defaults to [RouteNames.masterSchedule] (every existing
/// call site's behaviour, unchanged) — the Phase 309 D4 back-fallback tests
/// pass [RouteNames.salonMasterSchedule] instead, so a SALON_MASTER session
/// starts on ITS OWN schedule route with an empty navigator stack (`canPop ==
/// false`), matching production.
///
/// [redirectLog], when given, records every `state.matchedLocation` the
/// `redirect:` callback is asked to resolve (Phase 309 D4 proof: a SINGLE
/// entry after a back-fallback tap means no intermediate hop through the
/// wrong role-home literal before the guard corrects it).
GoRouter _redirectRouter(
  ProviderContainer container, {
  String initialLocation = RouteNames.masterSchedule,
  List<String>? redirectLog,
}) => GoRouter(
  initialLocation: initialLocation,
  refreshListenable: _ContainerListenable(container),
  redirect: (context, state) {
    redirectLog?.add(state.matchedLocation);
    return authRedirect(container.read(authProvider), state);
  },
  routes: _routes(),
);

Future<void> _pump(
  WidgetTester tester, {
  required List<Object> overrides,
  List<Booking> bookings = const <Booking>[],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: beauticaProviderRetry,
      overrides: <Object>[
        ...overrides,
        // The master nav's setup-hint dots (2026-10-30) are covered by
        // `velvet_bottom_nav_bar_setup_hints_test.dart`; pinned off here so this
        // screen suite never reaches the real schedule/catalogue APIs through them.
        masterNavSetupHintsProvider.overrideWithValue(
          BookingLinkSetupHints.none,
        ),
        kNoPendingBookingActionsOverride,
        _fakeWorkingHours(),
        _noFreeHoursEntry(),
        _noBookings(bookings),
        stubBookedDaysOverride(bookings),
      ].cast(),
      child: MaterialApp.router(
        routerConfig: _router(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Phase 608 — the free-hours share icon is hidden (no bookable link), so this
/// suite never reaches the real booking-links API through its visibility
/// provider. The icon itself is covered by its own group at the end of the file.
Object _noFreeHoursEntry() => freeHoursEntryVisibleProvider.overrideWith(
  (Ref ref, ScheduleScope? _) => false,
);

/// The working-hours repository override (CTA destination isolation). Typed as
/// [Object] to mirror the existing override lists (which `.cast()` to the
/// Riverpod `Override` type at the `overrides:` boundary).
Object _fakeWorkingHours() => workingHoursRepositoryProvider.overrideWithValue(
  _FakeWorkingHoursRepository(),
);

/// Booked-slots overlay (2026-10-30) — the screen now watches
/// `bookingsDayProvider` for the selected day. Every pump in this file
/// overrides it so no test ever touches real Dio; [bookings] (default none)
/// is what EVERY day's query resolves to.
Object _noBookings([List<Booking> bookings = const <Booking>[]]) =>
    stubBookingsDayOverride(bookings);

/// Counts the two day-fetch endpoints the overlay can reach; every day is
/// empty. Anything else is unimplemented ([Fake] throws).
class _CountingBookingRepository extends Fake implements BookingRepository {
  /// [rows] (default none) is the day's booking table. The salon endpoint
  /// narrows it by its `masterId` param exactly as the real server does (all
  /// rows when absent); `/bookings/me` serves it unfiltered.
  _CountingBookingRepository([this.rows = const <Booking>[]]);

  final List<Booking> rows;
  int salonFetches = 0;
  int myFetches = 0;
  String? lastSalonMasterId;
  Set<BookingStatus>? lastMyStatuses;

  static const PageResponse<Booking> _empty = PageResponse<Booking>(
    items: <Booking>[],
    page: 0,
    totalPages: 0,
    totalElements: 0,
  );

  @override
  Future<PageResponse<Booking>> getSalonBookings({
    required String salonId,
    DateTime? from,
    DateTime? to,
    String? masterId,
    Iterable<BookingStatus>? statuses,
    BookingPartition? partition,
    required int page,
    int size = kBookingsPageSize,
    BookingSort? sort,
    CancelToken? cancelToken,
  }) async {
    salonFetches++;
    lastSalonMasterId = masterId;
    final List<Booking> narrowed = <Booking>[
      for (final Booking b in rows)
        if (masterId == null || b.masterId == masterId) b,
    ];
    if (narrowed.isEmpty) return _empty;
    return PageResponse<Booking>(
      items: narrowed,
      page: 0,
      totalPages: 1,
      totalElements: narrowed.length,
    );
  }

  @override
  Future<PageResponse<Booking>> getMyBookings({
    required Iterable<BookingStatus> statuses,
    required int page,
    int size = kBookingsPageSize,
    BookingSort? sort,
    Iterable<String>? serviceIds,
    DateTime? from,
    DateTime? to,
    BookingPartition? partition,
    CancelToken? cancelToken,
    bool asMaster = false,
  }) async {
    myFetches++;
    lastMyStatuses = statuses.toSet();
    if (rows.isEmpty) return _empty;
    return PageResponse<Booking>(
      items: rows,
      page: 0,
      totalPages: 1,
      totalElements: rows.length,
    );
  }
}

/// A 30-min [status] booking for [masterId] starting at [kyivHour]:00 Kyiv on
/// `_today` (2026-06-13, summer UTC+3 → `kyivHour - 3` UTC).
Booking _dayBooking(
  String id, {
  required String masterId,
  required int kyivHour,
  BookingStatus status = BookingStatus.confirmed,
  int kyivMinute = 0,
  int durationMinutes = 30,
}) {
  final DateTime start = DateTime.utc(
    _today.year,
    _today.month,
    _today.day,
    kyivHour - 3,
    kyivMinute,
  );
  return Booking(
    id: id,
    masterId: masterId,
    masterFirstName: 'Оля',
    masterLastName: 'Коваль',
    masterType: 'SALON_MASTER',
    serviceId: 'svc-1',
    serviceName: 'Манікюр',
    durationMinutes: durationMinutes,
    price: 500,
    startAt: start,
    endAt: start.add(Duration(minutes: durationMinutes)),
    status: status,
    canReview: false,
  );
}

/// M584 rev. 2 — a `/bookings/me` double that holds the fetch pending
/// ([gate]) or fails it ([error]) so the loading / error renders can be pinned.
class _HeldBookingRepository extends _CountingBookingRepository {
  _HeldBookingRepository({this.gate, this.error});

  final Completer<void>? gate;
  final Object? error;

  @override
  Future<PageResponse<Booking>> getMyBookings({
    required Iterable<BookingStatus> statuses,
    required int page,
    int size = kBookingsPageSize,
    BookingSort? sort,
    Iterable<String>? serviceIds,
    DateTime? from,
    DateTime? to,
    BookingPartition? partition,
    CancelToken? cancelToken,
    bool asMaster = false,
  }) async {
    myFetches++;
    final Object? failure = error;
    if (failure != null) throw failure;
    await gate?.future;
    return const PageResponse<Booking>(
      items: <Booking>[],
      page: 0,
      totalPages: 0,
      totalElements: 0,
    );
  }
}

/// The start times of every booked [SlotChip] on screen, in grid order.
List<TimeOfDay> _bookedChipTimes(WidgetTester tester) => tester
    .widgetList<SlotChip>(find.byType(SlotChip))
    .where((SlotChip c) => c.cell.state == SlotState.booked)
    .map((SlotChip c) => c.cell.time)
    .toList();

/// Pumps the screen on a working week with the REAL `bookingsDayProvider`
/// over [repo] (no `_StubBookingsDay`), so the overlay's query → repository
/// wiring is what is under test. [scope] null → the own scope
/// (`ownScheduleScopeProvider` forced to `msst-test-master`).
Future<void> _pumpWithBookingRepo(
  WidgetTester tester, {
  required _CountingBookingRepository repo,
  required UserRole role,
  ScheduleScope? scope,
  EffectiveDay Function(DateTime) todayDay = _working,
  // Additive (M584 rev. 2): day-of-month numbers of OTHER days in the visible
  // week that resolve to a day off instead of the working filler.
  Set<int> offDays = const <int>{},
}) async {
  final days = _weekWith(
    todayDay: todayDay,
    filler: (DateTime d) => offDays.contains(d.day) ? _dayOff(d) : _working(d),
  );
  final GoRouter router = GoRouter(
    initialLocation: '/s',
    routes: <RouteBase>[
      GoRoute(
        path: '/s',
        builder: (context, state) => MasterScheduleScreen(
          clock: () => asClockInstant(_today),
          scope: scope,
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      retry: beauticaProviderRetry,
      overrides: <Object>[
        authProvider.overrideWith(() => _FixedAuth(role)),
        ownScheduleScopeProvider.overrideWithValue(
          const ScheduleScope.own(masterId: 'msst-test-master'),
        ),
        effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
        weeklyScheduleProvider.overrideWith2(
          (_) => _WeeklyData(<WeeklySchedule>[_template()]),
        ),
        mySalonsProvider.overrideWith(_SettledMySalonsOwning.new),
        salonManagementProfileProvider.overrideWith2(
          (_) => _SettledSalonRosterWithMaster(),
        ),
        _fakeWorkingHours(),
        _noFreeHoursEntry(),
        bookingRepositoryProvider.overrideWithValue(repo),
      ].cast(),
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Pumps the schedule screen inside the REDIRECT-bearing router, wired over a
/// fresh [ProviderContainer] seeded with [overrides] (which must include an
/// `authProvider` override so the guard resolves a settled session). Returns the
/// container so the caller can `addTearDown(container.dispose)`. Used by the
/// CTA-navigation tests to prove the destination is reached THROUGH the
/// production auth/role guard.
Future<ProviderContainer> _pumpGuarded(
  WidgetTester tester, {
  required List<Object> overrides,
  String initialLocation = RouteNames.masterSchedule,
  List<String>? redirectLog,
}) async {
  final container = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: <Object>[
      ...overrides,
      // The master nav's setup-hint dots (2026-10-30) are covered by
      // `velvet_bottom_nav_bar_setup_hints_test.dart`; pinned off here so this
      // screen suite never reaches the real schedule/catalogue APIs through them.
      masterNavSetupHintsProvider.overrideWithValue(BookingLinkSetupHints.none),
      _fakeWorkingHours(),
      _noFreeHoursEntry(),
      _noBookings(),
      stubBookedDaysOverride(),
    ].cast(),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: _redirectRouter(
          container,
          initialLocation: initialLocation,
          redirectLog: redirectLog,
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Editable-by-default overrides: an INDEPENDENT_MASTER session + a data
/// notifier returning [days] + a NON-EMPTY weekly template (so the full
/// calendar renders, not the focused empty state).
List<Object> _editableData(List<EffectiveDay> days) => <Object>[
  authProvider.overrideWith(() => _FixedAuth(UserRole.independentMaster)),
  // Phase 312 — additive `scope` on MasterScheduleScreen defaults to null,
  // resolving through `ownScheduleScopeProvider`, which (for
  // INDEPENDENT_MASTER/SALON_MASTER) watches the REAL `masterProfileProvider`.
  // Forced here so no test in this file ever touches real Dio; the exact
  // masterId is irrelevant — every `effectiveScheduleProvider`/
  // `weeklyScheduleProvider` fake below ignores its scope argument.
  ownScheduleScopeProvider.overrideWithValue(
    const ScheduleScope.own(masterId: 'msst-test-master'),
  ),
  effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
  weeklyScheduleProvider.overrideWith2(
    (_) => _WeeklyData(<WeeklySchedule>[_template()]),
  ),
];

/// Role + schedule overrides with an explicit weekly-template list. Used by the
/// role-gating and empty-state cases that need to control the "has any
/// schedule" signal independently of the effective-range data.
List<Object> _withWeekly(
  UserRole role,
  List<EffectiveDay> days,
  List<WeeklySchedule> templates,
) => <Object>[
  authProvider.overrideWith(() => _FixedAuth(role)),
  ownScheduleScopeProvider.overrideWithValue(
    const ScheduleScope.own(masterId: 'msst-test-master'),
  ),
  effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
  weeklyScheduleProvider.overrideWith2((_) => _WeeklyData(templates)),
];

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(MasterScheduleScreen)));

/// Taps the week-strip cell for [date] (selecting it). The strip renders the
/// day number; the cell is found via its localised day-number text inside the
/// WeekStripDay semantics. We tap by the visible day number text within the
/// strip row.
Future<void> _selectStripDay(WidgetTester tester, int dayNumber) async {
  // The strip shows the day-of-month number; tap it to select that date.
  // i18n-finder-ok: Arabic-numeral day-of-month digits, locale-invariant.
  final Finder dayText = find.text('$dayNumber');
  await tester.tap(dayText.first);
  await tester.pumpAndSettle();
}

/// Resolves the [WeekStripDay] cell for [dayNumber] in the visible week strip.
/// Each cell renders its day-of-month number, so we match the WeekStripDay whose
/// `day` equals [dayNumber] (robust against locale changes — keyed on the int,
/// not on any localised string).
WeekStripDay _stripCellForDay(WidgetTester tester, int dayNumber) {
  final Iterable<WeekStripDay> cells = tester
      .widgetList<WeekStripDay>(find.byType(WeekStripDay))
      .where((WeekStripDay c) => c.day == dayNumber);
  expect(
    cells,
    hasLength(1),
    reason: 'expected exactly one WeekStripDay for day $dayNumber',
  );
  return cells.first;
}

/// Resolves the under-number dot color for the strip cell of [dayNumber]. The
/// dot is the lone 5x5 circular [Container] inside that cell's subtree (the
/// 38px disc is an [AnimatedContainer], so it is excluded by type). Returns the
/// dot's [BoxDecoration.color] — [BrandColors.accentDeep] when shown,
/// [Colors.transparent] when reserved-but-hidden.
Color? _dotColorForDay(WidgetTester tester, int dayNumber) {
  final Finder dot = find.descendant(
    of: find.byWidget(_stripCellForDay(tester, dayNumber)),
    matching: find.byWidgetPredicate((Widget w) {
      if (w is! Container) return false;
      final Decoration? d = w.decoration;
      if (d is! BoxDecoration || d.shape != BoxShape.circle) return false;
      final BoxConstraints? c = w.constraints;
      return c != null && c.maxWidth == 5 && c.maxHeight == 5;
    }),
  );
  expect(
    dot,
    findsOneWidget,
    reason: 'expected exactly one 5x5 dot under day $dayNumber',
  );
  return (tester.widget<Container>(dot).decoration! as BoxDecoration).color;
}

// ───────────────────────────────────────────────────────────────────────────
// _MutableDiscreteRepository (Phase 15.9 refresh) — drives the effective-schedule
// REFRESH read-back over the GENUINE EffectiveScheduleNotifier. The target date
// starts as a plain INTERVAL working day; flipping [promoteToDiscrete] makes the
// NEXT `effectiveSchedule` read return that date as an EXPLICIT_TIMES day with
// discrete [times]. The test invalidates `effectiveScheduleProvider` (the same
// chain the 15.8 save → invalidate path uses) and asserts the new times surface
// as chips — proving the calendar re-reads `times` on refresh, not a stale
// interval snapshot. Only the repo is overridden so the real notifier (with its
// keepAlive TTL) runs end-to-end.
// ───────────────────────────────────────────────────────────────────────────
class _MutableDiscreteRepository implements ScheduleRepository {
  // M559 — the add-hours write is never exercised by this fake.
  @override
  Future<EffectiveDay> addExtraHours(
    DateTime date, {
    required bool explicitTimes,
    List<WorkInterval> intervals = const <WorkInterval>[],
    List<TimeOfDay> times = const <TimeOfDay>[],
  }) => throw UnimplementedError('addExtraHours');

  _MutableDiscreteRepository(this.target, this.discreteTimes);

  /// The date whose composition flips from interval → discrete on refresh.
  final DateTime target;

  /// The discrete start times the [target] day exposes once promoted.
  final List<TimeOfDay> discreteTimes;

  /// Until set true the [target] is a plain interval working day; after the flip
  /// the next effective read returns it as an EXPLICIT_TIMES day.
  bool promoteToDiscrete = false;

  EffectiveDay _dayFor(DateTime date) {
    if (_dateOnly(date) == _dateOnly(target)) {
      return promoteToDiscrete
          ? _discrete(date, times: discreteTimes)
          : _templateWorking(date);
    }
    return _templateWorking(date);
  }

  @override
  Future<List<EffectiveDay>> effectiveSchedule(
    DateTime from,
    DateTime to,
  ) async {
    final List<EffectiveDay> out = <EffectiveDay>[];
    DateTime cursor = _dateOnly(from);
    final DateTime end = _dateOnly(to);
    while (!cursor.isAfter(end)) {
      out.add(_dayFor(cursor));
      // DST-safe: `+24h` then truncate never advances on a fall-back day.
      cursor = kyivAddDays(cursor, 1);
    }
    return out;
  }

  @override
  Future<List<ScheduleOverride>> listOverrides(
    DateTime from,
    DateTime to,
  ) async => const <ScheduleOverride>[];

  @override
  Future<ScheduleOverride> putOverride(
    ScheduleOverride override, {
    bool cancelOverlapping = false,
  }) async => override;

  @override
  Future<void> clearOverride(
    DateTime date, {
    bool cancelOverlapping = false,
  }) async {}

  @override
  Future<OverrideConflictCheck> previewClearConflicts(DateTime date) async =>
      const OverrideConflictCheck(
        conflicts: <OverrideConflict>[],
        totalCount: 0,
        truncated: false,
        scanTruncated: false,
      );

  @override
  Future<OverrideConflictCheck> previewConflicts(ScheduleOverride span) async =>
      const OverrideConflictCheck(
        conflicts: <OverrideConflict>[],
        totalCount: 0,
        truncated: false,
        scanTruncated: false,
      );

  @override
  Future<List<WeeklySchedule>> listWeeklySchedules() async => <WeeklySchedule>[
    _template(),
  ];

  @override
  Future<WeeklySchedule> upsertWeeklySchedule(
    WeeklySchedule schedule, {
    String? scheduleId,
  }) async => schedule;

  @override
  Future<void> deleteWeeklySchedule(String scheduleId) async {}
}

void main() {
  // ── Slot-projection-bearing data states (golden + finder) ─────────────────

  // Phase 752 — every state of the page stays clear of its floating bar.
  for (final (
        String name,
        EffectiveScheduleNotifier Function() fake,
        bool weekly,
      )
      in <(String, EffectiveScheduleNotifier Function(), bool)>[
        ('loading', _LoadingSchedule.new, true),
        ('error', _ErrorSchedule.new, true),
        (
          'loaded',
          () => _DataSchedule(_weekWith(todayDay: _working, filler: _working)),
          true,
        ),
        ('empty', () => _DataSchedule(const <EffectiveDay>[]), false),
      ]) {
    testWidgets('bar clearance, $name state', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2((_) => fake()),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[if (weekly) _template()]),
            ),
            masterNavSetupHintsProvider.overrideWithValue(
              BookingLinkSetupHints.none,
            ),
            kNoPendingBookingActionsOverride,
            _fakeWorkingHours(),
            _noFreeHoursEntry(),
            _noBookings(),
            stubBookedDaysOverride(const <Booking>[]),
          ].cast(),
          child: MaterialApp.router(
            routerConfig: _router(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final Finder body = find.byType(MasterScheduleScreen);
      await expectAboveOwnBar(
        tester,
        bar: find.byType(VelvetBottomNavBar),
        // The lowest thing the body paints.
        last: find.descendant(
          // The body's own SafeArea: the bar holds one too, and comes after.
          of: find.descendant(of: body, matching: find.byType(SafeArea)).first,
          matching: switch (name) {
            'loading' => find.byType(CircularProgressIndicator),
            _ => find.byType(Text),
          },
        ),
      );
    });
  }

  group('MasterScheduleScreen — resolved data states', () {
    testWidgets('templated working day renders the grid + legend', (
      tester,
    ) async {
      final days = _weekWith(todayDay: _working, filler: _working);
      await _pump(tester, overrides: _editableData(days));

      // The grid + legend render (loaded data state). The selected (today) day
      // is a working day → no NO_SCHEDULE banner.
      expect(find.byType(MasterScheduleScreen), findsOneWidget);
      expect(find.byKey(const Key('no-schedule-banner')), findsNothing);
      expect(find.byType(MasterScheduleScreen), findsOneWidget);

      await expectLater(
        find.byType(MasterScheduleScreen),
        matchesGoldenFile('goldens/schedule_templated_working_day.png'),
      );
    });

    testWidgets(
      'booked-slots overlay: a CONFIRMED 10:00–10:30 booking on the selected '
      'day paints exactly the 10:00 chip booked; a CANCELLED one paints none',
      (tester) async {
        final days = _weekWith(todayDay: _working, filler: _working);
        // 10:00 Kyiv on _today (2026-06-13, summer UTC+3) == 07:00Z.
        Booking booking(String id, BookingStatus status) {
          final DateTime start = DateTime.utc(
            _today.year,
            _today.month,
            _today.day,
            7,
          );
          return Booking(
            id: id,
            masterId: 'msst-test-master',
            masterFirstName: 'Оля',
            masterLastName: 'Коваль',
            masterType: 'INDEPENDENT_MASTER',
            serviceId: 'svc-1',
            serviceName: 'Манікюр',
            durationMinutes: 30,
            price: 500,
            startAt: start,
            endAt: start.add(const Duration(minutes: 30)),
            status: status,
            canReview: false,
          );
        }

        await _pump(
          tester,
          overrides: _editableData(days),
          bookings: <Booking>[
            booking('b-confirmed', BookingStatus.confirmed),
            booking('b-cancelled', BookingStatus.cancelled),
          ],
        );

        final List<SlotChip> booked = tester
            .widgetList<SlotChip>(find.byType(SlotChip))
            .where((SlotChip c) => c.cell.state == SlotState.booked)
            .toList();
        expect(booked, hasLength(1));
        expect(booked.single.cell.time, const TimeOfDay(hour: 10, minute: 0));
        // The legend carries the booked + free labels.
        final AppLocalizations l10n = _l10n(tester);
        expect(find.text(l10n.scheduleSlotBooked), findsOneWidget);
        expect(find.text(l10n.scheduleSlotWorking), findsOneWidget);
      },
    );

    testWidgets('day-off date renders the day-off empty state, not a time grid', (
      tester,
    ) async {
      final days = _weekWith(todayDay: _dayOff, filler: _working);
      await _pump(tester, overrides: _editableData(days));

      // Day-off is an OVERRIDE_DAY_OFF, not NO_SCHEDULE → no banner.
      expect(find.byKey(const Key('no-schedule-banner')), findsNothing);

      // The new friendly day-off empty state replaces the old all-grey grid:
      // the keyed container, its bedtime icon, and the localised line all render.
      final Finder emptyState = find.byKey(const Key('schedule-day-off-empty'));
      expect(emptyState, findsOneWidget);
      expect(
        find.descendant(
          of: emptyState,
          matching: find.byIcon(Icons.bedtime_rounded),
        ),
        findsOneWidget,
      );
      final l10n = _l10n(tester);
      expect(
        find.descendant(
          of: emptyState,
          matching: find.text(l10n.scheduleDayOffEmptyState),
        ),
        findsOneWidget,
      );

      // The 30-min hour grid is GONE on a day off — no SlotChips render.
      expect(find.byType(SlotChip), findsNothing);

      // Structural lock for the legend-hidden-on-day-off change (do NOT rely on
      // the regenerated golden to catch a regression here — "golden is not
      // acceptance"). On a settled day off the SlotLegend swatch card is
      // intentionally hidden: the day-off empty state already communicates
      // "no hours", so the legend is redundant noise. This keyed/type finder
      // fails the moment the legend reappears on a day off.
      expect(find.byType(SlotLegend), findsNothing);

      await expectLater(
        find.byType(MasterScheduleScreen),
        matchesGoldenFile('goldens/schedule_day_off.png'),
      );
    });

    testWidgets('custom-hours date renders its custom green slots', (
      tester,
    ) async {
      final days = _weekWith(todayDay: _custom, filler: _working);
      await _pump(tester, overrides: _editableData(days));

      expect(find.byKey(const Key('no-schedule-banner')), findsNothing);

      await expectLater(
        find.byType(MasterScheduleScreen),
        matchesGoldenFile('goldens/schedule_custom_hours.png'),
      );
    });
  });

  // ── Bottom-nav label tripwire for the full-screen goldens ─────────────────
  //
  // Every golden in this file captures `find.byType(MasterScheduleScreen)`,
  // and that screen mounts `VelvetBottomNavBar` as its Scaffold's
  // `bottomNavigationBar` (master_schedule_screen.dart) — so a one-word edit
  // to ANY nav tab label repaints all seven baselines under
  // `test/features/schedule/presentation/goldens/`.
  //
  // That is exactly how commit 77677a95 («Мої записи» → «Записи») went wrong:
  // it regenerated the 15 baselines under `test/golden/goldens/` but swept by
  // directory, so this feature-local goldens dir was left behind. Nothing tied
  // the schedule screen to the bookings ARB key, so the only signal was an
  // opaque 283 px pixel diff deep into CI.
  //
  // This NON-golden assertion is that missing tie, and it is deliberately
  // split from the copy itself:
  //
  //   • HERE (structural): the schedule screen really does mount
  //     `VelvetBottomNavBar`, and tile 1 really does render
  //     `masterNavTabBookings` — not a sibling key, not nothing. It resolves
  //     the expected string from the live [AppLocalizations] rather than
  //     hardcoding «Записи», so it does NOT (and cannot) fail on a copy
  //     change; what it catches is the tile being rewired to another key,
  //     dropped, or the bar being unmounted from this screen.
  //   • The COPY change is already gated by the literal ledger in
  //     `test/l10n/staff_profile_services_count_copy_test.dart` ("masterNavTab*
  //     tile labels are pinned"), which pins all four labels against
  //     hardcoded literals in both locales. That ledger's `reason:` now names
  //     BOTH golden directories, so the next «…» → «…» edit fails there with
  //     a readable Expected:/Actual: that says exactly which baselines to
  //     regenerate — instead of surfacing as an opaque pixel diff.
  //
  // Duplicating the literal here instead would re-encode the copy in a third
  // place and rot the same way the PNGs did.
  group('MasterScheduleScreen — bottom-nav label tripwire', () {
    testWidgets(
      'tile 1 renders l10n.masterNavTabBookings — the structural tie that '
      'makes every nav label part of this screen\'s goldens',
      (tester) async {
        final days = _weekWith(todayDay: _working, filler: _working);
        await _pump(tester, overrides: _editableData(days));

        // The bar really is part of this screen's captured subtree — that is
        // the whole reason its labels reach the goldens.
        expect(
          find.descendant(
            of: find.byType(MasterScheduleScreen),
            matching: find.byType(VelvetBottomNavBar),
          ),
          findsOneWidget,
          reason:
              'the schedule screen hosts the shared bottom nav bar, so every '
              'nav label is baked into every schedule golden',
        );

        final l10n = _l10n(tester);
        expect(
          find.descendant(
            of: find.byKey(const Key('master-nav-tile-1')),
            matching: find.text(l10n.masterNavTabBookings),
          ),
          findsOneWidget,
          reason:
              'tile 1 must render the live `masterNavTabBookings` value — if '
              'this fails the tile was rewired to another key or the label '
              'stopped rendering (a COPY change fails in test/l10n/'
              'staff_profile_services_count_copy_test.dart instead)',
        );
      },
    );
  });

  // ── Selected-day body branch contract (regression) ────────────────────────
  //
  // `_SelectedDayView.build` picks exactly ONE of three mutually-exclusive
  // bodies for the selected day. These tests pin the user-visible contract of
  // each branch and the absences that define it. They FAIL against the
  // pre-change code (which rendered the all-grey/red SlotChip grid under BOTH a
  // day-off AND a NO_SCHEDULE gap) and PASS now:
  //
  //   • day-off (intervals empty, source != noSchedule) → the `_DayOffEmptyState`
  //     widget ONLY; the SlotChip grid is gone.
  //   • working day (intervals non-empty) → the SlotChip grid; no day-off state.
  //   • noSchedule gap → the NoScheduleBanner ONLY; both the grid AND the day-off
  //     state are absent (a gap is NOT labelled a day off).
  //
  // Structural Key/type finders only (mobile-qa M2). `_editableData` stubs a
  // non-empty weekly template so the FULL calendar renders (not the focused
  // "no schedule at all" empty state) for every case.
  group('MasterScheduleScreen — selected-day body branch (regression)', () {
    testWidgets('day-off date shows the day-off empty state and NO time grid', (
      tester,
    ) async {
      final days = _weekWith(todayDay: _dayOff, filler: _working);
      await _pump(tester, overrides: _editableData(days));

      // Day-off branch: the friendly empty state renders…
      expect(find.byKey(const Key('schedule-day-off-empty')), findsOneWidget);
      // …and the 30-min SlotChip grid is GONE (the core fix — pre-change this
      // rendered a wall of grey/red SlotChips).
      expect(find.byType(SlotChip), findsNothing);
      // It is a settled override day-off, not an unset gap → no banner.
      expect(find.byKey(const Key('no-schedule-banner')), findsNothing);
    });

    testWidgets('working day shows the time grid and NO day-off empty state', (
      tester,
    ) async {
      final days = _weekWith(todayDay: _working, filler: _working);
      await _pump(tester, overrides: _editableData(days));

      // Working branch: the SlotChip grid renders (the working day has two
      // intervals → multiple cells)…
      expect(find.byType(SlotChip), findsWidgets);
      // …and the day-off empty state is absent (unchanged path still works).
      expect(find.byKey(const Key('schedule-day-off-empty')), findsNothing);
      expect(find.byKey(const Key('no-schedule-banner')), findsNothing);
    });

    testWidgets(
      'noSchedule gap shows the banner ONLY — no grid and no day-off state',
      (tester) async {
        // Today is an unset gap; the rest of the week is templated so this is the
        // in-grid single-day banner, NOT the "no schedule at all" empty state.
        final days = _weekWith(todayDay: _noSchedule, filler: _working);
        await _pump(tester, overrides: _editableData(days));

        // noSchedule branch: the persistent banner renders…
        expect(find.byKey(const Key('no-schedule-banner')), findsOneWidget);
        // …the grid below the banner is removed (pre-change it rendered the
        // all-grey SlotChip grid under the banner)…
        expect(find.byType(SlotChip), findsNothing);
        // …and a gap is NOT a day off: the day-off empty state is absent.
        expect(find.byKey(const Key('schedule-day-off-empty')), findsNothing);
      },
    );
  });

  // ── Phase 15.9 — discrete-times calendar read-back ────────────────────────
  //
  // An EXPLICIT_TIMES effective day (non-empty `times`, empty `intervals`)
  // renders the discrete start times as read-only chips via `_DiscreteTimesView`
  // INSTEAD of the interval hour grid, and reads as a WORKING day (not a day
  // off / not a NO_SCHEDULE gap). INTERVAL days are unchanged. All finders are
  // structural Keys + `AppLocalizations` values (M2/M11): no raw UA literals and
  // — because every fake anchors on the injected `_today` clock — no device
  // weekday/clock coupling.
  group('MasterScheduleScreen — discrete times (Phase 15.9)', () {
    testWidgets(
      'discrete-mode selected day renders the discrete-times block + each chip '
      'by key, and NOT the interval grid',
      (tester) async {
        // Today is a discrete day (09:00 · 13:00 · 15:00); the rest of the week
        // is plain interval working days so the selected (today) body is the
        // discrete branch.
        final List<EffectiveDay> days = _weekWith(
          todayDay: (DateTime d) => _discrete(d),
          filler: _working,
        );
        await _pump(tester, overrides: _editableData(days));

        // The discrete-times container renders (the EXPLICIT_TIMES body branch).
        expect(
          find.byKey(const Key('schedule-discrete-times')),
          findsOneWidget,
        );

        // Each expected start time renders as its own keyed chip.
        for (final String hhmm in const <String>['09:00', '13:00', '15:00']) {
          expect(
            find.byKey(Key('schedule-discrete-chip-$hhmm')),
            findsOneWidget,
            reason: 'expected a discrete chip for $hhmm',
          );
        }

        // The discrete-times title renders via l10n (M11 — assert the localised
        // value, never a raw UA literal).
        final AppLocalizations l10n = _l10n(tester);
        expect(find.text(l10n.scheduleDiscreteTimesTitle), findsOneWidget);

        // Restyle (discrete-times-client): each discrete start now renders with
        // the SHARED [SlotChip] (synthetic available cell), matching the interval
        // grid's chip styling — the whole point of the change. Assert the chips
        // ARE SlotChips AND that they live UNDER the discrete container.
        expect(
          find.descendant(
            of: find.byKey(const Key('schedule-discrete-times')),
            matching: find.byType(SlotChip),
          ),
          findsNWidgets(3),
        );
        // …and that this is the DISCRETE body branch, NOT the interval hour grid.
        // Both branches now use SlotChip, so we distinguish by CONTAINER, not by
        // type: every SlotChip on screen is a discrete chip (count == discrete
        // chips). The interval grid would emit chips OUTSIDE the discrete
        // container, inflating the total — so a total equal to the discrete count
        // proves the grid code path was not taken.
        expect(find.byType(SlotChip), findsNWidgets(3));
        // It is a WORKING day, not a day off / gap.
        expect(find.byKey(const Key('schedule-day-off-empty')), findsNothing);
        expect(find.byKey(const Key('no-schedule-banner')), findsNothing);
      },
    );

    testWidgets('discrete day panel summary ENUMERATES the discrete starts '
        '(not a min–max window)', (tester) async {
      // Non-contiguous discrete times → the panel summary must list EVERY start
      // («Запис можливий в години: 08:30, 12:00, 17:00»), proving it reads
      // `times` as a discrete set, NOT deriving a misleading first–last span
      // («Робочий день: 08:30–17:00») nor the closed-day summary (empty
      // intervals).
      const List<TimeOfDay> times = <TimeOfDay>[
        TimeOfDay(hour: 8, minute: 30),
        TimeOfDay(hour: 12, minute: 0),
        TimeOfDay(hour: 17, minute: 0),
      ];
      final List<EffectiveDay> days = _weekWith(
        todayDay: (DateTime d) => _discrete(d, times: times),
        filler: _working,
      );
      await _pump(tester, overrides: _editableData(days));

      final AppLocalizations l10n = _l10n(tester);
      // The day-panel summary enumerates the discrete starts (M11 — built from
      // the l10n template, not a hardcoded string).
      expect(
        find.text(
          l10n.scheduleDiscreteTimesWindowSummary('08:30, 12:00, 17:00'),
        ),
        findsOneWidget,
      );
      // The old min–max working-day window must NOT appear.
      expect(
        find.text(l10n.scheduleDaySummaryWorking('08:30–17:00')),
        findsNothing,
      );
      expect(find.textContaining('08:30–17:00'), findsNothing);
      // The chips still match the (non-contiguous) source times by key.
      for (final TimeOfDay t in times) {
        expect(
          find.byKey(Key('schedule-discrete-chip-${_hhmm(t)}')),
          findsOneWidget,
        );
      }
    });

    // Feature regression — the reported bug was a SINGLE discrete time reading
    // «Вікно 09:00 - 09:00» / «Робочий день: 09:00–09:00». The read-only day
    // panel must enumerate the one start instead. FAILS on a revert to the
    // min–max window render.
    testWidgets('SINGLE discrete time day panel enumerates the one start '
        '(«…: 09:00») and NEVER a degenerate 09:00–09:00 working-day window', (
      tester,
    ) async {
      const List<TimeOfDay> times = <TimeOfDay>[TimeOfDay(hour: 9, minute: 0)];
      final List<EffectiveDay> days = _weekWith(
        todayDay: (DateTime d) => _discrete(d, times: times),
        filler: _working,
      );
      await _pump(tester, overrides: _editableData(days));

      final AppLocalizations l10n = _l10n(tester);
      // Positive: the enumerated single-hour summary.
      expect(
        find.text(l10n.scheduleDiscreteTimesWindowSummary('09:00')),
        findsOneWidget,
      );
      // Negative: NO min–max working-day window for a single discrete start —
      // this is the exact reported bug and must never render.
      expect(
        find.text(l10n.scheduleDaySummaryWorking('09:00–09:00')),
        findsNothing,
      );
      expect(find.textContaining('09:00 – 09:00'), findsNothing);
      expect(
        find.byKey(const Key('schedule-discrete-chip-09:00')),
        findsOneWidget,
      );
    });

    // Negative guard — the discrete-enumeration branch must NOT leak into
    // INTERVAL mode. A plain working interval day keeps its window summary and
    // renders NO discrete-times block.
    testWidgets(
      'INTERVAL day panel keeps its working-day window summary and shows NO '
      'discrete-times block (the explicitTimes branch did not leak)',
      (tester) async {
        // Today is an INTERVAL working day (09:00–13:00, 14:00–18:00 → span
        // 09:00–18:00), not a discrete day.
        final List<EffectiveDay> days = _weekWith(
          todayDay: _working,
          filler: _working,
        );
        await _pump(tester, overrides: _editableData(days));

        final AppLocalizations l10n = _l10n(tester);
        // The interval window summary is unchanged.
        expect(
          find.text(l10n.scheduleDaySummaryWorking('09:00–18:00')),
          findsOneWidget,
        );
        // No discrete enumeration for an interval day (structural proof the
        // guard did not leak): the discrete container is absent.
        expect(find.byKey(const Key('schedule-discrete-times')), findsNothing);
      },
    );

    testWidgets(
      'override-sourced discrete day also renders the discrete block (source '
      'does not gate the discrete branch)',
      (tester) async {
        // A single-date override that resolved to discrete times must read back
        // identically to a template-sourced discrete day.
        final List<EffectiveDay> days = _weekWith(
          todayDay: (DateTime d) =>
              _discrete(d, source: EffectiveSource.overrideCustom),
          filler: _working,
        );
        await _pump(tester, overrides: _editableData(days));

        expect(
          find.byKey(const Key('schedule-discrete-times')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('schedule-day-off-empty')), findsNothing);
        // Restyle: discrete starts render as the shared [SlotChip] under the
        // discrete container — assert by container, not by SlotChip type. Three
        // default discrete chips, none escaping the container (no interval grid).
        expect(
          find.descendant(
            of: find.byKey(const Key('schedule-discrete-times')),
            matching: find.byType(SlotChip),
          ),
          findsNWidgets(3),
        );
        expect(find.byType(SlotChip), findsNWidgets(3));
      },
    );

    testWidgets(
      'INTERVAL day regression — an interval working day renders the grid and '
      'NO discrete-times block (unchanged path)',
      (tester) async {
        final List<EffectiveDay> days = _weekWith(
          todayDay: _working,
          filler: _working,
        );
        await _pump(tester, overrides: _editableData(days));

        // Interval branch unchanged: the SlotChip grid renders…
        expect(find.byType(SlotChip), findsWidgets);
        // …and the discrete-times block is absent.
        expect(find.byKey(const Key('schedule-discrete-times')), findsNothing);
        expect(find.byKey(const Key('schedule-day-off-empty')), findsNothing);
      },
    );

    testWidgets(
      'day-off regression — an empty-intervals day-off still routes to the '
      'day-off empty state (NOT the discrete block)',
      (tester) async {
        // A day off has empty intervals AND empty times → `isExplicitTimes` is
        // false → it must NOT be mistaken for a discrete day.
        final List<EffectiveDay> days = _weekWith(
          todayDay: _dayOff,
          filler: _working,
        );
        await _pump(tester, overrides: _editableData(days));

        expect(find.byKey(const Key('schedule-day-off-empty')), findsOneWidget);
        expect(find.byKey(const Key('schedule-discrete-times')), findsNothing);
        expect(find.byType(SlotChip), findsNothing);
      },
    );

    // ── Overflow guard (Phase 17.2) — narrow width + 1.3× text scale ──────────
    //
    // Many discrete times at a 320px width and 1.3× text scale must reflow in the
    // chip [Wrap] without a RenderFlex overflow. The suite-wide overflow guard
    // (`flutter_test_config.dart` / `installOverflowGuard`) fails the test in
    // tearDown if any overflow is reported; the explicit `takeException` is a
    // belt-and-braces assertion that the pumped frame is overflow-free.
    testWidgets(
      'discrete chips reflow with NO overflow at 320px + 1.3× text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // A long run of discrete times to force the Wrap to reflow onto
        // multiple rows under the cramped width + enlarged text.
        const List<TimeOfDay> manyTimes = <TimeOfDay>[
          TimeOfDay(hour: 8, minute: 0),
          TimeOfDay(hour: 9, minute: 30),
          TimeOfDay(hour: 11, minute: 0),
          TimeOfDay(hour: 12, minute: 30),
          TimeOfDay(hour: 14, minute: 0),
          TimeOfDay(hour: 15, minute: 30),
          TimeOfDay(hour: 17, minute: 0),
          TimeOfDay(hour: 18, minute: 30),
        ];
        final List<EffectiveDay> days = _weekWith(
          todayDay: (DateTime d) => _discrete(d, times: manyTimes),
          filler: _working,
        );

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: <Object>[
              ..._editableData(days),
              _fakeWorkingHours(),
              _noFreeHoursEntry(),
              _noBookings(),
            ].cast(),
            child: MaterialApp.router(
              routerConfig: _router(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
              builder: (BuildContext context, Widget? child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // The block + every chip still render (no clipped/dropped chip).
        expect(
          find.byKey(const Key('schedule-discrete-times')),
          findsOneWidget,
        );
        for (final TimeOfDay t in manyTimes) {
          expect(
            find.byKey(Key('schedule-discrete-chip-${_hhmm(t)}')),
            findsOneWidget,
          );
        }
        // No RenderFlex overflow at the cramped width + enlarged text.
        expect(tester.takeException(), isNull);
      },
    );

    // ── Golden (supplementary) + structural pin ───────────────────────────────
    //
    // The golden is SUPPLEMENTARY (golden-is-not-acceptance): the load-bearing
    // assertions are the structural keyed finders above + here; the PNG only
    // catches incidental pixel drift in the chip styling. The discrete-times
    // container + each chip key are pinned BEFORE the golden so a regression that
    // (e.g.) drops a chip or swaps the body branch fails on the structure, not on
    // a re-generated baseline.
    testWidgets('discrete-day calendar panel golden (+ structural pin)', (
      tester,
    ) async {
      final List<EffectiveDay> days = _weekWith(
        todayDay: (DateTime d) => _discrete(d),
        filler: _working,
      );
      await _pump(tester, overrides: _editableData(days));

      // Structural pin (the real acceptance gate). Strengthened for the restyle:
      // the discrete starts must render as the SHARED [SlotChip] UNDER the
      // discrete container (the whole point of the change), and NO chip may
      // escape that container (the interval grid path must not be taken). This
      // keeps the golden strictly SUPPLEMENTARY — a body-branch regression fails
      // here on structure, never silently on a re-blessed PNG.
      expect(find.byKey(const Key('schedule-discrete-times')), findsOneWidget);
      for (final String hhmm in const <String>['09:00', '13:00', '15:00']) {
        expect(find.byKey(Key('schedule-discrete-chip-$hhmm')), findsOneWidget);
      }
      expect(
        find.descendant(
          of: find.byKey(const Key('schedule-discrete-times')),
          matching: find.byType(SlotChip),
        ),
        findsNWidgets(3),
      );
      expect(find.byType(SlotChip), findsNWidgets(3));

      // Supplementary pixel snapshot (re-baselined for the pills → SlotChip
      // restyle; ~2.82% intended drift).
      await expectLater(
        find.byType(MasterScheduleScreen),
        matchesGoldenFile('goldens/schedule_discrete_times_day.png'),
      );
    });

    // ── Refresh — newly-saved discrete day surfaces its times on re-read ──────
    //
    // Drives the GENUINE EffectiveScheduleNotifier over a mutable repo: today
    // starts as a plain INTERVAL day (grid renders), then the repo is promoted
    // to serve that date as EXPLICIT_TIMES and `effectiveScheduleProvider` is
    // invalidated (the same invalidate path the 15.8 save chain fires). After
    // the refresh the discrete chips must surface and the grid must disappear —
    // proving the calendar re-reads `times`, not a stale interval snapshot.
    testWidgets(
      'effective-schedule refresh picks up a newly-saved discrete day\'s times',
      (tester) async {
        const List<TimeOfDay> savedTimes = <TimeOfDay>[
          TimeOfDay(hour: 10, minute: 0),
          TimeOfDay(hour: 14, minute: 30),
        ];
        final repo = _MutableDiscreteRepository(_today, savedTimes);
        final ProviderContainer container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
            _fakeWorkingHours(),
            _noFreeHoursEntry(),
            _noBookings(),
          ].cast(),
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: _router(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pre-refresh: today is an interval working day — the grid renders and
        // there is NO discrete block.
        expect(find.byType(SlotChip), findsWidgets);
        expect(find.byKey(const Key('schedule-discrete-times')), findsNothing);

        // The discrete day is saved (the repo now serves it as EXPLICIT_TIMES)
        // and the effective-schedule family is invalidated — the exact refresh
        // chain a 15.8 save fires.
        repo.promoteToDiscrete = true;
        container.invalidate(effectiveScheduleProvider);
        await tester.pumpAndSettle();

        // Post-refresh: the discrete chips surfaced and the grid is gone.
        expect(
          find.byKey(const Key('schedule-discrete-times')),
          findsOneWidget,
        );
        for (final TimeOfDay t in savedTimes) {
          expect(
            find.byKey(Key('schedule-discrete-chip-${_hhmm(t)}')),
            findsOneWidget,
            reason: 'refreshed discrete time ${_hhmm(t)} must render as a chip',
          );
        }
        // Restyle: the interval grid is gone and the discrete starts now render
        // as the shared [SlotChip] under the discrete container. Assert by
        // container (both branches use SlotChip): exactly the two saved discrete
        // chips, none escaping the container — proving the grid path is gone, not
        // merely that SlotChips disappeared.
        expect(
          find.descendant(
            of: find.byKey(const Key('schedule-discrete-times')),
            matching: find.byType(SlotChip),
          ),
          findsNWidgets(savedTimes.length),
        );
        expect(find.byType(SlotChip), findsNWidgets(savedTimes.length));

        // Drain the real notifier's keepAlive release timers (test-side hygiene).
        await _drainKeepAliveTimers(tester);
      },
    );
  });

  // ── NO_SCHEDULE banner (OQ-3) ─────────────────────────────────────────────

  group('MasterScheduleScreen — NO_SCHEDULE banner (OQ-3)', () {
    testWidgets(
      'gap day shows the persistent banner + «Додати робочі години» CTA',
      (tester) async {
        // Today is a gap; the rest of the week is templated (so it is NOT a
        // whole-period gap → single-day copy).
        final days = _weekWith(todayDay: _noSchedule, filler: _working);
        await _pump(tester, overrides: _editableData(days));

        expect(find.byKey(const Key('no-schedule-banner')), findsOneWidget);
        // Editable viewer → the CTA is present.
        expect(find.byKey(const Key('no-schedule-add-hours')), findsOneWidget);
        // Single-day copy (not the whole-period copy).
        final l10n = _l10n(tester);
        expect(find.text(l10n.scheduleNoScheduleDay), findsOneWidget);
        expect(find.text(l10n.scheduleNoSchedulePeriod), findsNothing);
        // Editable viewer → the imperative helper, not the read-only variant.
        expect(find.text(l10n.scheduleNoScheduleHelper), findsOneWidget);
        expect(find.text(l10n.scheduleNoScheduleHelperReadOnly), findsNothing);

        await expectLater(
          find.byType(MasterScheduleScreen),
          matchesGoldenFile('goldens/schedule_no_schedule_gap.png'),
        );
      },
    );

    testWidgets(
      'whole-period gap uses the «На цей період графік не задано» copy',
      (tester) async {
        // Every day of the visible week is NO_SCHEDULE → whole-period copy.
        final days = _weekWith(todayDay: _noSchedule, filler: _noSchedule);
        await _pump(tester, overrides: _editableData(days));

        final l10n = _l10n(tester);
        expect(find.byKey(const Key('no-schedule-banner')), findsOneWidget);
        expect(find.text(l10n.scheduleNoSchedulePeriod), findsOneWidget);
        expect(find.text(l10n.scheduleNoScheduleDay), findsNothing);
      },
    );

    testWidgets(
      'navigating to a covered day removes the banner (non-blocking)',
      (tester) async {
        // Today is a gap; the OTHER days of the week are templated working days.
        final days = _weekWith(todayDay: _noSchedule, filler: _working);
        await _pump(tester, overrides: _editableData(days));

        // Banner present on the gap (today).
        expect(find.byKey(const Key('no-schedule-banner')), findsOneWidget);

        // Find a templated day in the visible week that is NOT today, and tap
        // its strip cell. Use the Monday of the week unless today IS Monday.
        final DateTime covered = _today == _weekStart
            ? _weekStart.add(const Duration(days: 1))
            : _weekStart;
        await _selectStripDay(tester, covered.day);

        // Banner gone now that a covered day is selected.
        expect(find.byKey(const Key('no-schedule-banner')), findsNothing);
      },
    );

    // ── Phase 15.5: in-grid banner CTA routes to the REAL weekly editor ───────
    //
    // The CTA used to point at the dead `WeeklyTemplateEditorStubScreen`
    // ("coming soon" placeholder); a prior fix briefly diverted it to the
    // legacy `/master/working-hours` editor. Phase 15.5 graduated the stub to
    // the real `WeeklyTemplateEditorScreen` at RouteNames.scheduleWeeklyEditor,
    // and `_openTemplateEditor` now targets it. This test pumps the schedule
    // screen inside the PRODUCTION authRedirect-guarded router, taps the CTA,
    // and asserts the genuine weekly editor mounts (its VelvetTopBar header +
    // the seven day-toggle rows + the real save button), NOT a stub and NOT the
    // deprecated working-hours editor. Routing THROUGH the production redirect
    // proves the CTA destination is reachable for the editable session here.
    testWidgets('banner CTA tap routes through authRedirect to the REAL '
        'weekly-template editor (Phase 15.5)', (tester) async {
      final days = _weekWith(todayDay: _noSchedule, filler: _working);
      final container = await _pumpGuarded(
        tester,
        overrides: _editableData(days),
      );
      addTearDown(container.dispose);

      // The CTA lives inside the scrollable calendar card — scroll it into view
      // before tapping so the hit-test lands on the button, not off-screen.
      await tester.ensureVisible(
        find.byKey(const Key('no-schedule-add-hours')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('no-schedule-add-hours')));
      await tester.pumpAndSettle();

      // Landed on the REAL weekly-template editor — the dead stub is gone and
      // the deprecated working-hours editor is NOT the destination.
      expect(
        find.byKey(const Key('stub-weekly-template-editor')),
        findsNothing,
        reason: 'CTA must NOT land on the removed "coming soon" stub',
      );
      expect(
        find.byType(WorkingHoursScreen),
        findsNothing,
        reason: 'CTA must NOT land on the deprecated working-hours editor',
      );
      expect(
        find.byType(WeeklyTemplateEditorScreen),
        findsOneWidget,
        reason: 'CTA must mount the real WeeklyTemplateEditorScreen',
      );
      // Its real affordances render: the save button and the seven day toggles.
      expect(
        find.byKey(const Key('btn-save-weekly-template')),
        findsOneWidget,
        reason: 'the real editor exposes its save button',
      );
      expect(
        find.byKey(const Key('weekly-toggle-1')),
        findsOneWidget,
        reason: 'the real editor renders the per-day toggle rows',
      );
    });

    // ── Regression: in-grid banner CTA must route via a Material tap affordance ─
    //
    // BUG (now fixed): GhostButton wrapped its label in a bare
    // GestureDetector(onTap:). Inside the calendar card's SingleChildScrollView,
    // the scroll view's vertical-drag recogniser won the gesture arena for a
    // real finger's tap-with-drift, so the CTA's onPressed never fired on
    // device. The widget-test gesture arena does NOT reproduce that device-only
    // drag-vs-tap contention (a simulated tap routes on both the old and new
    // widget), so a gesture-driven assertion cannot separate the two
    // implementations and would be a false guard. The faithful, deterministic
    // guard is STRUCTURAL: the CTA's tap is handled by an InkWell (a Material
    // tap affordance, which wins the arena on device), and NOT by a bare
    // GestureDetector. This assertion FAILS on the pre-fix code (no InkWell over
    // the CTA → a GestureDetector instead) and PASSES on the fix.
    testWidgets(
      'in-grid banner CTA is wired through an InkWell, not a bare '
      'GestureDetector (regression for the dropped tap inside the scroll view)',
      (tester) async {
        final days = _weekWith(todayDay: _noSchedule, filler: _working);
        await _pump(tester, overrides: _editableData(days));

        final Finder cta = find.byKey(const Key('no-schedule-add-hours'));
        await tester.ensureVisible(cta);
        await tester.pumpAndSettle();

        // The fix wires the CTA through an InkWell (the arena-winning Material
        // tap affordance). The pre-fix code has NO InkWell under the CTA — its
        // tap was a bare GestureDetector that lost the arena to the scroll view
        // on device. (InkWell renders a GestureDetector internally, so the
        // discriminator is the presence of InkWell, not absence of one.)
        expect(
          find.descendant(of: cta, matching: find.byType(InkWell)),
          findsOneWidget,
          reason: 'CTA must use InkWell so its tap wins the arena on device',
        );
      },
    );
  });

  // ── M563 rev. 2 / SCH-50 — extras render as ordinary hours ────────────────
  // Fixtures mirror the REAL wire: on an explicit-times day `intervals` /
  // `availableIntervals` carry the derived [min..max] window AND
  // `times` / `availableTimes` the declared starts.

  group('MasterScheduleScreen — extras look like ordinary hours (M563 r2)', () {
    // Day off + EXPLICIT extra 09:00 (the user-found bug).
    EffectiveDay explicitExtra(DateTime d) => EffectiveDay(
      date: _dateOnly(d),
      source: EffectiveSource.noSchedule,
      intervals: const <WorkInterval>[],
      extra: const EffectiveExtraHours(
        isExplicitTimes: true,
        times: <TimeOfDay>[TimeOfDay(hour: 9, minute: 0)],
      ),
      availableIntervals: <WorkInterval>[_interval(9, 0, 9, 0)],
      availableTimes: const <TimeOfDay>[TimeOfDay(hour: 9, minute: 0)],
    );

    // Base explicit-times day (no extras) with its derived window.
    EffectiveDay baseExplicit(DateTime d) => EffectiveDay(
      date: _dateOnly(d),
      source: EffectiveSource.overrideCustom,
      intervals: <WorkInterval>[_interval(10, 0, 14, 0)],
      times: const <TimeOfDay>[
        TimeOfDay(hour: 10, minute: 0),
        TimeOfDay(hour: 14, minute: 0),
      ],
      availableIntervals: <WorkInterval>[_interval(10, 0, 14, 0)],
      availableTimes: const <TimeOfDay>[
        TimeOfDay(hour: 10, minute: 0),
        TimeOfDay(hour: 14, minute: 0),
      ],
    );

    // Interval day: base 09-18 + extra 18-19:30, merged on the wire.
    EffectiveDay intervalExtra(DateTime d) => EffectiveDay(
      date: _dateOnly(d),
      source: EffectiveSource.template,
      intervals: <WorkInterval>[_interval(9, 0, 18, 0)],
      extra: EffectiveExtraHours(
        isExplicitTimes: false,
        intervals: <WorkInterval>[_interval(18, 0, 19, 30)],
      ),
      availableIntervals: <WorkInterval>[
        _interval(9, 0, 18, 0),
        _interval(18, 0, 19, 30),
      ],
      availableTimes: const <TimeOfDay>[],
    );

    void expectNoExtraAffordance() {
      expect(find.byKey(const Key('week-strip-day-extra-dot')), findsNothing);
      expect(find.byKey(const Key('schedule-day-extra-marker')), findsNothing);
      expect(find.byKey(const Key('override-extra-hours-row')), findsNothing);
      expect(find.textContaining('+'), findsNothing);
    }

    testWidgets('day off + EXPLICIT extra 09:00: day detail is the discrete '
        'view with 09:00', (tester) async {
      await _pump(
        tester,
        overrides: _editableData(
          _weekWith(todayDay: explicitExtra, filler: _working),
        ),
      );
      final AppLocalizations l10n = _l10n(tester);

      expect(
        find.byKey(const Key('schedule-discrete-chip-09:00')),
        findsOneWidget,
        reason: 'THE BUG: an interval grid / day-off banner here',
      );
      expect(
        find.text(l10n.scheduleDiscreteTimesWindowSummary('09:00')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.scheduleDaySummaryWorking('09:00–09:00')),
        findsNothing,
      );
      expect(find.text(l10n.scheduleDaySummaryUnset), findsNothing);
      expectNoExtraAffordance();
    });

    testWidgets('base explicit-times day with a derived window renders as '
        'discrete times', (tester) async {
      await _pump(
        tester,
        overrides: _editableData(
          _weekWith(todayDay: baseExplicit, filler: _working),
        ),
      );
      final AppLocalizations l10n = _l10n(tester);

      expect(
        find.byKey(const Key('schedule-discrete-chip-10:00')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('schedule-discrete-chip-14:00')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.scheduleDiscreteTimesWindowSummary('10:00, 14:00')),
        findsOneWidget,
      );
    });

    testWidgets('interval extras: the merged hours render as ordinary hours, '
        'with no marker, dot, «+» or row', (tester) async {
      await _pump(
        tester,
        overrides: _editableData(
          _weekWith(todayDay: intervalExtra, filler: _working),
        ),
      );
      final AppLocalizations l10n = _l10n(tester);

      // Non-vacuity: the extras' hours ARE on screen (ordinary summary).
      expect(
        find.textContaining('19:30'),
        findsWidgets,
        reason: 'extras hours must render as ordinary working hours',
      );
      expect(
        find.textContaining(l10n.scheduleDaySummaryWorking('').trim()),
        findsWidgets,
      );
      expectNoExtraAffordance();
    });

    testWidgets('control: without extras the 19:30 end is absent (the '
        'finder above is not vacuous)', (tester) async {
      await _pump(
        tester,
        overrides: _editableData(
          _weekWith(todayDay: _templateWorking, filler: _working),
        ),
      );
      expect(find.textContaining('19:30'), findsNothing);
    });

    testWidgets('pencil on an interval-extras date: ordinary editor, no extras '
        'row', (tester) async {
      final Map<DateTime, EffectiveDay> eff = <DateTime, EffectiveDay>{
        for (int i = 0; i < 7; i++)
          _dateOnly(_weekStart.add(Duration(days: i))): intervalExtra(
            _weekStart.add(Duration(days: i)),
          ),
      };
      await _pumpWithStatefulRepo(tester, eff);

      await tester.tap(find.byKey(const Key('schedule-day-pencil')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('override-save')), findsOneWidget);
      expect(find.byKey(const Key('override-extra-hours-row')), findsNothing);
      expect(
        find.byKey(const Key('override-extra-hours-remove')),
        findsNothing,
      );
      await _drainKeepAliveTimers(tester);
    });

    testWidgets('pencil on a day-off + EXPLICIT-extra date: opens the times '
        'editor with 09:00 (the user-found bug)', (tester) async {
      final Map<DateTime, EffectiveDay> eff = <DateTime, EffectiveDay>{
        for (int i = 0; i < 7; i++)
          _dateOnly(_weekStart.add(Duration(days: i))): explicitExtra(
            _weekStart.add(Duration(days: i)),
          ),
      };
      await _pumpWithStatefulRepo(tester, eff);

      await tester.tap(find.byKey(const Key('schedule-day-pencil')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('override-chip-09:00')),
        findsOneWidget,
        reason: 'merged explicit extras must open the declared-times editor',
      );
      await _drainKeepAliveTimers(tester);
    });
  });

  // ── Role-based read-only gating (OQ-2) ────────────────────────────────────

  group('MasterScheduleScreen — role gating (OQ-2)', () {
    testWidgets(
      'SALON_MASTER (read-only): all edit affordances absent, read content renders',
      (tester) async {
        final days = _weekWith(todayDay: _working, filler: _working);
        await _pump(
          tester,
          overrides: _withWeekly(UserRole.salonMaster, days, <WeeklySchedule>[
            _template(),
          ]),
        );

        // Read content still renders.
        expect(find.byType(MasterScheduleScreen), findsOneWidget);

        // Phase 311/309 test-list requirement: a test that only proves
        // absence would pass on a blank screen. Prove the read content
        // actually rendered — the day rail and the slot legend — not just
        // that the edit affordances below are gone.
        expect(
          find.byType(WeekStripDay),
          findsWidgets,
          reason: 'the week strip must render for a read-only viewer too',
        );
        expect(
          find.byType(SlotLegend),
          findsOneWidget,
          reason: 'the slot legend must render for a read-only viewer too',
        );

        // Every edit affordance is gone.
        expect(find.byKey(const Key('schedule-weekly-card')), findsNothing);
        expect(find.byKey(const Key('schedule-day-pencil')), findsNothing);
        expect(find.byKey(const Key('schedule-add-hours')), findsNothing);
        expect(find.byKey(const Key('schedule-time-off')), findsNothing);
        expect(find.byKey(const Key('schedule-copy')), findsNothing);

        // No GestureDetector/InkWell hides under the (semantics-only) weekly
        // card either — tapping where the card renders must not navigate.
        final router = _router();
        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: <Object>[
              masterNavSetupHintsProvider.overrideWithValue(
                BookingLinkSetupHints.none,
              ),
              kNoPendingBookingActionsOverride,
              ..._withWeekly(UserRole.salonMaster, days, <WeeklySchedule>[
                _template(),
              ]),
              _fakeWorkingHours(),
              _noFreeHoursEntry(),
              _noBookings(),
              stubBookedDaysOverride(),
            ].cast(),
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final String beforeTap =
            // router-location-ok: go-only navigation in this harness.
            router.routerDelegate.currentConfiguration.uri.toString();
        await tester.tap(find.text(_l10n(tester).scheduleWeeklyCardTitle));
        await tester.pumpAndSettle();
        expect(
          // router-location-ok: go-only navigation in this harness, no push.
          router.routerDelegate.currentConfiguration.uri.toString(),
          beforeTap,
          reason:
              'tapping the read-only weekly-summary card must never '
              'navigate to the weekly editor',
        );

        await expectLater(
          find.byType(MasterScheduleScreen),
          matchesGoldenFile('goldens/schedule_read_only_salon_master.png'),
        );
      },
    );

    testWidgets(
      'SALON_MASTER (read-only): NO_SCHEDULE banner shows WITHOUT the CTA',
      (tester) async {
        // A gap today but a non-empty template + working filler days → this is
        // NOT the "no schedule at all" empty state; the in-grid banner renders
        // for the selected gap day. (Read-only role suppresses the CTA.)
        final days = _weekWith(todayDay: _noSchedule, filler: _working);
        await _pump(
          tester,
          overrides: _withWeekly(UserRole.salonMaster, days, <WeeklySchedule>[
            _template(),
          ]),
        );

        // Banner shows informationally...
        expect(find.byKey(const Key('no-schedule-banner')), findsOneWidget);
        // ...but the CTA is suppressed for the read-only role.
        expect(find.byKey(const Key('no-schedule-add-hours')), findsNothing);

        // Phase 312 role-aware helper: the owner/admin-addressed variant,
        // never the imperative "you add hours" one this viewer cannot act on.
        final l10n = _l10n(tester);
        expect(
          find.text(l10n.scheduleNoScheduleHelperReadOnly),
          findsOneWidget,
        );
        expect(find.text(l10n.scheduleNoScheduleHelper), findsNothing);
      },
    );

    // CANONICAL DAY-PANEL DESIGN GUARD (Phase 15.2 off-design button removal).
    //
    // For an editable self-viewer on a today/future day with a PUBLISHED
    // schedule, the day panel must match the approved design: the date title +
    // a single pencil (`schedule-day-pencil`) + the working-hours summary —
    // and NOTHING ELSE. The three off-design day-panel buttons
    // (`schedule-add-hours` "Додати час", `schedule-time-off` "Час відпочинку",
    // `schedule-copy` "Копіювати") were removed; this is the canonical guard
    // that locks them out so they cannot regress back in. The other
    // `findsNothing` checks elsewhere (read-only role / empty state / past day)
    // cover different viewer/day states; THIS one pins the editable
    // present-day-with-schedule case where the buttons used to live.
    testWidgets(
      'INDEPENDENT_MASTER (self) on a scheduled day: day panel shows ONLY the '
      'pencil + summary; the three removed day-panel buttons are absent',
      (tester) async {
        final days = _weekWith(todayDay: _working, filler: _working);
        await _pump(tester, overrides: _editableData(days));

        // The approved affordances render: weekly-card tap target + the single
        // day pencil. (Today is a working day, so the pencil — not the muted
        // past-day hint — is shown.)
        expect(find.byKey(const Key('schedule-weekly-card')), findsOneWidget);
        expect(find.byKey(const Key('schedule-day-pencil')), findsOneWidget);

        // The working-hours summary renders next to the pencil.
        final l10n = _l10n(tester);
        expect(
          find.text(
            l10n.scheduleDaySummaryWorking(
              summariseSpan(_working(_today).intervals),
            ),
          ),
          findsOneWidget,
          reason: 'the day panel must show the working-hours summary line',
        );

        // The three off-design day-panel buttons are GONE by design.
        expect(
          find.byKey(const Key('schedule-add-hours')),
          findsNothing,
          reason: 'removed off-design button "Додати час" must not return',
        );
        expect(
          find.byKey(const Key('schedule-time-off')),
          findsNothing,
          reason: 'removed off-design button "Час відпочинку" must not return',
        );
        expect(
          find.byKey(const Key('schedule-copy')),
          findsNothing,
          reason: 'removed off-design button "Копіювати" must not return',
        );
      },
    );

    testWidgets('SALON_OWNER (their salon master): edit affordances present', (
      tester,
    ) async {
      // Phase 312 (D8) — a SALON_OWNER is editable ONLY when viewing a
      // [ScheduleScope.salonMaster] for a salon they manage AND whose roster
      // contains the viewed master — never an unconditional `true` for the
      // role, and never for an [OwnScheduleScope] (D8's own doc: "an
      // owner/admin has no 'own' master row this feature ever constructs a
      // scope for"). So this test — unlike every other case in this file —
      // does NOT use `_withWeekly`'s fixed `own(...)` scope override; it
      // wires the full membership chain `scheduleEditable`'s owner arm
      // actually reads: `mySalonsProvider` (fact 1) and
      // `salonManagementProfileProvider` (fact 2, the roster scan by
      // `masterId`).
      const String salonId = 'salon-owner-test';
      const String masterId = 'msst-test-master';
      final days = _weekWith(todayDay: _working, filler: _working);
      await _pump(
        tester,
        overrides: <Object>[
          authProvider.overrideWith(() => _FixedAuth(UserRole.salonOwner)),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.salonMaster(
              salonId: salonId,
              masterId: masterId,
            ),
          ),
          effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
          weeklyScheduleProvider.overrideWith2(
            (_) => _WeeklyData(<WeeklySchedule>[_template()]),
          ),
          mySalonsProvider.overrideWith(_SettledMySalonsOwning.new),
          salonManagementProfileProvider.overrideWith2(
            (_) => _SettledSalonRosterWithMaster(),
          ),
        ],
      );

      expect(find.byKey(const Key('schedule-weekly-card')), findsOneWidget);
      expect(find.byKey(const Key('schedule-day-pencil')), findsOneWidget);
    });
  });

  // ── Back-fallback lands on role home (Phase 309 D4) ───────────────────────
  //
  // `VelvetTopBar.onBack` falls back to `context.go(roleHomePath(role))` when
  // there is nothing to pop (empty navigator stack — this screen is the FIRST
  // route, exactly as it is when reached via `context.go` from either
  // `/schedule` or `/staff/schedule`). Before D4 the literal
  // `RouteNames.masterProfile` was hardcoded, so a SALON_MASTER's fallback
  // bounced through the wrong role home before the `/master/*` guard
  // corrected it to `/staff/profile` — a double navigation. These tests pin
  // BOTH the final location AND that no such intermediate hop occurs.
  group(
    'MasterScheduleScreen — back-fallback lands on role home (Phase 309 D4)',
    () {
      testWidgets('INDEPENDENT_MASTER: back-fallback from /schedule lands on '
          '/master/profile in ONE navigation (byte-identical to before D4)', (
        tester,
      ) async {
        final days = _weekWith(todayDay: _working, filler: _working);
        final redirectLog = <String>[];
        final container = await _pumpGuarded(
          tester,
          overrides: _editableData(days),
          redirectLog: redirectLog,
        );
        addTearDown(container.dispose);
        redirectLog.clear();

        expect(
          find.byType(NeumorphicIconButton),
          findsOneWidget,
          reason: 'the back arrow must be present (onBack != null)',
        );
        await tester.tap(find.byType(NeumorphicIconButton));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('master-profile-stub')), findsOneWidget);
        expect(find.byKey(const Key('staff-profile-stub')), findsNothing);
        expect(
          redirectLog,
          <String>[RouteNames.masterProfile],
          reason:
              'exactly one matched location — the fallback goes straight '
              'to /master/profile, never through a wrong literal first',
        );
      });

      testWidgets(
        'SALON_MASTER: back-fallback from /staff/schedule lands on '
        '/staff/profile in ONE navigation — no intermediate /master/profile hop',
        (tester) async {
          final days = _weekWith(todayDay: _working, filler: _working);
          final redirectLog = <String>[];
          final container = await _pumpGuarded(
            tester,
            overrides: _withWeekly(UserRole.salonMaster, days, <WeeklySchedule>[
              _template(),
            ]),
            initialLocation: RouteNames.salonMasterSchedule,
            redirectLog: redirectLog,
          );
          addTearDown(container.dispose);
          redirectLog.clear();

          await tester.tap(find.byType(NeumorphicIconButton));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('staff-profile-stub')), findsOneWidget);
          expect(find.byKey(const Key('master-profile-stub')), findsNothing);
          expect(
            redirectLog,
            <String>[RouteNames.salonMasterProfile],
            reason:
                'if D4 regressed to the RouteNames.masterProfile literal, the '
                'tap would `go` to /master/profile (rejected by the /master/* '
                'guard) and THEN /staff/profile (the correction) — two '
                'matched locations for one tap. Exactly one proves the '
                'single-hop landing.',
          );
        },
      );
    },
  );

  // ── Focused "no schedule at all" empty state ──────────────────────────────
  //
  // When the master has NO weekly template AND no override covers the visible
  // range (every day NO_SCHEDULE), the whole calendar is replaced by a single
  // centered empty-state card — NONE of the full layout renders.

  group('MasterScheduleScreen — no-schedule empty state', () {
    testWidgets(
      'editable master with no schedule sees ONLY the add-hours card; full '
      'layout absent',
      (tester) async {
        // No weekly template + an all-NO_SCHEDULE visible week.
        final days = _weekWith(todayDay: _noSchedule, filler: _noSchedule);
        await _pump(
          tester,
          overrides: _withWeekly(
            UserRole.independentMaster,
            days,
            const <WeeklySchedule>[],
          ),
        );

        // The focused empty-state card + whole-period copy + CTA render.
        expect(find.byKey(const Key('no-schedule-banner')), findsOneWidget);
        expect(find.byKey(const Key('no-schedule-add-hours')), findsOneWidget);
        final l10n = _l10n(tester);
        expect(find.text(l10n.scheduleNoSchedulePeriod), findsOneWidget);
        // Editable viewer → the imperative "you add hours" helper, NOT the
        // owner/admin-addressed read-only variant (Phase 312 role-aware copy).
        expect(find.text(l10n.scheduleNoScheduleHelper), findsOneWidget);
        expect(find.text(l10n.scheduleNoScheduleHelperReadOnly), findsNothing);

        // The full layout is ABSENT — no week strip, no day cells, no legend,
        // no template card, no month-navigator "Today" action, no quick actions.
        expect(find.byType(WeekStripDay), findsNothing);
        expect(find.byType(SlotLegend), findsNothing);
        expect(find.byKey(const Key('schedule-weekly-card')), findsNothing);
        expect(find.byKey(const Key('schedule-today')), findsNothing);
        expect(find.byKey(const Key('schedule-day-pencil')), findsNothing);
        expect(find.byKey(const Key('schedule-add-hours')), findsNothing);
        expect(find.byKey(const Key('schedule-time-off')), findsNothing);
        expect(find.byKey(const Key('schedule-copy')), findsNothing);

        await expectLater(
          find.byType(MasterScheduleScreen),
          matchesGoldenFile('goldens/schedule_empty_state.png'),
        );
      },
    );

    testWidgets(
      'read-only SALON_MASTER with no schedule sees the empty-state card '
      'WITHOUT the CTA',
      (tester) async {
        final days = _weekWith(todayDay: _noSchedule, filler: _noSchedule);
        await _pump(
          tester,
          overrides: _withWeekly(
            UserRole.salonMaster,
            days,
            const <WeeklySchedule>[],
          ),
        );

        // The empty-state card shows informationally...
        expect(find.byKey(const Key('no-schedule-banner')), findsOneWidget);
        // ...but the CTA is suppressed for the read-only role (OQ-2).
        expect(find.byKey(const Key('no-schedule-add-hours')), findsNothing);

        // Phase 312 role-aware helper copy: a read-only SALON_MASTER cannot
        // act on the imperative "you add hours" text (only the salon
        // owner/admin can set their hours), so they get the owner/admin-
        // addressed variant instead — and NEVER the imperative one.
        final l10n = _l10n(tester);
        expect(
          find.text(l10n.scheduleNoScheduleHelperReadOnly),
          findsOneWidget,
        );
        expect(find.text(l10n.scheduleNoScheduleHelper), findsNothing);

        // Full layout still absent.
        expect(find.byType(WeekStripDay), findsNothing);
        expect(find.byType(SlotLegend), findsNothing);
      },
    );

    testWidgets(
      'tapping the empty-state CTA routes through authRedirect to the REAL '
      'weekly-template editor (Phase 15.5)',
      (tester) async {
        final days = _weekWith(todayDay: _noSchedule, filler: _noSchedule);
        final container = await _pumpGuarded(
          tester,
          overrides: _withWeekly(
            UserRole.independentMaster,
            days,
            const <WeeklySchedule>[],
          ),
        );
        addTearDown(container.dispose);

        await tester.ensureVisible(
          find.byKey(const Key('no-schedule-add-hours')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('no-schedule-add-hours')));
        await tester.pumpAndSettle();

        // The dead "coming soon" stub is gone; the genuine weekly editor mounts
        // (NOT the deprecated working-hours editor).
        expect(
          find.byKey(const Key('stub-weekly-template-editor')),
          findsNothing,
        );
        expect(find.byType(WorkingHoursScreen), findsNothing);
        expect(find.byType(WeeklyTemplateEditorScreen), findsOneWidget);
        expect(
          find.byKey(const Key('btn-save-weekly-template')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('weekly-toggle-1')), findsOneWidget);
      },
    );

    // ── Regression: empty-state CTA must route via a Material tap affordance ──
    //
    // BUG (now fixed): GhostButton wrapped its label in a bare
    // GestureDetector(onTap:). Inside the empty-state SingleChildScrollView,
    // the scroll view's vertical-drag recogniser won the gesture arena for a
    // real finger's tap-with-drift, so the CTA's onPressed (navigate to the
    // weekly-template editor) never fired on device. The pre-existing CTA test
    // used `tester.tap` (zero movement), which routes on BOTH the old and new
    // widget — so it missed the bug.
    //
    // The widget-test gesture arena does NOT reproduce the device-only
    // drag-vs-tap contention: a measured sweep showed a simulated tap (and any
    // sub-slop drift) routes identically on the old GestureDetector and the new
    // InkWell, while any supra-slop drift correctly becomes a scroll on both.
    // So no gesture profile separates the implementations — a gesture-driven
    // assertion would be a false guard. The faithful, deterministic guard is
    // STRUCTURAL: the CTA's tap is handled by an InkWell (the arena-winning
    // Material tap affordance) and NOT a bare GestureDetector. This FAILS on
    // the pre-fix code and PASSES on the fix.
    testWidgets(
      'empty-state CTA is wired through an InkWell, not a bare GestureDetector '
      '(regression for the dropped GhostButton tap inside the scroll view)',
      (tester) async {
        final days = _weekWith(todayDay: _noSchedule, filler: _noSchedule);
        await _pump(
          tester,
          overrides: _withWeekly(
            UserRole.independentMaster,
            days,
            const <WeeklySchedule>[],
          ),
        );

        final Finder cta = find.byKey(const Key('no-schedule-add-hours'));
        await tester.ensureVisible(cta);
        await tester.pumpAndSettle();

        // The fix wires the CTA through an InkWell (the arena-winning Material
        // tap affordance). The pre-fix code has NO InkWell under the CTA — its
        // tap was a bare GestureDetector that lost the arena to the scroll view
        // on device. (Note: InkWell itself renders a GestureDetector internally,
        // so the discriminator is the *presence of InkWell*, not the absence of
        // GestureDetector.)
        expect(
          find.descendant(of: cta, matching: find.byType(InkWell)),
          findsOneWidget,
          reason: 'CTA must use InkWell so its tap wins the arena on device',
        );
      },
    );

    testWidgets(
      'a master with an override-only covered day (no template) renders the '
      'FULL layout, not the empty state',
      (tester) async {
        // No weekly template, but a per-date override covers today → this is
        // NOT "no schedule at all"; the calendar must render.
        final days = _weekWith(todayDay: _custom, filler: _noSchedule);
        await _pump(
          tester,
          overrides: _withWeekly(
            UserRole.independentMaster,
            days,
            const <WeeklySchedule>[],
          ),
        );

        // Full layout present (week strip + legend), empty-state copy absent.
        expect(find.byType(WeekStripDay), findsNWidgets(7));
        expect(find.byType(SlotLegend), findsOneWidget);
      },
    );

    testWidgets(
      'weekly signal still loading + all-NO_SCHEDULE effective data shows the '
      'spinner, NOT a premature empty state',
      (tester) async {
        // The empty-state verdict needs BOTH sources resolved. If only the
        // effective range has resolved (all NO_SCHEDULE) while the global
        // "has any schedule" signal is still loading, we must show the spinner
        // — never flash the empty-state card before the verdict is real.
        final days = _weekWith(todayDay: _noSchedule, filler: _noSchedule);
        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: <Object>[
              masterNavSetupHintsProvider.overrideWithValue(
                BookingLinkSetupHints.none,
              ),
              kNoPendingBookingActionsOverride,
              _noFreeHoursEntry(),
              authProvider.overrideWith(
                () => _FixedAuth(UserRole.independentMaster),
              ),
              ownScheduleScopeProvider.overrideWithValue(
                const ScheduleScope.own(masterId: 'msst-test-master'),
              ),
              effectiveScheduleProvider.overrideWith2(
                (_) => _DataSchedule(days),
              ),
              weeklyScheduleProvider.overrideWith2((_) => _LoadingWeekly()),
            ].cast(),
            child: MaterialApp.router(
              routerConfig: _router(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        // Pump (not settle — the weekly future never completes).
        await tester.pump();

        // Spinner, not the empty-state card.
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.byKey(const Key('no-schedule-banner')), findsNothing);
        expect(find.byKey(const Key('no-schedule-add-hours')), findsNothing);
      },
    );

    testWidgets(
      'weekly signal error + all-NO_SCHEDULE effective data shows the retry '
      'body, NOT the empty state (weekly-error precedence)',
      (tester) async {
        // The weekly source erroring must take precedence over the empty-state
        // verdict (the second error branch in `_body`). Otherwise a failed
        // global signal would be misread as "no schedule at all".
        final days = _weekWith(todayDay: _noSchedule, filler: _noSchedule);
        await _pump(
          tester,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
            weeklyScheduleProvider.overrideWith2((_) => _ErrorWeekly()),
          ],
        );

        // Retry body, not the empty-state card.
        expect(find.byKey(const Key('schedule-retry')), findsOneWidget);
        expect(find.byKey(const Key('no-schedule-banner')), findsNothing);
        expect(find.byKey(const Key('no-schedule-add-hours')), findsNothing);
      },
    );
  });

  // ── Async UI states (M3) ──────────────────────────────────────────────────

  group('MasterScheduleScreen — async states', () {
    testWidgets('loading shows a spinner', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            masterNavSetupHintsProvider.overrideWithValue(
              BookingLinkSetupHints.none,
            ),
            kNoPendingBookingActionsOverride,
            _noFreeHoursEntry(),
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2((_) => _LoadingSchedule()),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[_template()]),
            ),
          ].cast(),
          child: MaterialApp.router(
            routerConfig: _router(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      // Pump (not settle — the loading future never completes).
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    // ── Month-change loading-flash regression (BUG: full-screen spinner) ──────
    //
    // BUG (now fixed): tapping the next-month `>` arrow swapped the keyed
    // `effectiveScheduleProvider(month)` family instance, yielding a fresh
    // `AsyncLoading` whose `value == null`. The old `_body` gate
    // (`if (days == null) return CircularProgressIndicator(...)`) therefore
    // REPLACED the whole calendar with a full-screen spinner for the duration of
    // the new month's load — a jarring flash on every month step.
    //
    // The fix caches the last resolved list in `_lastDays`: during a month-step
    // reload the previous month's content stays on screen and a 2px top
    // `LinearProgressIndicator` (the `reloading` overlay) signals the load. The
    // full-screen spinner is now reserved for the genuine first load.
    //
    // This test PASSES on the fixed code and FAILS on the pre-fix gate: with the
    // old gate, after the tap `days == null` for the next month's key → the
    // calendar (WeekStripDay/SlotLegend) is gone and a CircularProgressIndicator
    // is present — the exact opposite of all three assertions below.
    testWidgets(
      'month change keeps previous content + inline indicator — no full-screen '
      'spinner',
      (tester) async {
        // Month 1 (today's month) resolves to a full templated week; the NEXT
        // month's range key never completes (still loading after the tap).
        final ScheduleRange month1 = ScheduleRange.month(_today);
        final List<EffectiveDay> days = _weekWith(
          todayDay: _working,
          filler: _working,
        );
        await _pump(
          tester,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2(
              (_) => _MonthAwareSchedule(month1, days),
            ),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[_template()]),
            ),
          ],
        );

        // ── First load resolved: calendar content is on screen, no spinner ────
        expect(find.byType(WeekStripDay), findsNWidgets(7));
        expect(find.byType(SlotLegend), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);

        // ── Tap the next-month `>` arrow (by its localised semantic label) ────
        final l10n = _l10n(tester);
        await tester.tap(find.bySemanticsLabel(l10n.scheduleNextMonth));
        // pump() ONLY — the next month's load never completes, so pumpAndSettle
        // would hang.
        await tester.pump();

        // ── Assertion 1: NO full-screen spinner on month change ───────────────
        // FAILS on the pre-fix gate (it returned the full-screen spinner here).
        expect(
          find.byType(CircularProgressIndicator),
          findsNothing,
          reason:
              'stepping the month must NOT replace the screen with a '
              'full-screen spinner while the new month loads',
        );

        // ── Assertion 2: previous month content is still visible ──────────────
        // FAILS on the pre-fix gate (the calendar was replaced by the spinner).
        expect(
          find.byType(WeekStripDay),
          findsNWidgets(7),
          reason:
              'the previous month content must stay on screen during the '
              'month-change reload (cached `_lastDays`)',
        );
        // The legend now lives INSIDE the selected-day `ValueListenableBuilder`
        // (it tracks the selected day's day-off state). During this in-flight
        // month-step reload the re-anchored selection lands on the new month's
        // week, which the stale cached range does not cover → `coverageUnknown`
        // → the `_SelectedDayLoadingPlaceholder` renders in place of the
        // selected-day view + legend. So the legend is intentionally absent
        // mid-reload; the week strip + month chrome (asserted above) remain.
        // (Pre-change the legend was a static sibling and always rendered; this
        // assertion was stale and asserted `findsOneWidget`.)
        expect(
          find.byType(SlotLegend),
          findsNothing,
          reason:
              'the legend is scoped to the selected-day builder and is '
              'suppressed while the re-anchored selection coverage is unknown '
              'during the month-step reload',
        );
        // The neutral selected-day loading placeholder stands in for the panel
        // (and the legend) while coverage is unknown — confirms WHY the legend
        // is absent here (not because it broke, but because the panel is parked).
        expect(
          find.byKey(const Key('schedule-selected-day-loading')),
          findsOneWidget,
          reason:
              'the selected-day loading placeholder replaces the panel + '
              'legend while the re-anchored selection coverage is unknown',
        );

        // ── Assertion 3: subtle inline reload indicator IS present ────────────
        // Scoped to the inline reload line's `Positioned` ancestor: the new
        // `_SelectedDayLoadingPlaceholder` (Key 'schedule-selected-day-loading')
        // also renders a `LinearProgressIndicator` when the re-anchored
        // selection is uncovered, so a global type count would now find 2. The
        // inline reload line is the only progress indicator inside a Positioned.
        expect(
          find.descendant(
            of: find.byType(Positioned),
            matching: find.byType(LinearProgressIndicator),
          ),
          findsOneWidget,
          reason:
              'a 2px top LinearProgressIndicator must signal the in-flight '
              'month-change reload',
        );
      },
    );

    testWidgets('error shows the retry control; tap retry re-fetches', (
      tester,
    ) async {
      await _pump(
        tester,
        overrides: <Object>[
          authProvider.overrideWith(
            () => _FixedAuth(UserRole.independentMaster),
          ),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.own(masterId: 'msst-test-master'),
          ),
          effectiveScheduleProvider.overrideWith2((_) => _ErrorSchedule()),
          weeklyScheduleProvider.overrideWith2(
            (_) => _WeeklyData(<WeeklySchedule>[_template()]),
          ),
        ],
      );

      expect(find.byKey(const Key('schedule-retry')), findsOneWidget);

      // Tapping retry invalidates the provider (re-runs build → error again).
      await tester.tap(find.byKey(const Key('schedule-retry')));
      await tester.pumpAndSettle();
      // Still on the error body (the fake always throws); the control survives.
      expect(find.byKey(const Key('schedule-retry')), findsOneWidget);
    });
  });

  // ── Past-day read-only + selected-day dot ─────────────────────────────────

  group('MasterScheduleScreen — past day + selected-day dot', () {
    testWidgets('past date hides the day pencil (read-only history)', (
      tester,
    ) async {
      // Build a week where a PAST day (yesterday, if in this week) is selected.
      // We select the Monday of the week; if Monday is in the past it must hide
      // the pencil. Skip when today IS Monday (no past day in the strip's start).
      final days = _weekWith(todayDay: _working, filler: _working);
      await _pump(tester, overrides: _editableData(days));

      final DateTime mondayOfWeek = _weekStart;
      if (mondayOfWeek.isBefore(_today)) {
        await _selectStripDay(tester, mondayOfWeek.day);
        // Past day selected → pencil + day-action buttons hidden.
        expect(find.byKey(const Key('schedule-day-pencil')), findsNothing);
        expect(find.byKey(const Key('schedule-add-hours')), findsNothing);
      } else {
        // Today is Monday — the present-day pencil is shown instead.
        expect(find.byKey(const Key('schedule-day-pencil')), findsOneWidget);
      }
    });

    // CONTRACT (changed): the under-number dot marks the SELECTED day ONLY — it
    // does NOT mark a non-selected day even when that day carries a schedule
    // override. (Previously the dot was tied to `hasOverride && !selected`; this
    // test passed only COINCIDENTALLY because the overridden day happened to be
    // the selected day. The user asked for the dot to track selection alone.)
    //
    // Setup: make a non-today day in the week a custom OVERRIDE while today
    // stays a plain templated working day. Today is selected on mount. We then
    // assert at the strip level:
    //   • the overridden, NON-selected day carries NO dot, even though it has an
    //     override (the exact behaviour the user asked for); and
    //   • the SELECTED day carries the dot.
    // Skipped when today IS Monday (no distinct non-today day at index 0).
    testWidgets(
      'dot marks the selected day only — an overridden non-selected day shows '
      'NO dot',
      (tester) async {
        // Pick a non-today overridden day. Use Monday unless today is Monday,
        // in which case use Tuesday so the overridden day differs from today.
        final bool todayIsMonday = _dateOnly(_weekStart) == _today;
        final int overrideIndex = todayIsMonday ? 1 : 0;
        final DateTime overrideDate = _weekStart.add(
          Duration(days: overrideIndex),
        );

        final List<EffectiveDay> days = <EffectiveDay>[
          for (int i = 0; i < 7; i++)
            if (_dateOnly(_weekStart.add(Duration(days: i))) == _today)
              _working(_today)
            else if (i == overrideIndex)
              _custom(_weekStart.add(Duration(days: i)))
            else
              _working(_weekStart.add(Duration(days: i))),
        ];
        await _pump(tester, overrides: _editableData(days));

        // The overridden day is NOT today/selected → its WeekStripDay must have
        // selected == false (and may carry hasOverride), and its dot must be
        // transparent. Today's WeekStripDay must be selected with a visible dot.
        final WeekStripDay overrideCell = _stripCellForDay(
          tester,
          overrideDate.day,
        );
        final WeekStripDay selectedCell = _stripCellForDay(tester, _today.day);

        expect(
          overrideCell.selected,
          isFalse,
          reason:
              'the overridden day must not be the selected day in this case',
        );
        expect(
          selectedCell.selected,
          isTrue,
          reason: 'today is selected on mount',
        );

        // The dot tracks selection: hidden under the overridden non-selected
        // day, visible under the selected day.
        expect(
          _dotColorForDay(tester, overrideDate.day),
          Colors.transparent,
          reason: 'an overridden, NON-selected day must NOT show the dot',
        );
        expect(
          _dotColorForDay(tester, _today.day),
          BrandColors.accentDeep,
          reason: 'the selected day must show the dot',
        );
      },
    );
  });

  // ── Header-alignment regression (VelvetTopBar shared widget contract) ───────
  //
  // BUG (now fixed): MasterScheduleScreen used a Material AppBar while
  // MasterProfileScreen used a custom 48 dp VelvetTopBar, causing the back
  // arrow + title to be misaligned across the two screens. The fix extracted
  // VelvetTopBar into lib/shared/widgets/velvet_top_bar.dart and replaced the
  // AppBar in the schedule screen with it.
  //
  // The durable guard is STRUCTURAL, not golden-based (regenerated goldens are
  // self-referential and do not prevent visual-divergence regressions):
  //   1. VelvetTopBar is present — the schedule screen renders the shared bar.
  //   2. AppBar is absent       — the old Material AppBar is NOT reintroduced.
  //   3. Title text matches scheduleTitle and a NeumorphicIconButton back arrow
  //      is present — alignment contract is fully enforced.
  //
  // Assertions (1) and (2) FAIL on the pre-fix code (AppBar present, no
  // VelvetTopBar) and PASS on the fixed code. Any future refactor that
  // accidentally swaps VelvetTopBar back to AppBar will be caught immediately.

  group('MasterScheduleScreen — header alignment regression (VelvetTopBar)', () {
    testWidgets('renders VelvetTopBar and NOT a Material AppBar '
        '(regression: schedule screen was misaligned vs profile screen)', (
      tester,
    ) async {
      // Any valid data state works — we need the screen to build fully so we
      // can walk the widget tree. Use the simplest editable case (working day).
      final days = _weekWith(todayDay: _working, filler: _working);
      await _pump(tester, overrides: _editableData(days));

      // ── Assertion 1: shared VelvetTopBar is present (exactly one) ────────
      // FAILS on the pre-fix code (no VelvetTopBar in the schedule screen).
      expect(
        find.byType(VelvetTopBar),
        findsOneWidget,
        reason:
            'MasterScheduleScreen must render the shared VelvetTopBar widget '
            'so header alignment matches MasterProfileScreen',
      );

      // ── Assertion 2: Material AppBar is absent ────────────────────────────
      // FAILS on the pre-fix code (AppBar was still present).
      expect(
        find.byType(AppBar),
        findsNothing,
        reason:
            'MasterScheduleScreen must NOT contain a Material AppBar — it '
            'was the root cause of the header misalignment vs the profile '
            'screen; VelvetTopBar is the replacement',
      );

      // ── Assertion 3: title text and back-arrow button rendered ────────────
      // Verifies the VelvetTopBar is correctly configured, not merely present.
      final l10n = _l10n(tester);
      expect(
        find.text(l10n.scheduleTitle),
        findsOneWidget,
        reason: 'Header title must be scheduleTitle ("Графік роботи")',
      );
      expect(
        find.byType(NeumorphicIconButton),
        findsOneWidget,
        reason:
            'VelvetTopBar must render a NeumorphicIconButton back arrow, '
            'confirming the onBack handler is wired',
      );
    });

    testWidgets(
      'NeumorphicIconButton back arrow carries the correct semantic label',
      (tester) async {
        final days = _weekWith(todayDay: _working, filler: _working);
        await _pump(tester, overrides: _editableData(days));

        // The semantic label drives accessibility and is passed from
        // l10n.registerBackStep ("Назад"). Assert via Semantics finder so the
        // test is coupled to the accessible name, not a visible text string.
        final l10n = _l10n(tester);
        expect(
          find.bySemanticsLabel(l10n.registerBackStep),
          findsOneWidget,
          reason:
              'Back arrow must carry the localised semantic label from '
              'l10n.registerBackStep so screen readers announce it correctly',
        );
      },
    );

    // ── Mirror guard: the CTA DESTINATION uses the shared header too ──────────
    //
    // The header-alignment contract (shared VelvetTopBar, never a Material
    // AppBar) must hold on the screen the schedule empty-state / banner /
    // weekly-card CTA routes to — otherwise the back arrow + title jump
    // vertically as the user crosses the CTA. Phase 15.5 repoints that CTA at
    // the real `WeeklyTemplateEditorScreen`, so this mirror guard now navigates
    // to it (via the production authRedirect router) and asserts it renders the
    // shared VelvetTopBar and NOT an AppBar. It locks any calendar-CTA-reachable
    // screen to the shared header — a future destination that reintroduces a
    // Material AppBar will be caught immediately.
    testWidgets(
      'CTA destination (weekly-template editor) renders VelvetTopBar and NOT a '
      'Material AppBar (mirror of the schedule-screen header guard)',
      (tester) async {
        final days = _weekWith(todayDay: _noSchedule, filler: _working);
        final container = await _pumpGuarded(
          tester,
          overrides: _editableData(days),
        );
        addTearDown(container.dispose);

        // Navigate via the real CTA so we assert the ACTUAL reachable screen.
        await tester.ensureVisible(
          find.byKey(const Key('no-schedule-add-hours')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('no-schedule-add-hours')));
        await tester.pumpAndSettle();

        // We are on the destination editor.
        expect(find.byType(WeeklyTemplateEditorScreen), findsOneWidget);

        // It uses the shared VelvetTopBar …
        expect(
          find.byType(VelvetTopBar),
          findsOneWidget,
          reason:
              'the CTA destination must render the shared VelvetTopBar so its '
              'header aligns with the schedule screen the user came from',
        );
        // … and NOT a Material AppBar.
        expect(
          find.byType(AppBar),
          findsNothing,
          reason:
              'the CTA destination must NOT contain a Material AppBar — the '
              'header would otherwise jump vertically across the CTA',
        );
      },
    );
  });

  // ── Month-navigator two-row header (intended design change) ────────────────
  //
  // DESIGN CHANGE (user-requested, intended): the month-navigator center title
  // changed from a SINGLE-LINE `Text(VelvetText.subheading())` ("<month>
  // <year>") to a centered TWO-ROW `Column` — the month name on row 1 and the
  // year on row 2, both using the smaller `VelvetText.monthNavTitle` (14sp),
  // wrapped in a `MergeSemantics`. The 5 full-screen goldens were re-blessed for
  // this pixel shift, but goldens are self-referential. THIS structural guard
  // asserts the layout INTENT independently of any pixel snapshot, so the
  // two-row stack cannot silently regress back to a single combined line.
  //
  // The screen anchors `_visibleMonth` to the device "today", so the expected
  // month name + year are computed from `_today` (NOT hardcoded). `monthNominative`
  // returns the Ukrainian nominative month name for the test locale.
  group('MasterScheduleScreen — month navigator two-row header', () {
    testWidgets(
      'month name and year render as TWO separate Texts, stacked vertically '
      '(month above year), wrapped in MergeSemantics — not one combined line',
      (tester) async {
        final days = _weekWith(todayDay: _working, filler: _working);
        await _pump(tester, overrides: _editableData(days));

        // The visible month is today's month (the screen anchors on `now()`).
        final String monthName = monthNominative(_today.month);
        final String yearLabel = '${_today.year}';

        // ── Assertion 1: month and year are TWO SEPARATE Text widgets ─────────
        // (NOT a single combined "<month> <year>" Text). The pre-change code had
        // one Text — so the combined finder matched and these two did not.
        // Found by Key (not `find.text(monthName)`) so the finder itself stays
        // locale-proof; the content check right below still pins the RENDERED
        // value against `monthNominative` — the assertion this test exists for.
        final Finder monthText = find.byKey(
          const Key('schedule-month-nav-month-text'),
        );
        final Finder yearText = find.byKey(
          const Key('schedule-month-nav-year-text'),
        );
        expect(
          monthText,
          findsOneWidget,
          reason: 'the month name renders as its own Text node',
        );
        expect(
          tester.widget<Text>(monthText).data,
          monthName,
          reason: 'the month Text node must render the current month name',
        );
        expect(
          yearText,
          findsOneWidget,
          reason: 'the year renders as its own Text node',
        );
        expect(
          tester.widget<Text>(yearText).data,
          yearLabel,
          reason: 'the year Text node must render the current year',
        );
        // The combined single-line label must NOT exist (regression guard
        // against collapsing the two rows back into one Text). This asserts
        // ABSENCE, so there is no single widget to key on; `monthName` /
        // `yearLabel` are computed via the same `monthNominative` derivation
        // production uses, not a hardcoded copy string, so the finder tracks
        // whatever the app actually renders in either locale.
        // i18n-finder-ok: computed from monthNominative(), same source as
        // production — not a hardcoded literal.
        expect(
          find.text('$monthName $yearLabel'),
          findsNothing,
          reason:
              'month + year must be two separate rows, not one combined Text',
        );

        // ── Assertion 2: month is stacked ABOVE the year (vertical order) ─────
        // Both Texts share the same centering Column; compare their global dy so
        // the test pins the vertical arrangement, not just co-existence.
        final Offset monthOffset = tester.getTopLeft(monthText);
        final Offset yearOffset = tester.getTopLeft(yearText);
        expect(
          monthOffset.dy < yearOffset.dy,
          isTrue,
          reason:
              'the month name must sit on the row ABOVE the year (two-row stack)',
        );
        // They are co-descendants of a single Column (the two-row stack).
        expect(
          find.ancestor(of: monthText, matching: find.byType(Column)),
          findsWidgets,
        );
        expect(
          find.ancestor(of: yearText, matching: find.byType(Column)),
          findsWidgets,
        );

        // ── Assertion 3: the split stays accessible via MergeSemantics ────────
        // The two Text nodes are wrapped in a MergeSemantics so TalkBack still
        // announces a single "<month> <year>" — assert it wraps BOTH rows.
        expect(
          find.ancestor(of: monthText, matching: find.byType(MergeSemantics)),
          findsOneWidget,
          reason: 'the month row must live under a MergeSemantics',
        );
        expect(
          find.ancestor(of: yearText, matching: find.byType(MergeSemantics)),
          findsOneWidget,
          reason:
              'the year row must live under the SAME MergeSemantics so the '
              'split stays a single accessible announcement',
        );
      },
    );
  });

  // ── Week-strip overflow regression (narrow phone widths) ──────────────────
  //
  // The seven WeekStripDay cells used to be laid out with
  // MainAxisAlignment.spaceBetween over intrinsic-width children, which cannot
  // shrink → a ~46px RenderFlex right-overflow on normal phone widths. The
  // cells are now Expanded (sharing the row) and the day disc is wrapped in a
  // FittedBox, so the strip fits any width. This test pins a narrow phone width
  // and fails if a RenderFlex overflow is ever reintroduced.
  group('MasterScheduleScreen — week strip fits narrow widths', () {
    testWidgets('no RenderFlex overflow at 320 logical px', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final List<EffectiveDay> days = _weekWith(
        todayDay: _working,
        filler: _working,
      );
      await _pump(tester, overrides: _editableData(days));

      // A RenderFlex overflow is reported as an exception during layout/paint;
      // takeException returns null only when the strip fits. This is the exact
      // guard for the original ~46px right-overflow bug.
      expect(tester.takeException(), isNull);
      expect(find.byType(WeekStripDay), findsNWidgets(7));
    });
  });

  // ── Jump-to-changed-day + show-changes-immediately (the fix under test) ─────
  //
  // `_openDayOverride` now awaits the sheet's `Future<DateTime?>`. On a non-null
  // result it (a) moves `_selected` onto the edited date and (b) awaits the
  // same-range `effectiveScheduleProvider` refetch so the selected-day panel
  // shows the JUST-SAVED override immediately — never the stale pre-save day.
  // The `_lastDaysRange` guard makes the same-range post-save reload skip the
  // `_lastDays` snapshot (else the panel would render pre-save intervals) while
  // a month STEP still serves the snapshot (no loading flash).
  //
  // These tests drive the REAL OverridesNotifier + EffectiveScheduleNotifier
  // against `_StatefulFakeScheduleRepository` (only the repo is overridden), so
  // the whole save → invalidate → refetch → re-select chain runs for real.
  group('MasterScheduleScreen — save jumps to + shows the changed day', () {
    testWidgets(
      'saving a per-date override (adds a pause) on the selected day shows the '
      'fresh override immediately — no stale pre-save intervals, no flash',
      (tester) async {
        // Today opens with a SOLID 09:00–18:00 day (NO interior pause). The
        // override save splits it into 09:00–13:00 · 14:00–18:00 (a 13:00–14:00
        // pause). Pre-save the panel must show ZERO interior break cells;
        // post-save it must show some — proving the fresh data is rendered.
        final container = await _pumpOverrideFlow(tester, edited: _today);

        // Pre-save: the selected (today) panel has NO interior pause.
        expect(_interiorBreakCount(tester), 0);

        await _editSelectedDayAddingPause(tester);

        // The save ran exactly once through the real notifier → repo.
        expect(_repoOf(container).putCount, 1);
        // Selection stayed on the edited date.
        expect(find.byKey(const Key('schedule-day-pencil')), findsOneWidget);
        // Post-save: the panel now renders the FRESH override — the 13:00–14:00
        // pause is present as interior break cells. A regression that served
        // the stale `_lastDays` snapshot would still show zero here.
        expect(
          _interiorBreakCount(tester),
          greaterThan(0),
          reason:
              'the just-saved pause must be visible immediately; a stale '
              '`_lastDays` snapshot would still show the pre-save solid day',
        );

        // Real notifiers park a 5-min keepAlive release timer; drain it so the
        // FakeAsync teardown sees zero pending timers (test-side hygiene only).
        await _drainKeepAliveTimers(tester);
      },
    );

    testWidgets(
      'editing a day that is NOT the currently-selected day moves `_selected` '
      'onto the changed date and renders its fresh override',
      (tester) async {
        // Find a future day in the visible week (editable; pencil shown). Skip
        // when today is the week's last editable day (no distinct future day).
        final DateTime? future = _futureDayInWeek();
        if (future == null) {
          // Degenerate week position — covered by the selected-day case above.
          return;
        }

        final container = await _pumpOverrideFlow(tester, edited: future);

        // Select the future day (moving `_selected` off today onto it), then
        // edit it. The fix sets `_selected` to the sheet's returned date and
        // re-reads it fresh.
        await _selectStripDay(tester, future.day);
        // Pre-save the future day is a solid 09:00–18:00 (no pause).
        expect(_interiorBreakCount(tester), 0);

        await _editSelectedDayAddingPause(tester);

        expect(_repoOf(container).putCount, 1);
        // `_selected` is on the edited (future) day: its strip cell is the lone
        // selected WeekStripDay. A regression dropping `_selected.value =
        // changed` in `_openDayOverride` would leave selection where it was.
        expect(
          _selectedStripDayNumber(tester),
          future.day,
          reason: '_openDayOverride must move `_selected` onto the saved date',
        );
        // The panel header now shows the edited (future) date's fresh override:
        // the interior pause is rendered.
        expect(
          _interiorBreakCount(tester),
          greaterThan(0),
          reason:
              'after save the panel must focus the edited date and show its '
              'fresh pause immediately',
        );

        // Drain the real notifiers' 5-min keepAlive release timer (hygiene).
        await _drainKeepAliveTimers(tester);
      },
    );

    testWidgets(
      'a month STEP still serves the cached snapshot (no flash) — the '
      '`_lastDaysRange` guard distinguishes a step from a same-range reload',
      (tester) async {
        // This pins the OTHER half of the `_lastDaysRange` branch: stepping the
        // month (a DIFFERENT range key) must keep the previous content + show
        // the inline indicator, NOT a full-screen spinner. A regression that
        // dropped the range tag (served stale on EVERY reload, or NEVER) would
        // break exactly one of this assertion and the freshness assertions
        // above — together they fence the guard on both sides.
        final ScheduleRange month1 = ScheduleRange.month(_today);
        final List<EffectiveDay> days = _weekWith(
          todayDay: _working,
          filler: _working,
        );
        await _pump(
          tester,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2(
              (_) => _MonthAwareSchedule(month1, days),
            ),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[_template()]),
            ),
          ],
        );

        expect(find.byType(WeekStripDay), findsNWidgets(7));

        final l10n = _l10n(tester);
        await tester.tap(find.bySemanticsLabel(l10n.scheduleNextMonth));
        await tester.pump();

        // Month step → previous content retained, inline indicator, NO spinner.
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(WeekStripDay), findsNWidgets(7));
        // The inline reload line lives in the calendar Stack inside a
        // `Positioned` (master_schedule_screen.dart:~493). Scope the assertion
        // to THAT indicator specifically: a global `LinearProgressIndicator`
        // count now also catches the new `_SelectedDayLoadingPlaceholder`
        // indicator (Key 'schedule-selected-day-loading'), which legitimately
        // renders when the re-anchored selection is not yet covered by the
        // cached range. The intent of this test — cached snapshot served +
        // inline reload shown — is preserved by pinning the inline one by its
        // `Positioned` ancestor (the placeholder is NOT inside a Positioned).
        expect(
          find.descendant(
            of: find.byType(Positioned),
            matching: find.byType(LinearProgressIndicator),
          ),
          findsOneWidget,
          reason:
              'the inline reload line (in the calendar Stack Positioned) '
              'must show during the month-step reload',
        );
        // The new placeholder ALSO renders after a month step (the re-anchored
        // selection is outside the cached range) — that is correct behavior.
        expect(
          find.byKey(const Key('schedule-selected-day-loading')),
          findsOneWidget,
          reason:
              'the re-anchored selection is uncovered by the cached range, so '
              'the neutral placeholder renders alongside the inline reload line',
        );
      },
    );
  });

  // ── REGRESSION (QA GATE): seamless-retention + read-after-write coherence ───
  //
  // The exact on-device bug that shipped despite the OLD green save-flow tests:
  // on a same-range post-save reload, Riverpod 3.1 `ref.invalidate` /
  // dependency-driven rebuild is SEAMLESS — the in-flight `AsyncLoading` RETAINS
  // the previous (pre-save) `.value` via `copyWithPrevious`. The old tests used a
  // zero-latency read-your-writes fake AND asserted only the FINAL settled frame
  // (`pumpAndSettle`), so they never observed the in-flight window where the
  // stale value leaked through and got re-rendered + re-cached.
  //
  // These two tests park the post-save effective fetch on a Completer the test
  // controls, so the reload is observably IN FLIGHT across an intermediate
  // `pump()`. They drive the REAL OverridesNotifier + EffectiveScheduleNotifier
  // (only `scheduleRepositoryProvider` is overridden), so the genuine reactive
  // `overridesProvider` watch is exercised.
  //
  // Both FAIL on the pre-fix code (where `effective_schedule_notifier.build` did
  // NOT watch `overridesProvider` and the screen keyed the reload off
  // `value == null`): the retained pre-save day would render the pre-save solid
  // grid during the in-flight frame (test #2) and the screen would never issue a
  // genuine refetch for the just-written override (test #3). Verified by reverting
  // the fix — see the QA report.
  group('MasterScheduleScreen — seamless-retention regression (QA gate)', () {
    testWidgets(
      'the in-flight post-save reload does NOT render the retained pre-save '
      'intervals: the screen shows the loading gate, then the FRESH override',
      (tester) async {
        // Today opens as a SOLID 09:00–18:00 day (zero interior pauses). The
        // override adds a 13:00–14:00 pause → post-save the day has interior
        // break cells. The post-save effective fetch is parked on a Completer.
        final repo = _CompleterScheduleRepository(
          targetDate: _today,
          preSave: _solidWorking(_today),
          postSave: EffectiveDay(
            date: _today,
            source: EffectiveSource.overrideCustom,
            intervals: <WorkInterval>[
              _interval(9, 0, 13, 0),
              _interval(14, 0, 18, 0),
            ],
          ),
        );

        final container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
          ].cast(),
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: _router(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pre-save: the selected (today) panel renders the SOLID day — zero
        // interior pauses.
        expect(_interiorBreakCount(tester), 0);

        // Open the override sheet for today, add the break, and save. The sheet's
        // own provider reload (`listOverrides`) settles synchronously; only the
        // SCREEN's post-save effective refetch is parked on the Completer.
        await tester.tap(find.byKey(const Key('schedule-day-pencil')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('override-add-break')));
        await tester.tap(find.byKey(const Key('override-add-break')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('override-save')));
        await tester.tap(find.byKey(const Key('override-save')));

        // Drive frames WITHOUT settling (pumpAndSettle would hang on the parked
        // Completer). The put has landed; the post-save effective refetch is now
        // in flight (parked). This is the EXACT window the bug lived in.
        await tester.pump();
        await tester.pump();

        // The write happened …
        expect(repo.putCount, 1);
        // … and a post-save effective fetch is parked (in flight).
        expect(
          repo.pendingPostSaveFetch,
          isNotNull,
          reason:
              'the post-save effective reload must be a genuine refetch '
              '(in flight), not a copyWithPrevious-retained snapshot',
        );
        expect(repo.pendingPostSaveFetch!.isCompleted, isFalse);

        // ── THE GUARD ───────────────────────────────────────────────────────
        // During the in-flight reload the screen MUST NOT render the retained
        // pre-save SOLID day. It routes through the loading gate instead. On the
        // pre-fix code the seamless-retained pre-save value rendered here, so the
        // SOLID grid (zero interior pauses) was on screen — the stale frame the
        // user saw. We assert the stale pre-save grid is NOT shown: either the
        // spinner gate is up (no SlotChips) OR — if any chips render — they are
        // never the pre-save solid composition. The robust, locale-independent
        // signal is the absence of the pre-save grid's full 18-cell solid
        // availability with zero breaks while NOT yet showing the fresh pause.
        final bool spinnerUp = find
            .byType(CircularProgressIndicator)
            .evaluate()
            .isNotEmpty;
        if (!spinnerUp) {
          // If content is on screen at all during the in-flight reload, it must
          // not be the stale pre-save solid day (which had availableCount==18,
          // breaks==0). The fresh pause has not resolved yet, so the only way
          // to avoid the stale render is the loading gate → this branch should
          // not be reached on the fixed code. Fail loudly if it is.
          fail(
            'in-flight post-save reload rendered content instead of the '
            'loading gate — the seamless-retained pre-save day leaked through '
            '(the exact on-device bug)',
          );
        }
        // The pre-save solid grid is NOT on screen during the in-flight reload.
        expect(_interiorBreakCount(tester), 0);
        expect(find.byType(SlotChip), findsNothing);

        // ── Complete the parked refetch → the FRESH override resolves ─────────
        repo.pendingPostSaveFetch!.complete(
          repo._composeRange(repo._rangeFrom, repo._rangeTo),
        );
        await tester.pumpAndSettle();

        // Now the panel renders the fresh override: the 13:00–14:00 pause shows
        // as interior break cells. A regression that served the retained
        // pre-save snapshot would still show zero here.
        expect(
          _interiorBreakCount(tester),
          greaterThan(0),
          reason:
              'once the genuine refetch resolves the just-saved pause must '
              'render — proving the FRESH value, not the retained one, is shown',
        );

        // Drain the real notifiers' 5-min keepAlive release timer (hygiene).
        await _drainKeepAliveTimers(tester);
      },
    );

    testWidgets(
      'read-after-write coherence: the effective fetch reflecting the override '
      'fires strictly AFTER the write — the screen renders the refetched '
      'composition, not the seamless-retained previous value',
      (tester) async {
        final repo = _CompleterScheduleRepository(
          targetDate: _today,
          preSave: _solidWorking(_today),
          postSave: EffectiveDay(
            date: _today,
            source: EffectiveSource.overrideCustom,
            intervals: <WorkInterval>[
              _interval(9, 0, 13, 0),
              _interval(14, 0, 18, 0),
            ],
          ),
        );

        final container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
          ].cast(),
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: _router(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Capture the fetch count at the moment of the first (pre-save) render so
        // we can prove a SECOND, post-write fetch fired.
        final int fetchesBeforeSave = repo.effectiveFetchCount;
        expect(_interiorBreakCount(tester), 0);

        await tester.tap(find.byKey(const Key('schedule-day-pencil')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('override-add-break')));
        await tester.tap(find.byKey(const Key('override-add-break')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('override-save')));
        await tester.tap(find.byKey(const Key('override-save')));
        await tester.pump();
        await tester.pump();

        // A genuine post-write effective refetch fired (driven by the reactive
        // `overridesProvider` watch) — the count grew AND it happened after the
        // put. On the pre-fix code (build NOT watching overridesProvider) the
        // override save would NOT trigger an effective refetch via the
        // dependency at all.
        expect(repo.putCount, 1);
        expect(
          repo.effectiveFetchCount,
          greaterThan(fetchesBeforeSave),
          reason:
              'the override write must drive a fresh effective fetch via the '
              'reactive overridesProvider dependency (read-after-write)',
        );
        expect(repo.pendingPostSaveFetch, isNotNull);

        // Resolve the parked refetch with the composition that reflects the
        // write (postSave). The screen must render THIS, not the retained
        // pre-save value.
        repo.pendingPostSaveFetch!.complete(
          repo._composeRange(repo._rangeFrom, repo._rangeTo),
        );
        await tester.pumpAndSettle();

        expect(
          _interiorBreakCount(tester),
          greaterThan(0),
          reason:
              'the rendered grid must be the refetched post-write '
              'composition (with the pause), proving read-after-write coherence',
        );

        // Drain the real notifiers' 5-min keepAlive release timer (hygiene).
        await _drainKeepAliveTimers(tester);
      },
    );
  });

  // ── Weekly-template card pills are WEEK-SCOPED, not month-aggregate ─────────
  //
  // Behaviour change under guard (master_schedule_screen.dart `_templatePattern`
  // + the `schedule-weekly-pills-<7 bits Mon→Sun>` ValueKey on WeekdayPillRow):
  // the top template card's weekday pills now reflect ONLY the currently-
  // displayed week (`_weekStart`..+6), not a whole-month aggregate. A recurring
  // Mon+Wed template plus a single-date Friday override that exists ONLY in the
  // current week must light Mon+Wed+Fri (`...-1010100`) WHILE that week is shown,
  // and collapse to Mon+Wed (`...-1010000`) the moment the strip steps to an
  // adjacent week (whose Friday carries no override).
  //
  // DETERMINISM (M2 / Phase 15.2 device-weekday coupling): the test never reads
  // the real device weekday. Both the screen and the fixtures derive the visible
  // week from `_mondayOf(DateTime.now())` (the screen's `_weekStart` seam), so
  // the Friday under test is ALWAYS `_weekStart + 4` and next-week's Friday is
  // ALWAYS `_weekStart + 11` regardless of the run date. The fake grants
  // intervals to `_weekStart + 4` only, so the "Friday present" and "Friday
  // absent next week" assertions both run every day of the year.
  //
  // GOLDEN-NOT-ACCEPTANCE (Phase 15.2): the acceptance signal is the structural
  // ValueKey of the active weekday set, asserted to FLIP across `_stepWeek` — not
  // a regenerated PNG.
  //
  // TRUE REGRESSION GUARD: the override flows through the SAME `_DayIndex` /
  // `EffectiveDay` projection the screen uses (a real single-date
  // `ScheduleOverride.custom(start: thatFriday, end: thatFriday)` resolved into a
  // `CUSTOM_HOURS` `EffectiveDay` with non-empty intervals). Under the OLD
  // month-aggregate logic the Friday pill would stay lit on EVERY week of the
  // month, so the post-step assertion (`...-1010000`) would FAIL; under the new
  // week-scoped logic it passes.
  group('MasterScheduleScreen — weekly-template pills are week-scoped', () {
    // ISO Monday-first bit strings (Mon,Tue,Wed,Thu,Fri,Sat,Sun).
    const String monWedFri = 'schedule-weekly-pills-1010100';
    const String monWed = 'schedule-weekly-pills-1010000';

    testWidgets(
      'current-week-only Friday override lights Mon+Wed+Fri on the displayed '
      'week, then collapses to Mon+Wed on the next week',
      (tester) async {
        // Recurring Mon+Wed across this week and the two adjacent weeks, plus a
        // SINGLE-DATE Friday override that exists ONLY in the current week.
        final List<EffectiveDay> days = _monWedTemplateWithThisWeekFriday();
        await _pump(
          tester,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[_template()]),
            ),
          ],
        );

        // Displayed week (contains the Friday override) → Mon+Wed+Fri.
        expect(
          find.byKey(const ValueKey<String>(monWedFri)),
          findsOneWidget,
          reason:
              'the current week carries the one-off Friday override, so the '
              'pills must light Mon+Wed+Fri',
        );
        expect(
          find.byKey(const ValueKey<String>(monWed)),
          findsNothing,
          reason: 'the Friday pill must be lit while its week is displayed',
        );

        // ── Step to the NEXT week (forward chevron, by its localised semantic
        // label — the same path `_stepWeek(1)` drives). ───────────────────────
        final l10n = _l10n(tester);
        await tester.tap(find.bySemanticsLabel(l10n.scheduleNextWeek));
        await tester.pumpAndSettle();

        // Next week's Friday has NO override → the pill set collapses to Mon+Wed.
        expect(
          find.byKey(const ValueKey<String>(monWed)),
          findsOneWidget,
          reason:
              'stepping to the next week (whose Friday has no override) must '
              'drop the Friday pill — week-scoped, not month-aggregate',
        );
        expect(
          find.byKey(const ValueKey<String>(monWedFri)),
          findsNothing,
          reason:
              'the one-off Friday must NOT bleed onto the next week (this is '
              'the exact assertion the old month-aggregate logic would fail)',
        );

        // ── Step BACK to the original week → Mon+Wed+Fri returns. ─────────────
        await tester.tap(find.bySemanticsLabel(l10n.schedulePrevWeek));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>(monWedFri)),
          findsOneWidget,
          reason: 'returning to the override week must restore the Friday pill',
        );

        // ── Step BACK one more (previous week) → Mon+Wed only. ────────────────
        await tester.tap(find.bySemanticsLabel(l10n.schedulePrevWeek));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>(monWed)),
          findsOneWidget,
          reason:
              'the previous week (no Friday override) must also show Mon+Wed '
              'only — confirming the override is scoped to its single week',
        );
        expect(find.byKey(const ValueKey<String>(monWedFri)), findsNothing);
      },
    );
  });

  // ── REGRESSION (QA GATE): month-boundary week-strip spillover days ──────────
  //
  // BUG (now fixed): when the visible week straddled a month boundary — e.g.
  // Mon 29 Jun 2026 → Sun 5 Jul 2026 with `_visibleMonth` resolved to JULY (the
  // majority month) — the trailing previous-month days (29–30 Jun) rendered as
  // NON-working even though the weekly template marked them working. Cause: the
  // `_range` getter keyed `effectiveScheduleProvider` on
  // `ScheduleRange.month(_visibleMonth)`, i.e. 1–31 Jul ONLY. The spillover days
  // 29–30 Jun were never fetched, so `_DayIndex.lookup` served a NO_SCHEDULE
  // fallback (empty intervals) → those strip cells rendered day-off.
  //
  // FIX: `_range` now returns the UNION of the visible month and the displayed
  // week (`from = min(firstOfMonth, weekStart)`, `to = max(lastOfMonth,
  // weekStart + 6)`), so a straddling week fetches from 29 Jun and the spillover
  // days resolve from their real effective schedule.
  //
  // This test reproduces the report EXACTLY: it navigates the screen to the
  // straddling week (Mon 29 Jun 2026 → Sun 5 Jul 2026) and asserts the 29-Jun
  // and 30-Jun strip cells render WORKING. The fake is RANGE-AWARE — it can only
  // serve a date that was actually fetched — so under the OLD month-only key the
  // 29/30-Jun cells fall outside the requested range and render day-off (the
  // assertion FAILS); under the union range they are in range and render working
  // (PASS). A second assertion pins the union directly: the requested range's
  // `from` must reach 29 Jun (≤), not start at 1 Jul.
  //
  // GOLDEN-NOT-ACCEPTANCE / M2 / M3: the acceptance signal is the STRUCTURAL
  // `WeekStripDay.working` flag on the spillover cells (read off the widget, not
  // a localised string or a PNG), plus the captured `ScheduleRange.from`.
  group('MasterScheduleScreen — month-boundary strip spillover (QA gate)', () {
    // The report's straddling week. 29 Jun 2026 IS a Monday, so its `_mondayOf`
    // is itself; Thursday (2 Jul) lives in July → `_visibleMonth` resolves to
    // July, the exact "majority month" shape from the bug report.
    final DateTime reportWeekMon = DateTime(2026, 6, 29);

    /// Whole-week delta from the device week to [reportWeekMon] — drives the
    /// week chevron a deterministic number of times regardless of run date.
    int weekStepsTo(DateTime targetMon) {
      final int days = _dateOnly(targetMon).difference(_weekStart).inDays;
      return days ~/ 7;
    }

    /// Reads the [WeekStripDay] cell rendered for day-of-month [dayNumber] (the
    /// strip shows one cell per visible-week date; day numbers are unique within
    /// a 7-day window). M2: structural — returns the widget, not a string.
    WeekStripDay stripCell(WidgetTester tester, int dayNumber) {
      return tester
          .widgetList<WeekStripDay>(find.byType(WeekStripDay))
          .singleWhere((WeekStripDay c) => c.day == dayNumber);
    }

    testWidgets(
      'a week straddling Jun→Jul (visible month = July) renders the 29-Jun and '
      '30-Jun spillover cells as WORKING — union range fetches them, not the '
      'month-only range (which left them day-off)',
      (tester) async {
        _PerWeekdayRangeSchedule.observedRanges.clear();
        addTearDown(_PerWeekdayRangeSchedule.observedRanges.clear);

        await _pump(
          tester,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2(
              (_) => _PerWeekdayRangeSchedule(),
            ),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[_template()]),
            ),
          ],
        );

        // Navigate from the device week onto the report's straddling week by
        // stepping the week chevron the deterministic number of times. Tapping
        // the chevron drives the exact `_stepWeek` path production uses (which
        // also recomputes `_visibleMonth` to the majority month → July here).
        final l10n = _l10n(tester);
        final int steps = weekStepsTo(reportWeekMon);
        final String chevron = steps >= 0
            ? l10n.scheduleNextWeek
            : l10n.schedulePrevWeek;
        for (int i = 0; i < steps.abs(); i++) {
          await tester.tap(find.bySemanticsLabel(chevron));
          await tester.pumpAndSettle();
        }

        // Sanity: we are on the straddling week — all seven cells present, and
        // the 29/30-Jun spillover cells carry the previous month (inMonth=false)
        // while the July majority days carry inMonth=true. This pins that the
        // navigation actually landed on the boundary week (not some other week).
        expect(find.byType(WeekStripDay), findsNWidgets(7));
        expect(
          stripCell(tester, 29).inMonth,
          isFalse,
          reason: '29 Jun is a previous-month spillover day in a July view',
        );
        expect(
          stripCell(tester, 30).inMonth,
          isFalse,
          reason: '30 Jun is a previous-month spillover day in a July view',
        );
        expect(
          stripCell(tester, 2).inMonth,
          isTrue,
          reason: '2 Jul belongs to the visible (July) month',
        );

        // ── THE REGRESSION ASSERTION ──────────────────────────────────────────
        // Mon 29 Jun + Tue 30 Jun are template working days. Under the OLD
        // `ScheduleRange.month(July)` key these dates were never fetched → the
        // range-aware fake never served them → `_DayIndex` fell back to
        // NO_SCHEDULE → `working == false`. Under the union range they ARE
        // fetched → `working == true`. This is the cell-level proof of the fix.
        expect(
          stripCell(tester, 29).working,
          isTrue,
          reason:
              'Mon 29 Jun is a template working day; the union range must fetch '
              'it so the spillover cell renders WORKING (FAILS on month-only)',
        );
        expect(
          stripCell(tester, 30).working,
          isTrue,
          reason:
              'Tue 30 Jun is a template working day; the union range must fetch '
              'it so the spillover cell renders WORKING (FAILS on month-only)',
        );

        // ── UNION-RANGE PROOF ─────────────────────────────────────────────────
        // Directly assert the screen queried a range whose `from` reaches the
        // spillover days (≤ 29 Jun), not one that starts at 1 Jul. This pins the
        // fix at the source — the `_range` getter — independent of the cells.
        final bool fetchedSpillover = _PerWeekdayRangeSchedule.observedRanges
            .any((ScheduleRange r) => !r.from.isAfter(DateTime(2026, 6, 29)));
        expect(
          fetchedSpillover,
          isTrue,
          reason:
              'the union range must request from ≤ 29 Jun (the spillover days); '
              'the old month-only range started at 1 Jul and never fetched them',
        );
      },
    );
  });

  // ── REGRESSION (QA GATE): the selection follows the visible week step ───────
  //
  // BUG (now fixed): `_stepWeek` / `_stepMonth` shifted the visible window
  // (`_weekStart` / `_visibleMonth`, and therefore `_range`) but left the
  // `_selected` ValueNotifier pointing at the ORIGINALLY-selected date. After
  // stepping forward two weeks the still-selected date fell OUTSIDE the freshly
  // fetched `_range`, so `_DayIndex.lookup(oldSelected)` returned the NO_SCHEDULE
  // fallback (empty intervals) → the selected-day detail panel wrongly rendered
  // the "no working hours" banner (`scheduleNoScheduleDay`) for what is, on its
  // own weekday, a working day.
  //
  // FIX: `_stepWeek` / `_stepMonth` re-anchor `_selected` into the new visible
  // week, preserving the weekday column:
  //   offset = (_selected - oldWeekStart).inDays.clamp(0, 6)   (_selectedWeekdayOffset)
  //   _selected = _dateOnly(newWeekStart + offset days)
  // so the selection is always inside `_range` and resolves real data.
  //
  // HONEST FAKE / TRUE REGRESSION: this reuses `_PerWeekdayRangeSchedule`, which
  // serves a working day for EVERY in-range Monday/Tuesday and is RANGE-AWARE —
  // it can only return a date that was actually fetched. So the old code's stale
  // selection (a date two weeks in the past, never inside the stepped `_range`)
  // would resolve NO_SCHEDULE → the banner appears → these assertions FAIL.
  // Under the fix the selection re-anchors to the same weekday two weeks later
  // (still Mon/Tue → working, in range) → no banner → PASS.
  //
  // M2 / M3 / GOLDEN-NOT-ACCEPTANCE: finders use the source `Key`
  // (`no-schedule-banner`) and the localised summary string read via
  // AppLocalizations — never a raw literal — plus the structural `selected` flag
  // off the `WeekStripDay` cells. No PNG is the acceptance signal.
  group('MasterScheduleScreen — selection follows week steps', () {
    /// The current week's Monday (offset 0) is always a `_PerWeekdayRangeSchedule`
    /// working day, regardless of run date, so selecting it is deterministic.
    final DateTime currentMonday = _weekStart;

    // Step forward SIX weeks. Six is the smallest count that guarantees the
    // visible window has crossed into a later month on EVERY run date, so the
    // originally-selected Monday is provably OUTSIDE the new `_range` (the union
    // of the visible month + visible week). That is precisely the condition under
    // which the OLD stale `_selected` resolves to a NO_SCHEDULE fallback → the
    // banner appears. (Two weeks could stay inside the same month, leaving the
    // stale date in-range and masking the bug; six weeks never can.)
    const int forwardSteps = 6;

    testWidgets('selecting a working weekday then stepping the week forward keeps the '
        'selection on a working day (no NO_SCHEDULE banner) — selection '
        're-anchors into the visible week instead of going stale', (tester) async {
      await _pump(
        tester,
        overrides: <Object>[
          authProvider.overrideWith(
            () => _FixedAuth(UserRole.independentMaster),
          ),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.own(masterId: 'msst-test-master'),
          ),
          effectiveScheduleProvider.overrideWith2(
            (_) => _PerWeekdayRangeSchedule(),
          ),
          weeklyScheduleProvider.overrideWith2(
            (_) => _WeeklyData(<WeeklySchedule>[_template()]),
          ),
        ],
      );

      // ── Select a KNOWN working weekday (Monday) in the current week. ───────
      await _selectStripDay(tester, currentMonday.day);

      // The selected day is Monday → a working day → the detail panel shows the
      // working-hours summary, NOT the NO_SCHEDULE banner.
      final l10n = _l10n(tester);
      expect(
        find.byKey(const Key('no-schedule-banner')),
        findsNothing,
        reason:
            'Monday is a working day; its detail panel must NOT show the '
            'no-working-hours banner before any week step',
      );
      expect(
        find.text(
          l10n.scheduleDaySummaryWorking(
            summariseSpan(_templateWorking(currentMonday).intervals),
          ),
        ),
        findsOneWidget,
        reason: 'the selected working day must render its hours summary',
      );
      // Sanity: the selected strip cell is Monday.
      expect(_selectedStripDayNumber(tester), currentMonday.day);

      // ── Step the next-week chevron (the exact `_stepWeek(1)` path). ────────
      for (int i = 0; i < forwardSteps; i++) {
        await tester.tap(find.bySemanticsLabel(l10n.scheduleNextWeek));
        await tester.pumpAndSettle();
      }

      // (1) THE REGRESSION ASSERTION — the detail panel must NOT show the
      // NO_SCHEDULE "no working hours" banner. The OLD `_stepWeek` left
      // `_selected` on the original Monday, now six weeks (and at least one
      // month) outside the stepped `_range`, so `_DayIndex.lookup` returned the
      // NO_SCHEDULE fallback and this banner rendered for a working weekday.
      // The re-anchor keeps the selection on an in-range working weekday → no
      // banner. (FAILS on the pre-fix code, PASSES on the fix.)
      expect(
        find.byKey(const Key('no-schedule-banner')),
        findsNothing,
        reason:
            'after the week steps the selection must re-anchor to an '
            'in-range working weekday — the stale-selection NO_SCHEDULE banner '
            'is the exact regression this pins',
      );
      // Neither NO_SCHEDULE copy variant may render.
      expect(find.text(l10n.scheduleNoScheduleDay), findsNothing);
      expect(find.text(l10n.scheduleNoSchedulePeriod), findsNothing);

      // (2) The selection now sits on a date WITHIN the currently-visible week
      // — specifically the same weekday N weeks later (Monday + 7*N days),
      // which is itself a `_PerWeekdayRangeSchedule` working day. This also
      // proves the selected strip cell is in-range (the old stale selection
      // had NO selected cell in the visible week at all).
      final DateTime expectedSelected = _dateOnly(
        currentMonday.add(const Duration(days: 7 * forwardSteps)),
      );
      expect(
        _selectedStripDayNumber(tester),
        expectedSelected.day,
        reason:
            'the selection must follow the week step to the same weekday '
            '$forwardSteps weeks later (preserving the Monday column), '
            'staying inside _range',
      );
      // Its resolved source is a real working day, so the summary renders.
      expect(
        find.text(
          l10n.scheduleDaySummaryWorking(
            summariseSpan(_templateWorking(expectedSelected).intervals),
          ),
        ),
        findsOneWidget,
        reason:
            'the re-anchored selection resolves to a real working day, so '
            'its hours summary — not the unset/no-schedule copy — renders',
      );
    });

    // ── REGRESSION (QA GATE): the loading-flash window the settled tests skip ──
    //
    // The forward-step test above (and the month-step tests) call
    // `pumpAndSettle`, which fast-forwards PAST the `AsyncLoading` window where
    // the flash actually occurred: while the new range is still in flight, the
    // re-anchored selection is not yet covered by the (stale) cached range, so
    // `_DayIndex.lookup` manufactures a NO_SCHEDULE fallback. The PRE-FIX code
    // rendered that fallback as a definitive day-off — the «Графік не задано»
    // summary + the NO_SCHEDULE banner — for one frame, then flipped to the
    // real working verdict once the fetch landed. That one-frame flash is the
    // bug. This test holds the window open with `_PendingNewRangeSchedule`
    // (whose new-range future stays PENDING on a Completer) and pumps a SINGLE
    // frame, asserting the neutral placeholder shows INSTEAD of the day-off
    // verdict, then resolves the Completer and asserts the working summary lands
    // and the placeholder is gone.
    //
    // Pre-fix this FAILS: the placeholder Key did not exist, and the no-banner /
    // not-unset assertions would fail (the banner + «Графік не задано» flashed
    // during the in-flight frame). Post-fix it PASSES.
    testWidgets('during the in-flight week-step reload the re-anchored working day '
        'shows the loading placeholder, NOT the NO_SCHEDULE day-off flash; then '
        'the working summary lands once the fetch resolves', (tester) async {
      _PendingNewRangeSchedule.reset();
      addTearDown(_PendingNewRangeSchedule.reset);

      await _pump(
        tester,
        overrides: <Object>[
          authProvider.overrideWith(
            () => _FixedAuth(UserRole.independentMaster),
          ),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.own(masterId: 'msst-test-master'),
          ),
          effectiveScheduleProvider.overrideWith2(
            (_) => _PendingNewRangeSchedule(),
          ),
          weeklyScheduleProvider.overrideWith2(
            (_) => _WeeklyData(<WeeklySchedule>[_template()]),
          ),
        ],
      );

      final l10n = _l10n(tester);

      // Select a KNOWN working weekday (Monday, offset 0) in the current week.
      await _selectStripDay(tester, currentMonday.day);
      expect(
        find.byKey(const Key('no-schedule-banner')),
        findsNothing,
        reason: 'Monday is a working day; no banner before any step',
      );

      // Step the prev-week chevron WITHOUT settling. Six steps guarantee the
      // re-anchored selection lands in a prior month outside the cached
      // (initial) range on EVERY run date — so `index.contains(selected)` is
      // false and the coverage is genuinely unknown. The new range's future is
      // PENDING on the Completer, so the AsyncLoading window stays open across
      // these single-frame pumps (NO `pumpAndSettle` — that would hang).
      for (int i = 0; i < forwardSteps; i++) {
        await tester.tap(find.bySemanticsLabel(l10n.schedulePrevWeek));
        await tester.pump();
      }

      // ── IN-FLIGHT FRAME ASSERTIONS — the heart of the regression. ──────────
      // The detail panel must show the neutral loading placeholder, NOT the
      // day-off verdict the pre-fix code flashed for the (not-yet-covered)
      // working weekday.
      expect(
        find.byKey(const Key('schedule-selected-day-loading')),
        findsOneWidget,
        reason:
            'while the re-anchored selection is uncovered during the in-flight '
            'reload, the neutral placeholder must render (this Key did not '
            'exist pre-fix)',
      );
      expect(
        find.byKey(const Key('no-schedule-banner')),
        findsNothing,
        reason:
            'the NO_SCHEDULE banner must NOT flash during the in-flight window '
            'for a day whose coverage is merely unknown — this is the bug',
      );
      expect(
        find.text(l10n.scheduleDaySummaryUnset),
        findsNothing,
        reason:
            'the «Графік не задано» day-off summary must NOT flash for the '
            're-anchored working day during the in-flight reload',
      );

      // ── Resolve the parked range → the reload settles. ─────────────────────
      _PendingNewRangeSchedule.resolvePending();
      await tester.pumpAndSettle();

      // Placeholder gone; the re-anchored Monday now resolves to a real working
      // day and renders its hours summary.
      expect(
        find.byKey(const Key('schedule-selected-day-loading')),
        findsNothing,
        reason: 'once the fetch lands the placeholder must be dismissed',
      );
      expect(
        find.byKey(const Key('no-schedule-banner')),
        findsNothing,
        reason: 'the settled re-anchored working day shows no banner',
      );
      final DateTime expectedSelected = _dateOnly(
        currentMonday.subtract(const Duration(days: 7 * forwardSteps)),
      );
      expect(
        find.text(
          l10n.scheduleDaySummaryWorking(
            summariseSpan(_templateWorking(expectedSelected).intervals),
          ),
        ),
        findsOneWidget,
        reason:
            'after the fetch resolves the re-anchored working weekday renders '
            'its hours summary — the verdict the placeholder deferred',
      );
    });
  });

  // ── REGRESSION (caching feature): bounded keepAlive serves a within-TTL ──────
  // revisit from cache (no refetch, no loading), then releases after the TTL.
  //
  // The shipped change keeps a successfully-fetched schedule range pinned via
  // `ref.keepAlive()` for a 5-min TTL (effective_schedule_notifier.dart /
  // overrides_notifier.dart). The user-visible win: paging month1 → month2 →
  // month1 within the TTL no longer flashes the loading placeholder, because the
  // month1 range instance is still alive and serves its cached data instantly —
  // its repository fetch is NOT issued a second time.
  //
  // This test drives the GENUINE notifiers (only `scheduleRepositoryProvider` is
  // overridden, with a per-range fetch counter), so the real keepAlive timers
  // run. It pins BOTH halves of the bound:
  //   • cache HIT: after paging away and BACK within the TTL, a single `pump()`
  //     shows the month1 content with NO `schedule-selected-day-loading`
  //     placeholder, and the month1 fetch count is still 1 (served from cache);
  //   • cache RELEASE: advancing fake time past the 5-min TTL while month1 is
  //     unwatched (we are on month2) lets the keepAlive link close; paging back
  //     to month1 then DOES re-fetch (count grows) — proving the cache is bounded,
  //     not a permanent leak.
  //
  // Against the PRE-cache (autoDispose) code the revisit re-fetched every time →
  // the placeholder flashed and the count grew on the within-TTL revisit, so the
  // cache-HIT assertions FAIL there and PASS now.
  group('MasterScheduleScreen — bounded keepAlive cache (revisit regression)', () {
    testWidgets(
      'paging month1 → month2 → month1 within the 5-min TTL serves the cached '
      'range (no refetch, no loading placeholder); after the TTL it re-fetches',
      (tester) async {
        final repo = _CountingRangeScheduleRepository();
        final container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
            stubBookedDaysOverride(),
          ].cast(),
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: _router(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // The initial (month1) range resolved exactly once. Its `from` is the
        // sole recorded fetch key — capture it as the month1 cache key.
        expect(repo.effectiveFetchByFrom.keys, hasLength(1));
        final DateTime month1From = repo.effectiveFetchByFrom.keys.single;
        expect(repo.effectiveFetchCountFor(month1From), 1);

        final l10n = _l10n(tester);

        // ── Page forward to month2 and let it resolve (a distinct range). ──────
        await tester.tap(find.bySemanticsLabel(l10n.scheduleNextMonth));
        await tester.pumpAndSettle();

        // month2 fetched (a new range key recorded); month1 untouched so far.
        expect(
          repo.effectiveFetchByFrom.keys.length,
          greaterThanOrEqualTo(2),
          reason: 'stepping to month2 fetches its own range',
        );
        expect(repo.effectiveFetchCountFor(month1From), 1);

        // ── Page BACK to month1 within the TTL (no time advanced). ─────────────
        await tester.tap(find.bySemanticsLabel(l10n.schedulePrevMonth));
        // A SINGLE frame: the cached month1 range is still alive, so its data is
        // available immediately — no loading window to settle through.
        await tester.pump();

        // THE GUARD (cache HIT): no loading placeholder on the revisit …
        expect(
          find.byKey(const Key('schedule-selected-day-loading')),
          findsNothing,
          reason:
              'a within-TTL revisit must serve the kept-alive cached range '
              'immediately — no loading placeholder (the user-visible win)',
        );
        // … and the month1 repository fetch was NOT issued a second time: the
        // keepAlive cache served it. (Pre-cache autoDispose code re-fetched here.)
        expect(
          repo.effectiveFetchCountFor(month1From),
          1,
          reason:
              'the kept-alive month1 range must serve from cache, not re-fetch',
        );

        await tester.pumpAndSettle();

        // ── Page forward to month2 again, then let the 5-min TTL elapse while ──
        // month1 is unwatched, so its keepAlive link closes (cache released).
        await tester.tap(find.bySemanticsLabel(l10n.scheduleNextMonth));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(minutes: 6)); // > 5-min TTL
        await tester.pumpAndSettle();

        // ── Page BACK to month1 — now released, so it MUST re-fetch. ───────────
        await tester.tap(find.bySemanticsLabel(l10n.schedulePrevMonth));
        await tester.pumpAndSettle();

        expect(
          repo.effectiveFetchCountFor(month1From),
          greaterThan(1),
          reason:
              'after the TTL elapses the keepAlive link closes; a later revisit '
              'must re-fetch — proving the cache is bounded, not permanent',
        );

        // Drain any keepAlive release timers still parked from the final fetches.
        await _drainKeepAliveTimers(tester);
      },
    );
  });

  // ── M6 — live-clock rollover hides the past-day edit affordances ────────────
  //
  // `_today` is now a LIVE getter (`_dateOnly(widget._clock?.call() ?? now)`),
  // so the past-day gate (`_isPast`) follows a midnight rollover instead of
  // freezing at mount. We mount with the live clock on the test "today" (the
  // selected cell), then advance the injected clock past that day and drive a
  // strip rebuild: the mount-time today is now PAST, so its edit pencil must
  // disappear and its strip cell must render as past.
  //
  // RED-ON-PRE-FIX: with a frozen `_today` snapshot the advance is invisible —
  // the mount-time today stays "today", so the pencil remains and the strip
  // cell's `past` stays false, failing both assertions below.
  group('MasterScheduleScreen — M6 live-clock rollover', () {
    testWidgets(
      'a rollover makes the mount-time today cell past → its pencil disappears '
      'and the strip cell reports past',
      (tester) async {
        // Live clock starts on _today (2026-06-13, Sat; week Jun 8..14). All
        // seven days are working so the selected day shows the edit pencil.
        DateTime now = _today;
        final List<EffectiveDay> days = _weekWith(
          todayDay: _working,
          filler: _working,
        );
        final GoRouter router = GoRouter(
          initialLocation: RouteNames.masterSchedule,
          routes: <RouteBase>[
            GoRoute(
              path: RouteNames.masterSchedule,
              builder: (context, state) =>
                  MasterScheduleScreen(clock: () => asClockInstant(now)),
            ),
            // Kept routable so the day pencil / CTA have a destination.
            GoRoute(
              path: RouteNames.scheduleWeeklyEditor,
              builder: (context, state) =>
                  WeeklyTemplateEditorScreen(clock: () => asClockInstant(now)),
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: <Object>[
              ..._editableData(days),
              _fakeWorkingHours(),
              _noFreeHoursEntry(),
              _noBookings(),
            ].cast(),
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Mount: today is selected, editable, NOT past → pencil shown; the
        // mount-time today strip cell is not yet past.
        expect(find.byKey(const Key('schedule-day-pencil')), findsOneWidget);
        expect(
          _stripCellForDay(tester, _today.day).past,
          isFalse,
          reason: 'the mount-time today is not past before the rollover',
        );

        // ── Cross midnight: the live clock now reads _today + 1 (Jun 14). ──
        now = _today.add(const Duration(days: 1));

        // Drive a strip + selected-day-panel rebuild through the live getter:
        // select the NEW today (Jun 14) then re-select the OLD today (Jun 13).
        await _selectStripDay(tester, now.day);
        await _selectStripDay(tester, _today.day);

        // The old today is PAST now → its edit pencil is gone (read-only) …
        expect(
          find.byKey(const Key('schedule-day-pencil')),
          findsNothing,
          reason:
              'after the rollover the mount-time today is past → its edit '
              'pencil must disappear (live _today getter, not a frozen snapshot)',
        );
        // … and the strip cell for the old today renders as past.
        expect(
          _stripCellForDay(tester, _today.day).past,
          isTrue,
          reason:
              '_isPast(oldToday) must flip true once the clock crosses midnight',
        );
      },
    );
  });

  // ── mobile-qa (2026-08-03, backlog :226) — Kyiv-anchored `_today` ──────────
  //
  // `_MasterScheduleScreenState._today` derives via `kyivDayOf(widget._clock
  // ?.call() ?? DateTime.now())` (`master_schedule_screen.dart:104`). Every
  // OTHER test in this file anchors its clock with [asClockInstant] on the
  // module-level `_today` (2026-06-13, noon UTC — nowhere near a Kyiv day
  // boundary), including the M6 rollover group directly above, whose two
  // instants (`_today` then `_today + 1 day`, both fed through
  // [asClockInstant]) are ALSO both noon-UTC-safe — so NONE of them can
  // disagree with a reverted `dateOnly(clock())` (a bare device/UTC-day
  // read, skipping the `kyivDayOf`/`toBeauticaTime` conversion): this is the
  // one fixture that pins the Kyiv-vs-UTC derivation itself, at the identical
  // boundary instant `slot_picker_test.dart`'s "Kyiv-anchored today" group
  // and `master_schedule_page_test.dart` use.
  //
  // Deliberately does NOT reuse the module-level `_today`/`_weekStart`
  // (2026-06-13, a non-boundary Saturday) — a boundary case needs its own
  // week fixture, built directly against a LOCAL boundary date so it stays
  // independent of every other test's fixture machinery.
  group('MasterScheduleScreen — Kyiv-anchored "today" (mobile-qa, '
      '2026-08-03, backlog :226)', () {
    testWidgets(
      'the day before Kyiv "today" renders as the PAST strip cell (and is '
      'NOT the initially-selected cell) even though it is still the SAME '
      'calendar day in UTC — a UTC/device-day _today would wrongly swap '
      'which of the two is "today"',
      (tester) async {
        // 2026-08-01T22:30Z: UTC calendar day = Aug 1; Kyiv calendar day
        // (EEST, +3) = Aug 2 (01:30 local, already rolled over) — the exact
        // fixture `kyiv_day_test.dart`, `slot_picker_test.dart`, and
        // `master_schedule_page_test.dart` all anchor on.
        final DateTime clockInstant = DateTime.utc(2026, 8, 1, 22, 30);
        // Monday of the week containing both Aug 1 (Sat) and Aug 2 (Sun) —
        // the visible week is IDENTICAL under either derivation (both
        // candidate "today"s fall in the same Mon-Sun week), so this fixture
        // isolates the past/selected verdict from any week-navigation
        // side effect.
        final DateTime boundaryWeekStart = DateTime(2026, 7, 27);
        final List<EffectiveDay> boundaryDays = <EffectiveDay>[
          for (int i = 0; i < 7; i++)
            _working(boundaryWeekStart.add(Duration(days: i))),
        ];

        final GoRouter router = GoRouter(
          initialLocation: RouteNames.masterSchedule,
          routes: <RouteBase>[
            GoRoute(
              path: RouteNames.masterSchedule,
              builder: (context, state) =>
                  MasterScheduleScreen(clock: () => clockInstant),
            ),
            GoRoute(
              path: RouteNames.scheduleWeeklyEditor,
              builder: (context, state) =>
                  WeeklyTemplateEditorScreen(clock: () => clockInstant),
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: <Object>[
              ..._editableData(boundaryDays),
              _fakeWorkingHours(),
              _noFreeHoursEntry(),
              _noBookings(),
            ].cast(),
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Aug 1 is already YESTERDAY once "today" correctly resolves to
        // Aug 2 in Kyiv — its strip cell reports past, and it is NOT the
        // cell the screen selected on mount.
        expect(
          _stripCellForDay(tester, 1).past,
          isTrue,
          reason:
              'Aug 1 is already YESTERDAY in Kyiv (today=Aug 2) even though '
              'it is still the SAME calendar day in UTC — a device/UTC-day '
              '_today would wrongly report this cell as not-past',
        );
        expect(
          _stripCellForDay(tester, 1).selected,
          isFalse,
          reason:
              'a device/UTC-day _today would wrongly select Aug 1 (its own '
              'UTC-day reading of the boundary instant) as "today" on mount',
        );

        // Aug 2 — the correct Kyiv "today" — is NOT past and IS the
        // initially-selected cell.
        expect(
          _stripCellForDay(tester, 2).past,
          isFalse,
          reason: 'the correct Kyiv "today" (Aug 2) must not report past',
        );
        expect(
          _stripCellForDay(tester, 2).selected,
          isTrue,
          reason:
              'the screen must select the Kyiv "today" (Aug 2) on mount, '
              'not its UTC/device-day sibling (Aug 1)',
        );
      },
    );
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 2026-07-27 — the SCREEN forwards `EffectiveDay.window` into the sheet.
  //
  // `master_schedule_screen.dart` passes `initialWindow: day.window` next to
  // `initialIntervals: day.intervals`. That single line is the only thing that
  // carries the backend's stored window from the resolved effective day to the
  // per-date editor — drop it and the sheet silently falls back to the legacy
  // gap reconstruction, so a break flush against a window edge disappears the
  // moment the master opens the pencil. `day_hours_sheet_test.dart` covers the
  // sheet's own behaviour given a window; this covers the WIRING that supplies
  // it.
  // ═════════════════════════════════════════════════════════════════════════

  group('MasterScheduleScreen — stored window reaches the override sheet', () {
    testWidgets(
      'a day whose effective window is 09:00–18:00 with intervals '
      '[10:00–18:00] opens the sheet від 09:00 WITH a 09:00–10:00 break row',
      (tester) async {
        // The effective day the backend now projects for the reported bug's
        // template: the break was carved off the window START.
        final Map<DateTime, EffectiveDay> effective = <DateTime, EffectiveDay>{
          for (int i = 0; i < 7; i++)
            _dateOnly(_weekStart.add(Duration(days: i))): EffectiveDay(
              date: _dateOnly(_weekStart.add(Duration(days: i))),
              source: EffectiveSource.template,
              intervals: <WorkInterval>[_interval(10, 0, 18, 0)],
              window: _interval(9, 0, 18, 0),
            ),
        };
        final repo = _StatefulFakeScheduleRepository(effective);

        final container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
          ].cast(),
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: _router(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('schedule-day-pencil')));
        await tester.pumpAndSettle();

        expect(
          _overrideWellText(tester, 'override-work-start'),
          '09:00',
          reason:
              'THE BUG: 10:00 here means the screen never forwarded '
              'EffectiveDay.window, so the sheet fell back to gap '
              'reconstruction and swallowed the break',
        );
        expect(_overrideWellText(tester, 'override-work-end'), '18:00');
        expect(
          find.byKey(const Key('override-break-0-start')),
          findsOneWidget,
          reason: 'the edge-flush break must render as a break row',
        );
        expect(_overrideWellText(tester, 'override-break-0-start'), '09:00');
        expect(_overrideWellText(tester, 'override-break-0-end'), '10:00');

        await _drainKeepAliveTimers(tester);
      },
    );

    testWidgets(
      'a LEGACY effective day (window == null) opens the sheet unchanged — '
      'від 10:00 with no break row',
      (tester) async {
        final Map<DateTime, EffectiveDay> effective = <DateTime, EffectiveDay>{
          for (int i = 0; i < 7; i++)
            _dateOnly(_weekStart.add(Duration(days: i))): EffectiveDay(
              date: _dateOnly(_weekStart.add(Duration(days: i))),
              source: EffectiveSource.template,
              intervals: <WorkInterval>[_interval(10, 0, 18, 0)],
            ),
        };
        final repo = _StatefulFakeScheduleRepository(effective);

        final container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
          ].cast(),
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: _router(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('schedule-day-pencil')));
        await tester.pumpAndSettle();

        expect(_overrideWellText(tester, 'override-work-start'), '10:00');
        expect(
          find.byKey(const Key('override-break-0-start')),
          findsNothing,
          reason: 'the legacy regime must stay byte-identical',
        );

        await _drainKeepAliveTimers(tester);
      },
    );
  });

  // ───────────────────────────────────────────────────────────────────────
  // Phase 244 — MasterScheduleScreen.initialDate: the master booking
  // timeline's "no working hours" CTA routes here with the day it was
  // showing pre-selected, instead of opening on today.
  // ───────────────────────────────────────────────────────────────────────
  group('MasterScheduleScreen — initialDate pre-selection (Phase 244)', () {
    testWidgets(
      'initialDate pre-selects that day\'s week-strip cell instead of today',
      (tester) async {
        final DateTime target = _dateOnly(
          _weekStart.add(const Duration(days: 2)),
        );
        expect(
          target,
          isNot(_today),
          reason:
              'fixture guard: the target must differ from "today" or '
              'the pre-selection cannot be distinguished from the default',
        );
        final List<EffectiveDay> days = _weekWith(
          todayDay: _working,
          filler: _working,
        );

        await tester.pumpApp(
          MasterScheduleScreen(
            initialDate: target,
            clock: () => asClockInstant(_today),
          ),
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[_template()]),
            ),
            _fakeWorkingHours(),
            _noFreeHoursEntry(),
            _noBookings(),
          ],
        );
        await tester.pumpAndSettle();

        expect(
          _selectedStripDayNumber(tester),
          target.day,
          reason: 'initialDate must pre-select that day, not today',
        );
      },
    );

    testWidgets(
      'initialDate: null (every pre-existing call site) opens on today, unchanged',
      (tester) async {
        final List<EffectiveDay> days = _weekWith(
          todayDay: _working,
          filler: _working,
        );

        await tester.pumpApp(
          MasterScheduleScreen(clock: () => asClockInstant(_today)),
          overrides: <Object>[
            authProvider.overrideWith(
              () => _FixedAuth(UserRole.independentMaster),
            ),
            ownScheduleScopeProvider.overrideWithValue(
              const ScheduleScope.own(masterId: 'msst-test-master'),
            ),
            effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[_template()]),
            ),
            _fakeWorkingHours(),
            _noFreeHoursEntry(),
            _noBookings(),
          ],
        );
        await tester.pumpAndSettle();

        expect(_selectedStripDayNumber(tester), _today.day);
      },
    );
  });

  // 2026-09-24 — `_stepWeek` moved `_weekStart` by `+Duration(days: 7 * n)`
  // then truncated. Across a Europe/Kyiv DST transition that lands an hour off
  // midnight and the truncation re-anchored the strip onto a SUNDAY: forward
  // from Mon 19 Oct 2026 → Sun 25 Oct 23:00 → week «25..31»; back from Mon 30
  // Mar 2026 → Sun 22 Mar 23:00 → week «22..28». Every later week stayed
  // mis-aligned. Only discriminating under `TZ=Europe/Kyiv`; holds under UTC.
  group('MasterScheduleScreen — week stepping across DST', () {
    Future<void> pumpOn(WidgetTester tester, DateTime day) async {
      await tester.pumpApp(
        MasterScheduleScreen(
          initialDate: day,
          clock: () => asClockInstant(day),
        ),
        overrides: <Object>[
          authProvider.overrideWith(
            () => _FixedAuth(UserRole.independentMaster),
          ),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.own(masterId: 'msst-test-master'),
          ),
          effectiveScheduleProvider.overrideWith2(
            (_) => _DataSchedule(const <EffectiveDay>[]),
          ),
          weeklyScheduleProvider.overrideWith2(
            (_) => _WeeklyData(<WeeklySchedule>[_template()]),
          ),
          _fakeWorkingHours(),
          _noFreeHoursEntry(),
          _noBookings(),
        ],
      );
      await tester.pumpAndSettle();
    }

    List<int> stripDays(WidgetTester tester) => tester
        .widgetList<WeekStripDay>(find.byType(WeekStripDay))
        .map((WeekStripDay c) => c.day)
        .toList();

    testWidgets('next week from the fall-back week (Mon 19 Oct 2026) is '
        'Mon 26 Oct .. Sun 1 Nov, not Sun 25 .. Sat 31', (tester) async {
      await pumpOn(tester, DateTime(2026, 10, 20));
      expect(stripDays(tester), <int>[19, 20, 21, 22, 23, 24, 25]);

      await tester.tap(find.byKey(const Key('schedule-week-next')));
      await tester.pumpAndSettle();

      expect(stripDays(tester), <int>[26, 27, 28, 29, 30, 31, 1]);
    });

    testWidgets('previous week from Mon 30 Mar 2026 (after the spring forward) '
        'is Mon 23 .. Sun 29 Mar, not Sun 22 .. Sat 28', (tester) async {
      await pumpOn(tester, DateTime(2026, 3, 31));
      expect(stripDays(tester), <int>[30, 31, 1, 2, 3, 4, 5]);

      await tester.tap(find.byKey(const Key('schedule-week-prev')));
      await tester.pumpAndSettle();

      expect(stripDays(tester), <int>[23, 24, 25, 26, 27, 28, 29]);
    });
  });

  // ── Booked-slots overlay: pull-to-refresh refetches the salon base day ────
  //
  // mobile-perf P1 (2026-10-30): on a [ScheduleScope.salonMaster] the overlay
  // query is a status-narrowed SALON member that DERIVES from the unfiltered
  // `fetchKey` member and issues no request of its own. Refresh must
  // invalidate + read the `fetchKey` member, or no network call ever fires.
  group('MasterScheduleScreen — booked-slots refresh (salon scope)', () {
    testWidgets('owner viewing a roster master: pull-to-refresh re-issues GET '
        '/bookings/salon for the selected day', (tester) async {
      const ScheduleScope scope = ScheduleScope.salonMaster(
        salonId: 'salon-owner-test',
        masterId: 'msst-test-master',
      );
      final days = _weekWith(todayDay: _working, filler: _working);
      final _CountingBookingRepository repo = _CountingBookingRepository();
      final GoRouter router = GoRouter(
        initialLocation: '/s',
        routes: <RouteBase>[
          GoRoute(
            path: '/s',
            builder: (context, state) => MasterScheduleScreen(
              clock: () => asClockInstant(_today),
              scope: scope,
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            authProvider.overrideWith(() => _FixedAuth(UserRole.salonOwner)),
            effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
            weeklyScheduleProvider.overrideWith2(
              (_) => _WeeklyData(<WeeklySchedule>[_template()]),
            ),
            mySalonsProvider.overrideWith(_SettledMySalonsOwning.new),
            salonManagementProfileProvider.overrideWith2(
              (_) => _SettledSalonRosterWithMaster(),
            ),
            _fakeWorkingHours(),
            _noFreeHoursEntry(),
            bookingRepositoryProvider.overrideWithValue(repo),
          ].cast(),
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SlotChip), findsWidgets);
      expect(repo.salonFetches, 1, reason: 'mount fetches the base day once');

      await tester
          .widget<AppRefreshIndicator>(find.byType(AppRefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();

      expect(
        repo.salonFetches,
        2,
        reason:
            'refresh must invalidate the fetchKey (base) member — the '
            'derived narrowed member alone issues no request',
      );
      expect(repo.myFetches, 0);
    });

    testWidgets('owner viewing a roster master: the overlay asks the server '
        'for THAT master only and paints only their booking', (tester) async {
      final _CountingBookingRepository repo =
          _CountingBookingRepository(<Booking>[
            _dayBooking('b-viewed', masterId: 'msst-test-master', kyivHour: 10),
            _dayBooking('b-other', masterId: 'msst-other-master', kyivHour: 14),
          ]);
      await _pumpWithBookingRepo(
        tester,
        repo: repo,
        role: UserRole.salonOwner,
        scope: const ScheduleScope.salonMaster(
          salonId: 'salon-owner-test',
          masterId: 'msst-test-master',
        ),
      );

      expect(repo.lastSalonMasterId, 'msst-test-master');
      expect(
        _bookedChipTimes(tester),
        const <TimeOfDay>[TimeOfDay(hour: 10, minute: 0)],
        reason: 'another master\'s 14:00 booking must never paint here',
      );
      expect(repo.myFetches, 0);
    });
  });

  // ── Booked-slots overlay: own scope reads GET /bookings/me ────────────────
  group('MasterScheduleScreen — booked-slots overlay (own scope)', () {
    testWidgets('INDEPENDENT_MASTER: /bookings/me is asked for CONFIRMED + '
        'COMPLETED only, paints its booking, and pull-to-refresh refetches '
        'it', (tester) async {
      final _CountingBookingRepository repo = _CountingBookingRepository(
        <Booking>[
          _dayBooking('b-own', masterId: 'msst-test-master', kyivHour: 11),
        ],
      );
      await _pumpWithBookingRepo(
        tester,
        repo: repo,
        role: UserRole.independentMaster,
      );

      expect(repo.myFetches, 1);
      expect(repo.lastMyStatuses, <BookingStatus>{
        BookingStatus.confirmed,
        BookingStatus.completed,
      });
      expect(_bookedChipTimes(tester), const <TimeOfDay>[
        TimeOfDay(hour: 11, minute: 0),
      ]);

      await tester
          .widget<AppRefreshIndicator>(find.byType(AppRefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();

      expect(repo.myFetches, 2, reason: 'refresh refetches the own day');
      expect(repo.salonFetches, 0);
    });
  });

  // ── M584 rev. 2 (SCH-56) — a day off / no-schedule day that keeps bookings ──
  group('MasterScheduleScreen — M584 rev. 2 day off with bookings', () {
    final Finder emptyState = find.byKey(const Key('schedule-day-off-empty'));
    final Finder banner = find.byKey(const Key('no-schedule-banner'));
    final Finder legend = find.byType(SlotLegend);

    List<TimeOfDay> chipTimes(WidgetTester tester, SlotState state) => tester
        .widgetList<SlotChip>(find.byType(SlotChip))
        .where((SlotChip c) => c.cell.state == state)
        .map((SlotChip c) => c.cell.time)
        .toList();

    Future<_CountingBookingRepository> pumpOff(
      WidgetTester tester, {
      required List<Booking> rows,
      EffectiveDay Function(DateTime) todayDay = _dayOff,
      UserRole role = UserRole.independentMaster,
      ScheduleScope? scope,
    }) async {
      final _CountingBookingRepository repo = _CountingBookingRepository(rows);
      await _pumpWithBookingRepo(
        tester,
        repo: repo,
        role: role,
        scope: scope,
        todayDay: todayDay,
      );
      return repo;
    }

    for (final BookingStatus status in <BookingStatus>[
      BookingStatus.confirmed,
      BookingStatus.completed,
    ]) {
      testWidgets('DAY_OFF + a $status 10:00-11:00 booking: no empty state; '
          '10:00/10:30 «Заброньовано», no other cell; legend shown', (
        tester,
      ) async {
        await pumpOff(
          tester,
          rows: <Booking>[
            _dayBooking(
              'b1',
              masterId: 'msst-test-master',
              kyivHour: 10,
              durationMinutes: 60,
              status: status,
            ),
          ],
        );

        expect(emptyState, findsNothing);
        expect(chipTimes(tester, SlotState.booked), const <TimeOfDay>[
          TimeOfDay(hour: 10, minute: 0),
          TimeOfDay(hour: 10, minute: 30),
        ]);
        expect(chipTimes(tester, SlotState.available), isEmpty);
        expect(chipTimes(tester, SlotState.unavailable), isEmpty);
        expect(find.byType(SlotChip), findsNWidgets(2));
        expect(legend, findsOneWidget);
      });
    }

    testWidgets('DAY_OFF + only CANCELLED / DECLINED bookings: the empty state '
        'stays, no grid, no legend (unchanged)', (tester) async {
      await pumpOff(
        tester,
        rows: <Booking>[
          _dayBooking(
            'b1',
            masterId: 'msst-test-master',
            kyivHour: 10,
            status: BookingStatus.cancelled,
          ),
          _dayBooking(
            'b2',
            masterId: 'msst-test-master',
            kyivHour: 12,
            status: BookingStatus.declined,
          ),
        ],
      );

      expect(emptyState, findsOneWidget);
      expect(find.byType(SlotChip), findsNothing);
      expect(legend, findsNothing);
    });

    testWidgets('a weekday switched off in the template (TEMPLATE source, no '
        'intervals) + a booking shows the grid (B581 rev. 2 case)', (
      tester,
    ) async {
      await pumpOff(
        tester,
        todayDay: (DateTime d) => EffectiveDay(
          date: _dateOnly(d),
          source: EffectiveSource.template,
          intervals: const <WorkInterval>[],
        ),
        rows: <Booking>[
          _dayBooking('b1', masterId: 'msst-test-master', kyivHour: 14),
        ],
      );

      expect(emptyState, findsNothing);
      expect(chipTimes(tester, SlotState.booked), const <TimeOfDay>[
        TimeOfDay(hour: 14, minute: 0),
      ]);
      expect(legend, findsOneWidget);
    });

    testWidgets('a 20:00-21:00 booking on a day off widens the grid past '
        '19:00', (tester) async {
      await pumpOff(
        tester,
        rows: <Booking>[
          _dayBooking(
            'b1',
            masterId: 'msst-test-master',
            kyivHour: 20,
            durationMinutes: 60,
          ),
        ],
      );

      expect(chipTimes(tester, SlotState.booked), const <TimeOfDay>[
        TimeOfDay(hour: 20, minute: 0),
        TimeOfDay(hour: 20, minute: 30),
      ]);
      expect(find.byType(SlotChip), findsNWidgets(2));
      expect(chipTimes(tester, SlotState.unavailable), isEmpty);
    });

    testWidgets('two bookings with a gap: the gap cells read «Неробочий час», '
        'nothing outside the span (rev. 3)', (tester) async {
      await pumpOff(
        tester,
        rows: <Booking>[
          _dayBooking('b1', masterId: 'msst-test-master', kyivHour: 10),
          _dayBooking('b2', masterId: 'msst-test-master', kyivHour: 12),
        ],
      );

      expect(chipTimes(tester, SlotState.booked), const <TimeOfDay>[
        TimeOfDay(hour: 10, minute: 0),
        TimeOfDay(hour: 12, minute: 0),
      ]);
      expect(chipTimes(tester, SlotState.unavailable), const <TimeOfDay>[
        TimeOfDay(hour: 10, minute: 30),
        TimeOfDay(hour: 11, minute: 0),
        TimeOfDay(hour: 11, minute: 30),
      ]);
      expect(find.byType(SlotChip), findsNWidgets(5));
    });

    testWidgets('working day + an out-of-hours booking keeps the full '
        'widened grid (D9 guard)', (tester) async {
      await pumpOff(
        tester,
        todayDay: (DateTime d) => EffectiveDay(
          date: _dateOnly(d),
          source: EffectiveSource.template,
          intervals: <WorkInterval>[
            WorkInterval(
              start: const TimeOfDay(hour: 10, minute: 0),
              end: const TimeOfDay(hour: 14, minute: 0),
            ),
          ],
        ),
        rows: <Booking>[
          _dayBooking('b1', masterId: 'msst-test-master', kyivHour: 16),
        ],
      );

      expect(chipTimes(tester, SlotState.available), isNotEmpty);
      expect(chipTimes(tester, SlotState.unavailable), isNotEmpty);
      expect(chipTimes(tester, SlotState.booked), const <TimeOfDay>[
        TimeOfDay(hour: 16, minute: 0),
      ]);
    });

    testWidgets('NO_SCHEDULE + a booking: the banner AND the grid; without a '
        'booking the banner alone (unchanged)', (tester) async {
      await pumpOff(
        tester,
        todayDay: _noSchedule,
        rows: <Booking>[
          _dayBooking('b1', masterId: 'msst-test-master', kyivHour: 11),
        ],
      );

      expect(banner, findsOneWidget);
      expect(emptyState, findsNothing);
      expect(chipTimes(tester, SlotState.booked), const <TimeOfDay>[
        TimeOfDay(hour: 11, minute: 0),
      ]);
      expect(find.byType(SlotChip), findsOneWidget);
      expect(legend, findsOneWidget);
    });

    testWidgets('NO_SCHEDULE without a booking: the banner only', (
      tester,
    ) async {
      await pumpOff(tester, todayDay: _noSchedule, rows: const <Booking>[]);

      expect(banner, findsOneWidget);
      expect(find.byType(SlotChip), findsNothing);
    });

    testWidgets('bookings still loading: the empty state (no flash of the '
        'grid)', (tester) async {
      final Completer<void> gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      final _HeldBookingRepository repo = _HeldBookingRepository(gate: gate);
      await _pumpWithBookingRepo(
        tester,
        repo: repo,
        role: UserRole.independentMaster,
        todayDay: _dayOff,
      );

      expect(repo.myFetches, 1, reason: 'the fetch really is in flight');
      expect(emptyState, findsOneWidget);
      expect(find.byType(SlotChip), findsNothing);
      expect(legend, findsNothing);
    });

    testWidgets('bookings failed: the empty state', (tester) async {
      final _HeldBookingRepository repo = _HeldBookingRepository(
        error: StateError('boom'),
      );
      await _pumpWithBookingRepo(
        tester,
        repo: repo,
        role: UserRole.independentMaster,
        todayDay: _dayOff,
      );

      expect(repo.myFetches, greaterThanOrEqualTo(1));
      expect(emptyState, findsOneWidget);
      expect(find.byType(SlotChip), findsNothing);
      expect(legend, findsNothing);
    });

    testWidgets('unresolved scope (null bookings query): the empty state, no '
        'bookings read', (tester) async {
      final _CountingBookingRepository repo = await pumpOff(
        tester,
        scope: const ScheduleScope.own(masterId: ''),
        rows: <Booking>[
          _dayBooking('b1', masterId: 'msst-test-master', kyivHour: 10),
        ],
      );

      expect(emptyState, findsOneWidget);
      expect(find.byType(SlotChip), findsNothing);
      expect(repo.myFetches, 0);
    });

    testWidgets('SALON_MASTER read-only view: the grid shows, no pencil', (
      tester,
    ) async {
      await pumpOff(
        tester,
        role: UserRole.salonMaster,
        rows: <Booking>[
          _dayBooking('b1', masterId: 'msst-test-master', kyivHour: 10),
        ],
      );

      expect(emptyState, findsNothing);
      expect(chipTimes(tester, SlotState.booked), isNotEmpty);
      expect(find.byKey(const Key('schedule-day-pencil')), findsNothing);
    });

    testWidgets('strip: a non-selected off day with a booking shows the '
        '«Заброньовано» dot and its semantics label; selected → accentDeep; '
        'working days neither dot nor fetch', (tester) async {
      // Today (Sat 13) is the off day with the booking; the rest of the week
      // is working. Select Fri 12 so today is the non-selected cell.
      final _CountingBookingRepository repo = await pumpOff(
        tester,
        rows: <Booking>[
          _dayBooking('b1', masterId: 'msst-test-master', kyivHour: 10),
        ],
      );
      final int offDay = _today.day;

      // Selected (today) → accentDeep, unchanged.
      expect(_dotColorForDay(tester, offDay), BrandColors.accentDeep);

      await _selectStripDay(tester, offDay - 1);

      expect(_dotColorForDay(tester, offDay), SlotState.booked.accent);
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(MasterScheduleScreen)),
      );
      final WeekStripDay cell = _stripCellForDay(tester, offDay);
      expect(
        cell.plainSemanticLabel,
        l10n.scheduleStripDayHasBookings(cell.weekdayLabel, offDay),
      );
      expect(
        cell.pastSemanticLabel,
        l10n.scheduleStripDayPastHasBookings(cell.weekdayLabel, offDay),
      );
      // A working day, even with the same fetch available: no dot.
      expect(_dotColorForDay(tester, offDay - 2), Colors.transparent);
      expect(
        _stripCellForDay(tester, offDay - 2).plainSemanticLabel,
        l10n.scheduleStripDay(
          _stripCellForDay(tester, offDay - 2).weekdayLabel,
          offDay - 2,
        ),
      );
      // Fetches: today (shared by the strip and the day view) + the selected
      // working day 12 — never one per working day of the week.
      expect(repo.myFetches, 2);
    });

    testWidgets('strip: a PAST off day with a booking uses the past semantics '
        'variant and the booked dot', (tester) async {
      final DateTime past = _today.subtract(const Duration(days: 2));
      final Booking onPast = _dayBooking(
        'b-past',
        masterId: 'msst-test-master',
        kyivHour: 10,
      );
      final DateTime start = DateTime.utc(past.year, past.month, past.day, 7);
      await _pumpWithBookingRepo(
        tester,
        repo: _CountingBookingRepository(<Booking>[
          onPast.copyWith(
            startAt: start,
            endAt: start.add(const Duration(minutes: 30)),
          ),
        ]),
        role: UserRole.independentMaster,
        offDays: <int>{past.day},
      );

      expect(_dotColorForDay(tester, past.day), SlotState.booked.accent);
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(MasterScheduleScreen)),
      );
      final WeekStripDay cell = _stripCellForDay(tester, past.day);
      expect(cell.past, isTrue);
      expect(
        cell.pastSemanticLabel,
        l10n.scheduleStripDayPastHasBookings(cell.weekdayLabel, past.day),
      );
    });
  });

  // ── Booked-slots overlay on an EXPLICIT_TIMES («окремі години») day ──────
  group('MasterScheduleScreen — booked-slots overlay (discrete times)', () {
    testWidgets('overrideCustom discrete day: the chip a CONFIRMED booking '
        'covers reads booked; the other chips stay available', (tester) async {
      final _CountingBookingRepository repo = _CountingBookingRepository(
        <Booking>[
          _dayBooking('b-disc', masterId: 'msst-test-master', kyivHour: 13),
        ],
      );
      await _pumpWithBookingRepo(
        tester,
        repo: repo,
        role: UserRole.independentMaster,
        todayDay: (DateTime d) =>
            _discrete(d, source: EffectiveSource.overrideCustom),
      );

      expect(find.byKey(const Key('schedule-discrete-times')), findsOneWidget);
      expect(_bookedChipTimes(tester), const <TimeOfDay>[
        TimeOfDay(hour: 13, minute: 0),
      ]);
      SlotChip chipAt(String hhmm) => tester.widget<SlotChip>(
        find.descendant(
          of: find.byKey(Key('schedule-discrete-chip-$hhmm')),
          matching: find.byType(SlotChip),
        ),
      );
      expect(chipAt('13:00').cell.state, SlotState.booked);
      expect(chipAt('09:00').cell.state, SlotState.available);
      expect(chipAt('15:00').cell.state, SlotState.available);
    });

    // Every chip on screen as (time, state), in render order.
    List<(TimeOfDay, SlotState)> chips(WidgetTester tester) => tester
        .widgetList<SlotChip>(
          find.descendant(
            of: find.byKey(const Key('schedule-discrete-times')),
            matching: find.byType(SlotChip),
          ),
        )
        .map((SlotChip c) => (c.cell.time, c.cell.state))
        .toList();

    Future<void> pumpWith(WidgetTester tester, Booking booking) =>
        _pumpWithBookingRepo(
          tester,
          repo: _CountingBookingRepository(<Booking>[booking]),
          role: UserRole.independentMaster,
          todayDay: (DateTime d) =>
              _discrete(d, source: EffectiveSource.overrideCustom),
        );

    testWidgets('a 12:30–13:30 booking covers the 13:00 chip → 13:00 booked, '
        'no extra chip', (tester) async {
      await pumpWith(
        tester,
        _dayBooking(
          'b-1230',
          masterId: 'msst-test-master',
          kyivHour: 12,
          kyivMinute: 30,
          durationMinutes: 60,
        ),
      );
      expect(chips(tester), const <(TimeOfDay, SlotState)>[
        (TimeOfDay(hour: 9, minute: 0), SlotState.available),
        (TimeOfDay(hour: 13, minute: 0), SlotState.booked),
        (TimeOfDay(hour: 15, minute: 0), SlotState.available),
      ]);
    });

    testWidgets('a 12:00–13:00 booking ends exactly at the 13:00 chip start → '
        '13:00 stays available (half-open span); the off-chip booking gets its '
        'own 12:00 chip', (tester) async {
      await pumpWith(
        tester,
        _dayBooking(
          'b-1200',
          masterId: 'msst-test-master',
          kyivHour: 12,
          durationMinutes: 60,
        ),
      );
      expect(chips(tester), const <(TimeOfDay, SlotState)>[
        (TimeOfDay(hour: 9, minute: 0), SlotState.available),
        (TimeOfDay(hour: 12, minute: 0), SlotState.booked),
        (TimeOfDay(hour: 13, minute: 0), SlotState.available),
        (TimeOfDay(hour: 15, minute: 0), SlotState.available),
      ]);
    });

    testWidgets('a 10:00–11:00 booking hitting no chip on a 09/13/15 day → an '
        'extra booked 10:00 chip, sorted in; the others unchanged', (
      tester,
    ) async {
      await pumpWith(
        tester,
        _dayBooking(
          'b-1000',
          masterId: 'msst-test-master',
          kyivHour: 10,
          durationMinutes: 60,
        ),
      );
      expect(
        find.byKey(const Key('schedule-discrete-chip-10:00')),
        findsOneWidget,
      );
      expect(chips(tester), const <(TimeOfDay, SlotState)>[
        (TimeOfDay(hour: 9, minute: 0), SlotState.available),
        (TimeOfDay(hour: 10, minute: 0), SlotState.booked),
        (TimeOfDay(hour: 13, minute: 0), SlotState.available),
        (TimeOfDay(hour: 15, minute: 0), SlotState.available),
      ]);
    });
  });

  // ── Phase 381 (24.1d) — owner master-mode mount ──────────────────────────
  //
  // The owner's «Графік» tab mounts THIS screen with a
  // `ScheduleScope.salonMaster` on their own row plus four additive params
  // (`bottomNavBar`, `backLabel`, `backSemanticLabel`, `onBack`). These pin
  // that the owner mount is editable, that the injected bar replaces the
  // role-resolved one (tiles 0/3 land on `/owner/master/*`), that `onBack`
  // replaces the pop-or-go fallback, and that the all-null default leaves
  // the INDEPENDENT_MASTER / SALON_MASTER bars exactly as before.
  group('MasterScheduleScreen — owner master-mode mount (Phase 381)', () {
    const String salonId = 'salon-owner-test';
    const String masterId = 'msst-test-master';
    const ScheduleScope ownerScope = ScheduleScope.salonMaster(
      salonId: salonId,
      masterId: masterId,
    );
    // Mirrors `app_router.dart`'s private `_kOwnerMasterNavBars[2]`.
    const VelvetBottomNavBar ownerBar = VelvetBottomNavBar(
      activeIndex: 2,
      servicesRoute: '/owner/master/services',
      scheduleRoute: '/owner/master/schedule',
      profileRoute: '/owner/master/profile',
    );

    Future<int Function()> pumpOwner(WidgetTester tester) async {
      int backTaps = 0;
      final List<WeeklySchedule> templates = <WeeklySchedule>[_template()];
      final days = _weekWith(todayDay: _working, filler: _working);
      final GoRouter router = GoRouter(
        initialLocation: '/owner/master/schedule',
        routes: <RouteBase>[
          GoRoute(
            path: '/owner/master/schedule',
            builder: (context, state) => MasterScheduleScreen(
              clock: () => asClockInstant(_today),
              scope: ownerScope,
              bottomNavBar: ownerBar,
              backLabel: AppLocalizations.of(context).ownerMasterModeBack,
              backSemanticLabel: AppLocalizations.of(
                context,
              ).ownerMasterModeBackSemantics,
              onBack: () => backTaps++,
            ),
          ),
          GoRoute(
            path: '/owner/master/services',
            builder: (context, state) =>
                const Scaffold(key: Key('owner-services-stub')),
          ),
          GoRoute(
            path: '/owner/master/profile',
            builder: (context, state) =>
                const Scaffold(key: Key('owner-profile-stub')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            authProvider.overrideWith(() => _FixedAuth(UserRole.salonOwner)),
            effectiveScheduleProvider.overrideWith2((_) => _DataSchedule(days)),
            weeklyScheduleProvider.overrideWith2((_) => _WeeklyData(templates)),
            mySalonsProvider.overrideWith(_SettledMySalonsOwning.new),
            salonManagementProfileProvider.overrideWith2(
              (_) => _SettledSalonRosterWithMaster(),
            ),
            _fakeWorkingHours(),
            _noFreeHoursEntry(),
            _noBookings(),
          ].cast(),
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return () => backTaps;
    }

    testWidgets('owner + own-row SalonMasterScheduleScope → editable', (
      tester,
    ) async {
      await pumpOwner(tester);
      expect(find.byKey(const Key('schedule-weekly-card')), findsOneWidget);
      expect(find.byKey(const Key('schedule-day-pencil')), findsOneWidget);
    });

    testWidgets('the injected bar REPLACES the role-resolved one: tile 2 '
        'active, tiles 0 / 3 land on /owner/master/*', (tester) async {
      await pumpOwner(tester);
      final VelvetBottomNavBar bar = tester.widget<VelvetBottomNavBar>(
        find.byType(VelvetBottomNavBar),
      );
      expect(identical(bar, ownerBar), isTrue);

      await tester.tap(find.byKey(const Key('master-nav-tile-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('owner-services-stub')), findsOneWidget);
    });

    testWidgets('tile 3 lands on /owner/master/profile', (tester) async {
      await pumpOwner(tester);
      await tester.tap(find.byKey(const Key('master-nav-tile-4')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('owner-profile-stub')), findsOneWidget);
    });

    testWidgets('«‹ Салон» pill renders the label and calls onBack — never '
        'the pop-or-go(profile) fallback', (tester) async {
      final int Function() backTaps = await pumpOwner(tester);
      final Finder pill = find.descendant(
        of: find.byType(VelvetTopBar),
        matching: find.byType(NeumorphicIconButton),
      );
      final AppLocalizations l10n = _l10n(tester);
      expect(
        find.descendant(
          of: pill,
          matching: find.text(l10n.ownerMasterModeBack),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(l10n.ownerMasterModeBackSemantics),
        findsOneWidget,
      );
      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(backTaps(), 1);
      expect(find.byType(MasterScheduleScreen), findsOneWidget);
      expect(find.byKey(const Key('owner-profile-stub')), findsNothing);
    });

    testWidgets('all-null params: INDEPENDENT_MASTER keeps its role-resolved '
        'bar and a bare back arrow', (tester) async {
      final days = _weekWith(todayDay: _working, filler: _working);
      await _pump(tester, overrides: _editableData(days));
      final VelvetBottomNavBar bar = tester.widget<VelvetBottomNavBar>(
        find.byType(VelvetBottomNavBar),
      );
      expect(bar.activeIndex, 2);
      expect(bar.servicesRoute, RouteNames.services);
      expect(bar.bookingsRoute, RouteNames.masterBookings);
      expect(bar.scheduleRoute, RouteNames.masterSchedule);
      expect(bar.profileRoute, RouteNames.masterProfile);
      final VelvetTopBar top = tester.widget<VelvetTopBar>(
        find.byType(VelvetTopBar),
      );
      expect(top.backLabel, isNull);
      expect(top.backSemanticLabel, _l10n(tester).registerBackStep);
    });

    testWidgets('all-null params: SALON_MASTER keeps its /staff/* bar', (
      tester,
    ) async {
      final days = _weekWith(todayDay: _working, filler: _working);
      await _pump(
        tester,
        overrides: _withWeekly(UserRole.salonMaster, days, <WeeklySchedule>[
          _template(),
        ]),
      );
      final VelvetBottomNavBar bar = tester.widget<VelvetBottomNavBar>(
        find.byType(VelvetBottomNavBar),
      );
      expect(bar.servicesRoute, RouteNames.salonMasterServices);
      expect(bar.bookingsRoute, RouteNames.salonMasterBookings);
      expect(bar.scheduleRoute, RouteNames.salonMasterSchedule);
      expect(bar.profileRoute, RouteNames.salonMasterProfile);
      expect(
        tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).backLabel,
        isNull,
      );
    });
  });

  // ── Phase 608 — the «Вільні години» share icon (A6, GST-91) ────────────────

  group('MasterScheduleScreen — free-hours share icon (phase 608)', () {
    const BookingLink master = BookingLink(
      kind: BookingLinkKind.master,
      slug: 'olena-koval-x7k2',
      url: 'https://beautica.app/book/olena-koval-x7k2',
      displayName: 'Олена Коваль',
      bookable: true,
    );

    Future<void> pumpIcon(
      WidgetTester tester, {
      required UserRole role,
      required BookingLinks links,
      ScheduleScope? scope,
      String? freeHoursRoute,
      Set<String> listedMasters = const <String>{},
      List<Object?>? pushedExtras,
      VoidCallback? onCreateBooking,
    }) async {
      final FakeFreeHoursRepository fhRepo = FakeFreeHoursRepository()
        ..salonMastersAnswer = <String, FreeHoursSalonMaster>{
          for (final String id in listedMasters)
            id: FreeHoursSalonMaster(
              masterId: id,
              name: 'Майстер $id',
              serviceId: 'ms-$id',
            ),
        };
      final days = _weekWith(todayDay: _working, filler: _working);
      final router = GoRouter(
        initialLocation: '/s',
        routes: <RouteBase>[
          GoRoute(
            path: '/s',
            builder: (context, state) => MasterScheduleScreen(
              clock: () => asClockInstant(_today),
              scope: scope,
              freeHoursRoute: freeHoursRoute,
              onCreateBooking: onCreateBooking,
            ),
          ),
          GoRoute(
            path: '/salon-free-hours',
            builder: (context, state) {
              pushedExtras?.add(state.extra);
              return const Scaffold(
                body: SizedBox(key: Key('stub-salon-free-hours')),
              );
            },
          ),
          GoRoute(
            path: RouteNames.scheduleFreeHours,
            builder: (context, state) =>
                const Scaffold(body: SizedBox(key: Key('stub-free-hours'))),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: <Object>[
            ..._withWeekly(role, days, <WeeklySchedule>[_template()]),
            bookingLinksProvider.overrideWith((Ref ref) async => links),
            freeHoursRepositoryProvider.overrideWithValue(fhRepo),
            masterNavSetupHintsProvider.overrideWithValue(
              BookingLinkSetupHints.none,
            ),
            kNoPendingBookingActionsOverride,
            _fakeWorkingHours(),
            _noBookings(),
            stubBookedDaysOverride(),
            timeBlockRepositoryProvider.overrideWithValue(_NoNotesRepo()),
          ].cast(),
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final Finder icon = find.byKey(MasterScheduleScreen.freeHoursKey);

    testWidgets('INDEPENDENT_MASTER with an active bookable link → shown; tap '
        'opens the page', (tester) async {
      await pumpIcon(
        tester,
        role: UserRole.independentMaster,
        links: const BookingLinks(
          shareEnabled: true,
          links: <BookingLink>[master],
        ),
      );
      expect(icon, findsOneWidget);
      expect(
        find.bySemanticsLabel(_l10n(tester).freeHoursEntrySemantic),
        findsOneWidget,
      );
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stub-free-hours')), findsOneWidget);
    });

    testWidgets('SALON_MASTER → absent', (tester) async {
      await pumpIcon(
        tester,
        role: UserRole.salonMaster,
        links: const BookingLinks(
          shareEnabled: true,
          links: <BookingLink>[master],
        ),
      );
      expect(find.byType(MasterScheduleScreen), findsOneWidget);
      expect(icon, findsNothing);
    });

    testWidgets('a scope owner viewing a staff schedule → absent', (
      tester,
    ) async {
      await pumpIcon(
        tester,
        role: UserRole.independentMaster,
        links: const BookingLinks(
          shareEnabled: true,
          links: <BookingLink>[master],
        ),
        scope: const ScheduleScope.salonMaster(
          salonId: 'salon-1',
          masterId: 'staff-1',
        ),
      );
      expect(icon, findsNothing);
    });

    testWidgets('revoked link, sharing off or no link → absent', (
      tester,
    ) async {
      const BookingLink revoked = BookingLink(
        kind: BookingLinkKind.master,
        slug: null,
        url: null,
        displayName: 'Олена',
        bookable: false,
        status: BookingLinkStatus.revoked,
      );
      await pumpIcon(
        tester,
        role: UserRole.independentMaster,
        links: const BookingLinks(
          shareEnabled: true,
          links: <BookingLink>[revoked],
        ),
      );
      expect(icon, findsNothing);

      await pumpIcon(
        tester,
        role: UserRole.independentMaster,
        links: const BookingLinks(
          shareEnabled: false,
          links: <BookingLink>[master],
        ),
      );
      expect(icon, findsNothing);
    });

    // ── phase 610 — owner / admin on a salon master ────────────────────────
    const ScheduleScope anna = ScheduleScope.salonMaster(
      salonId: 'salon-1',
      masterId: 'master-anna',
    );
    const BookingLink salonLink = BookingLink(
      kind: BookingLinkKind.salon,
      slug: 'studio-kyiv-ab12',
      url: 'https://beautica.app/book/s/studio-kyiv-ab12',
      displayName: 'Studio',
      salonId: 'salon-1',
      bookable: true,
    );
    const BookingLinks salonLinks = BookingLinks(
      shareEnabled: true,
      links: <BookingLink>[salonLink],
    );

    for (final UserRole role in <UserRole>[
      UserRole.salonOwner,
      UserRole.salonAdmin,
    ]) {
      testWidgets('${role.name} on a listed salon master → shown; tap pushes '
          'the scoped route with the scope as extra', (tester) async {
        final List<Object?> extras = <Object?>[];
        await pumpIcon(
          tester,
          role: role,
          links: salonLinks,
          scope: anna,
          freeHoursRoute: '/salon-free-hours',
          listedMasters: <String>{'master-anna'},
          pushedExtras: extras,
        );
        expect(icon, findsOneWidget);
        await tester.tap(icon);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('stub-salon-free-hours')), findsOneWidget);
        expect(extras.single, anna);
      });
    }

    for (final UserRole role in <UserRole>[
      UserRole.salonMaster,
      UserRole.client,
    ]) {
      testWidgets('${role.name} never gets the icon', (tester) async {
        await pumpIcon(
          tester,
          role: role,
          links: salonLinks,
          scope: anna,
          freeHoursRoute: '/salon-free-hours',
          listedMasters: <String>{'master-anna'},
        );
        expect(icon, findsNothing);
      });
    }

    testWidgets('SALON_MASTER on his own /staff/schedule (no scope, no route) '
        'never gets the icon even with a salon link listing him', (
      tester,
    ) async {
      await pumpIcon(
        tester,
        role: UserRole.salonMaster,
        links: const BookingLinks(
          shareEnabled: true,
          // BOTH links present: only the role gates (screen slot + entry
          // provider) keep the icon away, never a missing link.
          links: <BookingLink>[master, salonLink],
        ),
        listedMasters: <String>{'master-anna'},
      );
      expect(find.byType(MasterScheduleScreen), findsOneWidget);
      expect(icon, findsNothing);
    });

    testWidgets('a master the salon page does not list → absent', (
      tester,
    ) async {
      await pumpIcon(
        tester,
        role: UserRole.salonOwner,
        links: salonLinks,
        scope: anna,
        freeHoursRoute: '/salon-free-hours',
      );
      expect(icon, findsNothing);
    });

    testWidgets('sharing off → absent', (tester) async {
      await pumpIcon(
        tester,
        role: UserRole.salonOwner,
        links: const BookingLinks(
          shareEnabled: false,
          links: <BookingLink>[salonLink],
        ),
        scope: anna,
        freeHoursRoute: '/salon-free-hours',
        listedMasters: <String>{'master-anna'},
      );
      expect(icon, findsNothing);
    });

    testWidgets('only the master link, no salon link → absent', (tester) async {
      await pumpIcon(
        tester,
        role: UserRole.salonOwner,
        links: const BookingLinks(
          shareEnabled: true,
          links: <BookingLink>[master],
        ),
        scope: anna,
        freeHoursRoute: '/salon-free-hours',
        listedMasters: <String>{'master-anna'},
      );
      expect(icon, findsNothing);
    });

    testWidgets('a salon scope without a free-hours route → absent', (
      tester,
    ) async {
      await pumpIcon(
        tester,
        role: UserRole.salonOwner,
        links: salonLinks,
        scope: anna,
        listedMasters: <String>{'master-anna'},
      );
      expect(icon, findsNothing);
    });

    // ── SCH-79 — the owner/admin (+) on a salon master's «Графік» ─────────
    final Finder add = find.byKey(MasterScheduleScreen.addKey);

    for (final UserRole role in <UserRole>[
      UserRole.salonOwner,
      UserRole.salonAdmin,
    ]) {
      testWidgets('${role.name} on a salon master: (+) shown next to the '
          'share icon; the bar trailing is a Row', (tester) async {
        await pumpIcon(
          tester,
          role: role,
          links: salonLinks,
          scope: anna,
          freeHoursRoute: '/salon-free-hours',
          listedMasters: <String>{'master-anna'},
          onCreateBooking: () {},
        );
        expect(add, findsOneWidget);
        expect(icon, findsOneWidget);
        expect(
          tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).trailing,
          isA<Row>(),
        );
      });
    }

    testWidgets('(+) hidden: own scope, SALON_MASTER, CLIENT; the bar keeps '
        'its non-Row trailing', (tester) async {
      for (final (UserRole role, ScheduleScope? scope)
          in <(UserRole, ScheduleScope?)>[
            (UserRole.independentMaster, null),
            (UserRole.salonMaster, anna),
            (UserRole.client, anna),
          ]) {
        await pumpIcon(
          tester,
          role: role,
          links: salonLinks,
          scope: scope,
          freeHoursRoute: '/salon-free-hours',
          listedMasters: <String>{'master-anna'},
        );
        expect(add, findsNothing, reason: role.name);
        expect(
          tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).trailing,
          isNot(isA<Row>()),
          reason: role.name,
        );
      }
    });

    testWidgets('(+) hidden for an empty masterId scope', (tester) async {
      await pumpIcon(
        tester,
        role: UserRole.salonOwner,
        links: salonLinks,
        scope: const ScheduleScope.salonMaster(
          salonId: 'salon-1',
          masterId: '',
        ),
        freeHoursRoute: '/salon-free-hours',
      );
      expect(add, findsNothing);
    });

    testWidgets('(+) with a «Запис» target opens the chooser: «Нотатка» → '
        'note sheet for the scope master with the staff hint; «Запис» calls '
        'the callback', (tester) async {
      int created = 0;
      await pumpIcon(
        tester,
        role: UserRole.salonOwner,
        links: salonLinks,
        scope: anna,
        freeHoursRoute: '/salon-free-hours',
        onCreateBooking: () => created++,
      );
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(MasterScheduleScreen)),
      );
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(bookingAddChooserNoteKey));
      await tester.pumpAndSettle();
      expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(TimeBlockSheet.hintKey)).data,
        l10n.timeBlockHintStaff,
      );
      expect(created, 0);

      // Close the sheet (barrier tap), then pick «Запис».
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(bookingAddChooserBookingKey));
      await tester.pumpAndSettle();
      expect(created, 1);
      expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
    });

    testWidgets('(+) without a «Запис» target opens the note sheet directly', (
      tester,
    ) async {
      await pumpIcon(
        tester,
        role: UserRole.salonAdmin,
        links: salonLinks,
        scope: anna,
        freeHoursRoute: '/salon-free-hours',
      );
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.byKey(bookingAddChooserNoteKey), findsNothing);
      expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget);
    });
  });
}

/// A notes repository with no notes; writes are never reached by these tests.
class _NoNotesRepo implements TimeBlockRepository {
  @override
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) async => const <TimeBlock>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Reads the `HH:MM` rendered inside a keyed [TimeWell] in the override sheet.
String _overrideWellText(WidgetTester tester, String key) {
  final Finder well = find.byKey(Key(key));
  expect(well, findsOneWidget, reason: 'time well "$key" must be rendered');
  final Finder txt = find.descendant(of: well, matching: find.byType(Text));
  return tester.widget<Text>(txt.first).data!;
}

// ───────────────────────────────────────────────────────────────────────────
// Helpers for the jump-to-changed-day flow.
// ───────────────────────────────────────────────────────────────────────────

/// A solid (no interior pause) 09:00–18:00 working day for [date].
EffectiveDay _solidWorking(DateTime date) => EffectiveDay(
  date: _dateOnly(date),
  source: EffectiveSource.template,
  intervals: <WorkInterval>[_interval(9, 0, 18, 0)],
);

/// The first future day inside the visible week (strictly after today), or null
/// when today is the last day of the visible week (no distinct editable future
/// day to move onto).
DateTime? _futureDayInWeek() {
  for (int i = 0; i < 7; i++) {
    final DateTime d = _dateOnly(_weekStart.add(Duration(days: i)));
    if (d.isAfter(_today)) return d;
  }
  return null;
}

/// Pumps the screen with the REAL notifiers over a stateful fake repo. The whole
/// visible week is solid working days; [edited] is the date the test will add a
/// pause to. Returns the container so the caller can read the repo's put count.
Future<ProviderContainer> _pumpOverrideFlow(
  WidgetTester tester, {
  required DateTime edited,
}) async {
  final Map<DateTime, EffectiveDay> effective = <DateTime, EffectiveDay>{
    for (int i = 0; i < 7; i++)
      _dateOnly(_weekStart.add(Duration(days: i))): _solidWorking(
        _weekStart.add(Duration(days: i)),
      ),
  };
  final repo = _StatefulFakeScheduleRepository(effective);

  final container = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: <Object>[
      authProvider.overrideWith(() => _FixedAuth(UserRole.independentMaster)),
      ownScheduleScopeProvider.overrideWithValue(
        const ScheduleScope.own(masterId: 'msst-test-master'),
      ),
      scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
    ].cast(),
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: _router(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Drains the bounded-cache keepAlive [Timer]s the real schedule notifiers park
/// after a successful fetch (see `effective_schedule_notifier.dart` /
/// `overrides_notifier.dart` — `Timer(_kRangeCacheTtl, link.close)`).
///
/// Tests that drive the GENUINE notifiers (not static fakes) leave those 5-min
/// release timers parked: while the range is kept alive the provider is not
/// disposed before the test body ends, so its `onDispose(timer.cancel)` never
/// fires and Flutter's FakeAsync teardown trips `A Timer is still pending even
/// after the widget tree was disposed`. This is test-side timer hygiene, NOT a
/// production defect — on device `onDispose` cancels the timer on real disposal.
///
/// Advancing fake time past the TTL fires each release timer → `link.close()`
/// → the (now unwatched) provider disposes → its `onDispose(timer.cancel)` runs,
/// leaving zero pending timers at teardown. The trailing `pumpAndSettle` flushes
/// any frame the disposal scheduled. Add this at the END of any test that pumps
/// the screen over the real notifiers; it does NOT touch the screen's content,
/// so it cannot weaken the behavioural assertions made before it.
/// Pumps the screen over a stateful fake repository serving [effective]
/// (so the day-override sheet can open through the real pencil).
Future<void> _pumpWithStatefulRepo(
  WidgetTester tester,
  Map<DateTime, EffectiveDay> effective,
) async {
  final ProviderContainer container = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: <Object>[
      authProvider.overrideWith(() => _FixedAuth(UserRole.independentMaster)),
      ownScheduleScopeProvider.overrideWithValue(
        const ScheduleScope.own(masterId: 'msst-test-master'),
      ),
      scheduleRepositoryProvider.overrideWith(
        (ref, scope) => _StatefulFakeScheduleRepository(effective),
      ),
    ].cast(),
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: _router(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _drainKeepAliveTimers(WidgetTester tester) async {
  await tester.pump(const Duration(minutes: 6)); // > _kRangeCacheTtl (5 min)
  await tester.pumpAndSettle();
}

_StatefulFakeScheduleRepository _repoOf(ProviderContainer c) =>
    c.read(scheduleRepositoryProvider(c.read(ownScheduleScopeProvider)))
        as _StatefulFakeScheduleRepository;

/// Opens the day-override sheet (via the pencil) for the currently-selected day,
/// adds a 13:00–14:00 pause by inserting a break, and saves. The shared
/// IntervalEditor seeds a single 09:00–18:00 window from the day's intervals; we
/// add ONE break and set it to 13:00–14:00 via the break pickers.
Future<void> _editSelectedDayAddingPause(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('schedule-day-pencil')));
  await tester.pumpAndSettle();

  // Adding a break to a 09:00–18:00 window seeds a 13:00–14:00 lunch
  // (IntervalEditor._addBreak math), so the saved CUSTOM_HOURS override is
  // 09:00–13:00 · 14:00–18:00 — a clean interior pause. No wheel-driving needed.
  await tester.ensureVisible(find.byKey(const Key('override-add-break')));
  await tester.tap(find.byKey(const Key('override-add-break')));
  await tester.pumpAndSettle();

  await tester.ensureVisible(find.byKey(const Key('override-save')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('override-save')));
  await tester.pumpAndSettle();
}

/// Counts the rendered selected-day grid's interior break cells (the visual
/// signature of a pause). Since 2026-10-30 a break reads
/// [SlotState.unavailable]; the grid is clamped to the working span, so on an
/// interval day every unavailable cell IS an interior break. Locale-independent
/// (M2): asserts on `SlotChip.cell` state, not on the summary string.
int _interiorBreakCount(WidgetTester tester) {
  final Iterable<SlotChip> chips = tester.widgetList<SlotChip>(
    find.byType(SlotChip),
  );
  return chips
      .where((SlotChip c) => c.cell.state == SlotState.unavailable)
      .length;
}

/// The day-of-month of the currently-selected week-strip cell (the lone
/// [WeekStripDay] with `selected == true`). Locale-independent (M2): reads the
/// widget's `selected` flag, not a highlighted string.
int _selectedStripDayNumber(WidgetTester tester) {
  final Iterable<WeekStripDay> cells = tester.widgetList<WeekStripDay>(
    find.byType(WeekStripDay),
  );
  return cells.singleWhere((WeekStripDay c) => c.selected).day;
}

// Completer import lives at the bottom to keep the header import block tidy.
// (dart:async is required for the never-completing loading future.)
