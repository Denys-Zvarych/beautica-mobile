// Phase 608 — the card's time-grid fit (pure port of the preview's `_Fit`).

import 'package:beautica_mobile/features/free_hours/domain/free_hours_card_fit.dart';
import 'package:flutter_test/flutter_test.dart';

// The design space's time area: 320 − 16·2 wide; 569 (9:16) minus the safe margins, headline,
// wordmark and gaps (~350).
const double _w =
    kFreeHoursDesignWidth - kFreeHoursPadLeft - kFreeHoursPadRight;
// 9:16 card: 569 minus 2 × the 14 % safe margin, the headline, the wordmark
// and the gaps.
const double _h =
    kFreeHoursDesignHeight -
    kFreeHoursPadTop -
    kFreeHoursPadBottom -
    21 -
    10 -
    8 -
    19;

/// «00:00» is ~29 wide at 12 and shrinks linearly with the font (+8 padding).
double _measure(double font) => font * 2.4 + 8;

FreeHoursCardFit _fit(List<int> counts, {double h = _h}) =>
    FreeHoursCardFit.compute(counts, _w, h, _measure);

void main() {
  test('6 times on one day → 4 columns at the max font, nothing capped', () {
    final FreeHoursCardFit f = _fit(<int>[6]);
    expect(f.cols, 4);
    expect(f.font, kFreeHoursTimeFontMax);
    expect(f.caps, isNull);
  });

  test('a denser day widens the grid (5 columns) before shrinking the font', () {
    // 4 days × 5 times: two rows each at 4 columns is too tall, one row each at
    // 5 columns fits at the full font.
    final FreeHoursCardFit f = _fit(<int>[5, 5, 5, 5]);
    expect(f.cols, 5);
    expect(f.font, kFreeHoursTimeFontMax);
    expect(f.heightFor(<int>[5, 5, 5, 5]), lessThanOrEqualTo(_h));
  });

  test('the font never goes below the floor', () {
    for (final List<int> counts in <List<int>>[
      <int>[30],
      <int>[20, 20, 20, 20],
      <int>[40, 1, 40, 1],
    ]) {
      expect(_fit(counts).font, greaterThanOrEqualTo(kFreeHoursTimeFontFloor));
    }
  });

  test('4 dense days at the floor → «+ ще N» with N = the times not drawn', () {
    final List<int> counts = <int>[24, 24, 24, 24];
    final FreeHoursCardFit f = _fit(counts);
    expect(f.font, kFreeHoursTimeFontFloor);
    expect(f.caps, isNotNull);

    final List<String> times = <String>[
      for (int i = 0; i < 24; i++)
        '${(9 + i ~/ 2).toString().padLeft(2, '0')}:${i.isEven ? '00' : '30'}',
    ];
    final FreeHoursDayTimes day = f.visibleTimes(0, times);
    expect(day.hidden, greaterThan(0));
    // The cap counts the «+ ще N» chip itself: shown + 1 chip == cap.
    expect(day.shown.length + 1, f.caps![0]);
    // N is everything not drawn as a time chip.
    expect(day.hidden, times.length - day.shown.length);
    expect(f.heightFor(counts), lessThanOrEqualTo(_h));
  });

  test('a day that fits its cap shows every time and hides none', () {
    final FreeHoursCardFit f = _fit(<int>[24, 24, 24, 24]);
    final FreeHoursDayTimes day = f.visibleTimes(0, <String>['09:00', '09:30']);
    expect(day.shown, <String>['09:00', '09:30']);
    expect(day.hidden, 0);
  });

  test('removed times are simply not passed in: fewer times relax the fit', () {
    final FreeHoursCardFit dense = _fit(<int>[24, 24, 24, 24]);
    final FreeHoursCardFit relaxed = _fit(<int>[6, 6, 6, 6]);
    expect(relaxed.font, greaterThanOrEqualTo(dense.font));
    expect(relaxed.caps, isNull);
  });

  test('derived metrics follow the preview formulas', () {
    const FreeHoursCardFit f = FreeHoursCardFit(cols: 4, gap: 8, font: 12);
    expect(f.chipH, 29); // (12 × 2.4).round()
    expect(f.headerFont, 12);
    expect(f.headerH, 21);
    expect(f.dayGap, 12);
    const FreeHoursCardFit small = FreeHoursCardFit(
      cols: 6,
      gap: 5,
      font: 10.5,
    );
    expect(small.chipH, 25);
    expect(small.headerFont, 10.5);
    expect(
      const FreeHoursCardFit(cols: 6, gap: 5, font: 11, chipRatio: 1.8).chipH,
      20,
    );
    expect(small.dayGap, 8);
    expect(f.chipWidth(288), (288 - 8 * 3) / 4);
  });

  test(
    'a day with no times costs exactly its header (no negative row gap)',
    () {
      const FreeHoursCardFit f = FreeHoursCardFit(cols: 4, gap: 8, font: 12);
      expect(f.heightFor(<int>[0]), f.headerH);
      expect(f.heightFor(<int>[0, 0]), f.headerH * 2 + f.dayGap);
    },
  );

  test('2 full 18-time days + 2 empty days never exceed the area', () {
    final List<int> counts = <int>[18, 18, 0, 0];
    for (final double h in <double>[200, 230, 250, _h, 300]) {
      final FreeHoursCardFit f = _fit(counts, h: h);
      expect(f.heightFor(counts), lessThanOrEqualTo(h), reason: 'h=$h');
    }
  });

  test(
    '3 days × 18 times: every time fits, no «+ ще N», font at the floor+',
    () {
      final List<int> counts = <int>[18, 18, 18];
      final FreeHoursCardFit f = _fit(counts);
      expect(f.caps, isNull);
      expect(f.font, greaterThanOrEqualTo(kFreeHoursTimeFontFloor));
      expect(f.chipRatio, lessThan(kFreeHoursChipRatios.first));
      expect(f.heightFor(counts), lessThanOrEqualTo(_h));
    },
  );

  test('sparse days keep the default look (max font, default chip height)', () {
    for (final List<int> counts in <List<int>>[
      <int>[6],
      <int>[4, 6, 3],
      <int>[5, 5, 5],
    ]) {
      final FreeHoursCardFit f = _fit(counts);
      expect(f.font, kFreeHoursTimeFontMax, reason: '$counts');
      expect(f.chipRatio, kFreeHoursChipRatios.first, reason: '$counts');
      expect(f.caps, isNull);
    }
  });

  test('the largest step wins: the next bigger step would not fit', () {
    final List<int> counts = <int>[18, 18, 18];
    final FreeHoursCardFit f = _fit(counts);
    // The same grid one chip-height step up overflows.
    final int i = kFreeHoursChipRatios.indexOf(f.chipRatio);
    if (i > 0) {
      final FreeHoursCardFit bigger = FreeHoursCardFit(
        cols: f.cols,
        gap: f.gap,
        font: f.font,
        chipRatio: kFreeHoursChipRatios[i - 1],
      );
      expect(bigger.heightFor(counts), greaterThan(_h));
    }
  });

  test(
    'extreme days fall back to «+ ще N» at the floor font, flattest chip',
    () {
      final List<int> counts = <int>[40, 40, 40];
      final FreeHoursCardFit f = _fit(counts);
      expect(f.font, kFreeHoursTimeFontFloor);
      expect(f.chipRatio, kFreeHoursChipRatios.last);
      expect(f.caps, isNotNull);
      expect(f.heightFor(counts), lessThanOrEqualTo(_h));
    },
  );
}
