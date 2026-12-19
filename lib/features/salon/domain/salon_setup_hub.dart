// Phase 669 — SALON_OWNER setup hub: pure domain (SAL-57, SAL-D14).
//
// Five tasks, every verdict DERIVED from live data (no server flag). The two
// REQUIRED tasks are the owner's OWN MAS-02 predicate (own schedule + >= 1 own
// active service) handed in by the provider — never the salon-wide hints.
// The salon itself is created at registration, so it is not a task.
//
// Pure Dart: wording lives in ARB (`salonSetupHub*`); summaries here are
// structured values the presentation layer formats.

import 'package:freezed_annotation/freezed_annotation.dart';

import '../../master/domain/setup_hub.dart';

part 'salon_setup_hub.freezed.dart';

/// The five salon-hub tasks, in ring order (clockwise from 12 o'clock).
enum SalonHubTask {
  schedule(isRequired: true),
  services(isRequired: true),
  photos(isRequired: false),
  about(isRequired: false),
  team(isRequired: false);

  const SalonHubTask({required this.isRequired});

  /// MAS-02 — needed before clients can book.
  final bool isRequired;
}

/// Everything the salon hub renders, derived from live data.
@freezed
abstract class SalonSetupHubState with _$SalonSetupHubState {
  const SalonSetupHubState._();

  const factory SalonSetupHubState({
    required Map<SalonHubTask, bool> done,
    required bool bookable,
    required int doneCount,
    ScheduleSummary? schedule,
    ServicesSummary? services,
    @Default(false) bool hasLogo,
    @Default(false) bool hasCover,
    @Default(false) bool ownerHasAvatar,

    /// The owner's own professional title (trimmed); `null` when blank. Shown
    /// as the «Про салон» caption while that task is open (SAL-60); never
    /// counts toward done.
    String? ownerTitle,

    /// Trimmed salon description; `null` when blank.
    String? description,
    @Default(0) int staffCount,
    @Default(0) int pendingInvites,

    /// The PRIMARY salon this hub is about (SAL-57); the booking-link card
    /// matches its SALON link by this id.
    String? salonId,
  }) = _SalonSetupHubState;

  /// Derives the state from the raw verdicts.
  ///
  /// [scheduleDone] / [servicesDone] = `!hints.schedule` / `!hints.services`;
  /// **bookable = both**. «Фото» = logo AND cover (one whole segment, never
  /// half); the gallery and the owner's own photos never count. «Про салон» =
  /// a non-blank [description] (Instagram alone does not count). «Команда» =
  /// >= 1 live invite OR >= 1 staff member other than the owner ([staffCount]
  /// already excludes the owner).
  factory SalonSetupHubState.derive({
    required bool scheduleDone,
    required bool servicesDone,
    required bool hasLogo,
    required bool hasCover,
    required bool ownerHasAvatar,
    required String? description,
    String? ownerTitle,
    required int staffCount,
    required int pendingInvites,
    ScheduleSummary? schedule,
    ServicesSummary? services,
    String? salonId,
  }) {
    final String trimmed = description?.trim() ?? '';
    final String trimmedTitle = ownerTitle?.trim() ?? '';
    final Map<SalonHubTask, bool> done = <SalonHubTask, bool>{
      SalonHubTask.schedule: scheduleDone,
      SalonHubTask.services: servicesDone,
      SalonHubTask.photos: hasLogo && hasCover,
      SalonHubTask.about: trimmed.isNotEmpty,
      SalonHubTask.team: pendingInvites > 0 || staffCount > 0,
    };
    return SalonSetupHubState(
      done: Map<SalonHubTask, bool>.unmodifiable(done),
      bookable: scheduleDone && servicesDone,
      doneCount: done.values.where((bool v) => v).length,
      schedule: schedule,
      services: services,
      hasLogo: hasLogo,
      hasCover: hasCover,
      ownerHasAvatar: ownerHasAvatar,
      ownerTitle: trimmedTitle.isEmpty ? null : trimmedTitle,
      description: trimmed.isEmpty ? null : trimmed,
      staffCount: staffCount,
      pendingInvites: pendingInvites,
      salonId: salonId,
    );
  }

  bool isDone(SalonHubTask task) => done[task] ?? false;

  /// Ring-segment fill: one whole segment per task, 0 or 1 — never 0.5.
  double fill(SalonHubTask task) => isDone(task) ? 1 : 0;

  /// Done required tasks (of two).
  int get requiredDone => SalonHubTask.values
      .where((SalonHubTask t) => t.isRequired && isDone(t))
      .length;
}
