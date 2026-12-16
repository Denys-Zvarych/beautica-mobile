// Phase 663 (D9) — the setup hub's task card + group header. Ported literally
// from `docs/signup-designs/MasterOnboarding/lib/widgets/setup_hub_widgets.dart`
// (`HubTaskCard`, `HubGroupHeader`), driven by the derived [SetupHubState].
//
// Depth = state (VelvetTouch rule): raised while open, pressed INTO the
// surface (inset) once done.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/service_price_display.dart';

import '../../../domain/setup_hub.dart';

/// Task card title (ARB `setupHubTask*Title`).
String hubTaskTitle(AppLocalizations l10n, HubTask task) => switch (task) {
  HubTask.schedule => l10n.setupHubTaskScheduleTitle,
  HubTask.services => l10n.setupHubTaskServicesTitle,
  HubTask.photos => l10n.setupHubTaskPhotosTitle,
  HubTask.about => l10n.setupHubTaskAboutTitle,
};

/// Caption shown while the task is open. «Фото» names what is still missing
/// once one of its two parts is done (preview `openCaption`).
String hubTaskCaption(
  AppLocalizations l10n,
  HubTask task,
  SetupHubState state,
) => switch (task) {
  HubTask.schedule => l10n.setupHubTaskScheduleCaption,
  HubTask.services => l10n.setupHubTaskServicesCaption,
  HubTask.photos when state.hasAvatar => l10n.setupHubTaskPhotosNeedWorks,
  HubTask.photos when state.portfolioCount > 0 =>
    l10n.setupHubTaskPhotosNeedAvatar,
  HubTask.photos => l10n.setupHubTaskPhotosCaption,
  HubTask.about => l10n.setupHubTaskAboutCaption,
};

IconData _iconOf(HubTask task) => switch (task) {
  HubTask.schedule => Icons.calendar_month_outlined,
  HubTask.services => Icons.content_cut_rounded,
  HubTask.photos => Icons.photo_library_outlined,
  HubTask.about => Icons.notes_rounded,
};

/// One-line fact shown on a DONE card (D11).
String hubTaskSummary(
  AppLocalizations l10n,
  HubTask task,
  SetupHubState state,
) => switch (task) {
  HubTask.schedule => _scheduleSummary(l10n, state.scheduleSummary),
  HubTask.services => _servicesSummary(l10n, state.servicesSummary),
  HubTask.photos => l10n.setupHubSummaryPhotos(state.portfolioCount),
  HubTask.about => state.aboutSummary ?? '',
};

String _scheduleSummary(AppLocalizations l10n, ScheduleSummary? s) {
  if (s == null) return l10n.setupHubSummaryScheduleSet;
  final List<String> labels = <String>[
    l10n.weekdayShortMon,
    l10n.weekdayShortTue,
    l10n.weekdayShortWed,
    l10n.weekdayShortThu,
    l10n.weekdayShortFri,
    l10n.weekdayShortSat,
    l10n.weekdayShortSun,
  ];
  final String days = s.isRange
      ? l10n.setupHubScheduleDaysRange(
          labels[s.days.first],
          labels[s.days.last],
        )
      : s.days.map((int i) => labels[i]).join(', ');
  final int? from = s.startMinutes;
  final int? to = s.endMinutes;
  final String hours = switch (s.hours) {
    ScheduleHoursKind.explicitTimes => l10n.setupHubScheduleHoursExplicit,
    ScheduleHoursKind.mixed => l10n.setupHubScheduleHoursMixed,
    ScheduleHoursKind.uniform =>
      from == null || to == null
          ? l10n.setupHubScheduleHoursMixed
          : l10n.setupHubScheduleHoursRange(
              formatHubMinutes(from),
              formatHubMinutes(to),
            ),
  };
  return l10n.setupHubScheduleSummary(days, hours);
}

String _servicesSummary(AppLocalizations l10n, ServicesSummary? s) {
  if (s == null) return l10n.setupHubTaskServicesTitle;
  final double? floor = s.minPrice;
  return floor == null
      ? l10n.setupHubSummaryServices(s.count)
      : l10n.setupHubSummaryServicesFrom(
          s.count,
          ServicePriceDisplay.formatRange(floor, null),
        );
}

class HubTaskCard extends StatelessWidget {
  const HubTaskCard({
    super.key,
    required this.task,
    required this.state,
    required this.onTap,
  });

  final HubTask task;
  final SetupHubState state;

  /// `null` → the card is inert (optional task screens land in phase 664).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool done = state.isDone(task);
    final String title = hubTaskTitle(l10n, task);
    final String summary = done ? hubTaskSummary(l10n, task, state) : '';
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
                      child: Icon(
                        _iconOf(task),
                        size: 20,
                        color: BrandColors.accent,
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
                  done ? summary : hubTaskCaption(l10n, task, state),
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
        key: Key('hub-task-${task.name}'),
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
