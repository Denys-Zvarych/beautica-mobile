// Phase 608 — the card's dates line, the day header and the short chip label.

import 'package:beautica_mobile/features/free_hours/domain/free_hours_dates_line.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('freeHoursDatesLine', () {
    test('no days → empty', () {
      expect(freeHoursDatesLine(const <DateTime>[]), '');
    });

    test('one day → «Чт, 12 листопада»', () {
      expect(
        freeHoursDatesLine(<DateTime>[DateTime(2026, 11, 12)]),
        'Чт, 12 листопада',
      );
    });

    test('consecutive days in one month → «12–15 листопада»', () {
      expect(
        freeHoursDatesLine(<DateTime>[
          DateTime(2026, 11, 12),
          DateTime(2026, 11, 13),
          DateTime(2026, 11, 14),
          DateTime(2026, 11, 15),
        ]),
        '12–15 листопада',
      );
    });

    test('consecutive days across a month → «30 листопада – 2 грудня»', () {
      expect(
        freeHoursDatesLine(<DateTime>[
          DateTime(2026, 11, 30),
          DateTime(2026, 12),
          DateTime(2026, 12, 2),
        ]),
        '30 листопада – 2 грудня',
      );
    });

    test('a gap → list «12, 17 і 24 листопада»', () {
      expect(
        freeHoursDatesLine(<DateTime>[
          DateTime(2026, 11, 12),
          DateTime(2026, 11, 17),
          DateTime(2026, 11, 24),
        ]),
        '12, 17 і 24 листопада',
      );
    });

    test('a list over two months groups per month', () {
      expect(
        freeHoursDatesLine(<DateTime>[
          DateTime(2026, 11, 30),
          DateTime(2026, 12, 2),
          DateTime(2026, 12, 5),
        ]),
        '30 листопада, 2 і 5 грудня',
      );
    });

    test('two non-adjacent days → «12 і 14 листопада»', () {
      expect(
        freeHoursDatesLine(<DateTime>[
          DateTime(2026, 11, 12),
          DateTime(2026, 11, 14),
        ]),
        '12 і 14 листопада',
      );
    });

    test('unsorted input is sorted first', () {
      expect(
        freeHoursDatesLine(<DateTime>[
          DateTime(2026, 11, 24),
          DateTime(2026, 11, 12),
          DateTime(2026, 11, 17),
        ]),
        '12, 17 і 24 листопада',
      );
    });

    test('a duplicate day counts once', () {
      expect(
        freeHoursDatesLine(<DateTime>[
          DateTime(2026, 11, 12),
          DateTime(2026, 11, 12),
        ]),
        'Чт, 12 листопада',
      );
    });

    test('consecutive across the spring DST change stays consecutive', () {
      // 2026-03-28 → 03-29 → 03-30 straddles Kyiv's clock change (03-29).
      expect(
        freeHoursDatesLine(<DateTime>[
          DateTime(2026, 3, 28),
          DateTime(2026, 3, 29),
          DateTime(2026, 3, 30),
        ]),
        '28–30 березня',
      );
    });
  });

  group('freeHoursDayHeader', () {
    final DateTime today = DateTime(2026, 12, 5);
    String header(DateTime d) => freeHoursDayHeader(
      d,
      today,
      todayLabel: 'Сьогодні',
      tomorrowLabel: 'Завтра',
    );

    test('today, tomorrow, later', () {
      expect(header(DateTime(2026, 12, 5)), 'Сьогодні, 5 грудня');
      expect(header(DateTime(2026, 12, 6)), 'Завтра, 6 грудня');
      expect(header(DateTime(2026, 12, 7)), 'Понеділок, 7 грудня');
    });
  });

  test('freeHoursShortLabel → «Сб, 14»', () {
    expect(freeHoursShortLabel(DateTime(2026, 11, 14)), 'Сб, 14');
  });
}
