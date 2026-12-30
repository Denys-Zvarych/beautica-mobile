// Phase 762 (D3) — how far ahead a client can book.
//
// ONE definition for the three client booking calendars and the search date
// picker, so search never offers a day the booking page cannot open. BOOK-D15
// allows 730 days; phase 763 raises this for all of them at once.
//
// Pure Dart: no Flutter imports.

const int _kBookingHorizonMonths = 3;

/// The last day a client can open in a booking calendar, counted from [today]
/// (a Kyiv date token, `kyivToday`): the calendars page whole months up to
/// three after the current one, so this is that month's last day.
DateTime clientBookingLastDay(DateTime today) =>
    DateTime(today.year, today.month + _kBookingHorizonMonths + 1, 0);
