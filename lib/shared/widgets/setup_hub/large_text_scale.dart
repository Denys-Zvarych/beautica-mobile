// Device pass 2026-12-17 (R3/R4/R5): ONE text-scale threshold for the setup
// hub family. `SetupHubBody` scrolls above it, the salon team rows stack on two
// lines above it and the hub top bar reserves room for «Пізніше» above it.
// At TextScaler 1.0 (and up to ~1.1) every consumer keeps its current layout.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/velvet_text.dart';

/// True when the ambient text scale makes the 16 sp body text taller than
/// 18 sp (about 1.13x and up).
bool isLargeTextScale(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 18;

/// Width reserved for the hub's «Пізніше» `TextButton` at [scaler]: the link
/// label scaled plus the button's horizontal padding, never below 48 dp.
double setupHubLaterWidthFor(TextScaler scaler) {
  final double w = scaler.scale(64) + 24;
  return w < 48 ? 48 : w;
}

/// The hub top-bar title at large text: one ellipsised line that stops before
/// the trailing «Пізніше» button. `null` at normal text so the bar keeps its
/// byte-identical tree; pass the result to `VelvetTopBar.titleWidget`.
Widget? setupHubLargeTextTitle(
  BuildContext context,
  String title, {
  required bool hasTrailing,
}) {
  if (!hasTrailing || !isLargeTextScale(context)) return null;
  final double reserved = setupHubLaterWidthFor(
    MediaQuery.textScalerOf(context),
  );
  return Padding(
    padding: EdgeInsets.only(right: reserved),
    child: Text(
      title,
      style: VelvetText.pageTitle,
      textAlign: TextAlign.center,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
