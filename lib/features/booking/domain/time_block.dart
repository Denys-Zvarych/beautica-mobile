// Phase 612 — master calendar note (backend 611 «time block»): domain model,
// per-day clipping and the client-side validation that mirrors SCH-72.
//
// Pure Dart. A note is a half-open instant range `[startsAt, endsAt)` plus a
// 1–200 character description, on one master, possibly spanning several Kyiv
// days. It never touches the schedule («Графік», SCH-D18).
//
// PII: the description is free text the master typed. `toString()` is
// overridden so it can never reach a log line through freezed's interpolation.

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';

part 'time_block.freezed.dart';

/// Longest note description the backend accepts.
const int kTimeBlockMaxDescription = 200;

/// How far ahead a note may end — the BOOK-D15 horizon (SCH-72).
const int kTimeBlockMaxDaysAhead = 730;

/// A master calendar note.
@Freezed(toStringOverride: false)
abstract class TimeBlock with _$TimeBlock {
  const factory TimeBlock({
    required String id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) = _TimeBlock;

  const TimeBlock._();

  /// No description — see the file header.
  @override
  String toString() => 'TimeBlock($id, $startsAt – $endsAt)';
}

/// One booking that blocks a note write (409 `TIME_BLOCK_BOOKING_CONFLICT`).
@Freezed(toStringOverride: false)
abstract class TimeBlockConflict with _$TimeBlockConflict {
  const factory TimeBlockConflict({
    required String bookingId,
    required DateTime startsAt,
    required DateTime endsAt,
    String? serviceName,
    String? clientDisplayName,
  }) = _TimeBlockConflict;

  const TimeBlockConflict._();

  /// No client name — PII, see the file header.
  @override
  String toString() => 'TimeBlockConflict($bookingId, $startsAt – $endsAt)';
}

/// Thrown by the repository when a note write overlaps live bookings. Nothing
/// was saved or cancelled; the UI lists [conflicts] (SCH-73).
final class TimeBlockConflictException implements Exception {
  const TimeBlockConflictException(this.conflicts);

  final List<TimeBlockConflict> conflicts;

  @override
  String toString() => 'TimeBlockConflictException(${conflicts.length})';
}

/// A note clipped to one Kyiv day: minutes since that day's Kyiv midnight,
/// `0 <= startMinute < endMinute <= 1440`.
typedef TimeBlockSpan = ({TimeBlock block, int startMinute, int endMinute});

/// Minutes in a Kyiv wall-clock day (the grid is wall-clock, see
/// [minutesSinceDayStart]).
const int kMinutesPerDay = 1440;

/// [block] clipped to the Kyiv date token [day]; `null` when it does not touch
/// the day. Wall-clock minutes, so a DST day still maps 10:00 to 600.
TimeBlockSpan? clipTimeBlockToDay(TimeBlock block, DateTime day) {
  final tz.TZDateTime midnight = kyivMidnight(day);
  final int start = minutesSinceDayStart(block.startsAt, midnight);
  final int end = minutesSinceDayStart(block.endsAt, midnight);
  final int s = start < 0 ? 0 : start;
  final int e = end > kMinutesPerDay ? kMinutesPerDay : end;
  if (e <= s || s >= kMinutesPerDay) return null;
  return (block: block, startMinute: s, endMinute: e);
}

/// Widens [bounds] (`(startMin, endMin)` minutes since the Kyiv midnight) so
/// every note of [spans] can be SEEN — the master must see every note they
/// wrote (SCH-D18), the same promise bookings outside the hours get.
///
/// A note that already shows inside [bounds] is left alone, and so is a
/// day-edge piece of a multi-day note (it starts at 00:00 or ends at 24:00)
/// that overlaps [bounds]: its far end is another day's business. Otherwise
/// the start floors to the 30-minute cell and the end stays exact (same rule
/// as `widenForBookings`).
(int, int) widenForNotes((int, int) bounds, Iterable<TimeBlockSpan> spans) {
  int start = bounds.$1;
  int end = bounds.$2;
  for (final TimeBlockSpan n in spans) {
    final bool continued = n.startMinute == 0 || n.endMinute == kMinutesPerDay;
    final bool overlaps = n.startMinute < end && n.endMinute > start;
    if (continued && overlaps) continue;
    if (n.startMinute < start) start = (n.startMinute ~/ 30) * 30;
    if (n.endMinute > end) end = n.endMinute;
  }
  return (start, end);
}

/// The notes of [blocks] touching [day], clipped, start-ascending.
List<TimeBlockSpan> timeBlockSpansOn(List<TimeBlock> blocks, DateTime day) {
  final List<TimeBlockSpan> out = <TimeBlockSpan>[];
  for (final TimeBlock b in blocks) {
    final TimeBlockSpan? span = clipTimeBlockToDay(b, day);
    if (span != null) out.add(span);
  }
  out.sort(
    (TimeBlockSpan a, TimeBlockSpan b) =>
        a.startMinute.compareTo(b.startMinute),
  );
  return out;
}

/// The Kyiv wall-clock [day] + [hour]:[minute] as an instant.
DateTime kyivInstant(DateTime day, int hour, int minute) =>
    // A plain UTC [DateTime] (not a `TZDateTime`): value-equal to any other
    // UTC DateTime of the same instant, which the wire and the tests rely on.
    DateTime.fromMicrosecondsSinceEpoch(
      tz.TZDateTime(
        beauticaZone,
        day.year,
        day.month,
        day.day,
        hour,
        minute,
      ).microsecondsSinceEpoch,
      isUtc: true,
    );

/// Why a note form cannot be saved (SCH-72, mirrored client-side).
enum TimeBlockFormError {
  descriptionRequired,
  descriptionTooLong,
  descriptionInvalid,
  endNotAfterStart,
  endInPast,
  endTooFar,
}

/// Validates a note form; `null` = valid. [now] is the injected clock's
/// instant (never the device calendar).
TimeBlockFormError? validateTimeBlockForm({
  required String description,
  required DateTime startsAt,
  required DateTime endsAt,
  required DateTime now,
}) {
  final String d = description.trim();
  if (d.isEmpty) return TimeBlockFormError.descriptionRequired;
  if (d.length > kTimeBlockMaxDescription) {
    return TimeBlockFormError.descriptionTooLong;
  }
  // Backend (SCH-D19): no control characters in the description.
  if (RegExp(r'[\u0000-\u001F\u007F-\u009F]').hasMatch(d)) {
    return TimeBlockFormError.descriptionInvalid;
  }
  if (!endsAt.isAfter(startsAt)) return TimeBlockFormError.endNotAfterStart;
  if (!endsAt.isAfter(now)) return TimeBlockFormError.endInPast;
  final DateTime horizon = kyivMidnight(
    kyivAddDays(kyivDayOf(now), kTimeBlockMaxDaysAhead + 1),
  );
  if (endsAt.isAfter(horizon)) return TimeBlockFormError.endTooFar;
  return null;
}
