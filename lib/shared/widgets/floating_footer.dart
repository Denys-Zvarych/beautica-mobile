import 'package:flutter/material.dart';

import '../../core/theme/velvet_geometry.dart';

/// A [footer] (main button) floating over the page content (phase 784).
///
/// [child] runs to the bottom of the space, behind the footer, and gets the
/// footer's height plus the bottom inset as `MediaQuery.paddingOf.bottom`: a
/// scroll view with an explicit padding ends with a `BottomInsetSpacer`. Only
/// what the footer itself draws takes taps.
///
/// Sits inside the page's own [Scaffold], which takes the keyboard away first,
/// so the footer stands above it.
class FloatingFooter extends StatelessWidget {
  const FloatingFooter({super.key, required this.footer, required this.child});

  final Widget footer;
  final Widget child;

  /// `scrollPadding` of a text field under a [FloatingFooter], so that typing
  /// scrolls it above the footer. Read in the field's own `build`.
  static EdgeInsets fieldScrollPadding(BuildContext context) =>
      const EdgeInsets.all(VelvetSpacing.lg) +
      EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom);

  @override
  Widget build(BuildContext context) => Scaffold(
    primary: false,
    backgroundColor: Colors.transparent,
    extendBody: true,
    // A Scaffold body is loose: a short scroll view would stop above the
    // bottom.
    body: SizedBox.expand(child: child),
    bottomNavigationBar: SafeArea(top: false, child: footer),
  );
}
