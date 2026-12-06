// Phase 608 — the master's picks on the «Вільні години» page: up to
// [kFreeHoursMaxDays] days and the single times taken off the card.
//
// State is plain data ([FreeHoursSelection]); the free times themselves come
// from `freeHoursDayTimesProvider`. [refreshForShare] is A7 / GST-93: just
// before sharing, the picked days are re-read from the public link, vanished
// times are dropped and the share is held back until the master has seen the
// updated card.

import 'dart:developer';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';

import '../data/free_hours_repository.dart';
import '../domain/free_hours_day.dart';
import '../domain/free_hours_selection.dart';
import '../domain/free_hours_source.dart';
import 'free_hours_providers.dart';

part 'free_hours_controller.g.dart';

const String _logName = 'feature.free_hours.controller';

List<DateTime> _sorted(Iterable<DateTime> days) =>
    List<DateTime>.unmodifiable(<DateTime>[...days]..sort());

@riverpod
class FreeHoursController extends _$FreeHoursController {
  @override
  FreeHoursSelection build({ScheduleScope? scope}) =>
      const FreeHoursSelection();

  /// Picks the first selectable day once, when the calendar first loads.
  void seed(FreeHoursCalendar calendar) {
    if (state.seeded) return;
    final DateTime? first = calendar.firstSelectable;
    state = state.copyWith(
      seeded: true,
      selected: first == null ? state.selected : _sorted(<DateTime>[first]),
    );
  }

  /// A quick chip («Сьогодні», «Завтра», an extra day): toggles [day].
  FreeHoursToggle toggleQuickDay(DateTime day, {required bool selectable}) {
    if (state.selected.contains(day)) {
      removeDay(day);
      return FreeHoursToggle.removed;
    }
    if (!selectable) return FreeHoursToggle.blocked;
    if (state.selected.length >= kFreeHoursMaxDays) return FreeHoursToggle.full;
    state = state.copyWith(
      selected: _sorted(<DateTime>[...state.selected, day]),
    );
    return FreeHoursToggle.added;
  }

  /// «Готово» in the calendar sheet: the picked set replaces the selection;
  /// removals of days that left it are forgotten.
  void setPicked(Set<DateTime> picked) {
    final List<DateTime> days = _sorted(
      picked,
    ).take(kFreeHoursMaxDays).toList();
    state = state.copyWith(
      selected: List<DateTime>.unmodifiable(days),
      removed: <DateTime, Set<String>>{
        for (final MapEntry<DateTime, Set<String>> e in state.removed.entries)
          if (days.contains(e.key)) e.key: e.value,
      },
    );
  }

  /// The «×» of a removable day chip.
  void removeDay(DateTime day) {
    state = state.copyWith(
      selected: List<DateTime>.unmodifiable(<DateTime>[
        for (final DateTime d in state.selected)
          if (d != day) d,
      ]),
      removed: <DateTime, Set<String>>{
        for (final MapEntry<DateTime, Set<String>> e in state.removed.entries)
          if (e.key != day) e.key: e.value,
      },
    );
  }

  /// The «×» on a card time. Taking off a day's LAST time deselects the day
  /// (and forgets its removals, so picking it again shows every time).
  void removeTime(DateTime day, String time) {
    final List<String>? all = ref
        .read(freeHoursDayTimesProvider(day, scope: scope))
        .value;
    final Set<String> now = <String>{...?state.removed[day], time};
    if (all != null && all.every(now.contains)) {
      removeDay(day);
      return;
    }
    state = state.copyWith(
      removed: <DateTime, Set<String>>{...state.removed, day: now},
    );
  }

  /// «Повернути всі».
  void restoreAll() {
    state = state.copyWith(removed: const <DateTime, Set<String>>{});
  }

  /// A7 — re-reads the picked days from the public link right before sharing.
  /// Returns `true` when something the master was looking at changed (a shown
  /// time vanished, or a day lost its last time): the card is updated and the
  /// caller must NOT share. Throws a `Failure` when the link cannot be read.
  Future<bool> refreshForShare() async {
    final FreeHoursSource source = await ref.read(
      freeHoursSourceProvider(scope: scope).future,
    );
    final FreeHoursRepository repo = ref.read(freeHoursRepositoryProvider);
    final List<DateTime> days = state.selected;
    final List<List<String>> fresh = await Future.wait(<Future<List<String>>>[
      for (final DateTime d in days) freeHoursReadTimes(repo, source, d),
    ]);
    if (!ref.mounted) return false;

    bool changed = false;
    final List<DateTime> keep = <DateTime>[];
    final Map<DateTime, Set<String>> removed = <DateTime, Set<String>>{};
    for (int i = 0; i < days.length; i++) {
      final DateTime day = days[i];
      final Set<String> freshSet = fresh[i].toSet();
      final List<String> before = state.shownTimes(
        day,
        ref.read(freeHoursDayTimesProvider(day, scope: scope)).value ??
            const <String>[],
      );
      final bool vanished = before.any((String t) => !freshSet.contains(t));
      final Set<String> stillRemoved = <String>{
        for (final String t in state.removed[day] ?? const <String>{})
          if (freshSet.contains(t)) t,
      };
      final bool emptied = fresh[i].every(stillRemoved.contains);
      if (vanished || emptied) {
        changed = true;
        ref.invalidate(freeHoursDayTimesProvider(day, scope: scope));
      }
      if (emptied) continue; // a day left empty is deselected
      keep.add(day);
      if (stillRemoved.isNotEmpty) removed[day] = stillRemoved;
    }
    int count(Map<DateTime, Set<String>> m) =>
        m.values.fold(0, (int n, Set<String> s) => n + s.length);
    // Removals of times the link no longer offers are forgotten either way, so
    // «Повернути всі» never lingers for something that is not on the card.
    if (changed || count(removed) != count(state.removed)) {
      if (changed) {
        log('free hours changed before share', name: _logName, level: 800);
      }
      state = state.copyWith(
        selected: List<DateTime>.unmodifiable(keep),
        removed: removed,
      );
    }
    return changed;
  }
}
