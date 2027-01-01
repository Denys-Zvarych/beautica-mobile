// The second-level service chip of discovery: the services sheet, the rating
// choices and the slim filter chips of the results header.
//
// Transcribed from the approved preview
// `docs/signup-designs/SearchCategoryDisplay/lib/widgets/category_widgets.dart`.
// Resting = raised soft pill; selected = camel→mocha gradient fill with cream
// text + a check, so a chosen service reads as unmistakably "on".

import 'package:flutter/material.dart';

import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';

/// A selectable service chip (the SECOND level). Resting = raised soft pill;
/// selected = camel/mocha gradient fill with cream text + a check. The tap
/// target is 48 dp high around the 40 dp face.
class ServiceChip extends StatelessWidget {
  const ServiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.slimHeight,
    this.exclusive = false,
  }) : assert(slimHeight == null || (slimHeight > 0 && slimHeight <= 48));

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// ADDITIVE (phase 759): non-null → the raised unselected face at this height
  /// with a cross, for an active filter in a slim header; the tap target stays
  /// 48 dp high. `null` (default) → the chip as before.
  final double? slimHeight;

  /// ADDITIVE (phase 767): one choice of a group. Spoken as such. `false`
  /// (default) → a plain toggle.
  final bool exclusive;

  @override
  Widget build(BuildContext context) {
    final double? slim = slimHeight;
    if (slim != null) return _slim(slim);
    if (exclusive) {
      return Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: _target(),
      );
    }
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: _target(),
    );
  }

  Widget _target() => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: SizedBox(height: 48, child: Center(widthFactor: 1, child: _face())),
  );

  Widget _face() => AnimatedContainer(
    duration: const Duration(milliseconds: 160),
    curve: Curves.easeOut,
    height: 40,
    padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
    decoration: BoxDecoration(
      color: selected ? null : BrandColors.base,
      gradient: selected
          ? const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[BrandColors.accentLatte, BrandColors.accentDeep],
            )
          : null,
      borderRadius: BorderRadius.circular(20),
      boxShadow: selected
          ? VelvetShadows.extrudedButtonAccent
          : VelvetShadows.extrudedSmall,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (selected) ...<Widget>[
          const Icon(Icons.check_rounded, color: BrandColors.white, size: 16),
          const SizedBox(width: VelvetSpacing.xs + 2),
        ],
        // Spoken once, by the Semantics label above.
        Flexible(
          child: ExcludeSemantics(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VelvetText.discChipLabel.copyWith(
                color: selected ? BrandColors.white : BrandColors.text,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _slim(double height) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        height: 48,
        child: Center(
          widthFactor: 1,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: BrandColors.base,
              borderRadius: BorderRadius.circular(height / 2),
              boxShadow: VelvetShadows.extrudedSmall,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(width: 12),
                // Spoken once, by the Semantics label above.
                ExcludeSemantics(
                  child: Text(
                    label,
                    maxLines: 1,
                    style: VelvetText.discChipLabel.copyWith(
                      color: BrandColors.accentDeep,
                    ),
                  ),
                ),
                const SizedBox(width: VelvetSpacing.xs),
                const Icon(
                  Icons.close_rounded,
                  color: BrandColors.muted,
                  size: 14,
                ),
                const SizedBox(width: 10),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
