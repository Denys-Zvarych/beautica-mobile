// Phase 752 — the visual changes to the three bottom bars, shared by the client,
// salon and master bars: the selected tab's «Капсула» and the pill's lit edge.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';

/// A tab icon that, when [selected], turns cream on a mocha gradient capsule.
///
/// The capsule takes NO layout space: this widget is exactly as large as the
/// icon, so selecting a tab moves no icon and no label.
class NavSelectionCapsule extends StatelessWidget {
  const NavSelectionCapsule({
    super.key,
    required this.selected,
    required this.icon,
    this.growOnMount = false,
  });

  final bool selected;

  /// Builds the 22 dp glyph in the given colour.
  final Widget Function(Color color) icon;

  /// Grow the capsule in when the widget mounts already selected.
  final bool growOnMount;

  /// How far the 48 x 28 capsule reaches past the 22 dp icon on each side.
  static const double _sideBleed = 13;
  static const double _topBleed = 3;

  static const Key capsuleKey = Key('nav-selection-capsule');

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: growOnMount ? 0 : null,
        end: selected ? 1 : 0,
      ),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double t, _) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          if (t > 0)
            Positioned(
              key: capsuleKey,
              left: -_sideBleed,
              right: -_sideBleed,
              top: -_topBleed,
              bottom: -_topBleed,
              child: _capsule(t),
            ),
          icon(Color.lerp(BrandColors.muted, BrandColors.white, t)!),
        ],
      ),
    );
  }

  /// Grows from the middle of the tile while fading in.
  Widget _capsule(double t) {
    const BorderRadius radius = BorderRadius.all(Radius.circular(14));
    // dim-decorative: the selection capsule fading in behind the icon.
    return Opacity(
      opacity: t,
      child: Transform.scale(
        scaleX: 0.55 + 0.45 * t,
        scaleY: 0.85 + 0.15 * t,
        child: DecoratedBox(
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
        ),
      ),
    );
  }
}

/// Clips a bar's pill AND its hit test, so a tap in a cut-off corner reaches
/// the page behind. Paints nothing differently from a plain [ClipRRect].
class NavPillClipper extends CustomClipper<RRect> {
  const NavPillClipper();

  @override
  RRect getClip(Size size) =>
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(28));

  @override
  bool shouldReclip(NavPillClipper oldClipper) => false;
}

/// The pill's lit edge (phase 752), drawn INSIDE the shape so no size or
/// margin changes: cream at the top left, fading to a faint camel at the bottom
/// right.
class NavRimPainter extends CustomPainter {
  const NavRimPainter({required this.radius, this.width = 1.5});

  final double radius;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = (Offset.zero & size).deflate(width / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius - width / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            BrandColors.shadowLightStrong,
            BrandColors.shadowLightStrong.withValues(alpha: 0.75),
            BrandColors.shadowDarkCard.withValues(alpha: 0.6),
          ],
          stops: const <double>[0, 0.6, 1],
        ).createShader(rect),
    );
  }

  /// Paint only: a painter claims its whole rectangle by default, which would
  /// steal taps in the cut corners from the page.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(NavRimPainter old) =>
      old.radius != radius || old.width != width;
}
