// Promoted from `slot_picker_screen.dart` (M560, REUSE-FIRST) — the salon
// wizard's masters step needs the same empty state. Unchanged behaviour.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/destructive_action.dart'
    show QuietAction;

// ---------------------------------------------------------------------------
// Phase 14.15 — NoSlotsEmptyState: the fully-booked-day empty state.
//
// Renders when [SlotPickerNotifier.loadSlots] resolves SUCCESSFULLY to an
// empty list — i.e. the chosen day passed the Phase 14.14 calendar gate (it
// IS a working day), but every slot on it is already booked out. Mirrors the
// icon + centered-text composition of
// `MasterScheduleScreen`'s `_DayOffEmptyState`, plus a "Обрати іншу дату" CTA
// (the same back-to-`SlotDateScreen` affordance `BookingTopBar`'s back
// button already exposes above) so the client isn't left at a dead end.
// ---------------------------------------------------------------------------
class NoSlotsEmptyState extends StatelessWidget {
  const NoSlotsEmptyState({
    super.key,
    required this.onChangeDate,
    this.onAddHours,
    this.message,
  });

  final VoidCallback onChangeDate;

  /// M559 (additive) — walk-in only. Non-null renders ONE [message] sentence,
  /// the primary «Додати години на цей день» and a quiet «Обрати іншу дату»;
  /// `null` (every other caller) keeps the original title/body/«Змінити».
  final VoidCallback? onAddHours;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final VoidCallback? addHours = onAddHours;
    if (addHours != null) {
      return Padding(
        key: const Key('booking-no-slots-empty-state'),
        padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Icon(
              Icons.event_busy_rounded,
              size: 32,
              color: BrandColors.faint,
            ),
            const SizedBox(height: VelvetSpacing.md),
            Text(
              message ?? l10n.bookingNoSlotsFullyBookedMessage,
              textAlign: TextAlign.center,
              style: VelvetText.body().copyWith(
                color: BrandColors.textSecondary,
              ),
            ),
            const SizedBox(height: VelvetSpacing.lg),
            NeumorphicButton(
              key: const Key('booking-no-slots-add-hours'),
              label: l10n.bookingAddHoursToDayCta,
              icon: Icons.more_time_rounded,
              onPressed: addHours,
            ),
            const SizedBox(height: VelvetSpacing.xs),
            QuietAction(
              key: const Key('booking-no-slots-pick-other-date'),
              label: l10n.bookingPickOtherDateCta,
              onPressed: onChangeDate,
            ),
          ],
        ),
      );
    }
    return Padding(
      key: const Key('booking-no-slots-empty-state'),
      padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          const Icon(
            Icons.event_busy_rounded,
            size: 32,
            color: BrandColors.faint,
          ),
          const SizedBox(height: VelvetSpacing.md),
          Text(
            l10n.bookingNoSlotsTitle,
            textAlign: TextAlign.center,
            style: VelvetText.bodyStrong(),
          ),
          const SizedBox(height: VelvetSpacing.xs),
          Text(
            l10n.bookingNoSlotsMessage,
            textAlign: TextAlign.center,
            style: VelvetText.body().copyWith(color: BrandColors.textSecondary),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          NeumorphicButton(
            key: const Key('booking-no-slots-change-date'),
            label: l10n.bookingChangeDateCta,
            icon: Icons.edit_calendar_outlined,
            onPressed: onChangeDate,
          ),
        ],
      ),
    );
  }
}
