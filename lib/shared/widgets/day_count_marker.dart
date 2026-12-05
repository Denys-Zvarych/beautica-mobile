// Phase 608 — the per-day booking mark shared by the «Записи» week strip and
// the «Вільні години» day picker's month grid.
//
// PROMOTED verbatim out of `week_strip.dart` (`WeekStripDay._mark` plus its two
// count styles) so one fix lands on every surface that shows it:
//
//   * a day off  → a hollow 6×6 ring ("no working hours");
//   * a count of 0 → nothing (the slot keeps its height, so a mark appearing
//     never reflows the row — the CALLER owns that fixed-height slot);
//   * otherwise the digit, `VelvetText.weekCount` at height 1.1, mocha
//     (accentDeep) for an upcoming day and weekendMuted for a past one.
//
// The widgets carry no layout of their own beyond the glyph: the strip centres
// it inside its slot, the month grid (`CalendarDayCell`) does the same.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';

/// Day-off ring edge, in dp.
const double kDayCountMarkerRingSize = 6;

class DayCountMarker extends StatelessWidget {
  const DayCountMarker({
    super.key,
    required this.count,
    required this.dayOff,
    required this.isPast,
    this.countKey,
    this.dayOffKey,
  });

  /// Live bookings on the day (`0` renders nothing).
  final int count;

  /// A day off shows the hollow ring and wins over [count].
  final bool dayOff;

  /// A past day's digit reads `weekendMuted` instead of `accentDeep`.
  final bool isPast;

  /// Key put on the digit — present only when there is a count.
  final Key? countKey;

  /// Key put on the day-off ring.
  final Key? dayOffKey;

  static final TextStyle _countPast = VelvetText.weekCount.copyWith(
    color: BrandColors.weekendMuted,
    height: 1.1,
  );
  static final TextStyle _countUpcoming = VelvetText.weekCount.copyWith(
    color: BrandColors.accentDeep,
    height: 1.1,
  );

  @override
  Widget build(BuildContext context) {
    if (dayOff) {
      // Hollow ring = no working hours (the grid's hatched column).
      return Container(
        key: dayOffKey,
        width: kDayCountMarkerRingSize,
        height: kDayCountMarkerRingSize,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: BrandColors.faint, width: 1.2),
        ),
      );
    }
    if (count == 0) return const SizedBox.shrink();
    return Text(
      '$count',
      key: countKey,
      maxLines: 1,
      softWrap: false,
      style: isPast ? _countPast : _countUpcoming,
    );
  }
}
