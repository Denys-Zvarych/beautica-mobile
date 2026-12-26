// Phase 669 (D5) — salon hub state → the role-neutral views the shared setup
// widgets (`lib/shared/widgets/setup_hub/`) render. The salon copy (task
// titles, captions, done summaries) and icons live here, verbatim from the
// approved preview `setup_hub_widgets.dart` `HubTask`; the shared widgets know
// none of it. The schedule / services summaries reuse the master hub's
// formatters (no copy).

import 'package:flutter/material.dart';

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_summaries.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';

import '../../domain/salon_setup_hub.dart';

String _title(AppLocalizations l10n, SalonHubTask t) => switch (t) {
  SalonHubTask.schedule => l10n.salonSetupHubTaskScheduleTitle,
  SalonHubTask.services => l10n.salonSetupHubTaskServicesTitle,
  SalonHubTask.photos => l10n.salonSetupHubTaskPhotosTitle,
  SalonHubTask.about => l10n.salonSetupHubTaskAboutTitle,
  SalonHubTask.team => l10n.salonSetupHubTaskTeamTitle,
};

/// Caption on an OPEN card; «Фото» names what is missing once one of its two
/// salon parts is set (preview `openCaption`).
String salonHubCaption(
  AppLocalizations l10n,
  SalonHubTask t,
  SalonSetupHubState s,
) => switch (t) {
  SalonHubTask.schedule => l10n.salonSetupHubTaskScheduleCaption,
  SalonHubTask.services => l10n.salonSetupHubTaskServicesCaption,
  SalonHubTask.photos when s.hasLogo && !s.hasCover =>
    l10n.salonSetupHubTaskPhotosNeedCover,
  SalonHubTask.photos when s.hasCover && !s.hasLogo =>
    l10n.salonSetupHubTaskPhotosNeedLogo,
  SalonHubTask.photos => l10n.salonSetupHubTaskPhotosCaption,
  // SAL-60: the owner's saved title shows while the task is open.
  SalonHubTask.about => s.ownerTitle ?? l10n.salonSetupHubTaskAboutCaption,
  SalonHubTask.team => l10n.salonSetupHubTaskTeamCaption,
};

/// One-line fact shown on a DONE card.
String salonHubSummary(
  AppLocalizations l10n,
  SalonHubTask t,
  SalonSetupHubState s,
) => switch (t) {
  SalonHubTask.schedule => hubScheduleSummaryLine(l10n, s.schedule),
  SalonHubTask.services => hubServicesSummaryLine(l10n, s.services),
  SalonHubTask.photos =>
    s.ownerHasAvatar
        ? l10n.salonSetupHubSummaryPhotosWithOwner
        : l10n.salonSetupHubSummaryPhotosSalonOnly,
  // First line of the description; the card ellipsizes it.
  SalonHubTask.about => (s.description ?? '').split('\n').first.trim(),
  SalonHubTask.team =>
    s.staffCount > 0 && s.pendingInvites > 0
        ? l10n.salonSetupHubSummaryTeamBoth(s.staffCount, s.pendingInvites)
        : s.staffCount > 0
        ? l10n.salonSetupHubSummaryTeamJoined(s.staffCount)
        : l10n.salonSetupHubSummaryTeamPending(s.pendingInvites),
};

IconData _iconOf(SalonHubTask t) => switch (t) {
  SalonHubTask.schedule => Icons.calendar_month_outlined,
  SalonHubTask.services => Icons.content_cut_rounded,
  SalonHubTask.photos => Icons.photo_library_outlined,
  SalonHubTask.about => Icons.notes_rounded,
  SalonHubTask.team => Icons.group_add_outlined,
};

/// The five salon task cards, in [SalonHubTask] order.
List<HubTaskView> salonHubTaskViews(
  SalonSetupHubState state,
  AppLocalizations l10n,
) => <HubTaskView>[
  for (final SalonHubTask t in SalonHubTask.values)
    HubTaskView(
      id: t.name,
      required: t.isRequired,
      title: _title(l10n, t),
      summary: state.isDone(t)
          ? salonHubSummary(l10n, t, state)
          : salonHubCaption(l10n, t, state),
      icon: Icon(_iconOf(t)),
      fill: state.fill(t),
    ),
];

/// The five ring arcs, in [SalonHubTask] order; every one whole (0 or 1).
List<SetupRingSegment> salonRingSegments(SalonSetupHubState state) =>
    <SetupRingSegment>[
      for (final SalonHubTask t in SalonHubTask.values)
        SetupRingSegment(required: t.isRequired, fill: state.fill(t)),
    ];
