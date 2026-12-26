// Phase 668 (D3) — master hub state → the role-neutral views the shared setup
// widgets render. The master copy (task titles, captions, done summaries) and
// icons live here; the widgets in `lib/shared/widgets/setup_hub/` know none of
// it. Moved verbatim from the former `widgets/hub_task_card.dart`.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_summaries.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';

import '../../domain/setup_hub.dart';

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
  HubTask.schedule => hubScheduleSummaryLine(l10n, state.scheduleSummary),
  HubTask.services => hubServicesSummaryLine(l10n, state.servicesSummary),
  HubTask.photos => l10n.setupHubSummaryPhotos(state.portfolioCount),
  HubTask.about => state.aboutSummary ?? '',
};

/// The four master task cards, in [HubTask] order.
List<HubTaskView> masterHubTaskViews(
  SetupHubState state,
  AppLocalizations l10n,
) => <HubTaskView>[
  for (final HubTask t in HubTask.values)
    HubTaskView(
      id: t.name,
      required: t.isRequired,
      title: hubTaskTitle(l10n, t),
      summary:
          state.isDone(t) ||
              (t == HubTask.about && (state.aboutSummary ?? '').isNotEmpty)
          ? hubTaskSummary(l10n, t, state)
          : hubTaskCaption(l10n, t, state),
      icon: Icon(_iconOf(t)),
      fill: state.fill(t),
    ),
];

/// The four ring arcs, in [HubTask] order; «Фото» can be half (MAS-49).
List<SetupRingSegment> masterRingSegments(SetupHubState state) =>
    <SetupRingSegment>[
      for (final HubTask t in HubTask.values)
        SetupRingSegment(required: t.isRequired, fill: state.fill(t)),
    ];
