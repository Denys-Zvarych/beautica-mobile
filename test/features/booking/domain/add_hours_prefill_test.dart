// M559 — add-hours editor prefill (phase doc test cases: 10:00–11:30 for a
// non-working day, 09:00–19:30 for an 09:00–18:00 day, 90-minute chain).

import 'package:beautica_mobile/features/booking/domain/add_hours_prefill.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';

WorkInterval _iv(int sh, int eh, [int em = 0]) => WorkInterval(
  start: TimeOfDay(hour: sh, minute: 0),
  end: TimeOfDay(hour: eh, minute: em),
);

void main() {
  // future-date-ok: inert EffectiveDay.date carrier — addHoursPrefill reads only intervals/source, never the clock
  final DateTime date = DateTime(2026, 12, 5);

  test('non-working day: 10:00 + chain, mode unlocked', () {
    final AddHoursPrefill p = addHoursPrefill(
      day: EffectiveDay(
        date: date,
        source: EffectiveSource.noSchedule,
        intervals: <WorkInterval>[],
      ),
      durationMinutes: 90,
    );
    expect(p.window.startMinutes, 10 * 60);
    expect(p.window.endMinutes, 11 * 60 + 30);
    expect(p.bookingStartMinute, 10 * 60);
    expect(p.lockedMode, isNull);
  });

  test('duration rounds UP to the 15-minute wheel', () {
    final AddHoursPrefill p = addHoursPrefill(day: null, durationMinutes: 50);
    expect(p.window.endMinutes, 11 * 60);
  });

  test('working INTERVAL day: current hours, end pushed out; locked', () {
    final AddHoursPrefill p = addHoursPrefill(
      day: EffectiveDay(
        date: date,
        source: EffectiveSource.template,
        intervals: <WorkInterval>[_iv(9, 18)],
      ),
      durationMinutes: 90,
    );
    expect(p.window.startMinutes, 9 * 60);
    expect(p.window.endMinutes, 19 * 60 + 30);
    expect(p.bookingStartMinute, 18 * 60);
    expect(p.lockedMode, WeekdayMode.interval);
  });

  test(
    'merged (base + extra) hours drive the window, extra locks its mode',
    () {
      final AddHoursPrefill p = addHoursPrefill(
        day: EffectiveDay(
          date: date,
          source: EffectiveSource.noSchedule,
          intervals: <WorkInterval>[],
          availableIntervals: <WorkInterval>[_iv(10, 12)],
          extra: EffectiveExtraHours(
            isExplicitTimes: false,
            intervals: <WorkInterval>[_iv(10, 12)],
          ),
        ),
        durationMinutes: 60,
      );
      expect(p.window.endMinutes, 13 * 60);
      expect(p.lockedMode, WeekdayMode.interval);
    },
  );

  test('window end never passes 23:45', () {
    final AddHoursPrefill p = addHoursPrefill(
      day: EffectiveDay(
        date: date,
        source: EffectiveSource.template,
        intervals: <WorkInterval>[_iv(9, 23, 30)],
      ),
      durationMinutes: 120,
    );
    expect(p.window.endMinutes, kAddHoursLastMinute);
  });

  test('base fields keep BASE meaning; merged getters fall back to base', () {
    final EffectiveDay d = EffectiveDay(
      date: date,
      source: EffectiveSource.template,
      intervals: <WorkInterval>[_iv(9, 18)],
    );
    expect(d.mergedIntervals, d.intervals);
    expect(d.isMergedNonWorking, isFalse);
  });

  test('explicit-times day with a derived [min..max] window is merged-explicit '
      'and prefills times, never the derived window', () {
    final EffectiveDay d = EffectiveDay(
      date: date,
      source: EffectiveSource.template,
      intervals: <WorkInterval>[_iv(10, 12)],
      times: const <TimeOfDay>[
        TimeOfDay(hour: 10, minute: 0),
        TimeOfDay(hour: 12, minute: 0),
      ],
      availableIntervals: <WorkInterval>[_iv(10, 12)],
      availableTimes: const <TimeOfDay>[
        TimeOfDay(hour: 10, minute: 0),
        TimeOfDay(hour: 12, minute: 0),
      ],
    );
    expect(d.isMergedExplicitTimes, isTrue);
    final AddHoursPrefill p = addHoursPrefill(day: d, durationMinutes: 30);
    expect(p.times, hasLength(3));
    expect(p.lockedMode, WeekdayMode.explicitTimes);
  });
}
