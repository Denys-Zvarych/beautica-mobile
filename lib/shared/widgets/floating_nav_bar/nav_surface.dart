import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';

/// The light half of the neumorphic pair of a surface floating over content
/// (the dark half is [VelvetShadows.navFloating]): a lit edge drawn INSIDE the
/// shape, cream at the top left, fading to a faint camel at the bottom right.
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
