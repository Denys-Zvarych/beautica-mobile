// Phase 759 — PROMOTED from `search_filters_screen.dart`'s private
// `_LocalityTapRow` (moved, not copied) so the results header's location sheet
// can use the same row.

import 'package:flutter/material.dart';

import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/neumorphic.dart';

/// A single labelled locality tap-row: a recessed [NeumorphicInset] with a
/// leading icon, the selected value (or a placeholder), and a trailing
/// affordance — an inline clear («×») when [onClear] is non-null, else a
/// chevron. When [enabled] is false the row is non-tappable, greyed and drops the
/// trailing glyph.
class LocalityTapRow extends StatelessWidget {
  const LocalityTapRow({
    super.key,
    required this.fieldKey,
    required this.icon,
    required this.value,
    required this.placeholder,
    required this.enabled,
    required this.onTap,
    this.onClear,
    this.pillHeight,
    this.pillLabel,
    this.pillEndGap = pillGap,
    this.pillPadding = _pillPadding,
  }) : assert(
         pillHeight == null || (pillHeight > 0 && pillHeight <= _pillTarget),
       );

  final Key fieldKey;
  final IconData icon;
  final String? value;
  final String placeholder;
  final bool enabled;

  /// `null` (slim pill, phase 761): looks the same, is announced as disabled
  /// and takes no tap.
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  /// ADDITIVE (phase 759): non-null → the same well at this height, rounded
  /// like the search field, filling the given width.
  /// Both tap targets stay 48 dp high (the clear one 48 dp wide); the widget
  /// includes [pillEndGap] of free space after the pill, which the clear target
  /// uses. `null` (default) → the full-width row.
  final double? pillHeight;

  /// ADDITIVE (phase 785): what the pill is, for screen readers, where no label
  /// stands above it; the shown text is then its value. `null` (default) → the
  /// text alone.
  final String? pillLabel;

  /// ADDITIVE (phase 785): free space after the pill; 0 for the last pill of a
  /// row, which ends at the page gutter.
  final double pillEndGap;

  /// ADDITIVE (phase 785): the default is tight on purpose, «28 груд – 30 січ»
  /// fits in half of 360. A wider pill takes the insets of the search field.
  final EdgeInsets pillPadding;

  static const double pillGap = VelvetSpacing.sm;
  static const EdgeInsets _pillPadding = EdgeInsets.only(left: 9, right: 7);
  static const double _pillTarget = 48;

  static final TextStyle _placeholderStyle = VelvetText.input().copyWith(
    color: BrandColors.placeholder,
  );
  static final TextStyle _disabledStyle = VelvetText.input().copyWith(
    color: BrandColors.faint,
  );

  @override
  Widget build(BuildContext context) {
    final bool hasValue = value != null;
    final String text = value ?? placeholder;
    final TextStyle textStyle = !enabled
        ? _disabledStyle
        : (hasValue ? VelvetText.input() : _placeholderStyle);
    final Color iconColor = enabled ? BrandColors.muted : BrandColors.faint;

    final double? slim = pillHeight;
    if (slim != null) return _pill(context, slim, text, textStyle);

    final Widget row = NeumorphicInset(
      child: SizedBox(
        height: VelvetSizes.field,
        child: Row(
          children: <Widget>[
            const SizedBox(width: VelvetSpacing.md),
            Icon(icon, color: iconColor, size: 20),
            const SizedBox(width: VelvetSpacing.sm),
            Expanded(
              child: Text(
                text,
                key: fieldKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textStyle,
              ),
            ),
            _TrailingAffordance(
              enabled: enabled,
              onClear: onClear,
              clearKey: Key('${(fieldKey as ValueKey<String>).value}_clear'),
            ),
            const SizedBox(width: VelvetSpacing.md),
          ],
        ),
      ),
    );

    return Semantics(
      button: enabled,
      enabled: enabled,
      label: text,
      child: GestureDetector(
        // Swallow taps when disabled so the gated field reads as inert.
        onTap: enabled ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: row,
      ),
    );
  }

  Widget _pill(
    BuildContext context,
    double height,
    String text,
    TextStyle style,
  ) {
    final VoidCallback? clear = enabled ? onClear : null;
    final Color iconColor = enabled ? BrandColors.muted : BrandColors.faint;
    return SizedBox(
      height: _pillTarget,
      child: Stack(
        children: <Widget>[
          Semantics(
            // A named pill is its own node also when disabled (no tap action),
            // else its name merges into the row around it.
            container: pillLabel != null,
            button: enabled,
            enabled: enabled && onTap != null,
            label: pillLabel ?? text,
            value: pillLabel == null ? null : text,
            child: GestureDetector(
              onTap: enabled ? onTap : null,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: EdgeInsets.only(right: pillEndGap),
                child: Center(
                  child: NeumorphicInset(
                    animatedRing: false,
                    radius: 28,
                    child: Container(
                      height: height,
                      padding: pillPadding,
                      child: Row(
                        children: <Widget>[
                          Icon(icon, color: iconColor, size: 17),
                          const SizedBox(width: 4),
                          Expanded(
                            // Spoken once, by the Semantics label above.
                            child: ExcludeSemantics(
                              child: Text(
                                text,
                                key: fieldKey,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: VelvetText.inputSlim.copyWith(
                                  color: style.color,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          if (enabled)
                            Icon(
                              clear == null
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.close_rounded,
                              color: BrandColors.muted,
                              size: 16,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (clear != null)
            Positioned(
              right: 0,
              top: 0,
              width: _pillTarget,
              height: _pillTarget,
              child: Semantics(
                button: true,
                label: MaterialLocalizations.of(context).deleteButtonTooltip,
                child: GestureDetector(
                  key: Key('${(fieldKey as ValueKey<String>).value}_clear'),
                  behavior: HitTestBehavior.opaque,
                  onTap: clear,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The trailing glyph of a [LocalityTapRow]: a tappable clear («×») when a
/// value is set ([onClear] non-null), a chevron when enabled-but-empty, and
/// nothing when the row is disabled.
class _TrailingAffordance extends StatelessWidget {
  const _TrailingAffordance({
    required this.enabled,
    required this.onClear,
    required this.clearKey,
  });

  final bool enabled;
  final VoidCallback? onClear;
  final Key clearKey;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    final VoidCallback? clear = onClear;
    if (clear != null) {
      return Semantics(
        button: true,
        label: MaterialLocalizations.of(context).deleteButtonTooltip,
        child: GestureDetector(
          key: clearKey,
          onTap: clear,
          behavior: HitTestBehavior.opaque,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Icon(
              Icons.close_rounded,
              color: BrandColors.muted,
              size: 20,
            ),
          ),
        ),
      );
    }
    return const Icon(
      Icons.keyboard_arrow_down_rounded,
      color: BrandColors.textSecondary,
      size: 24,
    );
  }
}
