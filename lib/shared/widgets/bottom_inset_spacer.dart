import 'package:flutter/material.dart';

/// The last child of a scrolling page whose body extends under a bottom bar
/// (`extendBody` in the client and salon shells and on the master tab screens,
/// where the page shows around the floating pill): as tall as the inherited
/// bottom padding,
/// so the content above it scrolls fully clear. Zero where nothing overlaps.
///
/// Reads [MediaQuery] on its own context, so a padding change rebuilds only
/// this box, not the page around it.
class BottomInsetSpacer extends StatelessWidget {
  const BottomInsetSpacer({super.key});

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: MediaQuery.paddingOf(context).bottom);
}
