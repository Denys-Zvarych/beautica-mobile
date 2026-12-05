// Phase 608 — «Оберіть дні»: the «Інший день» calendar sheet (PORT of the
// preview's `DayPickerSheet`).
//
// It is the «Записи» month calendar in its expanded state, composed from the
// SAME widgets, not a copy: `MonthCalendarTopRow` + `CalendarDragHandle`
// (promoted out of `BookingsMonthCalendarPanel`), a PageView of headerless
// `MonthCalendar` pages (six rows, weekday bar composed) and the week strip's
// count digit (`CalendarDayMarker.digit`, `DayCountMarker`). Multi-select over
// today + 29 days, at most [kFreeHoursMaxDays]; a day that is past, a day off,
// fully booked, finished or outside the window cannot be picked, and once four
// are picked every other day is disabled. «Готово» pops the picked set.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/month_calendar.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:beautica_mobile/shared/widgets/calendar_grid.dart';
import 'package:beautica_mobile/shared/widgets/month_calendar_chrome.dart';

import '../../domain/free_hours_day.dart';

/// Key of the «Готово» button.
const Key kFreeHoursSheetDoneKey = Key('free-hours-sheet-done');

/// Key of the sheet's month pager.
const Key kFreeHoursSheetPagerKey = Key('free-hours-sheet-pager');

/// The pager's height: [MonthCalendar]'s own top pad + weekday bar + gap + six
/// rows of the digit-marker height (+ their 3 dp vertical padding).
const double kFreeHoursSheetGridHeight =
    VelvetSpacing.sm +
    kMonthCalendarWeekdayBarHeight +
    VelvetSpacing.xs +
    kMonthCalendarSixRows * (kCalendarCountRowHeight + 6);

class FreeHoursDayPickerSheet extends StatefulWidget {
  const FreeHoursDayPickerSheet({
    super.key,
    required this.calendar,
    required this.initial,
  });

  final FreeHoursCalendar calendar;

  /// The days already on the card.
  final Set<DateTime> initial;

  @override
  State<FreeHoursDayPickerSheet> createState() =>
      _FreeHoursDayPickerSheetState();
}

class _FreeHoursDayPickerSheetState extends State<FreeHoursDayPickerSheet> {
  late final Set<DateTime> _picked = <DateTime>{...widget.initial};
  final PageController _pages = PageController();
  int _page = 0;

  DateTime get _today => widget.calendar.today;

  int get _pageCount {
    final DateTime last = widget.calendar.lastDay;
    return (last.year - _today.year) * 12 + last.month - _today.month + 1;
  }

  DateTime _monthFor(int page) => DateTime(_today.year, _today.month + page);

  bool get _full => _picked.length >= kFreeHoursMaxDays;

  bool _isSelected(DateTime d) => _picked.contains(d);

  bool _isAvailable(DateTime d) =>
      widget.calendar.infoFor(d).selectable && (_picked.contains(d) || !_full);

  void _onDay(DateTime d) {
    setState(() {
      if (!_picked.remove(d) && !_full) _picked.add(d);
    });
  }

  /// «Сьогодні»: back to today's month and pick today (when it can be).
  void _onToday() {
    _pages.animateToPage(
      0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
    if (_isAvailable(_today) && !_picked.contains(_today)) _onDay(_today);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DateTime month = _monthFor(_page);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(
          top: VelvetSpacing.sm,
          bottom: VelvetSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                VelvetSpacing.lg,
                VelvetSpacing.xs,
                VelvetSpacing.lg,
                VelvetSpacing.xs,
              ),
              child: Text(
                l10n.freeHoursSheetTitle,
                style: VelvetText.cardTitle(),
              ),
            ),
            MonthCalendarTopRow(
              label: '${monthNominative(month.month)} ${month.year}',
              open: kAlwaysCompleteAnimation,
              onToggle: null,
              todayActive: _picked.contains(_today),
              onToday: _onToday,
              l10n: l10n,
            ),
            SizedBox(
              key: kFreeHoursSheetPagerKey,
              height: kFreeHoursSheetGridHeight,
              child: PageView.builder(
                controller: _pages,
                itemCount: _pageCount,
                onPageChanged: (int p) => setState(() => _page = p),
                itemBuilder: (BuildContext context, int page) => MonthCalendar(
                  visibleMonth: _monthFor(page),
                  today: _today,
                  selected: null,
                  isSelected: _isSelected,
                  isAvailable: _isAvailable,
                  onSelectDay: _onDay,
                  composeWeekdayBar: true,
                  sixWeekRows: true,
                  showHeader: false,
                  marker: CalendarDayMarker.digit,
                  bookingCount: (DateTime d) =>
                      widget.calendar.infoFor(d).bookings,
                  isDayOff: (DateTime d) =>
                      widget.calendar.infoFor(d).block ==
                      FreeHoursDayBlock.dayOff,
                ),
              ),
            ),
            CalendarDragHandle(
              open: kAlwaysCompleteAnimation,
              onTap: null,
              l10n: l10n,
            ),
            const SizedBox(height: VelvetSpacing.xs),
            SizedBox(
              height: 20,
              child: Center(
                child: Text(
                  _full
                      ? l10n.freeHoursMaxDaysHint
                      : l10n.freeHoursUpToDaysHint,
                  style: VelvetText.label().copyWith(
                    color: _full ? BrandColors.accentDeep : BrandColors.muted,
                    fontWeight: _full ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: VelvetSpacing.sm),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
              child: NeumorphicButton(
                key: kFreeHoursSheetDoneKey,
                label: l10n.freeHoursDone,
                onPressed: _picked.isEmpty
                    ? null
                    : () => context.pop(<DateTime>{..._picked}),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
