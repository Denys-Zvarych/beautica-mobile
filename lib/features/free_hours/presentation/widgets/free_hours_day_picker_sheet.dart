// Phase 608 — «Оберіть дні»: the «Інший день» calendar sheet (PORT of the
// preview's `DayPickerSheet`).
//
// It is the «Записи» month calendar in its expanded state, composed from the
// SAME widgets, not a copy: `MonthCalendarTopRow` + `CalendarDragHandle`
// (promoted out of `BookingsMonthCalendarPanel`), a PageView of headerless
// `MonthCalendar` pages (six rows, weekday bar composed) and the week strip's
// count digit (`CalendarDayMarker.digit`, `DayCountMarker`). Multi-select with
// NO date window (GST-D15): it scrolls forward month by month without limit,
// at most [kFreeHoursMaxDays] picked. Each month's days come from
// `freeHoursMonthProvider` (the «Графік» schedule data) — refreshed when the
// sheet opens, loaded on demand when scrolled to (the next month is prefetched);
// an unloaded month shows a spinner, never days off. A day that is past, a day
// off, fully booked or finished cannot be picked, and once three are picked
// every other day is disabled. «Готово» pops the picked set.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/month_calendar.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:beautica_mobile/shared/widgets/calendar_grid.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/month_calendar_chrome.dart';

import '../../application/free_hours_providers.dart';
import '../../domain/free_hours_day.dart';

/// Key of the «Готово» button.
const Key kFreeHoursSheetDoneKey = Key('free-hours-sheet-done');

/// Key of the sheet's month pager.
const Key kFreeHoursSheetPagerKey = Key('free-hours-sheet-pager');

/// Key of the spinner a month shows while its days load.
const Key kFreeHoursSheetMonthLoadingKey = Key(
  'free-hours-sheet-month-loading',
);

/// The pager's height: [MonthCalendar]'s own top pad + weekday bar + gap + six
/// rows of the digit-marker height (+ their 3 dp vertical padding).
const double kFreeHoursSheetGridHeight =
    VelvetSpacing.sm +
    kMonthCalendarWeekdayBarHeight +
    VelvetSpacing.xs +
    kMonthCalendarSixRows * (kCalendarCountRowHeight + 6);

class FreeHoursDayPickerSheet extends ConsumerStatefulWidget {
  const FreeHoursDayPickerSheet({super.key, required this.initial, this.scope});

  /// The days already on the card.
  final Set<DateTime> initial;

  /// Phase 610 — the salon master the days are read for; `null` = own.
  final ScheduleScope? scope;

  @override
  ConsumerState<FreeHoursDayPickerSheet> createState() =>
      _FreeHoursDayPickerSheetState();
}

class _FreeHoursDayPickerSheetState
    extends ConsumerState<FreeHoursDayPickerSheet> {
  late final Set<DateTime> _picked = <DateTime>{...widget.initial};
  final PageController _pages = PageController();

  /// Month subscriptions per page. Only the visible page ±1 stay held; a
  /// farther one is closed (the sheet scrolls without limit, so this must not
  /// grow with the scrolling) and loads again when you come back to it.
  final Map<int, List<ProviderSubscription<Object?>>> _held =
      <int, List<ProviderSubscription<Object?>>>{};
  late final DateTime _today = ref.read(freeHoursTodayProvider);

  /// The visible page. A notifier, not `setState`: a page change mid-drag
  /// rebuilds only the month caption, never the pager or the picked-day UI.
  final ValueNotifier<int> _page = ValueNotifier<int>(0);
  bool _opened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Opening the sheet re-reads the visible month and prefetches the next
    // (the scope is reachable only once the element is mounted, so not in
    // `initState`); once only.
    if (_opened) return;
    _opened = true;
    _settle(0, refreshCurrent: true);
  }

  DateTime _monthFor(int page) => DateTime(_today.year, _today.month + page);

  /// Called when a scroll has ENDED on [page] (never mid-drag): holds the
  /// visible month and its two neighbours, closes every other.
  void _settle(int page, {bool refreshCurrent = false}) {
    for (int p = page - 1; p <= page + 1; p++) {
      if (p < 0) continue;
      // The month being scrolled in loads through its own watch; only the
      // NEXT one (not yet seen) and the opening month are refreshed, so a
      // watched page is never invalidated under the user.
      _hold(p, refresh: p == page + 1 || (refreshCurrent && p == page));
    }
    for (final int p in _held.keys.toList()) {
      if ((p - page).abs() > 1) {
        for (final ProviderSubscription<Object?> sub in _held.remove(p)!) {
          sub.close();
        }
      }
    }
  }

  /// Starts the load of [page]'s month and keeps it alive while held. With
  /// [refresh] the «Графік» month data is re-read first, so what the sheet
  /// shows is current, never a cached copy.
  void _hold(int page, {required bool refresh}) {
    if (_held.containsKey(page)) return;
    final DateTime month = _monthFor(page);
    if (refresh) {
      final ScheduleScope scope =
          widget.scope ?? ref.read(ownScheduleScopeProvider);
      refreshEffectiveScheduleWindow(ref, scope, ScheduleRange.month(month));
      ref.invalidate(freeHoursMonthProvider(month, scope: widget.scope));
      ref.invalidate(
        freeHoursMonthBookingCountsProvider(month, scope: widget.scope),
      );
    }
    _held[page] = <ProviderSubscription<Object?>>[
      ref.listenManual<AsyncValue<Map<DateTime, FreeHoursDayInfo>>>(
        freeHoursMonthProvider(month, scope: widget.scope),
        (_, _) {},
      ),
      ref.listenManual<AsyncValue<Map<DateTime, int>>>(
        freeHoursMonthBookingCountsProvider(month, scope: widget.scope),
        (_, _) {},
      ),
    ];
  }

  bool get _full => _picked.length >= kFreeHoursMaxDays;

  bool _isSelected(DateTime d) => _picked.contains(d);

  /// [d]'s verdict from its month's loaded data; `null` while not loaded.
  FreeHoursDayInfo? _info(DateTime d) => ref
      .read(
        freeHoursMonthProvider(DateTime(d.year, d.month), scope: widget.scope),
      )
      .value?[DateTime(d.year, d.month, d.day)];

  bool _isAvailable(DateTime d) =>
      (_info(d)?.selectable ?? false) && (_picked.contains(d) || !_full);

  void _onDay(DateTime d) {
    setState(() {
      if (!_picked.remove(d) && !_full) _picked.add(d);
    });
  }

  /// The one pending «pick today once month 0 has loaded», if any.
  ProviderSubscription<AsyncValue<Map<DateTime, FreeHoursDayInfo>>>? _todaySub;

  /// «Сьогодні»: back to today's month and pick today (when it can be).
  ///
  /// Month 0 may have been released (the pager holds the visible page ±1), so
  /// it is held first (no refresh: it is about to be watched anyway) and today
  /// is picked once it has loaded, not judged against a still-loading read.
  /// From far away the pager jumps: animating would build and fetch every
  /// month in between.
  void _onToday() {
    _hold(0, refresh: false);
    if (_page.value > 2) {
      _pages.jumpToPage(0);
      _settle(0);
    } else {
      _pages.animateToPage(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
    _todaySub?.close();
    _todaySub = null;
    bool settled = false;
    final ProviderSubscription<AsyncValue<Map<DateTime, FreeHoursDayInfo>>>
    sub = ref.listenManual<AsyncValue<Map<DateTime, FreeHoursDayInfo>>>(
      freeHoursMonthProvider(_monthFor(0), scope: widget.scope),
      (_, AsyncValue<Map<DateTime, FreeHoursDayInfo>> next) {
        if (settled || (next.isLoading && !next.hasValue)) return;
        settled = true;
        _todaySub?.close();
        _todaySub = null;
        if (next.hasValue &&
            _isAvailable(_today) &&
            !_picked.contains(_today)) {
          _onDay(_today);
        }
      },
      fireImmediately: true,
    );
    if (settled) {
      sub.close(); // resolved at once (month 0 already loaded)
    } else {
      _todaySub = sub;
    }
  }

  @override
  void dispose() {
    for (final List<ProviderSubscription<Object?>> subs in _held.values) {
      for (final ProviderSubscription<Object?> sub in subs) {
        sub.close();
      }
    }
    _todaySub?.close();
    _page.dispose();
    _pages.dispose();
    super.dispose();
  }

  /// A page builds outside [State.build] (inside the pager's sliver), so it
  /// watches through its own [Consumer].
  Widget _monthPage(AppLocalizations l10n, int page) => Consumer(
    builder: (BuildContext context, WidgetRef ref, _) =>
        _monthGrid(l10n, ref, _monthFor(page)),
  );

  Widget _monthGrid(AppLocalizations l10n, WidgetRef ref, DateTime month) {
    final AsyncValue<Map<DateTime, FreeHoursDayInfo>> async = ref.watch(
      freeHoursMonthProvider(month, scope: widget.scope),
    );
    final Map<DateTime, FreeHoursDayInfo>? days = async.value;
    if (days == null) {
      final Object? error = async.error;
      if (error == null) {
        return const Center(
          child: CircularProgressIndicator(key: kFreeHoursSheetMonthLoadingKey),
        );
      }
      return ErrorState(
        failure: error is Failure ? error : UnknownFailure(cause: error),
        message: l10n.freeHoursLoadError,
        onRetry: () =>
            ref.invalidate(freeHoursMonthProvider(month, scope: widget.scope)),
      );
    }
    final Map<DateTime, int>? counts = ref
        .watch(freeHoursMonthBookingCountsProvider(month, scope: widget.scope))
        .value;
    FreeHoursDayInfo info(DateTime d) =>
        days[DateTime(d.year, d.month, d.day)] ??
        const FreeHoursDayInfo(block: FreeHoursDayBlock.past);
    return MonthCalendar(
      visibleMonth: month,
      today: _today,
      selected: null,
      isSelected: _isSelected,
      isAvailable: _isAvailable,
      onSelectDay: _onDay,
      composeWeekdayBar: true,
      sixWeekRows: true,
      showHeader: false,
      marker: CalendarDayMarker.digit,
      bookingCount: (DateTime d) => counts?[d] ?? 0,
      isDayOff: (DateTime d) => info(d).block == FreeHoursDayBlock.dayOff,
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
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
            ValueListenableBuilder<int>(
              valueListenable: _page,
              builder: (BuildContext context, int page, _) {
                final DateTime month = _monthFor(page);
                return MonthCalendarTopRow(
                  label: '${monthNominative(month.month)} ${month.year}',
                  open: kAlwaysCompleteAnimation,
                  onToggle: null,
                  todayActive: _picked.contains(_today),
                  onToday: _onToday,
                  l10n: l10n,
                );
              },
            ),
            SizedBox(
              key: kFreeHoursSheetPagerKey,
              height: kFreeHoursSheetGridHeight,
              child: NotificationListener<ScrollEndNotification>(
                onNotification: (ScrollEndNotification n) {
                  if (n.depth == 0) _settle(_page.value);
                  return false;
                },
                child: PageView.builder(
                  controller: _pages,
                  onPageChanged: (int p) => _page.value = p,
                  itemBuilder: (BuildContext context, int page) =>
                      _monthPage(l10n, page),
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
