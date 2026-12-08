// Phase 612 — WeekTimeGrid «3 дні» with calendar-note bands at 360 dp,
// ×1.0 / ×1.3: a one-hour note on Ср, a multi-day note (Вт 15:00 → Чт 11:00)
// clipped per day, on a plain working week.
//
// Self-referential tripwire (generated from the current build), NOT acceptance
// evidence.
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_week_state.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/features/booking/domain/week_day_model.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter/material.dart';

import 'helpers/golden_pump.dart';

const double _kWidth = 360;
const double _kHeight = 640;

/// Tablet portrait cell (768 dp) — no other golden carries a tablet viewport.
const double _kTabletWidth = 768;

final DateTime _monday = DateTime(2026, 11, 9);

/// A Kyiv wall-clock instant (UTC+2 in November).
DateTime _kyiv(int day, int h, [int m = 0]) =>
    // future-date-ok: pinned fixture week; `now` is injected, never the host.
    DateTime.utc(2026, 11, 9 + day, h - 2, m);

EffectiveDay _hours(int day) => EffectiveDay(
  date: kyivAddDays(_monday, day),
  source: EffectiveSource.template,
  intervals: <WorkInterval>[
    WorkInterval(
      start: const TimeOfDay(hour: 9, minute: 0),
      end: const TimeOfDay(hour: 19, minute: 0),
    ),
  ],
);

List<WeekDayModel> _week() => buildWeekDays(
  BookingsWeekState(
    weekStart: _monday,
    byDay: <DateTime, List<Booking>>{
      for (int i = 0; i < 7; i++) kyivAddDays(_monday, i): const <Booking>[],
    },
  ),
  schedule: <DateTime, EffectiveDay>{
    for (int i = 0; i < 7; i++) kyivAddDays(_monday, i): _hours(i),
  },
  timeBlocks: <TimeBlock>[
    TimeBlock(
      id: 'n-lunch',
      startsAt: _kyiv(2, 12),
      endsAt: _kyiv(2, 13),
      description: 'Лікар',
    ),
    TimeBlock(
      id: 'n-trip',
      startsAt: _kyiv(1, 15),
      endsAt: _kyiv(3, 11),
      description: 'Відпустка',
    ),
  ],
);

Widget _scene({double width = _kWidth}) => SizedBox(
  width: width,
  height: _kHeight,
  child: ColoredBox(
    color: BrandColors.base,
    child: WeekTimeGrid(
      weekStart: _monday,
      days: _week(),
      today: kyivAddDays(_monday, 0),
      now: _kyiv(0, 8),
      pageController: WeekTimeGrid.controllerFor(
        visibleColumns: 3,
        firstVisibleDay: 1,
      ),
      visibleColumns: 3,
      onBookingTap: (_) {},
      onTapHeader: (_) {},
      showsAllOccupancy: true,
      onNoteTap: (_) {},
    ),
  ),
);

void main() {
  for (final double scale in kGoldenTextScales) {
    final String suffix = widthScaleSuffix(_kWidth, scale);
    goldenTest(
      'week time grid notes $suffix',
      fileName: 'week_time_grid_notes_$suffix',
      constraints: BoxConstraints.tight(const Size(_kWidth, _kHeight)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(width: _kWidth),
      builder: _scene,
    );
  }
  goldenTest(
    'week time grid notes tablet 768_1x',
    fileName: 'week_time_grid_notes_768_1x',
    constraints: BoxConstraints.tight(const Size(_kTabletWidth, _kHeight)),
    pumpWidget: goldenPumpWidget(width: _kTabletWidth),
    builder: () => _scene(width: _kTabletWidth),
  );
}
