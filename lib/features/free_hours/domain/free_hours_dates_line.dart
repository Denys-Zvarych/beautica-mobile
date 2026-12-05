// Phase 608 — the date strings of the «Вільні години» card and chips.
//
// Port of the approved preview's `datesSubtitle` / `FreeDay.title` /
// `FreeDay.short` (`docs/signup-designs/FreeSlotsTodayEntry/lib/data/
// free_days.dart`). Days are Kyiv DATE TOKENS (`shared/time/kyiv_day.dart`);
// "next day" is decided with `kyivDaysBetween`, never a hand-rolled
// `difference().inDays` (DST). Pure Dart, no Flutter.

import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';

List<DateTime> _sortedDistinct(List<DateTime> days) {
  final List<DateTime> sorted = <DateTime>[...days]
    ..sort((DateTime a, DateTime b) => a.compareTo(b));
  final List<DateTime> out = <DateTime>[];
  for (final DateTime d in sorted) {
    if (out.isEmpty || kyivDaysBetween(out.last, d) != 0) out.add(d);
  }
  return out;
}

/// «Чт, 12 листопада».
String _dateLine(DateTime d) =>
    '${ukCapitalize(weekdayAbbrev(d.weekday))}, ${_dayMonth(d)}';

/// «12 листопада».
String _dayMonth(DateTime d) => '${d.day} ${monthGenitive(d.month)}';

/// The card's dates line (and the caption's `{dates}`).
///
/// One day «Чт, 12 листопада»; consecutive days «12–15 листопада» /
/// «30 листопада – 2 грудня»; otherwise a list grouped by month
/// «12, 17 і 24 листопада» / «30 листопада, 2 і 5 грудня». [days] may be
/// unsorted; the empty list gives `''`.
String freeHoursDatesLine(List<DateTime> days) {
  final List<DateTime> d = _sortedDistinct(days);
  if (d.isEmpty) return '';
  if (d.length == 1) return _dateLine(d.first);

  bool consecutive = true;
  for (int k = 1; k < d.length; k++) {
    if (kyivDaysBetween(d[k - 1], d[k]) != 1) consecutive = false;
  }
  final DateTime a = d.first;
  final DateTime b = d.last;
  if (consecutive) {
    return a.month == b.month
        ? '${a.day}–${b.day} ${monthGenitive(b.month)}'
        : '${_dayMonth(a)} – ${_dayMonth(b)}';
  }

  final List<String> groups = <String>[];
  int k = 0;
  while (k < d.length) {
    final int month = d[k].month;
    final List<String> nums = <String>[];
    while (k < d.length && d[k].month == month) {
      nums.add('${d[k].day}');
      k++;
    }
    groups.add('${_joinAnd(nums)} ${monthGenitive(month)}');
  }
  return groups.join(', ');
}

String _joinAnd(List<String> p) => p.length == 1
    ? p.first
    : '${p.sublist(0, p.length - 1).join(', ')} і ${p.last}';

/// A day's header on the card: «Сьогодні, 5 грудня», «Завтра, 6 грудня»,
/// «Понеділок, 8 грудня». The two relative words are passed in (localised by
/// the caller; this layer is pure Dart).
String freeHoursDayHeader(
  DateTime day,
  DateTime today, {
  required String todayLabel,
  required String tomorrowLabel,
}) {
  final int offset = kyivDaysBetween(today, day);
  final String lead = switch (offset) {
    0 => todayLabel,
    1 => tomorrowLabel,
    _ => ukCapitalize(weekdayName(day.weekday)),
  };
  return '$lead, ${_dayMonth(day)}';
}

/// Compact chip label of a day that has no quick chip: «Сб, 14».
String freeHoursShortLabel(DateTime day) =>
    '${ukCapitalize(weekdayAbbrev(day.weekday))}, ${day.day}';
