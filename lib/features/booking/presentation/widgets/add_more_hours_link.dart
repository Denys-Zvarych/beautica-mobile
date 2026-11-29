// Promoted from `slot_picker_screen.dart` (M560, REUSE-FIRST).

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

// ---------------------------------------------------------------------------
// M559 — «+ Додати ще години на цей день»: a quiet link row (no surface, no
// pill) under the slot chips, so it never reads as one more slot. 48dp target;
// look = `IntervalEditor`'s «Додати перерву» label (`VelvetText.link13`).
// Walk-in only (`_SlotsSection.onAddHours`, salon wizard masters step).
// ---------------------------------------------------------------------------
class AddMoreHoursLink extends StatelessWidget {
  const AddMoreHoursLink({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String label = AppLocalizations.of(context).bookingAddMoreHoursLink;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: const Key('booking-add-more-hours'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(VelvetRadii.field),
        splashColor: BrandColors.accent.withValues(alpha: 0.14),
        highlightColor: BrandColors.accent.withValues(alpha: 0.07),
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: BrandColors.accentDeep,
                ),
                const SizedBox(width: VelvetSpacing.xs + 2),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VelvetText.link13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
