// Phase 608 — what a day looks like in the «Вільні години» day picker.
//
// Pure Dart. [freeHoursDayBlock] decides, from facts the providers gather, why
// a day can or cannot go on the card; [FreeHoursCalendar] is the 30-day table
// the quick chips read (the calendar sheet has no window: it loads per month).

import 'package:freezed_annotation/freezed_annotation.dart';

import 'package:beautica_mobile/shared/time/kyiv_day.dart';

part 'free_hours_day.freezed.dart';

/// Days of the quick table (today + 29, Kyiv): the «Сьогодні» / «Завтра»
/// chips and the card's first pick. NOT a limit of the «Інший день» sheet.
const int kFreeHoursWindowDays = 30;

/// One picture holds at most this many days.
const int kFreeHoursMaxDays = 3;

/// The public link refuses a start closer than this to now (SCH-12).
const int kFreeHoursLeadMinutes = 15;

/// Why a day can or cannot be put on the card.
enum FreeHoursDayBlock {
  /// Has ≥ 1 free start the link offers — selectable.
  none,

  /// A day off (no working hours, no extra hours).
  dayOff,

  /// A working day with every start taken.
  full,

  /// Today, after the last working hour.
  ended,

  /// Before today.
  past,
}

/// A day's verdict plus its booking count (the week strip's digit).
@freezed
abstract class FreeHoursDayInfo with _$FreeHoursDayInfo {
  const factory FreeHoursDayInfo({
    required FreeHoursDayBlock block,

    /// Live bookings (cancelled / declined not counted); `0` hides the digit.
    @Default(0) int bookings,
  }) = _FreeHoursDayInfo;

  const FreeHoursDayInfo._();

  bool get selectable => block == FreeHoursDayBlock.none;
}

/// The reason [day] is (not) selectable.
///
/// [hasFreeTime] is `bookable-days` `working` for [day]; [isDayOff] the
/// resolved schedule has no hours; [windowEndMinutes] is today's last working
/// minute-of-day (`null` when unknown) and [nowMinutes] the Kyiv minute-of-day
/// of now — only read for today.
FreeHoursDayBlock freeHoursDayBlock({
  required DateTime day,
  required DateTime today,
  required bool hasFreeTime,
  required bool isDayOff,
  int? windowEndMinutes,
  int nowMinutes = 0,
}) {
  final int offset = kyivDaysBetween(today, day);
  if (offset < 0) return FreeHoursDayBlock.past;
  if (hasFreeTime) return FreeHoursDayBlock.none;
  if (isDayOff) return FreeHoursDayBlock.dayOff;
  if (offset == 0 &&
      windowEndMinutes != null &&
      windowEndMinutes <= nowMinutes + kFreeHoursLeadMinutes) {
    return FreeHoursDayBlock.ended;
  }
  return FreeHoursDayBlock.full;
}

/// Today + the 29 days after it, each with its [FreeHoursDayInfo].
@freezed
abstract class FreeHoursCalendar with _$FreeHoursCalendar {
  const factory FreeHoursCalendar({
    required DateTime today,
    required Map<DateTime, FreeHoursDayInfo> days,
  }) = _FreeHoursCalendar;

  const FreeHoursCalendar._();

  /// [day]'s info; a day outside the table reads `past` before today and
  /// `none` after it (not known here, so not blocked — the day sheet reads
  /// per-month data instead).
  FreeHoursDayInfo infoFor(DateTime day) =>
      days[day] ??
      FreeHoursDayInfo(
        block: kyivDaysBetween(today, day) < 0
            ? FreeHoursDayBlock.past
            : FreeHoursDayBlock.none,
      );

  /// This calendar with the booking digit of every day taken from [counts]
  /// (a day without an entry reads `0`) — the counts arrive after the calendar.
  FreeHoursCalendar withBookingCounts(Map<DateTime, int> counts) =>
      FreeHoursCalendar(
        today: today,
        days: <DateTime, FreeHoursDayInfo>{
          for (final MapEntry<DateTime, FreeHoursDayInfo> e in days.entries)
            e.key: e.value.copyWith(bookings: counts[e.key] ?? 0),
        },
      );

  /// The first selectable day, or `null`.
  DateTime? get firstSelectable {
    for (int i = 0; i < kFreeHoursWindowDays; i++) {
      final DateTime d = kyivAddDays(today, i);
      if (infoFor(d).selectable) return d;
    }
    return null;
  }
}
