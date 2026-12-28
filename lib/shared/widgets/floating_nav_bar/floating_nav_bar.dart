import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';

import 'nav_surface.dart';
import 'nav_tile.dart';
import 'search_disc.dart';

export 'nav_tile.dart' show FloatingNavItem, NavMetrics;

/// Wraps one tile so a per-tile provider watch rebuilds only that tile.
typedef NavTileWrapper =
    Widget Function(
      int index,
      FloatingNavItem item,
      Widget Function(FloatingNavItem item) tile,
    );

/// The floating bottom bar of every role (phase 752).
///
/// Only the pill and the disc paint and take taps: no backdrop, no fade, no
/// coloured strip. With `Scaffold.extendBody: true` the page shows and stays
/// tappable above, beside and below the pill.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.tapFor,
    required this.tileKeyFor,
    this.discIndex,
    this.discKey,
    this.wrapTile,
    this.growOnMount = false,
  });

  final List<FloatingNavItem> items;
  final int currentIndex;

  /// The tap handler of tile [index]; `null` = inert.
  final VoidCallback? Function(int index) tapFor;
  final Key Function(int index) tileKeyFor;

  /// Tab drawn as the raised centre disc; `null` = equal tiles only.
  final int? discIndex;
  final Key? discKey;

  final NavTileWrapper? wrapTile;

  /// The selected capsule grows in when the bar mounts (the master bar: every
  /// tab builds a new bar).
  final bool growOnMount;

  /// Pages use a 24 dp gutter. The pill is 8 dp narrower on each side, so cards
  /// stay visible past both of its ends. Narrow phones keep the width.
  static const double _wideSideMargin = VelvetSpacing.lg + VelvetSpacing.sm;
  static const double _narrowSideMargin = VelvetSpacing.md;
  static const double _narrowScreen = 360;
  static const double _narrowPill = 296;

  static const double _discSlot = SearchDisc.size + 4;
  static const double _radiusValue = 28;
  static const BorderRadius _radius = BorderRadius.all(
    Radius.circular(_radiusValue),
  );

  /// 16 dp above the screen edge, or 8 dp above the system buttons.
  static double bottomGap(double systemInset) =>
      math.max(VelvetSpacing.md, systemInset + VelvetSpacing.sm);

  /// One scale for all labels of the bar: the system scale up to 1.3, or less
  /// when the longest word would not fit its tile. Mixed sizes look broken.
  double _labelScale(BuildContext context, double tileWidth) {
    final double wanted = MediaQuery.textScalerOf(
      context,
    ).scale(1).clamp(1.0, 1.3);
    final TextStyle style = VelvetText.navTabLabel.copyWith(
      fontWeight: FontWeight.w800,
    );
    double widest = 0;
    for (int i = 0; i < items.length; i++) {
      if (i == discIndex) continue;
      final TextPainter painter = TextPainter(
        text: TextSpan(text: NavLabel.lines(items[i].label), style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return math.min(wanted, (tileWidth - 6) / widest).clamp(0.8, 1.3);
  }

  Widget _tile(int i, double scale) {
    Widget build(FloatingNavItem item) => NavTile(
      key: tileKeyFor(i),
      item: item,
      selected: i == currentIndex,
      textScale: scale,
      onTap: tapFor(i),
      growOnMount: growOnMount,
    );
    final NavTileWrapper? wrap = wrapTile;
    return Expanded(
      child: wrap == null ? build(items[i]) : wrap(i, items[i], build),
    );
  }

  @override
  Widget build(BuildContext context) {
    // `paddingOf` only: `MediaQuery.of` would rebuild the bar on every
    // keyboard frame.
    final EdgeInsets system = MediaQuery.paddingOf(context);
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double side = constraints.maxWidth < _narrowScreen
              ? _narrowSideMargin
              : _wideSideMargin;
          final double left = side + system.left;
          final double right = side + system.right;
          final double pillWidth = constraints.maxWidth - left - right;
          final double innerPad = pillWidth < _narrowPill
              ? VelvetSpacing.xs
              : VelvetSpacing.sm;
          final bool hasDisc = discIndex != null;
          final double tileWidth = hasDisc
              ? (pillWidth - 2 * innerPad - _discSlot) / (items.length - 1)
              : (pillWidth - 2 * innerPad) / items.length;
          final double scale = _labelScale(context, tileWidth);
          final double height = NavMetrics.barHeight(math.max(1, scale));

          final Widget pill = Container(
            height: height,
            decoration: BoxDecoration(
              color: BrandColors.base,
              borderRadius: _radius,
              boxShadow: VelvetShadows.navFloating,
            ),
            // Clips hits as well as paint: the cut corners belong to the page.
            child: ClipRRect(
              clipper: const _PillClipper(_radius),
              child: CustomPaint(
                painter: const NavRimPainter(radius: _radiusValue),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: innerPad),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (int i = 0; i < items.length; i++)
                        if (i == discIndex)
                          _discSeat(scale)
                        else
                          _tile(i, scale),
                    ],
                  ),
                ),
              ),
            ),
          );

          return Padding(
            padding: EdgeInsets.fromLTRB(
              left,
              0,
              right,
              bottomGap(system.bottom),
            ),
            child: !hasDisc
                ? pill
                : SizedBox(
                    // The Stack would otherwise shrink to the disc.
                    width: double.infinity,
                    height: height + SearchDisc.size / 2,
                    child: Stack(
                      alignment: Alignment.topCenter,
                      children: <Widget>[
                        Positioned(left: 0, right: 0, bottom: 0, child: pill),
                        SearchDisc(
                          key: discKey,
                          selected: currentIndex == discIndex,
                          semanticLabel: items[discIndex!].label,
                          onTap: tapFor(discIndex!) ?? () {},
                        ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }

  /// The place under the disc. Its caption appears when search is open, on the
  /// same baseline as the other labels, and it widens the tap area.
  Widget _discSeat(double scale) => ExcludeSemantics(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tapFor(discIndex!),
      child: Container(
        width: _discSlot,
        alignment: Alignment.bottomCenter,
        padding: const EdgeInsets.only(bottom: NavMetrics.bottomPad),
        child: currentIndex == discIndex
            ? NavLabel(
                label: items[discIndex!].label,
                selected: true,
                color: BrandColors.text,
                textScale: scale,
              )
            : null,
      ),
    ),
  );
}

/// `ClipRRect.borderRadius` clips paint only; hits are clipped only through a
/// custom clipper.
class _PillClipper extends CustomClipper<RRect> {
  const _PillClipper(this.radius);

  final BorderRadius radius;

  @override
  RRect getClip(Size size) => radius.toRRect(Offset.zero & size);

  @override
  bool shouldReclip(_PillClipper old) => old.radius != radius;
}
