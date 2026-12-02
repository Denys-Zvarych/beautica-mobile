// Phase 312 — a compact one-line summary of a master's CURRENT weekly working
// hours, e.g. "Пн–Пт · 09:00–18:00" or "Пн, Ср, Пт · 10:00–19:00" for a
// non-contiguous pattern. Feeds the D3 «Графік роботи» `SettingsRow`'s
// trailing value on `salon_staff_profile_screen.dart`.
//
// Grepped first (REUSE-FIRST, plan file 15) — no existing weekly-summary
// formatter was found anywhere under `lib/`; `summariseSpan`
// (`schedule/domain/schedule_model.dart`) formats a single day's interval
// span ("09:00–18:00") but has no notion of a WEEK, so it is reused here for
// the hours half rather than re-derived.

import 'package:flutter/material.dart' show TimeOfDay;

import '../../features/schedule/domain/schedule_model.dart';
import '../../features/schedule/domain/weekly_schedule.dart';
import 'uk_calendar.dart';

/// Summarises [schedules] — every persisted weekly template — as it stands on
/// [today]. Returns [notSetLabel] when no template covers [today] (or the
/// resolved template has no working day at all).
String weeklyScheduleSummary(
  List<WeeklySchedule> schedules,
  DateTime today,
  String notSetLabel, {
  String? variedHoursLabel,
}) {
  final WeeklySchedule? active = activeWeeklyTemplate(schedules, today);
  if (active == null) return notSetLabel;

  final List<TemplateDay> working = active.days
      .where((TemplateDay d) => !d.isDayOff)
      .toList(growable: false);
  if (working.isEmpty) return notSetLabel;

  // Qase defect #36 (case 88) — [_hoursLabel] reduces the whole week to ONE
  // min-max span, so Mon 09:00-14:00 + Tue 15:00-20:00 rendered as
  // «Пн-Вт · 09:00-20:00»: hours the owner never set, on days they never set
  // them. When the working days do not agree, say so instead of inventing a
  // span that is wrong for every one of them.
  //
  // ADDITIVE (CLAUDE.md): [variedHoursLabel] is optional and a caller that
  // omits it keeps the legacy min-max span byte-for-byte, so no existing
  // call site changes behaviour by upgrading past this commit.
  final String hours = (variedHoursLabel != null && _hoursVary(working))
      ? variedHoursLabel
      : _hoursLabel(working);

  return '${_dayRangeLabel(working)} · $hours';
}

/// Whether [working] disagrees about its hours — the guard behind
/// [weeklyScheduleSummary]'s `variedHoursLabel`.
///
/// Compares each day's canonical hours SIGNATURE rather than its min-max
/// span: two days can share a span and still differ (09:00-12:00 + 14:00-18:00
/// against one flat 09:00-18:00), and a day carrying discrete times never
/// agrees with one carrying intervals. A single working day can never vary.
bool _hoursVary(List<TemplateDay> working) {
  if (working.length < 2) return false;
  final String first = _hoursSignature(working.first);
  return working.any((TemplateDay d) => _hoursSignature(d) != first);
}

/// A day's hours as a comparable string. INTERVAL days are keyed on their
/// interval list, EXPLICIT_TIMES days on their discrete times — the same
/// precedence [_hoursLabel] applies, so the two functions can never disagree
/// about which half of a day they are reading.
String _hoursSignature(TemplateDay day) {
  if (day.intervals.isNotEmpty) {
    final List<String> parts = <String>[
      for (final WorkInterval i in day.intervals)
        '${formatTime(i.start)}-${formatTime(i.end)}',
    ]..sort();
    return 'i:${parts.join(',')}';
  }
  final List<String> times = <String>[
    for (final TimeOfDay t in day.times) formatTime(t),
  ]..sort();
  return 't:${times.join(',')}';
}

/// The template whose `[validFrom, validTo]` window covers [today], or —
/// defensively, should none match (a gap between windows) — the first
/// template in [schedules]. `schedules` is small (a master rarely has more
/// than a couple of windows), so a linear scan is fine.
///
/// [fallbackToFirst] (additive, default `true` = the historical behaviour):
/// `false` returns `null` when no window covers [today], for callers that must
/// not present a template that does not actually govern that date (the day
/// sheet's «за шаблоном» comparison). Promoted from the private
/// `_activeTemplate` (REUSE-FIRST) — [today] is any date, not only "today".
WeeklySchedule? activeWeeklyTemplate(
  List<WeeklySchedule> schedules,
  DateTime today, {
  bool fallbackToFirst = true,
}) {
  if (schedules.isEmpty) return null;
  final DateTime day = DateTime(today.year, today.month, today.day);
  for (final WeeklySchedule s in schedules) {
    final DateTime from = DateTime(
      s.validFrom.year,
      s.validFrom.month,
      s.validFrom.day,
    );
    final DateTime? to = s.validTo;
    final bool afterFrom = !day.isBefore(from);
    final bool beforeTo =
        to == null || !day.isAfter(DateTime(to.year, to.month, to.day));
    if (afterFrom && beforeTo) return s;
  }
  return fallbackToFirst ? schedules.first : null;
}

/// «Пн–Пт» for a contiguous run of working ISO weekdays, «Пн» for a single
/// day, or a comma-joined list for a non-contiguous pattern (e.g. «Пн, Ср,
/// Пт»).
String _dayRangeLabel(List<TemplateDay> working) {
  final List<int> weekdays =
      working.map((TemplateDay d) => d.dayOfWeek).toList()..sort();
  if (weekdays.length == 1) {
    return ukCapitalize(weekdayAbbrev(weekdays.first));
  }
  final bool contiguous = weekdays.last - weekdays.first + 1 == weekdays.length;
  if (contiguous) {
    return '${ukCapitalize(weekdayAbbrev(weekdays.first))}–'
        '${ukCapitalize(weekdayAbbrev(weekdays.last))}';
  }
  return weekdays.map((int w) => ukCapitalize(weekdayAbbrev(w))).join(', ');
}

/// The working-hours half of the summary. Prefers the min–max span across
/// every working INTERVAL day (reusing [summariseSpan] — REUSE-FIRST); falls
/// back to the min–max of every working EXPLICIT_TIMES day's discrete start
/// times when no day carries intervals.
String _hoursLabel(List<TemplateDay> working) {
  final List<WorkInterval> allIntervals = <WorkInterval>[
    for (final TemplateDay d in working) ...d.intervals,
  ];
  if (allIntervals.isNotEmpty) return summariseSpan(allIntervals);

  final List<TimeOfDay> allTimes = <TimeOfDay>[
    for (final TemplateDay d in working) ...d.times,
  ];
  if (allTimes.isEmpty) return '';
  TimeOfDay min = allTimes.first;
  TimeOfDay max = allTimes.first;
  for (final TimeOfDay t in allTimes) {
    if (_minutes(t) < _minutes(min)) min = t;
    if (_minutes(t) > _minutes(max)) max = t;
  }
  return '${formatTime(min)}–${formatTime(max)}';
}

int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;

/// The template day (ISO weekday of [date]) that governs [date], or `null` when
/// no template window covers it. The «за шаблоном» comparison in the per-date
/// sheet and the reset's conflict dialog both read it.
TemplateDay? templateDayFor(List<WeeklySchedule> schedules, DateTime date) {
  final WeeklySchedule? active = activeWeeklyTemplate(
    schedules,
    date,
    fallbackToFirst: false,
  );
  if (active == null) return null;
  for (final TemplateDay d in active.days) {
    if (d.dayOfWeek == date.weekday) return d;
  }
  return null;
}

/// The template [day]'s hours as plain text, or `null` for a day off (`isDayOff`,
/// or a working day with no intervals): discrete start times joined by «, », or
/// every interval joined by [summariseIntervals]. ONE formatter for the per-date
/// sheet's «За шаблоном» line and its reset button (M583 rev. 2 / SCH-55) —
/// `summariseIntervals([])` returns a hardcoded «Вихідний», so the day-off case
/// is decided here, never left to it.
String? templateDayHoursText(TemplateDay day) {
  if (day.isDayOff) return null;
  if (day.mode == WeekdayMode.explicitTimes) {
    final String text = sortDedupeTimes(day.times).map(formatTime).join(', ');
    return text.isEmpty ? null : text;
  }
  if (day.intervals.isEmpty) return null;
  return summariseIntervals(day.intervals);
}

/// What a template day looks like to the per-date sheet.
enum TemplateDayKind {
  /// A working day; [TemplateDayLabel.text] carries the hours.
  hours,

  /// The template marks the day off (or a working day with nothing to show).
  dayOff,

  /// No template window covers the date, or the template is not loaded.
  unknown,
}

/// A [TemplateDayKind] plus the hours text (`''` unless [TemplateDayKind.hours]).
/// A record, so it has value equality and is safe as a Riverpod `.select` result.
typedef TemplateDayLabel = ({TemplateDayKind kind, String text});

/// ONE classification of [day] shared by the «За шаблоном» notice and the
/// reset button (M583 rev. 2): `null` -> unknown, no hours text -> day off,
/// otherwise the hours from [templateDayHoursText].
TemplateDayLabel templateDayLabel(TemplateDay? day) {
  if (day == null) return (kind: TemplateDayKind.unknown, text: '');
  final String? hours = templateDayHoursText(day);
  if (hours == null) return (kind: TemplateDayKind.dayOff, text: '');
  return (kind: TemplateDayKind.hours, text: hours);
}
