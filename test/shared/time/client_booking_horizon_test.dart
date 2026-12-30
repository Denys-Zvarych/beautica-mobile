// Phase 762 (D3) — the one client booking horizon.

import 'package:beautica_mobile/shared/time/client_booking_horizon.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('is the last day of the third month after today', () {
    expect(clientBookingLastDay(DateTime(2026, 12, 30)), DateTime(2027, 3, 31));
    expect(clientBookingLastDay(DateTime(2027, 1, 1)), DateTime(2027, 4, 30));
  });

  test('handles February, leap and not', () {
    expect(clientBookingLastDay(DateTime(2027, 11, 5)), DateTime(2028, 2, 29));
    expect(clientBookingLastDay(DateTime(2026, 11, 30)), DateTime(2027, 2, 28));
  });
}
