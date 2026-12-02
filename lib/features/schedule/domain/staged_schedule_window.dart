// M585 rev. 3 (SCH-65) — the validity window the «Період дії графіка» sheet
// STAGES for the weekly template editor. `DateTimeRange` cannot express "no end
// date", so the sheet pops this type in every mode (D6). Pure Dart; both ends
// are date TOKENS (host-local midnight, see `kyiv_day.dart`) — never convert
// them with `.toUtc()` / `.toLocal()`.

import 'package:freezed_annotation/freezed_annotation.dart';

part 'staged_schedule_window.freezed.dart';

/// A staged validity window: [start] plus an optional [end] (`null` =
/// open-ended, «Постійно»; maps to `validTo = null`).
@freezed
abstract class StagedScheduleWindow with _$StagedScheduleWindow {
  const factory StagedScheduleWindow({required DateTime start, DateTime? end}) =
      _StagedScheduleWindow;

  const StagedScheduleWindow._();

  /// True when the window has no end date.
  bool get isOpenEnded => end == null;
}
