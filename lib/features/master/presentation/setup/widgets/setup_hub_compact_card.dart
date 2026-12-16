// Phase 665 (D4) — the compact setup card on the master home (MAS-52).
//
// Ported literally from `docs/signup-designs/MasterOnboarding/lib/widgets/
// setup_hub_widgets.dart:532-651` (`SetupHubCompactCard`), fed by the derived
// [SetupHubState] instead of the preview's draft, with production tokens and
// ARB copy. REUSES [SetupRing] (64 dp) + [RingCenter] (`large: false`) and the
// shared [QuietAction] — nothing forked.
//
// Pure presentation: the visibility rule (D2) and the hidden flag live in
// `SetupHubHomeSlot`; this widget only draws the card it is handed.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/destructive_action.dart';

import '../../../domain/setup_hub.dart';
import 'hub_task_card.dart';
import 'setup_ring.dart';

class SetupHubCompactCard extends StatelessWidget {
  const SetupHubCompactCard({
    super.key,
    required this.state,
    required this.onOpen,
    required this.onHide,
  });

  final SetupHubState state;
  final VoidCallback onOpen;

  /// Shown only once bookable (MAS-02 items cannot be hidden).
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool ready = state.bookable;
    final HubTask? next = state.next;
    final String title = ready
        ? l10n.setupHubCardTitleReady
        : l10n.setupHubCardTitleNotReady;
    final String line = next == null
        ? l10n.setupHubCardAllDone
        : ready
        ? l10n.setupHubCardOptional(hubTaskTitle(l10n, next).toLowerCase())
        : l10n.setupHubCardNext(hubTaskTitle(l10n, next).toLowerCase());
    return NeumorphicCard(
      key: const Key('setup-hub-compact'),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            button: true,
            label: l10n.setupHubCardOpenSemantics(title, line),
            excludeSemantics: true,
            child: InkWell(
              key: const Key('setup-hub-compact-open'),
              onTap: onOpen,
              borderRadius: BorderRadius.circular(VelvetRadii.card),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  VelvetSpacing.md,
                  VelvetSpacing.md,
                  VelvetSpacing.sm,
                  VelvetSpacing.md,
                ),
                child: Row(
                  children: <Widget>[
                    SetupRing(
                      state: state,
                      size: 64,
                      center: RingCenter(state: state, large: false),
                    ),
                    const SizedBox(width: VelvetSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            style: VelvetText.cardTitle().copyWith(
                              color: ready
                                  ? BrandColors.accentDeep
                                  : BrandColors.text,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(line, style: VelvetText.body()),
                          const SizedBox(height: 2),
                          Text(
                            l10n.setupHubCardDone(
                              state.doneCount,
                              HubTask.values.length,
                            ),
                            style: VelvetText.label(),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 22,
                      color: BrandColors.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (ready)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                VelvetSpacing.sm,
                0,
                VelvetSpacing.sm,
                VelvetSpacing.xs,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: VelvetSpacing.sm),
                      child: Text(
                        l10n.setupHubCardRest,
                        style: VelvetText.label(),
                      ),
                    ),
                  ),
                  QuietAction(
                    key: const Key('setup-hub-hide'),
                    label: l10n.setupHubHide,
                    icon: Icons.visibility_off_outlined,
                    onPressed: onHide,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
