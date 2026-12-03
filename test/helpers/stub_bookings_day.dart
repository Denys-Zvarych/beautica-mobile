// 2026-10-30 «Графік» booked-slots overlay — test double for
// `bookingsDayProvider`.
//
// `MasterScheduleScreen` watches `bookingsDayProvider` for the selected day so
// it can paint booked cells. Unstubbed, that reaches the REAL
// `HttpBookingRepository` → Dio, whose zero-duration timer outlives the widget
// tree ("A Timer is still pending even after the widget tree was disposed").
// Every test that mounts the schedule screen without a fake booking
// repository adds [stubBookingsDayOverride] to its overrides.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/booking/application/booked_days_notifier.dart';
import 'package:beautica_mobile/features/booking/application/bookings_day_notifier.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_query.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_state.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';

/// Resolves EVERY `bookingsDayProvider(query)` member to [bookings] — no
/// network, no timer, no LRU touch.
class StubBookingsDay extends BookingsDayNotifier {
  StubBookingsDay([this._bookings = const <Booking>[]]);

  final List<Booking> _bookings;

  @override
  Future<BookingsDayState> build(BookingsDayQuery query) async =>
      BookingsDayState(
        items: stableBookingList(_bookings),
        totalElements: _bookings.length,
      );
}

/// The `bookingsDayProvider` override: every day resolves to [bookings]
/// (default: none). Typed [Object] to match the `<Object>[...].cast()`
/// override lists the schedule tests use.
Object stubBookingsDayOverride([List<Booking> bookings = const <Booking>[]]) =>
    bookingsDayProvider.overrideWith2((_) => StubBookingsDay(bookings));

/// The one-call `bookedDaysProvider` twin of [stubBookingsDayOverride] — the
/// week-strip dot is gated by it. Mirrors the day stub's "every day resolves to
/// [bookings]" rule: every day of the ±[kBookedDaysSpanDays] window when
/// [bookings] is non-empty, none otherwise. No network, no keepAlive timer.
Object stubBookedDaysOverride([List<Booking> bookings = const <Booking>[]]) =>
    bookedDaysProvider.overrideWith((Ref ref) {
      if (bookings.isEmpty) return <DateTime>{};
      final DateTime today = kyivToday(ref.read(clockProvider));
      return <DateTime>{
        for (int i = -kBookedDaysSpanDays; i <= kBookedDaysSpanDays; i++)
          DateTime(today.year, today.month, today.day + i),
      };
    });

/// The salon-board twin of [stubBookedDaysOverride] — `salonBookedDaysProvider`
/// (every salon id) resolves like the own-scope stub, so a «Графік» mounted
/// with a salon-master scope never reaches the real Dio either.
Object stubSalonBookedDaysOverride([
  List<Booking> bookings = const <Booking>[],
]) => salonBookedDaysProvider.overrideWith((Ref ref, String salonId) {
  if (bookings.isEmpty) return <DateTime>{};
  final DateTime today = kyivToday(ref.read(clockProvider));
  return <DateTime>{
    for (int i = -kBookedDaysSpanDays; i <= kBookedDaysSpanDays; i++)
      DateTime(today.year, today.month, today.day + i),
  };
});
