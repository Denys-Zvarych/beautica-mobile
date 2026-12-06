// Phase 608 — golden for the «Оберіть дні» sheet: the digit markers under the
// day numbers, a day-off ring, blocked days, and picked days.
//
// Self-referential tripwire, NOT acceptance evidence (see the card golden).
// Fixed today (Sat 2026-12-05); no clock is read.

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_day.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_day_picker_sheet.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'helpers/golden_pump.dart';

final DateTime _today = DateTime(2026, 12, 5);

final Map<DateTime, FreeHoursDayInfo> _december = <DateTime, FreeHoursDayInfo>{
  for (int n = 1; n <= 31; n++)
    DateTime(2026, 12, n): FreeHoursDayInfo(
      block: switch (n - 5) {
        < 0 => FreeHoursDayBlock.past,
        0 => FreeHoursDayBlock.ended,
        2 || 9 => FreeHoursDayBlock.dayOff,
        4 => FreeHoursDayBlock.full,
        _ => FreeHoursDayBlock.none,
      },
      bookings: switch (n - 5) {
        1 => 3,
        3 => 1,
        4 => 7,
        6 => 2,
        _ => 0,
      },
    ),
};

void main() {
  const double height = 640;
  const List<(double, double)> matrix = <(double, double)>[
    (360, 1.0),
    (320, 1.0),
    (320, 1.3),
  ];
  for (final (double width, double scale) in matrix) {
    final String suffix = widthScaleSuffix(width, scale);
    goldenTest(
      'free_hours_day_picker_sheet $suffix',
      fileName: 'free_hours_day_picker_sheet_$suffix',
      constraints: BoxConstraints.tight(Size(width, height)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(
        width: width,
        overrides: <Object>[
          freeHoursTodayProvider.overrideWithValue(_today),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.own(masterId: 'm1'),
          ),
          freeHoursMonthProvider.overrideWith(
            (Ref ref, DateTime month) async => _december,
          ),
          freeHoursMonthBookingCountsProvider.overrideWith(
            (Ref ref, DateTime month) async => <DateTime, int>{
              for (final MapEntry<DateTime, FreeHoursDayInfo> e
                  in _december.entries)
                if (e.value.bookings > 0) e.key: e.value.bookings,
            },
          ),
        ],
      ),
      builder: () => Material(
        color: BrandColors.base,
        child: FreeHoursDayPickerSheet(
          initial: <DateTime>{DateTime(2026, 12, 6), DateTime(2026, 12, 9)},
        ),
      ),
    );
  }
}
