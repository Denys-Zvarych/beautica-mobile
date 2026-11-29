// Phase 15.1 — Wire-facing freezed value objects for the persisted schedule
// shape (weekly template + effective day).
//
// These are the durable, equatable representations the data layer maps to/from
// the generated DTOs. The mutable, editor-facing model (`WorkInterval`,
// `TemplateDay`, `DayHours`, `ScheduleOverride`) lives in `schedule_model.dart`
// — it stays plain Dart so the editors' lossless window+breaks round-trip is
// preserved. Here we capture the immutable persisted snapshots:
//
//   • [WeeklySchedule]  — one active-window weekly template (validFrom/validTo
//     plus the seven ISO [TemplateDay]s).
//   • [EffectiveDay]    — the resolved schedule for one calendar date (the
//     calendar's data source), tagged with the [EffectiveSource] that produced
//     it.
//
// Dates are date-only `DateTime` at local midnight; times ride on
// [WorkInterval] (TimeOfDay). [TemplateDay]/[WorkInterval] are intentionally
// mutable plain-Dart classes referenced by these freezed records — freezed only
// guarantees the container's value identity, not deep immutability of the
// mutable members, which is acceptable here because these snapshots are rebuilt
// (never mutated in place) on every load.

import 'package:flutter/material.dart' show TimeOfDay;
import 'package:freezed_annotation/freezed_annotation.dart';

import 'schedule_model.dart';

part 'weekly_schedule.freezed.dart';

/// What produced an [EffectiveDay] for a given date. Maps 1:1 to the backend
/// `EffectiveDayResponse.source` wire enum (TEMPLATE / OVERRIDE_CUSTOM /
/// OVERRIDE_DAY_OFF / NO_SCHEDULE) — see [ScheduleMapper] for the translation.
enum EffectiveSource {
  /// The day is governed by the recurring weekly template.
  template,

  /// A per-date override replaced the template hours with custom intervals.
  overrideCustom,

  /// A per-date override closed the day entirely (a plain full day-off).
  overrideDayOff,

  /// No weekly template covers this date and no override exists — the master
  /// has not published hours for it.
  noSchedule,
}

/// One persisted active-window weekly template.
///
/// [validFrom] / [validTo] are date-only (local midnight); a null [validTo]
/// means the template is open-ended (still the active one). [days] is always
/// the dense, ordered seven-entry ISO week (Monday(1) … Sunday(7)) — the mapper
/// gap-fills any weekday the backend omitted with an empty-intervals day-off.
///
/// [id] is the backend schedule-row UUID when this template was loaded from the
/// server; it is `null` for a not-yet-persisted draft. The PUT path
/// (`updateWeeklySchedule`) needs the id, but the wire response does NOT carry
/// it — callers pass `scheduleId` explicitly to the repository's upsert.
@freezed
abstract class WeeklySchedule with _$WeeklySchedule {
  const factory WeeklySchedule({
    required DateTime validFrom,
    required DateTime? validTo,
    required List<TemplateDay> days,
    String? id,
  }) = _WeeklySchedule;
}

/// The resolved schedule for one calendar date — the calendar's per-day data
/// source.
///
/// [intervals] are the working intervals in effect for [date] (empty for a
/// day-off, a no-schedule day, OR an EXPLICIT_TIMES day). [times] (Phase 15.7)
/// are the resolved discrete start times — non-empty ONLY for an EXPLICIT_TIMES
/// day. The wire `EffectiveDayResponse` carries no `mode`, so [isExplicitTimes]
/// is derived from a non-empty [times] list. [source] tags how the day was
/// resolved.
///
/// [window] is the resolved DISPLAY-ONLY working window the backend projects
/// (TEMPLATE → the template day's stored window; OVERRIDE_CUSTOM → the
/// override's; `null` for a day-off, a no-schedule day, an EXPLICIT_TIMES day,
/// and every legacy row that has no stored window). It never affects
/// availability — [intervals] alone does — it exists so the per-date editor can
/// re-render a break flush against a window edge (see [DayHours.fromIntervals]).
@freezed
abstract class EffectiveDay with _$EffectiveDay {
  const factory EffectiveDay({
    required DateTime date,
    required EffectiveSource source,
    required List<WorkInterval> intervals,
    @Default(<TimeOfDay>[]) List<TimeOfDay> times,
    WorkInterval? window,
    EffectiveExtraHours? extra,
    List<WorkInterval>? availableIntervals,
    List<TimeOfDay>? availableTimes,
  }) = _EffectiveDay;

  const EffectiveDay._();

  /// Intervals customers can actually book: the base [intervals] merged with
  /// the day's [extra] hours (B562). Falls back to the BASE [intervals] when
  /// the wire omitted `availableIntervals` (older server / hand-built day), so
  /// a day without extras reads identically to before. [intervals] itself
  /// keeps its BASE meaning.
  List<WorkInterval> get mergedIntervals => availableIntervals ?? intervals;

  /// Discrete start times customers can book (base + extras); falls back to
  /// the base [times] exactly like [mergedIntervals].
  List<TimeOfDay> get mergedTimes => availableTimes ?? times;

  /// True when the merged day offers no bookable hours at all — a day off, a
  /// no-schedule day or a template weekday off, with no extras.
  bool get isMergedNonWorking => mergedIntervals.isEmpty && mergedTimes.isEmpty;

  /// True when this resolved day is expressed as discrete start times rather
  /// than continuous intervals — i.e. the wire response returned a non-empty
  /// `times` list (the response has no `mode` field to read directly).
  bool get isExplicitTimes => times.isNotEmpty;

  /// [isExplicitTimes] over the MERGED day (base + extras): discrete start
  /// times with no continuous interval. A day whose only extras are discrete
  /// times is explicit too; a mixed base-interval + extra-times day stays an
  /// interval day. Identical to [isExplicitTimes] for a day without extras.
  bool get isMergedExplicitTimes =>
      mergedTimes.isNotEmpty && mergedIntervals.isEmpty;
}

/// The "додаткові години" (B561) a provider added on top of a day's base
/// schedule. The server allows ONE mode per date, so [isExplicitTimes] decides
/// which of [intervals] / [times] is populated.
@freezed
abstract class EffectiveExtraHours with _$EffectiveExtraHours {
  const factory EffectiveExtraHours({
    required bool isExplicitTimes,
    @Default(<WorkInterval>[]) List<WorkInterval> intervals,
    @Default(<TimeOfDay>[]) List<TimeOfDay> times,
  }) = _EffectiveExtraHours;
}

/// Display summary of a date's extra hours — «18:00–19:30» (interval mode,
/// pauses between intervals kept as «·» separated spans) or «18:00, 19:00»
/// (explicit times). Shared by the per-date editor row and the day-detail
/// marker line so both read identically.
extension EffectiveExtraHoursSummary on EffectiveExtraHours {
  String get summary => isExplicitTimes
      ? times.map(formatTime).join(', ')
      : summariseIntervals(intervals);
}
