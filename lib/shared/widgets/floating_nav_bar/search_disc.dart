import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';

import 'nav_surface.dart';
import 'nav_tile.dart';

/// The raised «Пошук» disc of the client bar: a pale raised button with a mocha
/// glyph at rest, filled mocha only while search is open (the current tab is the
/// only mocha-filled thing in the bar).
class SearchDisc extends StatefulWidget {
  const SearchDisc({
    super.key,
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
  });

  static const double size = 52;

  final bool selected;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  State<SearchDisc> createState() => _SearchDiscState();
}

class _SearchDiscState extends State<SearchDisc> {
  bool _pressed = false;

  // RRect at half the side, not BoxShape.circle: blurred circle shadows
  // rasterise as squares under Impeller GLES (see the
  // `impeller_circle_shadow_guard_test.dart` header).
  static final BorderRadius _radius = BorderRadius.circular(
    SearchDisc.size / 2,
  );

  void _setPressed(bool value) => setState(() => _pressed = value);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.semanticLabel,
      selected: widget.selected,
      button: true,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: GestureDetector(
        // Default hit behaviour: only the round face takes taps, the corners
        // around it belong to the page.
        onTapDown: (_) => _setPressed(true),
        onTapCancel: () => _setPressed(false),
        onTapUp: (_) {
          _setPressed(false);
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1,
          duration: const Duration(milliseconds: 110),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: widget.selected ? 1 : 0),
            duration: NavMetrics.motion(context),
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double t, _) => _face(t),
          ),
        ),
      ),
    );
  }

  Widget _face(double t) {
    return Container(
      width: SearchDisc.size,
      height: SearchDisc.size,
      decoration: BoxDecoration(
        color: BrandColors.base,
        borderRadius: _radius,
        boxShadow: VelvetShadows.navFloating,
      ),
      child: CustomPaint(
        foregroundPainter: const NavRimPainter(radius: SearchDisc.size / 2),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Positioned.fill(
              // dim-decorative: the mocha fill fading in when search opens.
              child: Opacity(
                opacity: t,
                child: Transform.scale(
                  scale: 0.6 + 0.4 * t,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: _radius,
                      gradient: VelvetGradients.accentDiscFace,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: _radius,
                        gradient: VelvetGradients.accentDiscBevel,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            AppIcon(
              BeauticaAssetIcons.searchFilled,
              size: 24,
              color: Color.lerp(BrandColors.accentDeep, BrandColors.white, t),
            ),
          ],
        ),
      ),
    );
  }
}
