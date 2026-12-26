// Phase 668 — the ring's arc geometry is a function of the segment count.

import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SetupRing.sweepDegFor', () {
    test('4 segments keep the master hub arc (81 deg, 9 deg gaps)', () {
      // Pre-move constant: (360 - 9 * 4) / 4.
      expect(SetupRing.sweepDegFor(4), 81);
    });

    test('5 segments give 63 deg', () {
      expect(SetupRing.sweepDegFor(5), 63);
    });

    test('arcs plus gaps always close the circle', () {
      for (int n = 1; n <= 8; n++) {
        expect(SetupRing.sweepDegFor(n) * n + 9 * n, closeTo(360, 1e-9));
      }
    });
  });
}
