// Phase 608 — the master's picks on the «Вільні години» page: which days are
// on the card and which single times were taken off it. Pure Dart.

import 'package:freezed_annotation/freezed_annotation.dart';

part 'free_hours_selection.freezed.dart';

/// Result of tapping a day chip.
enum FreeHoursToggle {
  /// The day was added.
  added,

  /// The day was removed.
  removed,

  /// The day could not be added: [kFreeHoursMaxDays] are already picked.
  full,

  /// The day is not selectable (the caller guards; defence in depth).
  blocked,
}

@freezed
abstract class FreeHoursSelection with _$FreeHoursSelection {
  const factory FreeHoursSelection({
    /// Picked Kyiv date tokens, ascending, at most `kFreeHoursMaxDays`.
    @Default(<DateTime>[]) List<DateTime> selected,

    /// `HH:mm` times taken off the card, per picked day.
    @Default(<DateTime, Set<String>>{}) Map<DateTime, Set<String>> removed,

    /// The first selectable day was chosen once on open; never again, so
    /// clearing every day leaves the card empty.
    @Default(false) bool seeded,
  }) = _FreeHoursSelection;

  const FreeHoursSelection._();

  bool get anyRemoved => removed.values.any((Set<String> r) => r.isNotEmpty);

  /// [times] of [day] without the ones the master removed.
  List<String> shownTimes(DateTime day, List<String> times) {
    final Set<String> r = removed[day] ?? const <String>{};
    return r.isEmpty
        ? times
        : <String>[
            for (final String t in times)
              if (!r.contains(t)) t,
          ];
  }
}
