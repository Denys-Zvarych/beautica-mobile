// Phase 663 (D9) — the setup hub's task card + group header, promoted to
// `shared/` in phase 668. Ported literally from
// `docs/signup-designs/MasterOnboarding/lib/widgets/setup_hub_widgets.dart`
// (`HubTaskCard`, `HubGroupHeader`), driven by a role-neutral [HubTaskView].
//
// Depth = state (VelvetTouch rule): raised while open, pressed INTO the
// surface (inset) once done.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

import 'setup_hub_view.dart';

class HubTaskCard extends StatelessWidget {
  const HubTaskCard({super.key, required this.task, required this.onTap});

  final HubTaskView task;

  /// `null` → the card is inert (optional task screens land in phase 664).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool done = task.done;
    final String title = task.title;
    final String summary = done ? task.summary : '';
    // Phase 666 (user 2026-12-16): height 60 = 10 + 40 well + 10, so four
    // cards and the ring fit a 360x690 phone. Text sizes unchanged (§ 9).
    final Widget content = Padding(
      padding: const EdgeInsets.fromLTRB(
        VelvetSpacing.md,
        VelvetSpacing.sm + 2,
        VelvetSpacing.sm,
        VelvetSpacing.sm + 2,
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 40,
            height: 40,
            child: done
                ? const DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          BrandColors.accentLatte,
                          BrandColors.accentDeep,
                        ],
                      ),
                      boxShadow: VelvetShadows.extrudedSmall,
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 20,
                      color: BrandColors.white,
                    ),
                  )
                : NeumorphicInset(
                    radius: 20,
                    child: Center(
                      child: IconTheme(
                        data: const IconThemeData(
                          size: 20,
                          color: BrandColors.accent,
                        ),
                        child: task.icon,
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: VelvetSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: VelvetText.cardTitle()),
                const SizedBox(height: 1),
                Text(
                  task.summary,
                  style: done
                      ? VelvetText.bodyStrong().copyWith(
                          color: BrandColors.accentDeep,
                        )
                      : VelvetText.body(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: VelvetSpacing.xs),
          Icon(
            done ? Icons.edit_outlined : Icons.chevron_right_rounded,
            size: done ? 18 : 22,
            color: BrandColors.muted,
          ),
          const SizedBox(width: VelvetSpacing.xs),
        ],
      ),
    );
    return Semantics(
      button: true,
      label: done
          ? l10n.setupHubTaskSemanticsDone(title, summary)
          : l10n.setupHubTaskSemanticsOpen(title),
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('hub-task-${task.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 260),
          child: done
              ? NeumorphicInset(
                  key: const ValueKey<bool>(true),
                  radius: VelvetRadii.card,
                  child: content,
                )
              : NeumorphicCard(
                  key: const ValueKey<bool>(false),
                  padding: EdgeInsets.zero,
                  shadows: VelvetShadows.extrudedSmall,
                  child: content,
                ),
        ),
      ),
    );
  }
}

/// Group heading over the task cards: name + a plain fact on the right.
class HubGroupHeader extends StatelessWidget {
  const HubGroupHeader({super.key, required this.title, required this.note});

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: VelvetSpacing.xs,
        bottom: VelvetSpacing.sm + 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(child: Text(title, style: VelvetText.sectionLabel())),
          Text(note, style: VelvetText.label()),
        ],
      ),
    );
  }
}
