// Phase 668 — golden for the shared `SetupRing` with FIVE segments (the salon
// hub, phase 669): 2 required + 3 optional, fills 1 / 1 / 0 / 1 / 0, at 118 dp.
// The 4-segment master rings are pinned by `setup_hub_golden_test.dart`.
//
// Generate with
// `flutter test test/golden/setup_ring_golden_test.dart --update-goldens`.

import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';
import 'package:flutter/material.dart' hide BoxConstraints, Size;

import 'helpers/golden_pump.dart';

const double _kSize = 118;

void main() {
  goldenTest(
    'setup ring — 5 segments (118)',
    fileName: 'setup_ring_five_segments',
    constraints: BoxConstraints.tight(const Size(_kSize + 24, _kSize + 24)),
    pumpWidget: goldenPumpWidget(width: _kSize + 24),
    builder: () => const SizedBox(
      width: _kSize + 24,
      height: _kSize + 24,
      child: Center(
        child: SetupRing(
          size: _kSize,
          segments: <SetupRingSegment>[
            SetupRingSegment(required: true, fill: 1),
            SetupRingSegment(required: true, fill: 1),
            SetupRingSegment(required: false, fill: 0),
            SetupRingSegment(required: false, fill: 1),
            SetupRingSegment(required: false, fill: 0),
          ],
          center: RingCenter(done: 3, total: 5, bookable: true, large: false),
        ),
      ),
    ),
  );

  // R4 (device pass 2026-12-17): the count + caption centre at 1.3x text, in
  // the 112 dp fallback ring the hub uses for big text — scaled to the disc.
  goldenTest(
    'setup ring — count centre at 1.3x text (112)',
    fileName: 'setup_ring_count_1_3x',
    constraints: BoxConstraints.tight(const Size(136, 136)),
    textScaleFactor: 1.3,
    pumpWidget: goldenPumpWidget(width: 136),
    builder: () => const SizedBox(
      width: 136,
      height: 136,
      child: Center(
        child: SetupRing(
          size: 112,
          segments: <SetupRingSegment>[
            SetupRingSegment(required: true, fill: 0),
            SetupRingSegment(required: true, fill: 0),
            SetupRingSegment(required: false, fill: 0),
            SetupRingSegment(required: false, fill: 0),
            SetupRingSegment(required: false, fill: 0),
          ],
          center: RingCenter(done: 0, total: 5, bookable: false),
        ),
      ),
    ),
  );
}
