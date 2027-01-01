// Phase 15.5 — PeriodRangePicker: the VelvetTouch scrolling-months range
// calendar (the soft-UI replacement for the native `showDateRangePicker`).
//
// Ported VERBATIM from the approved preview app at
// `docs/signup-designs/MasterSchedule/lib/screens/period_range_picker.dart`,
// adapted to the project's structure:
//   • preview `Scaffold` + raw Navigator push/pop  → a `showModalBottomSheet`
//     overlay (exempt from the go_router-only rule, like `showVelvetTimePicker`)
//     that returns the chosen `DateTimeRange`; the picker closes with the
//     go_router `context.pop(range)` extension (NEVER raw Navigator pop).
//   • preview `VelvetColors`/`VelvetText`/`Velvet*` tokens → `BrandColors` /
//     `VelvetText` / `velvet_geometry` project tokens.
//   • the preview's hard-coded Ukrainian header/summary copy → `AppLocalizations`
//     keys (the picker takes resolved strings via [PeriodRangePickerStrings] so
//     it imports no localization itself).
//
// ## Phase 7.7 — promoted from `features/schedule/presentation/` to `shared/`
//
// The master's «Мої записи» filter (Phase 7.7) needs the same calendar, and a
// second 600-line copy of it is not a design decision. Three things changed in
// the move, all additive — the schedule caller's behaviour is byte-identical:
//   • `monthNames` joins `weekdayShort` in [PeriodRangePickerStrings], so this
//     surface no longer imports `schedule/domain/schedule_model.dart` (a
//     `shared/` widget must not reach into a feature's `domain/`). The table
//     itself now lives in `shared/formatters/uk_calendar.dart` (moved there
//     from its former single-purpose home, retired in Phase 23.2).
//   • [monthCount] is a parameter rather than a private constant — bookings
//     reach into the PAST, so the booking caller renders months on both sides
//     of today while the schedule caller keeps its forward-only 24.
//   • [lastSelectableDay] and [maxSpanDays] are new, both optional and both
//     `null` (= unconstrained) for the schedule caller. See [maxSpanDays] for
//     why a picker that PREVENTS an over-long span beats a server 400.
//
// Behaviour is IDENTICAL to the preview: tap a START day then an END day; the
// whole span (endpoints + in-between) renders as one continuous recessed
// neumorphic trough; endpoints are bold camel numbers (no ring); the camel ring
// marks "today"; past days (before [firstSelectableDay]) are faint and ignore
// taps; whole months stack in a single vertical scroll (no chevrons, no swipe);
// the bottom «Зберегти» CTA returns the range. Tapping a new start once a full
// range exists resets the selection.
//
// ## Phase 7.13's single-day `mode` was REMOVED 2026-07-22 (mobile-qa MEDIUM)
//
// A `PeriodRangePickerMode` enum briefly gave this picker a second,
// tap-once-and-resolve behaviour for the booking filter's Дата section. That
// section was itself retired (Phase 7.13 → 7.16, in favour of the day rail
// and the month switcher) before the mode ever acquired a caller, leaving
// shipped, untested branches in `_onTapDay`, the CTA footer and the summary
// line for a behaviour nothing could reach. All of it is gone: this picker
// has exactly ONE behaviour again — tap a start, tap an end, confirm with
// «Зберегти». Do not reintroduce a mode enum without a live caller.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/widgets/calendar_grid.dart';

/// Widget key for the picker's cell representing [day].
///
/// Keyed by the FULL date, never the day-of-month. The picker renders 14–36
/// consecutive months, so a bare day number repeats a dozen times and
/// `find.byKey` would silently resolve to whichever month came first — the
/// exact trap `bookings_day_rail.dart`'s `dayChipKey` documents, where a test
/// asserted against January while believing it had tapped July. Exposed so
/// tests address a cell through the same derivation the picker uses instead of
/// re-spelling the format and drifting from it.
Key periodDayCellKey(DateTime day) => Key(
  'period-range-day-'
  '${day.year.toString().padLeft(4, '0')}-'
  '${day.month.toString().padLeft(2, '0')}-'
  '${day.day.toString().padLeft(2, '0')}',
);

/// Default number of consecutive months rendered — long enough to feel like
/// "all months" for a forward-only picker. Callers that need the past (the
/// booking filter) pass their own [PeriodRangePicker.monthCount].
const int kPeriodRangePickerDefaultMonths = 24;

/// Resolved Ukrainian copy for the picker chrome. The caller resolves these via
/// `AppLocalizations` so this surface imports no localization itself (mirrors
/// `showVelvetTimePicker`'s string-bundle pattern).
@immutable
class PeriodRangePickerStrings {
  const PeriodRangePickerStrings({
    required this.title,
    required this.emptyHint,
    required this.backSemantic,
    required this.saveLabel,
    required this.weekdayShort,
    required this.monthNames,
    this.clearLabel = '',
    this.summaryOf,
  });

  /// ADDITIVE (phase 759): the clear button's label; used only with `onClear`.
  final String clearLabel;

  /// ADDITIVE (phase 759): the header text of the chosen period (`end` is null
  /// while only the start is picked). `null` (default) → «DD.MM – DD.MM».
  final String Function(DateTime start, DateTime? end)? summaryOf;

  final String title;
  final String emptyHint;

  /// The «Зберегти» CTA label. Always rendered — the picker has a single
  /// behaviour and always confirms through the CTA.
  final String saveLabel;
  final String backSemantic;

  /// Seven Monday-leading short weekday labels (Пн … Нд).
  final List<String> weekdayShort;

  /// Twelve nominative month names in calendar order (Січень … Грудень) —
  /// `monthNamesNominative` from `shared/formatters/uk_calendar.dart`. Passed
  /// in rather than imported so this widget stays free of any feature's copy
  /// tables, exactly like [weekdayShort].
  final List<String> monthNames;
}

/// Opens the range picker as a full-height modal sheet and resolves with the
/// chosen [DateTimeRange] (or `null` when dismissed without confirming).
///
/// [firstMonth] is the first month rendered at the top of the scroll list;
/// [monthCount] is how many consecutive months follow it. [firstSelectableDay]
/// is the earliest tappable DAY and [lastSelectableDay] the latest — days
/// outside the pair render faint and ignore taps. [maxSpanDays] caps how wide
/// a selection may get; see [PeriodRangePicker.maxSpanDays].
///
/// [clock] is forwarded verbatim to [PeriodRangePicker.clock] — the injectable
/// LIVE "now" source for the "today" ring. `null` falls back to
/// [PeriodRangePicker]'s own [DateTime.now] default, so callers that don't
/// route through an injected clock seam are unaffected.
Future<DateTimeRange?> showPeriodRangePicker(
  BuildContext context, {
  required DateTime firstMonth,
  required DateTime firstSelectableDay,
  required PeriodRangePickerStrings strings,
  DateTimeRange? initialRange,
  DateTime? lastSelectableDay,
  DateTime? initialScrollMonth,
  int? maxSpanDays,
  int monthCount = kPeriodRangePickerDefaultMonths,
  DateTime Function()? clock,
  bool allowSingleDay = false,
  VoidCallback? onClear,
}) {
  assert(onClear == null || strings.clearLabel.isNotEmpty);
  return showModalBottomSheetOnce<DateTimeRange>(
    context: context,
    isScrollControlled: true,
    backgroundColor: BrandColors.base,
    barrierColor: BrandColors.text.withValues(alpha: 0.35),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(VelvetRadii.card),
      ),
    ),
    builder: (BuildContext sheetContext) {
      // Near-full-height so the scrolling month list has room.
      final double maxHeight = MediaQuery.of(sheetContext).size.height * 0.92;
      return SizedBox(
        height: maxHeight,
        child: PeriodRangePicker(
          firstMonth: firstMonth,
          firstSelectableDay: firstSelectableDay,
          lastSelectableDay: lastSelectableDay,
          initialScrollMonth: initialScrollMonth,
          maxSpanDays: maxSpanDays,
          monthCount: monthCount,
          initialRange: initialRange,
          strings: strings,
          clock: clock,
          allowSingleDay: allowSingleDay,
          onClear: onClear,
        ),
      );
    },
  );
}

/// The scrolling-months range calendar body. Returns its [DateTimeRange] via the
/// go_router `context.pop` extension when «Зберегти» is tapped.
class PeriodRangePicker extends StatefulWidget {
  const PeriodRangePicker({
    super.key,
    required this.firstMonth,
    required this.firstSelectableDay,
    required this.strings,
    this.initialRange,
    this.lastSelectableDay,
    this.initialScrollMonth,
    this.maxSpanDays,
    this.monthCount = kPeriodRangePickerDefaultMonths,
    this.clock,
    this.allowSingleDay = false,
    this.onClear,
  }) : assert(
         maxSpanDays == null || maxSpanDays > 0,
         'maxSpanDays must be positive when set',
       ),
       assert(monthCount > 0, 'monthCount must be positive');

  /// First selectable month (anchored to "today"); top of the scroll list.
  final DateTime firstMonth;

  /// First selectable DAY (inclusive) — typically "today". Earlier days render
  /// faint and ignore taps.
  final DateTime firstSelectableDay;

  /// Last selectable DAY (inclusive), or `null` for no upper bound. Later days
  /// render faint and ignore taps.
  final DateTime? lastSelectableDay;

  /// Which month the list is scrolled to on open, when there is no
  /// [initialRange] to scroll to instead. Defaults to [firstMonth].
  ///
  /// Separate from [firstMonth] because the two answer different questions:
  /// [firstMonth] is where the reachable window BEGINS, this is where the
  /// user's attention should LAND. They coincide for a forward-only picker,
  /// which is why the picker had only the one value until Phase 7.7 pointed a
  /// caller's window backwards.
  ///
  /// For the booking filter [firstMonth] is `today − 180 days`, so scrolling to
  /// it opened the calendar roughly SIX MONTHS IN THE PAST — the master had to
  /// scroll a quarter of a year (~250 day cells) to reach today before they
  /// could pick anything. That is the same bug the master bookings rail had at
  /// its own origin, fixed for the rail in Phase 7.6 (`_centreRailOnOpen`); the
  /// picker did not get the equivalent at the time.
  ///
  /// Left `null` by the schedule caller, whose [firstMonth] IS the current
  /// month — so its open behaviour is unchanged.
  final DateTime? initialScrollMonth;

  /// Maximum width of a selection, in inclusive days, or `null` for no cap.
  ///
  /// Enforced by DISABLING the out-of-reach days the moment a start is chosen,
  /// rather than by rejecting the pair afterwards. The distinction matters:
  /// the backend's `from`/`to` window is capped (366 days on
  /// `GET /bookings/me`, backend Phase 26.2) and an over-wide pair is a **400**,
  /// so a picker that merely *reports* the violation has already let the user
  /// build something invalid and hand it to the server. Here the invalid tap
  /// target does not exist, which is why there is no error copy for this case
  /// anywhere in the app.
  final int? maxSpanDays;

  /// How many consecutive months are rendered, starting at [firstMonth].
  final int monthCount;

  /// Optional pre-selected range (e.g. a preset chip pre-filled it).
  final DateTimeRange? initialRange;

  final PeriodRangePickerStrings strings;

  /// Injectable LIVE "now" source for the camel "today" ring (backlog :226 —
  /// Kyiv-anchored, mirrors `DayHoursSheet.clock`). `null` → [DateTime.now]
  /// in production; tests pass a callback over a fixed/mutable clock for
  /// deterministic, device-zone-independent rendering.
  final DateTime Function()? clock;

  /// When `true`, one picked day is enough: «Зберегти» returns a one-day range
  /// (start == end) without a second tap. Default `false` keeps the
  /// two-taps-required behaviour of every existing caller.
  final bool allowSingleDay;

  /// ADDITIVE (phase 759): non-null → a text button at the top right while a
  /// day is selected. It runs this and closes the sheet (result `null`).
  /// `null` (default) → no button.
  final VoidCallback? onClear;

  @override
  State<PeriodRangePicker> createState() => _PeriodRangePickerState();
}

class _PeriodRangePickerState extends State<PeriodRangePicker> {
  late final DateTime _firstDay;
  late final DateTime _initialScrollMonth;
  late final DateTime _firstSelectable;
  late final DateTime? _lastSelectable;
  late final DateTime _today;

  final ScrollController _scrollController = ScrollController();

  DateTime? _start;
  DateTime? _end;

  /// Height of one month's header band: the padding plus one text line.
  double _headerHeight = 0;

  static const double _headerPadding = VelvetSpacing.sm;
  static const double _weekRowPadding = 3;
  static const double _listBottomPadding = VelvetSpacing.xl;

  @override
  void initState() {
    super.initState();
    _firstDay = DateTime(widget.firstMonth.year, widget.firstMonth.month, 1);
    final DateTime fsd = widget.firstSelectableDay;
    _firstSelectable = DateTime(fsd.year, fsd.month, fsd.day);
    final DateTime? lsd = widget.lastSelectableDay;
    _lastSelectable = lsd == null
        ? null
        : DateTime(lsd.year, lsd.month, lsd.day);
    // The camel ring means TODAY, and for a forward-only picker
    // `firstSelectableDay` IS today — which is why it was read from there. The
    // booking filter's first selectable day is six months in the PAST, so
    // deriving "today" from it would ring an arbitrary day in January. Read
    // the clock instead; the schedule caller is unaffected because for it the
    // two values coincide.
    //
    // Kyiv-anchored (backlog :226): both callers' "today" concepts are Kyiv
    // civil days on the backend, so the ring must follow Kyiv's calendar, not
    // the device's — see `shared/time/kyiv_day.dart`.
    // instant-ok: feeds kyivDayOf below, not used as a bare device-day anchor
    _today = kyivDayOf(widget.clock?.call() ?? DateTime.now());
    final DateTime? ism = widget.initialScrollMonth;
    _initialScrollMonth = ism == null
        ? _firstDay
        : DateTime(ism.year, ism.month, 1);
    final DateTimeRange? init = widget.initialRange;
    if (init != null) {
      _start = _dateOnly(init.start);
      _end = _dateOnly(init.end);
    }
    _recomputeSpanBounds();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scrollToMonth(_start ?? _initialScrollMonth, animated: false);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The month list needs exact heights (`itemExtentBuilder` and the opening
    // jump), so the header's text line is measured the way `Text` lays it out.
    final DefaultTextStyle defaults = DefaultTextStyle.of(context);
    TextStyle style = defaults.style.merge(VelvetText.subheading());
    if (MediaQuery.boldTextOf(context)) {
      style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final TextPainter painter = TextPainter(
      text: TextSpan(text: _monthLabel(_firstDay), style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      textHeightBehavior:
          defaults.textHeightBehavior ??
          DefaultTextHeightBehavior.maybeOf(context),
      maxLines: 1,
    )..layout();
    _headerHeight = 2 * _headerPadding + painter.height;
    painter.dispose();
  }

  String _monthLabel(DateTime month) =>
      '${widget.strings.monthNames[month.month - 1]} ${month.year}';

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool get _hasFullRange => _start != null && _end != null;

  /// `DD.MM` for the header summary (e.g. "01.06 – 31.08").
  static String _short(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

  bool _sameDay(DateTime a, DateTime? b) =>
      b != null && a.year == b.year && a.month == b.month && a.day == b.day;

  bool _isStart(DateTime d) => _sameDay(d, _start);
  bool _isEnd(DateTime d) => _sameDay(d, _end);

  bool _inBetween(DateTime d) {
    if (_start == null || _end == null) return false;
    return d.isAfter(_start!) && d.isBefore(_end!);
  }

  /// Whether [d] falls outside the picker's absolute selectable window.
  bool _outOfWindow(DateTime d) {
    if (d.isBefore(_firstSelectable)) return true;
    final DateTime? last = _lastSelectable;
    return last != null && d.isAfter(last);
  }

  /// Whether [d] is unreachable because picking it would exceed [maxSpanDays].
  ///
  /// Only bites in the half-open state — a start chosen, no end yet — which is
  /// exactly when the next tap decides the span. With no start, or with a full
  /// range already (where the next tap RESTARTS the selection at [d]), every
  /// in-window day stays reachable; both cases leave the bounds `null`.
  ///
  /// This is now two `DateTime` COMPARISONS against bounds computed once per
  /// selection change ([_recomputeSpanBounds]), not an arithmetic span
  /// measurement per cell. The old form allocated two `DateTime.utc` values and
  /// a `Duration` for every one of the ~90 cells on screen, on every rebuild —
  /// and it did so *only* while a half-open range existed, i.e. during exactly
  /// the mid-selection rebuild storm the cap is being consulted for (perf P6).
  bool _outOfSpan(DateTime d) {
    final DateTime? min = _spanMinDay;
    final DateTime? max = _spanMaxDay;
    if (min == null || max == null) return false;
    return d.isBefore(min) || d.isAfter(max);
  }

  bool _isDisabled(DateTime d) => _outOfWindow(d) || _outOfSpan(d);

  /// Inclusive bounds of what the cap still allows, or `null`/`null` when the
  /// cap does not currently bite. Recomputed on every selection change.
  DateTime? _spanMinDay;
  DateTime? _spanMaxDay;

  /// Derives [_spanMinDay]/[_spanMaxDay] from the current start.
  ///
  /// `cap - 1` because the cap counts INCLUSIVELY: with a 366-day cap, the
  /// start itself is day 1 and the furthest legal end is 365 days away.
  ///
  /// Pure CALENDAR arithmetic (`DateTime(y, m, d ± n)`), which is DST-immune by
  /// construction — it never measures a duration, so there is no 23/25-hour day
  /// for integer division to truncate. The previous implementation had to
  /// project both days onto UTC to dodge exactly that off-by-one (a 366-day
  /// span across the March transition measured 365 and slipped past the cap);
  /// with bounds there is nothing to measure. Pinned by
  /// `period_range_picker_span_cap_test.dart`'s DST-straddling case.
  void _recomputeSpanBounds() {
    final int? cap = widget.maxSpanDays;
    final DateTime? start = _start;
    if (cap == null || start == null || _hasFullRange) {
      _spanMinDay = null;
      _spanMaxDay = null;
      return;
    }
    _spanMinDay = DateTime(start.year, start.month, start.day - (cap - 1));
    _spanMaxDay = DateTime(start.year, start.month, start.day + (cap - 1));
  }

  bool _isToday(DateTime d) => _sameDay(d, _today);

  DateTime _monthForIndex(int index) =>
      DateTime(_firstDay.year, _firstDay.month + index, 1);

  int _indexForMonth(DateTime date) {
    final int raw =
        (date.year - _firstDay.year) * 12 + (date.month - _firstDay.month);
    return raw.clamp(0, widget.monthCount - 1);
  }

  void _scrollToMonth(DateTime date, {bool animated = true}) {
    if (!_scrollController.hasClients) return;
    final double target = _offsetForIndex(_indexForMonth(date));
    // Not `position.maxScrollExtent`: the sliver extrapolates it from the
    // months laid out so far, which would stop short of a far-down month.
    final double max = math.max(
      0,
      _offsetForIndex(widget.monthCount) +
          _listBottomPadding -
          _scrollController.position.viewportDimension,
    );
    final double clamped = target.clamp(0.0, max);
    if (animated) {
      _scrollController.animateTo(
        clamped,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOut,
      );
    } else {
      _scrollController.jumpTo(clamped);
    }
  }

  double _offsetForIndex(int index) {
    double offset = 0;
    for (int i = 0; i < index; i++) {
      offset += _monthExtent(_monthForIndex(i));
    }
    return offset;
  }

  /// The exact height of [_monthSection] for [month].
  double _monthExtent(DateTime month) {
    final int daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final int leadingBlanks = DateTime(month.year, month.month, 1).weekday - 1;
    final int weekRows = ((leadingBlanks + daysInMonth) / 7).ceil();
    return _headerHeight +
        weekRows * (kCalendarRowHeight + 2 * _weekRowPadding) +
        VelvetSpacing.lg;
  }

  void _onTapDay(DateTime d) {
    if (_isDisabled(d)) return;
    setState(() {
      if (_start == null || _hasFullRange) {
        _start = d;
        _end = null;
      } else if (d.isBefore(_start!)) {
        _end = _start;
        _start = d;
      } else {
        _end = d;
      }
      // The cap's reach is a function of `_start` and `_hasFullRange`, so it is
      // re-derived exactly where those change — never during `build`, which
      // would couple correctness to whether the list's `itemBuilder` happens to
      // run before or after the state field was written.
      _recomputeSpanBounds();
    });
  }

  bool get _canSave =>
      _hasFullRange || (widget.allowSingleDay && _start != null);

  void _save() {
    final DateTime? start = _start;
    if (start == null || !_canSave) return;
    context.pop<DateTimeRange>(DateTimeRange(start: start, end: _end ?? start));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              VelvetSpacing.md,
              VelvetSpacing.md,
              VelvetSpacing.md,
              0,
            ),
            child: _header(),
          ),
          const SizedBox(height: VelvetSpacing.md),
          _rangeSummary(),
          const SizedBox(height: VelvetSpacing.md),
          _weekdayHeaderBar(),
          const SizedBox(height: VelvetSpacing.sm),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                VelvetSpacing.md,
                0,
                VelvetSpacing.md,
                _listBottomPadding,
              ),
              itemCount: widget.monthCount,
              itemExtentBuilder: (int index, _) => index < widget.monthCount
                  ? _monthExtent(_monthForIndex(index))
                  : null,
              itemBuilder: (BuildContext context, int index) =>
                  _monthSection(_monthForIndex(index)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              VelvetSpacing.md,
              VelvetSpacing.sm,
              VelvetSpacing.md,
              VelvetSpacing.md,
            ),
            // dim-gated: test/features/schedule/presentation/period_range_picker_test.dart
            child: Opacity(
              opacity: _canSave ? 1 : 0.55,
              child: IgnorePointer(
                ignoring: !_canSave,
                child: NeumorphicButton(
                  key: const Key('btn-range-picker-save'),
                  label: widget.strings.saveLabel,
                  icon: Icons.check_rounded,
                  onPressed: _save,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return SizedBox(
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: NeumorphicIconButton(
              key: const Key('btn-range-picker-back'),
              icon: Icons.arrow_back_ios_new_rounded,
              semanticLabel: widget.strings.backSemantic,
              onTap: () => context.pop(),
            ),
          ),
          Text(
            widget.strings.title,
            textAlign: TextAlign.center,
            style: VelvetText.heading20,
          ),
          if (widget.onClear case final VoidCallback clear when _start != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('btn-range-picker-clear'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: VelvetSpacing.sm,
                  ),
                ),
                onPressed: () {
                  clear();
                  context.pop();
                },
                child: Text(
                  widget.strings.clearLabel,
                  style: VelvetText.link(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rangeSummary() {
    final String text = _start == null
        ? widget.strings.emptyHint
        : widget.strings.summaryOf != null
        ? widget.strings.summaryOf!(_start!, _end)
        : _end == null
        ? '${_short(_start!)} – …'
        : '${_short(_start!)} – ${_short(_end!)}';
    return Center(
      child: NeumorphicCard(
        padding: const EdgeInsets.symmetric(
          horizontal: VelvetSpacing.md,
          vertical: VelvetSpacing.sm,
        ),
        shadows: VelvetShadows.extrudedSmall,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.date_range_rounded,
              size: 18,
              color: BrandColors.accentDeep,
            ),
            const SizedBox(width: VelvetSpacing.sm),
            Text(text, style: VelvetText.bodyStrong14),
          ],
        ),
      ),
    );
  }

  Widget _weekdayHeaderBar() {
    // `VelvetSpacing.md` — matching `_monthGrid`'s own effective inset (the
    // `ListView`'s `EdgeInsets.fromLTRB(VelvetSpacing.md, …)` content padding
    // in `build()` below) exactly, so the seven weekday labels line up with
    // the seven day-grid columns beneath them. mobile-backlog D4/D5: this
    // used to be `VelvetSpacing.md + 2` (18dp/side) — a leftover mismatch
    // against the grid's own 16dp inset that a hand-rolled forked copy of
    // this bar never had a way to catch; now both derive from the SAME
    // shared [CalendarWeekdayBar] contract `month_calendar.dart` uses.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
      child: CalendarWeekdayBar(labels: widget.strings.weekdayShort),
    );
  }

  Widget _monthSection(DateTime month) {
    return Padding(
      padding: const EdgeInsets.only(bottom: VelvetSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            height: _headerHeight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                VelvetSpacing.xs,
                _headerPadding,
                0,
                _headerPadding,
              ),
              child: Text(
                _monthLabel(month),
                maxLines: 1,
                softWrap: false,
                style: VelvetText.subheading(),
              ),
            ),
          ),
          _monthGrid(month),
        ],
      ),
    );
  }

  Widget _monthGrid(DateTime month) {
    final DateTime first = DateTime(month.year, month.month, 1);
    final int daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final int leadingBlanks = first.weekday - 1;

    final List<int?> cellDays = <int?>[
      for (int i = 0; i < leadingBlanks; i++) null,
      for (int day = 1; day <= daysInMonth; day++) day,
    ];
    while (cellDays.length % 7 != 0) {
      cellDays.add(null);
    }

    final List<Widget> rows = <Widget>[];
    for (int i = 0; i < cellDays.length; i += 7) {
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: _weekRowPadding),
          // `start` offset rather than `cellDays.sublist(i, i + 7)` — the slice
          // allocated a throwaway 7-element list per week row, per month, per
          // rebuild (perf P7). The row reads the same seven entries by index.
          child: _weekRow(month, cellDays, i),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _weekRow(DateTime month, List<int?> cellDays, int start) {
    final List<_DayInfo> infos = <_DayInfo>[
      for (int c = 0; c < 7; c++)
        if (cellDays[start + c] case final int day)
          _classify(DateTime(month.year, month.month, day))
        else
          const _DayInfo.blank(),
    ];

    // Shared with `month_calendar.dart`'s own week row (mobile-backlog D5) —
    // see `calendar_grid.dart`'s file header.
    return CalendarWeekRow(
      selectedRuns: computeSelectedRuns(<bool>[
        for (final _DayInfo info in infos) info.selected,
      ]),
      cells: <Widget>[for (final _DayInfo info in infos) _DayCell(info: info)],
    );
  }

  _DayInfo _classify(DateTime d) {
    return _DayInfo(
      cellKey: periodDayCellKey(d),
      day: d.day,
      disabled: _isDisabled(d),
      isStart: _isStart(d),
      isEnd: _isEnd(d),
      inBetween: _inBetween(d),
      isToday: _isToday(d),
      // mobile-backlog D3 — see `calendar_grid.dart`'s file header for the
      // precedence [_DayCell] applies: endpoint/in-between beats disabled
      // beats weekend beats normal.
      isWeekend: isWeekendWeekday(d.weekday),
      onTap: () => _onTapDay(d),
    );
  }
}

/// Per-column classification for one day in a week row.
class _DayInfo {
  const _DayInfo({
    required this.cellKey,
    required this.day,
    required this.disabled,
    required this.isStart,
    required this.isEnd,
    required this.inBetween,
    required this.isToday,
    required this.isWeekend,
    required this.onTap,
  }) : blank = false;

  const _DayInfo.blank()
    : cellKey = null,
      day = 0,
      disabled = true,
      isStart = false,
      isEnd = false,
      inBetween = false,
      isToday = false,
      isWeekend = false,
      onTap = null,
      blank = true;

  /// `null` for a leading/trailing blank cell — a blank is not a day and must
  /// not be addressable.
  final Key? cellKey;

  final int day;
  final bool disabled;
  final bool isStart;
  final bool isEnd;
  final bool inBetween;
  final bool isToday;

  /// Saturday/Sunday — see [isWeekendWeekday]. Mobile-backlog D3.
  final bool isWeekend;
  final bool blank;
  final VoidCallback? onTap;

  bool get selected => isStart || isEnd || inBetween;
}

/// One day cell layered over the week-row inset trough. Endpoints are bold
/// camel numbers (no ring) so the selected span reads as one recessed band;
/// the camel ring marks "today" — mobile-backlog D2: ONLY when today is not
/// itself part of the selected span, since the trough already carries the
/// "picked" signal (see `calendar_grid.dart`'s file header — this cell used
/// to draw the ring unconditionally, which read as mud on a selected today).
class _DayCell extends StatelessWidget {
  const _DayCell({required this.info});

  final _DayInfo info;

  /// The five reachable number colors.
  ///
  /// Precedence, mobile-backlog D3 extends this table by one rung: endpoint
  /// wins over disabled, which wins over in-between, which wins over WEEKEND
  /// (new), which wins over normal. A selected (endpoint/in-between) weekend
  /// day therefore never turns muted — see [_DayCell]'s class doc.
  ///
  /// mobile-security LOW (calendar-consolidation audit, WCAG 2.1 SC 1.4.3):
  /// [_disabledColor] is legal at 1.66:1 only because a disabled day here is
  /// a genuinely INACTIVE component — `build()`'s `onTap: info.disabled ?
  /// null : info.onTap` unconditionally nulls the tap for every disabled
  /// cell, at every [PeriodRangePicker] call site; there is no
  /// `allowTapOnUnavailable`-style override in this widget the way
  /// `MonthCalendar` has, so this exemption determination is caller-
  /// independent (unlike `month_calendar.dart`'s `_dayCell`, which must
  /// check per-cell). [_weekendColor] is `weekendMuted`, not `muted`: a
  /// weekend day IS interactive here (an in-range weekend day is still
  /// selectable), so it needs a token that clears AA on its own — see
  /// [BrandColors.weekendMuted]'s doc.
  static const Color _endpointColor = BrandColors.accentDeep;
  static const Color _disabledColor = BrandColors.faint;
  static const Color _inBetweenColor = BrandColors.accentDeep;
  static const Color _weekendColor = BrandColors.weekendMuted;
  static const Color _normalColor = BrandColors.text;

  /// The five reachable number STYLES, resolved once at class-load instead
  /// of via a `copyWith` per cell per rebuild (~90 throwaway `TextStyle`s a
  /// frame during a scroll — perf P5). Endpoint keeps its own explicit bold
  /// weight (w700); every other state preserves `bodyStrong15`'s own w700,
  /// unchanged from before this consolidation — `VelvetText.bodyStrong15` is
  /// already w700, so this is a no-op weight, kept explicit for parity with
  /// the pre-consolidation styles this restores.
  static final TextStyle _endpointStyle = VelvetText.bodyStrong15.copyWith(
    color: _endpointColor,
    fontWeight: FontWeight.w700,
  );
  static final TextStyle _disabledStyle = VelvetText.bodyStrong15.copyWith(
    color: _disabledColor,
  );
  static final TextStyle _inBetweenStyle = VelvetText.bodyStrong15.copyWith(
    color: _inBetweenColor,
  );
  static final TextStyle _weekendStyle = VelvetText.bodyStrong15.copyWith(
    color: _weekendColor,
  );
  static final TextStyle _normalStyle = VelvetText.bodyStrong15.copyWith(
    color: _normalColor,
  );

  @override
  Widget build(BuildContext context) {
    if (info.blank) {
      return const CalendarDayCell(
        day: null,
        cellKey: null,
        // Unused — [CalendarDayCell.build] returns before reading
        // [CalendarDayCell.numberStyle] for a `day: null` cell. A trivial
        // const value only so this constructor call stays `const`
        // (mobile-perf, calendar-consolidation audit) — the hoisted
        // `static final` styles below can't be used in a `const` context.
        numberStyle: TextStyle(),
        isToday: false,
        hasSelectionTrough: false,
        semanticsSelected: false,
        ringColor: BrandColors.accent,
        semanticsLabel: '',
        onTap: null,
      );
    }

    final bool endpoint = info.isStart || info.isEnd;
    final TextStyle numberStyle = endpoint
        ? _endpointStyle
        : info.disabled
        ? _disabledStyle
        : info.inBetween
        ? _inBetweenStyle
        : info.isWeekend
        ? _weekendStyle
        : _normalStyle;

    return CalendarDayCell(
      day: info.day,
      cellKey: info.cellKey,
      numberStyle: numberStyle,
      isToday: info.isToday,
      hasSelectionTrough: info.selected,
      semanticsSelected: endpoint,
      ringColor: BrandColors.accent.withValues(alpha: 0.95),
      semanticsLabel: '${info.day}',
      onTap: info.disabled ? null : info.onTap,
    );
  }
}
