// Phase 762 (D3) / 763 (D5) — the one client booking horizon: today + 730
// calendar days. Run also with TZ=Europe/Kyiv (DST changes fall between).

import 'package:beautica_mobile/shared/time/client_booking_horizon.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('is 730 calendar days after today', () {
    expect(
      clientBookingLastDay(DateTime(2026, 12, 31)),
      DateTime(2028, 12, 30),
    );
    expect(clientBookingLastDay(DateTime(2026, 8, 2)), DateTime(2028, 8, 1));
  });

  test('handles February, leap and not', () {
    expect(clientBookingLastDay(DateTime(2027, 3, 1)), DateTime(2029, 2, 28));
    expect(clientBookingLastDay(DateTime(2028, 2, 29)), DateTime(2030, 2, 28));
  });

  test('a clock change between does not shift the day (00:00 stays 00:00)', () {
    final DateTime last = clientBookingLastDay(DateTime(2026, 10, 30));
    expect(last, DateTime(2028, 10, 29));
    expect(last.hour, 0);
  });
}
