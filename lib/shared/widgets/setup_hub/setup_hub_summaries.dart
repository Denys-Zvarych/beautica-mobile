// Phase 669 — the schedule / services done-summary lines shared by the master
// and salon setup hubs (moved verbatim from `master_hub_task_views.dart`, one
// formatter for both; the widgets in this folder stay role-neutral).

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/service_price_display.dart';

import 'package:beautica_mobile/features/master/domain/setup_hub.dart';

String hubScheduleSummaryLine(AppLocalizations l10n, ScheduleSummary? s) {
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

String hubServicesSummaryLine(AppLocalizations l10n, ServicesSummary? s) {
  if (s == null) return l10n.setupHubTaskServicesTitle;
  final String? single = s.singlePriceDisplay;
  if (single != null) return l10n.setupHubSummaryServicesPrice(s.count, single);
  final double? floor = s.minPrice;
  return floor == null
      ? l10n.setupHubSummaryServices(s.count)
      : l10n.setupHubSummaryServicesFrom(
          s.count,
          ServicePriceDisplay.formatRange(floor, null),
        );
}
