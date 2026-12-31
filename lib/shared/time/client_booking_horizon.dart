// Phase 762 (D3) / 763 (D5) — how far ahead a client can book.
//
// ONE definition for every client booking calendar, the provider's salon
// wizard and walk-in, and the search date picker, so search never offers a day
// the booking page cannot open (BOOK-11 / BOOK-D15 / BOOK-87: 730 days).
//
// Pure Dart: no Flutter imports.

import 'kyiv_day.dart';

const int _kBookingHorizonDays = 730;

/// The last day a client can open in a booking calendar, counted from [today]
/// (a Kyiv date token, `kyivToday`) in calendar days. The last month of a
/// calendar therefore holds days past it, which callers must not offer, and a
/// schedule / working-days read must end no later than this day.
DateTime clientBookingLastDay(DateTime today) =>
    kyivAddDays(today, _kBookingHorizonDays);
