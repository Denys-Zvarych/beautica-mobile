// Phase 663 — INDEPENDENT_MASTER setup hub: pure domain.
//
// The hub's four tasks, the derived [SetupHubState] and the one-line facts
// shown on a done card (D2 / D11). Everything here is DERIVED from live data
// the app already reads — there is no server flag (MAS-49). The predicate for
// the two REQUIRED tasks is the MAS-02 readiness verdict, handed in by the
// provider (reused, never re-implemented here).
//
// Pure Dart: user-facing wording lives in ARB (`setupHub*`); the summaries
// below are STRUCTURED values the presentation layer formats.

import 'package:freezed_annotation/freezed_annotation.dart';

import '../../schedule/domain/schedule_model.dart';
import '../../schedule/domain/weekly_schedule.dart';
import '../../services/domain/master_service.dart';

part 'setup_hub.freezed.dart';

/// The four setup tasks, in ring order (clockwise from 12 o'clock). «Фото» is
/// ONE task: the avatar plus the master's own portfolio (phase 666, MAS-49).
enum HubTask {
  schedule(isRequired: true),
  services(isRequired: true),
  photos(isRequired: false),
  about(isRequired: false);

  const HubTask({required this.isRequired});

  /// MAS-02 — needed before clients can book.
  final bool isRequired;
}

/// How a master's working hours read across their working days.
enum ScheduleHoursKind {
  /// Every working day has the same window — [ScheduleSummary.startMinutes]
  /// / [ScheduleSummary.endMinutes] are set.
  uniform,

  /// Working days differ.
  mixed,

  /// At least one working day uses discrete start times («Окремі години»).
  explicitTimes,
}

/// The working days + hours of one weekly template (D11).
@immutable
final class ScheduleSummary {
  const ScheduleSummary({
    required this.days,
    required this.hours,
    this.startMinutes,
    this.endMinutes,
  });

  /// Working weekdays only, Monday = 0 … Sunday = 6, ascending.
  final List<int> days;

  final ScheduleHoursKind hours;

  /// Minutes since midnight; set only for [ScheduleHoursKind.uniform].
  final int? startMinutes;
  final int? endMinutes;

  /// True when [days] is one unbroken run of two or more days («Пн–Пт»).
  bool get isRange =>
      days.length > 1 && days.last - days.first == days.length - 1;

  @override
  bool operator ==(Object other) =>
      other is ScheduleSummary &&
      other.hours == hours &&
      other.startMinutes == startMinutes &&
      other.endMinutes == endMinutes &&
      _sameInts(other.days, days);

  @override
  int get hashCode =>
      Object.hash(hours, startMinutes, endMinutes, Object.hashAll(days));

  static bool _sameInts(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// `9:00` — hours without a leading zero, minutes padded (the preview's `_h`).
String formatHubMinutes(int minutes) =>
    '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}';

/// Summarises the WORKING days of [template] (a port of the preview's
/// `scheduleSummary`; day-off days are ignored — preview item 12). `null`
/// when no day works.
ScheduleSummary? summarizeSchedule(List<TemplateDay> template) {
  final List<TemplateDay> working = <TemplateDay>[
    for (final TemplateDay d in template)
      if (!d.isDayOff) d,
  ]..sort((TemplateDay a, TemplateDay b) => a.dayOfWeek - b.dayOfWeek);
  if (working.isEmpty) return null;
  final List<int> days = <int>[
    for (final TemplateDay d in working) d.dayOfWeek - 1,
  ];

  final bool explicit = working.any(
    (TemplateDay d) => d.mode == WeekdayMode.explicitTimes,
  );
  if (explicit) {
    return ScheduleSummary(days: days, hours: ScheduleHoursKind.explicitTimes);
  }
  (int, int) span(TemplateDay d) {
    final WorkInterval? w = d.window;
    if (w != null) return (w.startMinutes, w.endMinutes);
    int start = d.intervals.first.startMinutes;
    int end = d.intervals.first.endMinutes;
    for (final WorkInterval i in d.intervals) {
      if (i.startMinutes < start) start = i.startMinutes;
      if (i.endMinutes > end) end = i.endMinutes;
    }
    return (start, end);
  }

  final (int, int) first = span(working.first);
  final bool same = working.every((TemplateDay d) => span(d) == first);
  return same
      ? ScheduleSummary(
          days: days,
          hours: ScheduleHoursKind.uniform,
          startMinutes: first.$1,
          endMinutes: first.$2,
        )
      : ScheduleSummary(days: days, hours: ScheduleHoursKind.mixed);
}

/// The template the schedule card summarises: the one valid on [today], else
/// the earliest one starting later, else `null`. [today] and the template
/// dates are date tokens (`kyivToday`), compared as such — never instants.
WeeklySchedule? pickSummaryTemplate(
  List<WeeklySchedule> templates,
  DateTime today,
) {
  WeeklySchedule? upcoming;
  for (final WeeklySchedule t in templates) {
    final DateTime? to = t.validTo;
    if (!t.validFrom.isAfter(today) && (to == null || !to.isBefore(today))) {
      return t;
    }
    if (t.validFrom.isAfter(today) &&
        (upcoming == null || t.validFrom.isBefore(upcoming.validFrom))) {
      upcoming = t;
    }
  }
  return upcoming;
}

/// The active services: how many, and the lowest price floor (D11).
@immutable
final class ServicesSummary {
  const ServicesSummary({
    required this.count,
    this.minPrice,
    this.singlePriceDisplay,
  });

  final int count;

  /// Lowest `priceMin` among the active services — a FLOOR, never a rebuilt
  /// `priceDisplay` band (SVC-10 untouched). `null` → show the count only.
  final double? minPrice;

  /// Phase 670 (R2) — set only when exactly ONE active service exists and it
  /// has a usable price: that service's SERVER `priceDisplay` (SVC-10: price
  /// text is never rebuilt from raw fields). With it the line reads «800 ₴»,
  /// not the «від 800 ₴» floor that is only true across several services.
  final String? singlePriceDisplay;

  @override
  bool operator ==(Object other) =>
      other is ServicesSummary &&
      other.count == count &&
      other.minPrice == minPrice &&
      other.singlePriceDisplay == singlePriceDisplay;

  @override
  int get hashCode => Object.hash(count, minPrice, singlePriceDisplay);
}

/// Active services of [catalog] → count + price floor. A non-finite or
/// non-positive `priceMin` is ignored (count-only fallback).
ServicesSummary summarizeServices(List<MasterService> catalog) {
  int count = 0;
  double? floor;
  String? display;
  for (final MasterService s in catalog) {
    if (!s.isActive) continue;
    count++;
    display = s.priceDisplay.trim().isEmpty ? null : s.priceDisplay;
    final double p = s.priceMin;
    if (p.isFinite && p > 0 && (floor == null || p < floor)) floor = p;
  }
  return ServicesSummary(
    count: count,
    minPrice: floor,
    singlePriceDisplay: count == 1 && floor != null ? display : null,
  );
}

/// Everything the hub renders, derived from live data.
@freezed
abstract class SetupHubState with _$SetupHubState {
  const SetupHubState._();

  const factory SetupHubState({
    required Map<HubTask, bool> done,
    required bool bookable,
    required int doneCount,
    ScheduleSummary? scheduleSummary,
    ServicesSummary? servicesSummary,

    /// Professional title if set, else the trimmed bio; `null` when not done.
    String? aboutSummary,
    @Default(0) int portfolioCount,

    /// The master has an avatar — one of the two parts of «Фото».
    @Default(false) bool hasAvatar,
  }) = _SetupHubState;

  /// Derives the state from the raw verdicts (D2).
  ///
  /// [scheduleDone] / [servicesDone] are the MAS-02 readiness verdicts
  /// (`!hints.schedule` / `!hints.services`); **bookable = both**. «Про себе»
  /// is done by a non-blank [bio] only — a title alone does not count, but a
  /// saved title still shows as the card line (MAS-61).
  factory SetupHubState.derive({
    required bool scheduleDone,
    required bool servicesDone,
    required bool hasAvatar,
    required String? bio,
    required String? title,
    required int portfolioCount,
    ScheduleSummary? scheduleSummary,
    ServicesSummary? servicesSummary,
  }) {
    final String trimmedBio = bio?.trim() ?? '';
    final String trimmedTitle = title?.trim() ?? '';
    final bool aboutDone = trimmedBio.isNotEmpty;
    final Map<HubTask, bool> done = <HubTask, bool>{
      HubTask.schedule: scheduleDone,
      HubTask.services: servicesDone,
      // «Фото» needs BOTH parts; one part fills half its ring segment only.
      HubTask.photos: hasAvatar && portfolioCount > 0,
      HubTask.about: aboutDone,
    };
    return SetupHubState(
      done: Map<HubTask, bool>.unmodifiable(done),
      bookable: scheduleDone && servicesDone,
      doneCount: done.values.where((bool v) => v).length,
      scheduleSummary: scheduleSummary,
      servicesSummary: servicesSummary,
      // MAS-61: a saved title is the card line even while «Про себе» is open
      // (a title alone never marks it done); otherwise the bio once done.
      aboutSummary: trimmedTitle.isNotEmpty
          ? trimmedTitle
          : (aboutDone ? trimmedBio : null),
      portfolioCount: portfolioCount,
      hasAvatar: hasAvatar,
    );
  }

  /// All four tasks done.
  bool get complete => doneCount == HubTask.values.length;

  bool isDone(HubTask task) => done[task] ?? false;

  /// Ring-segment fill, 0 / 0.5 / 1. Only «Фото» can be half: one of its two
  /// parts (avatar, own portfolio photo) is done. Half does NOT count toward
  /// [doneCount].
  double fill(HubTask task) {
    if (task == HubTask.photos) {
      return (hasAvatar ? 0.5 : 0) + (portfolioCount > 0 ? 0.5 : 0);
    }
    return isDone(task) ? 1 : 0;
  }

  /// Done required tasks (of two).
  int get requiredDone =>
      HubTask.values.where((HubTask t) => t.isRequired && isDone(t)).length;
}
