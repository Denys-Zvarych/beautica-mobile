import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';

/// A base-tone gradient that eats the clipped edge of a scroll viewport.
///
/// Must sit in a [Stack]. [alignment] picks the edge: `topCenter` /
/// `bottomCenter` span the full width (vertical lists), `centerLeft` /
/// `centerRight` span the full height (horizontal rows). [extent] is the fade
/// depth in dp.
class EdgeFade extends StatelessWidget {
  const EdgeFade({
    super.key,
    required this.alignment,
    required this.visible,
    this.extent = 28,
  });

  final Alignment alignment;
  final bool visible;
  final double extent;

  @override
  Widget build(BuildContext context) {
    final bool horizontal =
        alignment == Alignment.centerLeft || alignment == Alignment.centerRight;
    final bool start =
        alignment == Alignment.topCenter || alignment == Alignment.centerLeft;
    final Alignment begin = horizontal
        ? (start ? Alignment.centerLeft : Alignment.centerRight)
        : (start ? Alignment.topCenter : Alignment.bottomCenter);
    final Alignment end = horizontal
        ? (start ? Alignment.centerRight : Alignment.centerLeft)
        : (start ? Alignment.bottomCenter : Alignment.topCenter);
    return Positioned(
      top: horizontal || start ? 0 : null,
      bottom: horizontal || !start ? 0 : null,
      left: horizontal ? (start ? 0 : null) : 0,
      right: horizontal ? (start ? null : 0) : 0,
      width: horizontal ? extent : null,
      child: IgnorePointer(
        // dim-decorative: scroll-overflow edge hint; 0/1
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: Container(
            height: horizontal ? null : extent,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: begin,
                end: end,
                colors: <Color>[
                  BrandColors.base,
                  BrandColors.base.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
