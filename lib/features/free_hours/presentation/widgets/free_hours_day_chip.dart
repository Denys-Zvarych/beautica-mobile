// Phase 608 — one day chip of the «Вільні години» page (PORT of the preview's
// `_DayChip`, 88×44).
//
// Three faces: selectable (raised, camel hairline), selected (accent 0.32
// fill, no lift — the week strip's selected recipe) and disabled (faint, with
// the 10-pt reason underneath). The removable variant (an extra picked day)
// ends with a «×» and a tap removes the day.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Chip width.
const double kFreeHoursDayChipWidth = 88;

/// Chip face height.
const double kFreeHoursDayChipHeight = 44;

class FreeHoursDayChip extends StatelessWidget {
  const FreeHoursDayChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.reason,
    this.removable = false,
  });

  /// «Сьогодні» / «Завтра» / «Сб, 14».
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Why the day cannot be picked; `null` = it can.
  final String? reason;

  /// Extra picked day: a trailing «×»; a tap removes it.
  final bool removable;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? why = reason;
    final bool ok = why == null;
    return SizedBox(
      width: kFreeHoursDayChipWidth,
      child: Semantics(
        button: ok,
        enabled: ok,
        selected: selected,
        label: !ok
            ? l10n.freeHoursDayChipSemantics(label, why)
            : removable
            ? l10n.freeHoursRemoveDay(label)
            : label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            children: <Widget>[
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: kFreeHoursDayChipHeight,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? BrandColors.accent.withValues(alpha: 0.32)
                      : BrandColors.base,
                  borderRadius: BorderRadius.circular(VelvetRadii.button),
                  border: Border.all(
                    color: selected
                        ? BrandColors.accent.withValues(alpha: 0.9)
                        : ok
                        ? BrandColors.accent.withValues(alpha: 0.45)
                        : BrandColors.faint.withValues(alpha: 0.5),
                    width: selected ? 1.6 : 1.2,
                  ),
                  boxShadow: selected || !ok
                      ? null
                      : VelvetShadows.extrudedSmall,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        label,
                        maxLines: 1,
                        style: VelvetText.bodyStrong().copyWith(
                          color: !ok
                              ? BrandColors.faint
                              : selected
                              ? BrandColors.accentDeep
                              : BrandColors.text,
                        ),
                      ),
                      if (removable) ...<Widget>[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: BrandColors.accentDeep,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (!ok) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  why,
                  textAlign: TextAlign.center,
                  style: VelvetText.freeHoursChipReason,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
