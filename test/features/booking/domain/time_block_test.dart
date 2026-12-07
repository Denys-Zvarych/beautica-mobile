// Phase 612 — TimeBlock clipping per Kyiv day (multi-day, DST) and the
// client-side form validation mirroring SCH-72.
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter_test/flutter_test.dart';

TimeBlock _block(DateTime s, DateTime e) =>
    TimeBlock(id: 'b', startsAt: s, endsAt: e, description: 'Відпустка');

void main() {
  group('clipTimeBlockToDay', () {
    // Mon 9 Nov 10:00 → Wed 11 Nov 18:00 Kyiv.
    final TimeBlock threeDay = _block(
      kyivInstant(DateTime(2026, 11, 9), 10, 0),
      kyivInstant(DateTime(2026, 11, 11), 18, 0),
    );

    test('a 3-day note: first day from 10:00 to midnight', () {
      final TimeBlockSpan? s = clipTimeBlockToDay(
        threeDay,
        DateTime(2026, 11, 9),
      );
      expect((s?.startMinute, s?.endMinute), (600, 1440));
    });

    test('middle day is the whole day, last day ends 18:00', () {
      final TimeBlockSpan? mid = clipTimeBlockToDay(
        threeDay,
        DateTime(2026, 11, 10),
      );
      final TimeBlockSpan? last = clipTimeBlockToDay(
        threeDay,
        DateTime(2026, 11, 11),
      );
      expect((mid?.startMinute, mid?.endMinute), (0, 1440));
      expect((last?.startMinute, last?.endMinute), (0, 1080));
    });

    test('days outside the note get nothing', () {
      expect(clipTimeBlockToDay(threeDay, DateTime(2026, 11, 8)), isNull);
      expect(clipTimeBlockToDay(threeDay, DateTime(2026, 11, 12)), isNull);
    });

    test('a note ending exactly at midnight does not touch the next day', () {
      final TimeBlock b = _block(
        kyivInstant(DateTime(2026, 11, 9), 20, 0),
        kyivInstant(DateTime(2026, 11, 10), 0, 0),
      );
      expect(clipTimeBlockToDay(b, DateTime(2026, 11, 10)), isNull);
      expect(clipTimeBlockToDay(b, DateTime(2026, 11, 9))?.endMinute, 1440);
    });

    test('DST spring-forward day (29 Mar 2026) keeps wall-clock minutes', () {
      final TimeBlock b = _block(
        kyivInstant(DateTime(2026, 3, 29), 10, 0),
        kyivInstant(DateTime(2026, 3, 29), 12, 0),
      );
      final TimeBlockSpan? s = clipTimeBlockToDay(b, DateTime(2026, 3, 29));
      expect((s?.startMinute, s?.endMinute), (600, 720));
    });

    test('DST fall-back day (25 Oct 2026) keeps wall-clock minutes', () {
      final TimeBlock b = _block(
        kyivInstant(DateTime(2026, 10, 25), 10, 0),
        kyivInstant(DateTime(2026, 10, 26), 9, 0),
      );
      final TimeBlockSpan? s = clipTimeBlockToDay(b, DateTime(2026, 10, 25));
      expect(s?.startMinute, 600);
      expect(s?.endMinute, 1440);
      expect(clipTimeBlockToDay(b, DateTime(2026, 10, 26))?.endMinute, 540);
    });
  });

  group('validateTimeBlockForm', () {
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    final DateTime now = DateTime.utc(2026, 11, 9, 8); // 10:00 Kyiv
    final DateTime s = kyivInstant(DateTime(2026, 11, 10), 10, 0);
    final DateTime e = kyivInstant(DateTime(2026, 11, 10), 12, 0);

    TimeBlockFormError? v({
      String d = 'Лікар',
      DateTime? start,
      DateTime? end,
    }) => validateTimeBlockForm(
      description: d,
      startsAt: start ?? s,
      endsAt: end ?? e,
      now: now,
    );

    test('valid form', () => expect(v(), isNull));

    test('blank description (whitespace only)', () {
      expect(v(d: '   '), TimeBlockFormError.descriptionRequired);
    });

    test('201 chars is too long, 200 is fine, trimmed before counting', () {
      expect(v(d: 'а' * 201), TimeBlockFormError.descriptionTooLong);
      expect(v(d: 'а' * 200), isNull);
      expect(v(d: ' ${'а' * 200} '), isNull);
    });

    test('control characters in the description are refused', () {
      expect(v(d: 'а\u0007б'), TimeBlockFormError.descriptionInvalid);
    });

    test('end must be after start', () {
      expect(v(end: s), TimeBlockFormError.endNotAfterStart);
    });

    test('end in the past', () {
      expect(
        v(
          start: kyivInstant(DateTime(2026, 11, 9), 8, 0),
          end: kyivInstant(DateTime(2026, 11, 9), 9, 0),
        ),
        TimeBlockFormError.endInPast,
      );
    });

    test('end beyond today + 730 days (Kyiv) is rejected, inside is fine', () {
      final DateTime today = kyivDayOf(now);
      final DateTime lastDay = kyivAddDays(today, 730);
      expect(
        v(end: kyivInstant(lastDay, 23, 55)),
        isNull,
        reason: 'the horizon day itself is allowed',
      );
      expect(
        v(end: kyivInstant(kyivAddDays(today, 731), 0, 5)),
        TimeBlockFormError.endTooFar,
      );
    });
  });

  // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
  test('toString never carries the description or client names', () {
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    final TimeBlock b = _block(DateTime.utc(2026), DateTime.utc(2027));
    expect(b.toString(), isNot(contains('Відпустка')));
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    final TimeBlockConflict c = TimeBlockConflict(
      // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
      bookingId: 'x',
      // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
      startsAt: DateTime.utc(2026),
      // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
      endsAt: DateTime.utc(2027),
      clientDisplayName: 'Олена К.',
    );
    expect(c.toString(), isNot(contains('Олена')));
  });
}
