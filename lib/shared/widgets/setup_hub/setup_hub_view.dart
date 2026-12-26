// Phase 668 — the role-neutral input of the shared setup-hub widgets
// (`SetupRing`, `HubTaskCard`). A feature (master hub, salon hub) maps its own
// state into these plain values; the shared widgets never see a feature type.

import 'package:flutter/widgets.dart';

/// One arc of the setup ring.
@immutable
final class SetupRingSegment {
  const SetupRingSegment({required this.required, required this.fill});

  /// Required tasks draw heavier, with the mocha gradient.
  final bool required;

  /// 0, 0.5 or 1.
  final double fill;
}

/// One task card of the setup hub.
@immutable
final class HubTaskView {
  const HubTaskView({
    required this.id,
    required this.required,
    required this.title,
    required this.summary,
    required this.icon,
    required this.fill,
  });

  /// Stable id; the card key is `hub-task-<id>`.
  final String id;
  final bool required;
  final String title;

  /// Caption under the title: the open-state caption while the task is open,
  /// the one-line fact once it is done.
  final String summary;

  /// Leading glyph of an open card, built by the feature.
  final Widget icon;

  /// 0, 0.5 or 1. Only `1` renders the done card (check + inset).
  final double fill;

  bool get done => fill >= 1;
}
