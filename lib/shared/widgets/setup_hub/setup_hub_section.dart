// Phase 674 — the «Фото» task's bounded section card, PROMOTED from the salon
// photos screen (`_PhotoSection`) so the salon «Про салон» page's owner section
// reuses it (REUSE-FIRST). `where` became optional; every existing caller
// passes it and renders as before.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';

/// One clearly bounded group: raised card, icon + title, and one «де це
/// видно» line. Two of these make the page's split obvious.
class SetupHubSection extends StatelessWidget {
  const SetupHubSection({
    super.key,
    required this.icon,
    required this.title,
    this.where,
    required this.children,
  });

  final IconData icon;
  final String title;

  /// The «де це видно» line; `null` omits it (phase 674).
  final String? where;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return NeumorphicCard(
      padding: const EdgeInsets.all(VelvetSpacing.sm + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 20, color: BrandColors.accentDeep),
              const SizedBox(width: VelvetSpacing.sm),
              Expanded(child: Text(title, style: VelvetText.subheading())),
            ],
          ),
          if (where case final String line) ...<Widget>[
            const SizedBox(height: VelvetSpacing.xs),
            Row(
              children: <Widget>[
                const Icon(
                  Icons.visibility_outlined,
                  size: 14,
                  color: BrandColors.muted,
                ),
                const SizedBox(width: VelvetSpacing.xs + 2),
                Expanded(child: Text(line, style: VelvetText.body())),
              ],
            ),
          ],
          const SizedBox(height: VelvetSpacing.sm + 2),
          ...children,
        ],
      ),
    );
  }
}
