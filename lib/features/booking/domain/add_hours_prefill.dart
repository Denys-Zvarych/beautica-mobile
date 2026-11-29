// M559 — what the walk-in add-hours editor opens with, derived from the
// provider's merged day (B562 `availableIntervals` / `availableTimes`) and the
// booking chain's total duration. Pure value logic: no interval subtraction
// (the server subtracts the base from the window the editor sends, D3).

import 'package:flutter/material.dart' show TimeOfDay;

import '../../schedule/domain/schedule_model.dart';
import '../../schedule/domain/weekly_schedule.dart';

/// First-hour of the booking window on a day with no hours at all (10:00).
const int kAddHoursDefaultStartMinute = 10 * 60;

/// The editor wheels step in 15 minutes; the prefilled window rounds UP to it.
const int kAddHoursStepMinutes = 15;

/// Latest end the wheels can express (23:45) — the backend rejects 24:00.
const int kAddHoursLastMinute = 23 * 60 + 45;

/// Seed for [DayHoursSheet] in add-hours mode.
class AddHoursPrefill {
  const AddHoursPrefill({
    required this.window,
    required this.times,
    required this.bookingStartMinute,
    required this.lockedMode,
  });

  /// The single working window to seed the INTERVAL editor with (no breaks —
  /// an extra covering a base break opens it, B562 D3 / phase D5).
  final WorkInterval window;

  /// The seed for the EXPLICIT_TIMES editor (only meaningful when the day is
  /// locked to / switched into that mode); never empty when [lockedMode] is
  /// [WeekdayMode.explicitTimes].
  final List<TimeOfDay> times;

  /// Minute of the Kyiv day the booking is built around — the first slot at or
  /// after it is pre-selected once the hours are saved.
  final int bookingStartMinute;

  /// Non-null pins the editor's mode (working day → its base mode; a stored
  /// extra → the extra's mode). `null` on a non-working day: the toggle shows.
  final WeekdayMode? lockedMode;
}

int _roundUpToStep(int minutes) =>
    ((minutes + kAddHoursStepMinutes - 1) ~/ kAddHoursStepMinutes) *
    kAddHoursStepMinutes;

TimeOfDay _minuteToTime(int m) => TimeOfDay(hour: m ~/ 60, minute: m % 60);

int _clampEnd(int m) => m > kAddHoursLastMinute ? kAddHoursLastMinute : m;

/// Computes the prefill for [day] (the provider's effective day, or `null`
/// when unknown — treated as a non-working day) and a chain of
/// [durationMinutes].
AddHoursPrefill addHoursPrefill({
  required EffectiveDay? day,
  required int durationMinutes,
}) {
  final int step = _roundUpToStep(durationMinutes <= 0 ? 1 : durationMinutes);
  final List<WorkInterval> intervals = day?.mergedIntervals ?? <WorkInterval>[];
  final List<TimeOfDay> times = day?.mergedTimes ?? <TimeOfDay>[];

  final EffectiveExtraHours? extra = day?.extra;
  final bool baseHasHours =
      day != null && (day.intervals.isNotEmpty || day.times.isNotEmpty);
  final WeekdayMode? locked = extra != null
      ? (extra.isExplicitTimes
            ? WeekdayMode.explicitTimes
            : WeekdayMode.interval)
      : baseHasHours
      ? (day.isExplicitTimes ? WeekdayMode.explicitTimes : WeekdayMode.interval)
      : null;

  // Declared times first: on a times day the wire's `availableIntervals` holds
  // a derived [min..max] window that must never seed the interval editor.
  if (times.isNotEmpty) {
    final List<TimeOfDay> sorted = List<TimeOfDay>.of(times)
      ..sort(
        (TimeOfDay a, TimeOfDay b) =>
            (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
      );
    final int last = sorted.last.hour * 60 + sorted.last.minute;
    final int next = _clampEnd(_roundUpToStep(last + step));
    final int first = sorted.first.hour * 60 + sorted.first.minute;
    return AddHoursPrefill(
      window: WorkInterval(
        start: _minuteToTime(first),
        end: _minuteToTime(next),
      ),
      times: <TimeOfDay>[...sorted, _minuteToTime(next)],
      bookingStartMinute: next,
      lockedMode: locked ?? WeekdayMode.explicitTimes,
    );
  }

  if (intervals.isNotEmpty) {
    final int start = intervals
        .map((WorkInterval i) => i.startMinutes)
        .reduce((int a, int b) => a < b ? a : b);
    final int end = intervals
        .map((WorkInterval i) => i.endMinutes)
        .reduce((int a, int b) => a > b ? a : b);
    final int newEnd = _clampEnd(_roundUpToStep(end + step));
    return AddHoursPrefill(
      window: WorkInterval(
        start: _minuteToTime(start),
        end: _minuteToTime(newEnd),
      ),
      times: const <TimeOfDay>[],
      bookingStartMinute: end,
      lockedMode: locked,
    );
  }

  final int end = _clampEnd(kAddHoursDefaultStartMinute + step);
  return AddHoursPrefill(
    window: WorkInterval(
      start: _minuteToTime(kAddHoursDefaultStartMinute),
      end: _minuteToTime(end),
    ),
    times: <TimeOfDay>[_minuteToTime(kAddHoursDefaultStartMinute)],
    bookingStartMinute: kAddHoursDefaultStartMinute,
    lockedMode: locked,
  );
}
