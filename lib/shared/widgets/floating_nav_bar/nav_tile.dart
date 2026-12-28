import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/shared/widgets/count_badge.dart';

/// One destination of a [FloatingNavBar]: either a Material glyph pair or an
/// SVG asset pair (the SVG wins when given).
@immutable
class FloatingNavItem {
  const FloatingNavItem({
    required this.label,
    this.icon,
    this.activeIcon,
    this.svgIcon,
    this.svgActiveIcon,
    this.badgeCount = 0,
    this.badgeKey,
    this.setupDotKey,
    this.semanticsHint,
  });

  final String label;
  final IconData? icon;
  final IconData? activeIcon;
  final String? svgIcon;
  final String? svgActiveIcon;

  /// Red pending-actions count; `0` = no badge.
  final int badgeCount;
  final Key? badgeKey;

  /// Non-null = show the «setup is not finished» dot under this key (ignored
  /// while a [badgeCount] badge is shown).
  final Key? setupDotKey;

  /// Spoken after the label: the pending count or the setup step.
  final String? semanticsHint;

  FloatingNavItem copyWith({
    int? badgeCount,
    Key? setupDotKey,
    String? semanticsHint,
  }) => FloatingNavItem(
    label: label,
    icon: icon,
    activeIcon: activeIcon,
    svgIcon: svgIcon,
    svgActiveIcon: svgActiveIcon,
    badgeCount: badgeCount ?? this.badgeCount,
    badgeKey: badgeKey,
    setupDotKey: setupDotKey ?? this.setupDotKey,
    semanticsHint: semanticsHint ?? this.semanticsHint,
  );
}

/// Geometry shared by every tile and by the bar that lays them out.
abstract final class NavMetrics {
  static const double iconSize = 22;
  static const double iconBox = 32;
  static const double capsuleWidth = 48;
  static const double topPad = 6;
  static const double iconGap = 3;
  static const double bottomPad = 5;

  /// Two label lines: 10 sp at line height 1.1.
  static const double labelBox = 22;

  /// 68 dp at text scale 1.0; grows with the label. The extra 4 dp keep the
  /// second label line clear of the rounded corners.
  static double barHeight(double textScale) =>
      topPad + iconBox + iconGap + labelBox * textScale + bottomPad;

  static Duration motion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 220);
}

/// Label under an icon. The selected one is heavier and darker, so the tab
/// also reads without colour.
class NavLabel extends StatelessWidget {
  const NavLabel({
    super.key,
    required this.label,
    required this.selected,
    required this.color,
    required this.textScale,
  });

  final String label;
  final bool selected;
  final Color color;
  final double textScale;

  /// «BEAUTY PASSPORT» always breaks between its two words.
  static String lines(String label) => label.replaceAll(' ', '\n');

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: NavMetrics.labelBox * textScale,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            lines(label),
            softWrap: false,
            textAlign: TextAlign.center,
            textScaler: TextScaler.linear(textScale),
            style: VelvetText.navTabLabel.copyWith(
              color: color,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// One tab. It never changes its own box: selecting only animates paint
/// inside it, so neither the tile nor the bar can shift.
class NavTile extends StatefulWidget {
  const NavTile({
    super.key,
    required this.item,
    required this.selected,
    required this.textScale,
    required this.onTap,
    this.growOnMount = false,
  });

  final FloatingNavItem item;
  final bool selected;
  final double textScale;

  /// `null` = inert (the master bar's current tab).
  final VoidCallback? onTap;

  /// Grow the capsule in when the tile mounts already selected.
  final bool growOnMount;

  @override
  State<NavTile> createState() => _NavTileState();
}

class _NavTileState extends State<NavTile> {
  bool _pressed = false;

  void _setPressed(bool value) => setState(() => _pressed = value);

  @override
  Widget build(BuildContext context) {
    final FloatingNavItem item = widget.item;
    final VoidCallback? onTap = widget.onTap;
    return Semantics(
      label: item.label,
      hint: item.semanticsHint,
      selected: widget.selected,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: onTap == null ? null : (_) => _setPressed(true),
        onTapCancel: onTap == null ? null : () => _setPressed(false),
        onTapUp: onTap == null
            ? null
            : (_) {
                _setPressed(false);
                onTap();
              },
        child: AnimatedScale(
          scale: _pressed ? 0.92 : 1,
          duration: const Duration(milliseconds: 110),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(
              begin: widget.growOnMount ? 0 : null,
              end: widget.selected ? 1 : 0,
            ),
            duration: NavMetrics.motion(context),
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double t, _) => _face(t),
          ),
        ),
      ),
    );
  }

  Widget _face(double t) {
    return Padding(
      padding: const EdgeInsets.only(
        top: NavMetrics.topPad,
        bottom: NavMetrics.bottomPad,
      ),
      child: Column(
        children: <Widget>[
          Container(
            height: NavMetrics.iconBox,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: <Widget>[
                if (t > 0)
                  SizedBox(
                    width: NavMetrics.capsuleWidth,
                    height: NavMetrics.iconBox,
                    child: _capsule(t),
                  ),
                _icon(
                  Color.lerp(BrandColors.textSecondary, BrandColors.white, t)!,
                ),
              ],
            ),
          ),
          const SizedBox(height: NavMetrics.iconGap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: NavLabel(
              label: widget.item.label,
              selected: widget.selected,
              color: Color.lerp(
                BrandColors.textSecondary,
                BrandColors.text,
                t,
              )!,
              textScale: widget.textScale,
            ),
          ),
        ],
      ),
    );
  }

  /// Grows from the middle of the tile while fading in.
  Widget _capsule(double t) {
    // dim-decorative: the selection capsule fading in behind the icon.
    return Opacity(
      opacity: t,
      child: Transform.scale(
        scaleX: 0.55 + 0.45 * t,
        scaleY: 0.85 + 0.15 * t,
        child: const _AccentCapsule(),
      ),
    );
  }

  Widget _icon(Color color) {
    final FloatingNavItem item = widget.item;
    final bool on = widget.selected;
    final String? svg = item.svgIcon;
    final Widget glyph = svg != null
        ? AppIcon(
            on ? (item.svgActiveIcon ?? svg) : svg,
            size: NavMetrics.iconSize,
            color: color,
          )
        : Icon(
            (on ? item.activeIcon : item.icon) ?? Icons.circle,
            size: NavMetrics.iconSize,
            color: color,
          );
    if (item.badgeCount > 0) {
      return CountBadgeAnchor(
        count: item.badgeCount,
        badgeColor: BrandColors.notificationBadge,
        maxCount: 99,
        badgeKey: item.badgeKey,
        growRight: true,
        child: glyph,
      );
    }
    if (item.setupDotKey != null) {
      // The mocha dot would vanish on a mocha fill, so it turns camel there.
      return CountBadgeAnchor(
        count: 0,
        dot: true,
        badgeColor: on ? BrandColors.accent : null,
        badgeKey: item.setupDotKey,
        child: glyph,
      );
    }
    return glyph;
  }
}

/// Camel to mocha fill with the promoted disc bevel: the same material as the
/// app's round accent buttons.
class _AccentCapsule extends StatelessWidget {
  const _AccentCapsule();

  @override
  Widget build(BuildContext context) {
    const BorderRadius radius = BorderRadius.all(
      Radius.circular(NavMetrics.iconBox / 2),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: VelvetGradients.accentDiscFace,
        boxShadow: VelvetShadows.navAccent,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: VelvetGradients.accentDiscBevel,
        ),
      ),
    );
  }
}
