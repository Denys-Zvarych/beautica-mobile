// Phase 762 (D8) — the text of a chosen day or period: the «Коли?» field and
// the picker's summary line.

import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';

/// «груд», «жовт» — the CLDR short genitive without its dot.
String _day(DateTime d) =>
    '${d.day} ${monthAbbrevGenitive(d.month).replaceAll('.', '')}';

/// «28 груд», «10 – 20 січ», «28 груд – 3 січ». The year appears only when it
/// differs from [today]'s and the period does not touch [today]'s year.
/// [end] is null while only the first day is picked.
String searchDateLabel(DateTime start, DateTime? end, DateTime today) {
  final DateTime last = end == null || !end.isAfter(start) ? start : end;
  final bool withYear = last.year < today.year || start.year > today.year;
  final String year = withYear ? ' ${last.year}' : '';
  if (last == start) return '${_day(start)}$year';
  if (start.year != last.year) {
    final String startYear = withYear ? ' ${start.year}' : '';
    return '${_day(start)}$startYear – ${_day(last)}$year';
  }
  final String from = start.month == last.month ? '${start.day}' : _day(start);
  return '$from – ${_day(last)}$year';
}
