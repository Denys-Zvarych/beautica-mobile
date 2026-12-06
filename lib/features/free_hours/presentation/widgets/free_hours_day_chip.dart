// Phase 608 — one of the three equal buttons of the «Вільні години» page
// («Сьогодні» / «Завтра» / «Інший день»); width comes from the parent
// (`Expanded`), height is fixed.
//
// Three faces: selectable (raised, camel hairline), selected (accent 0.32
// fill, no lift — the week strip's selected recipe) and disabled (faint, with
// the 10-pt reason underneath). An optional leading [icon] serves «Інший день».

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Chip face height.
const double kFreeHoursDayChipHeight = 44;

class FreeHoursDayChip extends StatelessWidget {
  const FreeHoursDayChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.reason,
    this.icon,
  });

  /// «Сьогодні» / «Завтра» / «Інший день».
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Why the day cannot be picked; `null` = it can.
  final String? reason;

  /// Optional leading icon («Інший день»).
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? why = reason;
    final bool ok = why == null;
    final Color fg = !ok
        ? BrandColors.faint
        : selected
        ? BrandColors.accentDeep
        : BrandColors.text;
    return Semantics(
      button: ok,
      enabled: ok,
      selected: selected,
      label: !ok ? l10n.freeHoursDayChipSemantics(label, why) : label,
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
                boxShadow: selected || !ok ? null : VelvetShadows.extrudedSmall,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (icon case final IconData i) ...<Widget>[
                      Icon(i, size: 18, color: fg),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      maxLines: 1,
                      style: VelvetText.bodyStrong().copyWith(color: fg),
                    ),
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
    );
  }
}
