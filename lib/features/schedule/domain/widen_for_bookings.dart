// M584 — shared "widen a working-hours window to cover bookings kept outside
// it" rule. Promoted from the day view's private `_widenForBookings`
// (`day_schedule.dart`) so the day grid and the week grid's shared hour window
// (`weekGridWindow`) use ONE widening rule. Pure Dart.

import 'package:beautica_mobile/features/booking/domain/booking_status.dart';

/// The DAY view's booked-span rule: it only draws live visits (CONFIRMED /
/// COMPLETED), so only those may widen the day window. NOT used by the week
/// grid, which draws every status and so widens for every booking (SCH-39,
/// BOOK-71).
bool widensGridWindow(BookingStatus status) =>
    status == BookingStatus.confirmed || status == BookingStatus.completed;

/// Widens [bounds] (`(startMin, endMin)` minutes from midnight) to also cover
/// every booked span in [spans] that falls OUTSIDE it (a booking outside the
/// day's — e.g. custom — working hours must still get a cell instead of
/// vanishing). The start floors to the enclosing 30-min cell, the end stays
/// exact. When no span falls outside, [bounds] is returned unchanged, so every
/// booking-free / in-window grid keeps exactly the bounds it always had.
(int, int) widenForBookings((int, int) bounds, List<(int, int)> spans) {
  final (int startMin, int endMin) = bounds;
  int start = startMin;
  int end = endMin;
  const int cellLen = 30;
  for (final (int s, int e) in spans) {
    if (s < start) start = (s ~/ cellLen) * cellLen;
    if (e > end) end = e;
  }
  return (start, end);
}
