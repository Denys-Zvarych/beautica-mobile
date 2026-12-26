// Phase 612 — the master's calendar notes for ONE Kyiv week, plus the write
// notifier.
//
// [timeBlocksWeekProvider] runs ALONGSIDE `bookingsWeekProvider` (the week view
// watches both). A multi-day note comes back in every window it touches (611),
// so one read per week is enough; the week grid clips it per day.
//
// Key = (masterId, weekStart): `masterId` is part of the family key, and the
// signed-in user id is watched too, so a week cache can never be served to
// another account (the booking week cache key lacks a user id — known issue).
//
// Writes never optimistic-update: they go to the server, then the read
// providers (and the free-hours providers) are invalidated.

import 'package:beautica_mobile/core/state/write_then_refresh.dart';
import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/shared/time/kyiv_day.dart';

import '../../auth/presentation/auth_notifier.dart';
import '../data/time_block_providers.dart';
import '../data/time_block_repository.dart';
import '../domain/time_block.dart';
import 'booking_calendar_invalidation.dart';
import 'keep_alive_lru.dart';

part 'time_blocks_week_notifier.g.dart';

const String _tag = 'feature.booking.time_blocks';

/// Family key of [timeBlocksWeekProvider], as the LRU tracks it.
typedef TimeBlocksWeekKey = (String masterId, DateTime weekStart);

/// Weeks pinned at once — previous / current / next, like the bookings week.
const int _kMaxKeptWeeks = 3;

/// Container-scoped LRU pinning the last [_kMaxKeptWeeks] note weeks, so
/// swiping back does not refetch. Same [KeepAliveLru] class and bookkeeping as
/// `weekKeepAliveLruProvider`; `AuthNotifier.logout` clears it.
@Riverpod(keepAlive: true)
KeepAliveLru<TimeBlocksWeekKey> timeBlocksKeepAliveLru(Ref ref) =>
    KeepAliveLru<TimeBlocksWeekKey>(capacity: _kMaxKeptWeeks);

/// Notes of [masterId] touching the Kyiv week starting [weekStart] (a Monday
/// date token). An empty [masterId] (unresolved scope) reads nothing.
@riverpod
Future<List<TimeBlock>> timeBlocksWeek(
  Ref ref,
  String masterId,
  DateTime weekStart,
) async {
  ref.watch(authProvider.select(authUserIdOrNull));
  if (masterId.isEmpty) return const <TimeBlock>[];
  final TimeBlocksWeekKey key = (masterId, weekStart);
  final KeepAliveLru<TimeBlocksWeekKey> lru = ref.read(
    timeBlocksKeepAliveLruProvider,
  );
  final link = ref.keepAlive();
  lru.touch(key, link);
  ref.onDispose(() => lru.forget(key, link));
  ref.onAddListener(() => lru.markWatched(key));
  ref.onRemoveListener(() => lru.markUnwatched(key));
  final CancelToken cancelToken = CancelToken();
  ref.onDispose(cancelToken.cancel);
  final List<TimeBlock> blocks = await ref
      .watch(timeBlockRepositoryProvider)
      .list(
        masterId: masterId,
        from: kyivMidnight(weekStart).toUtc(),
        to: kyivMidnight(kyivAddDays(weekStart, 7)).toUtc(),
        cancelToken: cancelToken,
      );
  return List<TimeBlock>.unmodifiable(blocks);
}

/// Create / edit / delete of a note. Throws a `Failure`, or a
/// [TimeBlockConflictException] on 409 (nothing was saved).
///
/// `keepAlive`: the sheet only `ref.read`s the notifier and awaits it, so an
/// auto-disposed writer would be unmounted mid-request and
/// [invalidateAfterTimeBlockWrite] would throw after a successful save.
@Riverpod(keepAlive: true)
class TimeBlockWriter extends _$TimeBlockWriter {
  @override
  void build() {}

  /// Creates a note, or edits the one with [id].
  Future<void> save({
    required String masterId,
    String? id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
    final TimeBlockRepository repo = ref.read(timeBlockRepositoryProvider);
    // Phase 694 (D6): a timeout or a 5xx may have saved it.
    await writeThenRefresh(() async {
      if (id == null) {
        await repo.create(
          masterId: masterId,
          startsAt: startsAt,
          endsAt: endsAt,
          description: description,
        );
      } else {
        await repo.update(
          masterId: masterId,
          id: id,
          startsAt: startsAt,
          endsAt: endsAt,
          description: description,
        );
      }
      log('note saved', name: _tag, level: 800);
    }, refresh: () => invalidateAfterTimeBlockWrite(ref));
  }

  Future<void> delete({required String masterId, required String id}) async {
    final TimeBlockRepository repo = ref.read(timeBlockRepositoryProvider);
    await writeThenRefresh(() async {
      await repo.delete(masterId: masterId, id: id);
      log('note deleted', name: _tag, level: 800);
    }, refresh: () => invalidateAfterTimeBlockWrite(ref));
  }
}
