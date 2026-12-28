import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';

/// Overlay count pill (promoted from the bookings filter button's private
/// `_CountBadge`, Phase 24.7). Excluded from semantics — callers announce the
/// count in their own semantics label.
///
/// Defaults reproduce the filter button exactly: mocha fill, no cap, and the
/// `master-bookings-filter-badge` key. `count <= 0` renders nothing.
class CountBadge extends StatelessWidget {
  // ignore: use_key_in_widget_constructors — `key` is routed to the pill, see _badgeKey.
  const CountBadge({required this.count, this.color, this.maxCount, Key? key})
    : _badgeKey = key ?? const Key('master-bookings-filter-badge'),
      _dot = false;

  /// 2026-10-30 — additive numberless variant: a [dotSize] mocha dot with the
  /// same `base`-coloured ring as the pill, for a "something to do here" hint
  /// (the master nav's setup dots). Never red — red stays the «Архів»
  /// pending-actions count. Excluded from semantics like the pill; the host
  /// announces the hint itself.
  // ignore: use_key_in_widget_constructors — `key` is routed to the dot, see _badgeKey.
  const CountBadge.dot({this.color, Key? key})
    : count = 1,
      maxCount = null,
      _badgeKey = key ?? const Key('count-badge-dot'),
      _dot = true;

  /// Outer diameter of [CountBadge.dot], ring included (5 dp fill inside a
  /// 1.5 dp ring each side).
  static const double dotSize = 8;

  final bool _dot;

  /// Keyed on the pill itself (not on this widget) so the key is absent from
  /// the tree when the badge is hidden, exactly as before the promotion.
  final Key _badgeKey;

  final int count;

  /// Fill colour; defaults to [BrandColors.accentDeep].
  final Color? color;

  /// When non-null, a count above this renders `<maxCount>+`.
  final int? maxCount;

  // Mocha, not the design's camel dot — see `VelvetText.filterBadge` for the
  // contrast reason (a dot carries no digit). Const so the default pill
  // allocates no decoration per build.
  static const BorderSide _ring = BorderSide(
    color: BrandColors.base,
    width: 1.5,
  );
  static const BoxDecoration _defaultDecoration = BoxDecoration(
    color: BrandColors.accentDeep,
    borderRadius: BorderRadius.all(Radius.circular(VelvetRadii.pill)),
    border: Border(top: _ring, right: _ring, bottom: _ring, left: _ring),
  );

  @override
  Widget build(BuildContext context) {
    if (_dot) {
      return ExcludeSemantics(
        child: Container(
          key: _badgeKey,
          width: dotSize,
          height: dotSize,
          decoration: color == null
              ? _defaultDecoration
              : _defaultDecoration.copyWith(color: color),
        ),
      );
    }
    if (count <= 0) return const SizedBox.shrink();
    final int? cap = maxCount;
    final String label = (cap != null && count > cap) ? '$cap+' : '$count';
    return ExcludeSemantics(
      child: Container(
        key: _badgeKey,
        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.xs),
        decoration: color == null
            ? _defaultDecoration
            : _defaultDecoration.copyWith(color: color),
        child: Text(label, style: VelvetText.filterBadge),
      ),
    );
  }
}

/// Anchors a [CountBadge] to the top-right corner of [child]. Hidden at 0.
///
/// [dot] (2026-10-30, additive, default `false`) swaps the count pill for a
/// [CountBadge.dot], shown whenever `dot` is true regardless of [count].
class CountBadgeAnchor extends StatelessWidget {
  const CountBadgeAnchor({
    required this.child,
    required this.count,
    this.badgeColor,
    this.maxCount,
    this.badgeKey,
    this.dot = false,
    this.growRight = false,
    super.key,
  });

  /// Dot overlap past the child's top-right corner — tucked onto a 22 dp icon's
  /// corner rather than floating off it like the larger pill.
  static const double _dotInset = -1;

  final Widget child;
  final int count;
  final Color? badgeColor;
  final int? maxCount;
  final Key? badgeKey;
  final bool dot;

  /// Phase 752 — a count pill that keeps its LEFT edge and widens to the right
  /// (bottom-nav tiles), so `99+` does not cover a 22 dp icon. One digit lands
  /// exactly where the default right-anchored pill does.
  final bool growRight;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        child,
        if (dot)
          Positioned(
            top: _dotInset,
            right: _dotInset,
            child: CountBadge.dot(key: badgeKey, color: badgeColor),
          )
        else if (count > 0)
          Positioned(
            top: -4,
            right: growRight ? null : -4,
            left: growRight ? (count > 9 ? 11 : 8) : null,
            child: CountBadge(
              key: badgeKey,
              count: count,
              color: badgeColor,
              maxCount: maxCount,
            ),
          ),
      ],
    );
  }
}
