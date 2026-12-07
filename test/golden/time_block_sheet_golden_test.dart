// Phase 612 — the calendar-note sheet (edit mode of a two-day note, with the
// delete action) at 360 dp, ×1.0 / ×1.3.
//
// Self-referential tripwire (generated from the current build), NOT acceptance
// evidence.
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/booking/data/time_block_providers.dart';
import 'package:beautica_mobile/features/booking/data/time_block_repository.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/time_block_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'helpers/golden_pump.dart';

const double _kWidth = 360;
const double _kHeight = 760;

class _NoopRepo implements TimeBlockRepository {
  @override
  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) => throw UnimplementedError();

  @override
  Future<TimeBlock> update({
    required String masterId,
    required String id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) => throw UnimplementedError();

  @override
  Future<void> delete({required String masterId, required String id}) =>
      throw UnimplementedError();

  @override
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) async => const <TimeBlock>[];
}

// future-date-ok: pinned fixture; the clock is injected below, never the host.
final DateTime _now = DateTime.utc(2026, 11, 9, 8);

Widget _scene() => SizedBox(
  width: _kWidth,
  height: _kHeight,
  child: ColoredBox(
    color: BrandColors.base,
    child: SingleChildScrollView(
      child: TimeBlockSheet(
        masterId: 'm1',
        existing: TimeBlock(
          id: 'b1',
          // future-date-ok: pinned fixture relative to the injected clock.
          startsAt: DateTime.utc(2026, 11, 10, 8),
          endsAt: DateTime.utc(2026, 11, 11, 16),
          description: 'Лікар',
        ),
      ),
    ),
  ),
);

void main() {
  for (final double scale in kGoldenTextScales) {
    final String suffix = widthScaleSuffix(_kWidth, scale);
    goldenTest(
      'time block sheet edit $suffix',
      fileName: 'time_block_sheet_edit_$suffix',
      constraints: BoxConstraints.tight(const Size(_kWidth, _kHeight)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(
        width: _kWidth,
        overrides: <Object>[
          timeBlockRepositoryProvider.overrideWithValue(_NoopRepo()),
          clockProvider.overrideWithValue(() => _now),
        ],
      ),
      builder: _scene,
    );
  }
}
