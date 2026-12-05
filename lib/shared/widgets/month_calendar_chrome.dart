// Phase 608 — the month-calendar chrome shared by `BookingsMonthCalendarPanel`
// («Записи») and the «Вільні години» day-picker sheet.
//
// PROMOTED verbatim from the panel's private `_TopRow`, `_TodayPill` and
// `_DragHandle` (one fix, every surface). The panel keeps passing its drag
// animation as [MonthCalendarTopRow.open] / [CalendarDragHandle.open]; a
// surface with no drag (the sheet) passes `kAlwaysCompleteAnimation` (open:
// chevron up, wide camel handle) and a `null` toggle.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// [MonthCalendarTopRow]'s toggle hit-area height (same as the month header).
const double kMonthCalendarTopRowHeight = 40;

/// The row above the calendar: month + year with a dropdown chevron, and the
/// «Сьогодні» pill.
///
/// ## The label never moves and never fades (user-requested, this session)
///
/// It used to be wrapped in `if (t < 0.45) Opacity(...)`, cross-fading out as
/// the panel expanded because [MonthCalendar]'s own header took the month name
/// over at 40dp lower. The master's complaint was exactly that: the one label
/// they navigate by disappeared the moment they opened the thing they were
/// navigating.
///
/// It is now unconditional — same anchor, same [VelvetText.monthSwitcherLabel],
/// same baseline, at every value of [open] — and the grid is composed with
/// `showHeader: false`, so this is the SINGLE month readout on the screen.
/// With months now changing by a horizontal page turn rather than a tapped
/// chevron, a permanently-visible label is also the only thing that tells the
/// master the swipe landed, which is a second, independent reason it cannot
/// be allowed to animate.
///
/// Only the dropdown chevron reads [open] now, so only IT sits inside an
/// `AnimatedBuilder` — the label subtree is built once per real month change
/// and never per drag frame.
class MonthCalendarTopRow extends StatelessWidget {
  const MonthCalendarTopRow({
    super.key,
    required this.label,
    required this.open,
    required this.onToggle,
    required this.todayActive,
    required this.onToday,
    required this.l10n,
  });

  final String label;
  final Animation<double> open;

  /// `null` = not a toggle (a surface without a collapsible grid).
  final VoidCallback? onToggle;
  final bool todayActive;
  final VoidCallback onToday;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: VelvetSpacing.lg,
        vertical: VelvetSpacing.xs,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Semantics(
              button: true,
              label: l10n.bookingsMonthCalendarToggleSemantics(label),
              child: GestureDetector(
                key: const Key('bookings-month-calendar-toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: onToggle,
                child: SizedBox(
                  height: kMonthCalendarTopRowHeight,
                  child: Row(
                    children: <Widget>[
                      // Unconditional, un-faded, un-translated — see the
                      // class doc. `Flexible` + ellipsis so a long month name
                      // at a large text scale yields to the chevron beside it
                      // instead of overflowing the row.
                      Flexible(
                        child: Text(
                          label,
                          key: const Key('bookings-month-calendar-label'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VelvetText.monthSwitcherLabel,
                        ),
                      ),
                      const SizedBox(width: VelvetSpacing.xs),
                      AnimatedBuilder(
                        animation: open,
                        // `child:` — the icon itself is constant; only the
                        // rotation reads the animation, so a drag frame
                        // rebuilds one `Transform`, never the label above.
                        child: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 22,
                          color: BrandColors.accentDeep,
                        ),
                        builder: (BuildContext context, Widget? child) {
                          return Transform.rotate(
                            angle: open.value * math.pi,
                            child: child,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: VelvetSpacing.sm),
          MonthCalendarTodayPill(
            onTap: onToday,
            active: todayActive,
            label: l10n.scheduleTodayAction,
          ),
        ],
      ),
    );
  }
}

/// The «Сьогодні» pill. Renders already-pressed (inset) when the selection
/// IS today, so it doubles as a state readout — the approved design's
/// `SoftPill(active:)` behaviour, ported onto production's own bordered pill
/// shape (`_TodayButton`, pre-port): `NeumorphicShadows.extrudedSmall` is
/// deliberately NOT used for the raised state — this codebase's own
/// Impeller white-corner-wedge fix specifically targets an offset,
/// near-white extruded shadow on a rounded-rect/circle surface, which the
/// bordered recipe (`VelvetShadows.borderedButton` + a hairline border)
/// avoids. The pressed/active state uses `NeumorphicInset` instead — an
/// INSET (inward) shadow, already used throughout this feature
/// (`month_calendar.dart`'s `_MonthChevron`/trough) with no such artifact.
class MonthCalendarTodayPill extends StatelessWidget {
  const MonthCalendarTodayPill({
    super.key,
    required this.onTap,
    required this.active,
    required this.label,
  });

  final VoidCallback onTap;
  final bool active;
  final String label;

  static final BoxDecoration _raisedDecoration = BoxDecoration(
    color: BrandColors.base,
    borderRadius: BorderRadius.circular(VelvetRadii.pill),
    boxShadow: VelvetShadows.borderedButton,
    border: Border.all(color: BrandColors.accent.withValues(alpha: 0.18)),
  );

  @override
  Widget build(BuildContext context) {
    final Widget content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: VelvetSpacing.sm + 2,
        vertical: 6,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(
            Icons.today_rounded,
            size: 15,
            color: BrandColors.accentDeep,
          ),
          const SizedBox(width: 4),
          Text(label, style: VelvetText.monthSwitcherTodayLabel),
        ],
      ),
    );

    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        key: const Key('master-bookings-today'),
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: 32,
          child: active
              ? NeumorphicInset(
                  radius: VelvetRadii.pill,
                  child: Center(child: content),
                )
              : DecoratedBox(
                  decoration: _raisedDecoration,
                  child: Center(child: content),
                ),
        ),
      ),
    );
  }
}

/// The grab bar under the calendar. It is a second surface for the same
/// vertical drag (the recogniser lives on the parent), plus a tap target,
/// plus the only always-visible hint that the strip pulls down at all.
class CalendarDragHandle extends StatelessWidget {
  const CalendarDragHandle({
    super.key,
    required this.open,
    required this.onTap,
    required this.l10n,
  });

  final Animation<double> open;

  /// `null` = the grab bar is only a visual hint.
  final VoidCallback? onTap;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: l10n.bookingsMonthCalendarHandleSemantics,
      child: GestureDetector(
        key: const Key('bookings-month-calendar-handle'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(top: 4, bottom: VelvetSpacing.xs),
          child: AnimatedBuilder(
            animation: open,
            builder: (BuildContext context, Widget? _) {
              // The bar widens as the month opens — a small, honest readout
              // of how far the drag has travelled.
              return Container(
                width: 34 + 16 * open.value,
                height: 4,
                decoration: BoxDecoration(
                  color: Color.lerp(
                    BrandColors.faint,
                    BrandColors.accent,
                    open.value,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
