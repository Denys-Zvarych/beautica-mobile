// Phase 608 — the time-grid fit of the «Вільні години» card.
//
// PURE PORT of the approved preview's `_Fit` + `kTimeFontFloor`
// (`docs/signup-designs/FreeSlotsTodayEntry/lib/screens/
// free_slots_compose_screen.dart`). The card is laid out in a fixed 320×569
// (9:16) design space and scaled uniformly, so fitting here equals fitting on the
// real card. Order of effort:
//
//   1. width first — 4 → 5 → 6 equal columns (gaps 8 / 6 / 5) at font 12;
//   2. then shrink: at each font (12 → [kFreeHoursTimeFontFloor], step 0.5)
//      the chip height steps down through [kFreeHoursChipRatios] (2.4 → 1.8 ×
//      font), widest grid that still fits each step — height before font, so
//      the times stay as large as the area allows;
//   3. at the floor font and the flattest chip, give every day a row budget
//      (≥ 1 row), spare rows going round-robin to the days that need them; the
//      rest becomes «+ ще N».
//
// The one thing that needs the font engine — the width of the widest «00:00»
// at a given size — is injected as [FreeHoursChipMeasure], so this file stays
// pure Dart and unit-testable without a widget tree.

/// Design space of the card the fit runs in (logical units): a 9:16 Instagram
/// Story picture, exported at 1080×1920.
const double kFreeHoursDesignWidth = 320;
const double kFreeHoursDesignHeight = kFreeHoursDesignWidth * 16 / 9;

/// Story safe margin (top and bottom): Instagram's own UI covers ~14 % of the
/// picture at each end, so no text goes there.
const double kFreeHoursSafeMargin = kFreeHoursDesignHeight * 0.14;

/// Card padding in the design space: left, top, right, bottom (top and bottom
/// are the Story safe margins).
const double kFreeHoursPadLeft = 16;
const double kFreeHoursPadTop = kFreeHoursSafeMargin;
const double kFreeHoursPadRight = 16;
const double kFreeHoursPadBottom = kFreeHoursSafeMargin;

/// Smallest time-chip font: 11 of the 320-wide design = 3.44 % of the post
/// width.
const double kFreeHoursTimeFontFloor = 11;

/// Chip height as a multiple of the font, largest first. The first is the
/// default look; the rest are the compaction steps tried before the font
/// shrinks.
const List<double> kFreeHoursChipRatios = <double>[2.4, 2.2, 2.0, 1.8];

/// Largest time-chip font.
const double kFreeHoursTimeFontMax = 12;

/// Width of the widest chip label («00:00») at [font], plus the chip's side
/// padding. Measured by the presentation layer.
typedef FreeHoursChipMeasure = double Function(double font);

/// A day's visible times after the per-day cap.
typedef FreeHoursDayTimes = ({List<String> shown, int hidden});

/// The chosen grid geometry for the card's time area.
final class FreeHoursCardFit {
  const FreeHoursCardFit({
    required this.cols,
    required this.gap,
    required this.font,
    this.caps,
    this.chipRatio = 2.4,
  });

  /// Columns of the time grid (4, 5 or 6).
  final int cols;

  /// Gap between chips (horizontal and vertical).
  final double gap;

  /// Chip label font size, [kFreeHoursTimeFontFloor]..[kFreeHoursTimeFontMax].
  final double font;

  /// Chips shown per day INCLUDING the «+ ще N» chip; `null` = all times.
  final List<int>? caps;

  /// Chip height ÷ font; 2.4 is the default look, smaller = compacted.
  final double chipRatio;

  double get chipH => (font * chipRatio).roundToDouble();
  double get headerFont => font.clamp(10.5, 12.0).toDouble();
  double get headerH => headerFont + 9;
  double get dayGap => font >= 12 ? 12 : 8;

  /// Width of one chip in an area [areaWidth] wide.
  double chipWidth(double areaWidth) => (areaWidth - gap * (cols - 1)) / cols;

  /// The times of day [day] to draw. When the day is capped, the last slot is
  /// the «+ ще N» chip: [FreeHoursDayTimes.hidden] is that N (the number of
  /// times NOT drawn as a chip), 0 when nothing is hidden.
  FreeHoursDayTimes visibleTimes(int day, List<String> times) {
    final int? m = caps?[day];
    if (m == null || times.length <= m) return (shown: times, hidden: 0);
    return (shown: times.take(m - 1).toList(), hidden: times.length - (m - 1));
  }

  /// Height of the whole grid for days holding [timeCounts] times each.
  double heightFor(List<int> timeCounts) {
    double h = 0;
    for (int k = 0; k < timeCounts.length; k++) {
      final int n = caps == null
          ? timeCounts[k]
          : timeCounts[k].clamp(0, caps![k]);
      final int rows = (n + cols - 1) ~/ cols;
      // A day without times is its header only: no chip rows, no row gaps.
      final double grid = rows == 0 ? 0 : rows * chipH + (rows - 1) * gap;
      h += (k > 0 ? dayGap : 0) + headerH + grid;
    }
    return h;
  }

  static const List<(int, double)> _grids = <(int, double)>[
    (4, 8),
    (5, 6),
    (6, 5),
  ];

  /// Fits days holding [timeCounts] times each into a [width] × [height] area.
  static FreeHoursCardFit compute(
    List<int> timeCounts,
    double width,
    double height,
    FreeHoursChipMeasure measure,
  ) {
    bool widthOk(int cols, double gap, double font) =>
        (width - gap * (cols - 1)) / cols >= measure(font);

    // 1. Width first: more columns at the full font, default chip height.
    for (final (int cols, double gap) in _grids) {
      final FreeHoursCardFit f = FreeHoursCardFit(
        cols: cols,
        gap: gap,
        font: kFreeHoursTimeFontMax,
      );
      if (widthOk(cols, gap, kFreeHoursTimeFontMax) &&
          f.heightFor(timeCounts) <= height) {
        return f;
      }
    }
    // 2. Then compact: per font, flatter chips; widest grid that still fits.
    for (
      double font = kFreeHoursTimeFontMax;
      font >= kFreeHoursTimeFontFloor;
      font -= 0.5
    ) {
      for (final double ratio in kFreeHoursChipRatios) {
        for (final (int cols, double gap) in _grids.reversed) {
          final FreeHoursCardFit f = FreeHoursCardFit(
            cols: cols,
            gap: gap,
            font: font,
            chipRatio: ratio,
          );
          if (widthOk(cols, gap, font) && f.heightFor(timeCounts) <= height) {
            return f;
          }
        }
      }
    }
    // 3. At the floor: a row budget per day, the rest into «+ ще N».
    const double font = kFreeHoursTimeFontFloor;
    final double ratio = kFreeHoursChipRatios.last;
    final (int cols, double gap) = _grids.lastWhere(
      ((int, double) g) => widthOk(g.$1, g.$2, font),
      orElse: () => _grids.first,
    );
    final List<int> need = <int>[
      for (final int n in timeCounts) (n + cols - 1) ~/ cols,
    ];
    final List<int> rows = List<int>.filled(timeCounts.length, 1);
    List<int> capsFor(List<int> r) => <int>[
      for (int k = 0; k < timeCounts.length; k++) r[k] * cols,
    ];
    bool grew = true;
    while (grew) {
      grew = false;
      for (int k = 0; k < timeCounts.length; k++) {
        if (rows[k] >= need[k]) continue;
        final List<int> next = <int>[...rows]..[k] += 1;
        final FreeHoursCardFit f = FreeHoursCardFit(
          cols: cols,
          gap: gap,
          font: font,
          chipRatio: ratio,
          caps: capsFor(next),
        );
        if (f.heightFor(timeCounts) <= height) {
          rows[k] += 1;
          grew = true;
        }
      }
    }
    return FreeHoursCardFit(
      cols: cols,
      gap: gap,
      font: font,
      chipRatio: ratio,
      caps: capsFor(rows),
    );
  }
}
