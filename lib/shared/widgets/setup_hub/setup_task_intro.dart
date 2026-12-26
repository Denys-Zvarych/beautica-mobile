// Phase 663 (D4 / D9) — headline + lead block rendered under the top bar of a
// REUSED production screen when the setup hub opened it (`?from=setup`).
// Today only `ServiceSetupScreen` takes it («Що ви пропонуєте?»).

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';

class SetupTaskIntro extends StatelessWidget {
  const SetupTaskIntro({super.key, required this.title, required this.lead});

  final String title;
  final String lead;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        VelvetSpacing.md,
        VelvetSpacing.lg,
        VelvetSpacing.md,
      ),
      child: Column(
        key: const Key('setup-task-intro'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(title, style: VelvetText.subheadingWizard15),
          const SizedBox(height: VelvetSpacing.sm),
          Text(lead, style: VelvetText.body()),
        ],
      ),
    );
  }
}
