// Phase 612 — timeBlocksWeekProvider (keep-alive LRU, identity-only auth
// watch, Kyiv-week window) and the TimeBlockWriter notifier.
//
// Run under BOTH `TZ=UTC` and `TZ=Europe/Kyiv`: the window is Kyiv midnights.

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/keep_alive_lru.dart';
import 'package:beautica_mobile/features/booking/application/time_blocks_week_notifier.dart';
import 'package:beautica_mobile/features/booking/data/time_block_providers.dart';
import 'package:beautica_mobile/features/booking/data/time_block_repository.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';

const User _u1 = User(
  id: 'master-1',
  email: 'm1@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Оля',
  lastName: 'Коваль',
);
const User _u2 = User(
  id: 'master-2',
  email: 'm2@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Ірина',
  lastName: 'Бондар',
);

class _MutableAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _u1, accessToken: 't1');

  void set(AuthSession s) => state = AsyncData<AuthSession>(s);
}

typedef _ListCall = ({String masterId, DateTime from, DateTime to});

class _FakeRepo implements TimeBlockRepository {
  final List<_ListCall> lists = <_ListCall>[];
  final List<String> writes = <String>[];
  Object? listError;
  Object? writeError;

  /// When set, create / update / delete complete only once it does.
  Completer<void>? gate;
  List<TimeBlock> served = <TimeBlock>[];

  @override
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) async {
    lists.add((masterId: masterId, from: from, to: to));
    final Object? err = listError;
    if (err != null) throw err;
    return served;
  }

  TimeBlock _b(String id, DateTime s, DateTime e, String d) =>
      TimeBlock(id: id, startsAt: s, endsAt: e, description: d);

  @override
  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
    await gate?.future;
    final Object? err = writeError;
    if (err != null) throw err;
    writes.add('create:$masterId');
    return _b('new', startsAt, endsAt, description);
  }

  @override
  Future<TimeBlock> update({
    required String masterId,
    required String id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
    await gate?.future;
    final Object? err = writeError;
    if (err != null) throw err;
    writes.add('update:$masterId:$id');
    return _b(id, startsAt, endsAt, description);
  }

  @override
  Future<void> delete({required String masterId, required String id}) async {
    await gate?.future;
    final Object? err = writeError;
    if (err != null) throw err;
    writes.add('delete:$masterId:$id');
  }
}

Future<({ProviderContainer c, _FakeRepo repo, _MutableAuth auth})>
_boot() async {
  final _FakeRepo repo = _FakeRepo();
  final _MutableAuth auth = _MutableAuth();
  final ProviderContainer c = ProviderContainer(
    retry: (int _, Object _) => null,
    overrides: [
      authProvider.overrideWith(() => auth),
      timeBlockRepositoryProvider.overrideWithValue(repo),
    ],
  );
  addTearDown(c.dispose);
  await c.read(authProvider.future);
  return (c: c, repo: repo, auth: auth);
}

/// Reads [week] once and lets the container settle (no listener kept).
Future<List<TimeBlock>> _visit(
  ProviderContainer c,
  String masterId,
  DateTime week,
) => c.read(timeBlocksWeekProvider(masterId, week).future);

/// Instant [hour]h after a fixed epoch day (value is irrelevant here).
DateTime _at(int hour) => DateTime.fromMillisecondsSinceEpoch(
  0,
  isUtc: true,
).add(Duration(hours: hour));

DateTime _monday(int offsetWeeks) =>
    DateTime(2026, 6, 8 + 7 * offsetWeeks); // a Monday token

void main() {
  setUpAll(initBeauticaTimeZones);

  group('window + payload', () {
    test(
      'asks for exactly Kyiv Monday 00:00 .. next Monday 00:00 (UTC)',
      () async {
        final r = await _boot();
        final DateTime week = _monday(0);
        r.repo.served = <TimeBlock>[
          TimeBlock(
            id: 'n1',
            startsAt: _at(8),
            endsAt: _at(9),
            description: 'Лікар',
          ),
        ];

        final List<TimeBlock> got = await _visit(r.c, 'm-1', week);

        expect(got.single.id, 'n1');
        expect(r.repo.lists, hasLength(1));
        expect(r.repo.lists.single.masterId, 'm-1');
        expect(r.repo.lists.single.from, kyivMidnight(week).toUtc());
        expect(
          r.repo.lists.single.to,
          kyivMidnight(kyivAddDays(week, 7)).toUtc(),
        );
      },
    );

    test('the returned list is unmodifiable', () async {
      final r = await _boot();
      final List<TimeBlock> got = await _visit(r.c, 'm-1', _monday(0));
      expect(
        () => got.add(got.isEmpty ? _blk() : got.first),
        throwsUnsupportedError,
      );
    });

    test('an empty masterId reads nothing and yields an empty list', () async {
      final r = await _boot();
      final List<TimeBlock> got = await _visit(r.c, '', _monday(0));
      expect(got, isEmpty);
      expect(r.repo.lists, isEmpty);
    });

    test('a repository failure surfaces as a terminal AsyncError', () async {
      final r = await _boot();
      r.repo.listError = const NetworkFailure();
      final sub = r.c.listen(
        timeBlocksWeekProvider('m-1', _monday(0)),
        (_, _) {},
      );
      addTearDown(sub.close);
      await expectLater(
        r.c.read(timeBlocksWeekProvider('m-1', _monday(0)).future),
        throwsA(isA<NetworkFailure>()),
      );
      expect(
        r.c.read(timeBlocksWeekProvider('m-1', _monday(0))),
        isA<AsyncError<List<TimeBlock>>>(),
      );
    });
  });

  group('keep-alive LRU', () {
    test(
      'an unwatched week stays cached: a second read does not refetch',
      () async {
        final r = await _boot();
        await _visit(r.c, 'm-1', _monday(0));
        await Future<void>.delayed(Duration.zero);
        await _visit(r.c, 'm-1', _monday(0));
        expect(r.repo.lists, hasLength(1));
      },
    );

    test('pins at most 3 weeks; the least-recently-used is evicted', () async {
      final r = await _boot();
      final KeepAliveLru<TimeBlocksWeekKey> lru = r.c.read(
        timeBlocksKeepAliveLruProvider,
      );
      for (int i = 0; i < 4; i++) {
        await _visit(r.c, 'm-1', _monday(i));
      }
      await Future<void>.delayed(Duration.zero);

      expect(lru.liveQueries, hasLength(3));
      expect(lru.contains(('m-1', _monday(0))), isFalse);
      expect(lru.contains(('m-1', _monday(3))), isTrue);

      // The evicted week refetches; a pinned one does not.
      final int before = r.repo.lists.length;
      await _visit(r.c, 'm-1', _monday(3));
      expect(r.repo.lists, hasLength(before));
      await _visit(r.c, 'm-1', _monday(0));
      expect(r.repo.lists, hasLength(before + 1));
    });

    test('logout sweep (lru.clear) frees every slot', () async {
      final r = await _boot();
      final KeepAliveLru<TimeBlocksWeekKey> lru = r.c.read(
        timeBlocksKeepAliveLruProvider,
      );
      await _visit(r.c, 'm-1', _monday(0));
      await _visit(r.c, 'm-1', _monday(1));
      expect(lru.liveQueries, hasLength(2));

      lru.clear();

      expect(lru.liveQueries, isEmpty);
    });
  });

  group('auth — identity-only watch', () {
    test('a different user id refetches the SAME week key', () async {
      final r = await _boot();
      await _visit(r.c, 'm-1', _monday(0));
      r.auth.set(const AuthSession.authenticated(user: _u2, accessToken: 't2'));
      await _visit(r.c, 'm-1', _monday(0));
      expect(r.repo.lists, hasLength(2));
    });

    test('logout drops the cached week: the next read refetches', () async {
      final r = await _boot();
      await _visit(r.c, 'm-1', _monday(0));
      r.auth.set(const AuthSession.unauthenticated());
      await Future<void>.delayed(Duration.zero);
      await _visit(r.c, 'm-1', _monday(0));
      expect(r.repo.lists, hasLength(2));
    });

    test('a token refresh for the same user does NOT refetch', () async {
      final r = await _boot();
      await _visit(r.c, 'm-1', _monday(0));
      r.auth.set(
        const AuthSession.authenticated(user: _u1, accessToken: 'refreshed'),
      );
      await Future<void>.delayed(Duration.zero);
      await _visit(r.c, 'm-1', _monday(0));
      expect(r.repo.lists, hasLength(1));
    });
  });

  group('TimeBlockWriter', () {
    final DateTime s = _at(8);
    final DateTime e = _at(9);

    test('save without id creates; with id updates', () async {
      final r = await _boot();
      final w = r.c.read(timeBlockWriterProvider.notifier);

      await w.save(masterId: 'm-1', startsAt: s, endsAt: e, description: 'a');
      await w.save(
        masterId: 'm-1',
        id: 'n9',
        startsAt: s,
        endsAt: e,
        description: 'b',
      );
      await w.delete(masterId: 'm-1', id: 'n9');

      expect(r.repo.writes, <String>[
        'create:m-1',
        'update:m-1:n9',
        'delete:m-1:n9',
      ]);
    });

    test('a write refetches a WATCHED week (invalidate after write)', () async {
      final r = await _boot();
      final sub = r.c.listen(
        timeBlocksWeekProvider('m-1', _monday(0)),
        (_, _) {},
      );
      addTearDown(sub.close);
      await _visit(r.c, 'm-1', _monday(0));
      expect(r.repo.lists, hasLength(1));
      r.repo.served = <TimeBlock>[_blk()];

      await r.c
          .read(timeBlockWriterProvider.notifier)
          .save(masterId: 'm-1', startsAt: s, endsAt: e, description: 'x');
      final List<TimeBlock> after = await _visit(r.c, 'm-1', _monday(0));

      expect(r.repo.lists, hasLength(2));
      expect(after.single.id, 'n1');
    });

    test(
      'the writer survives an async create: invalidate after the await',
      () async {
        final r = await _boot();
        final sub = r.c.listen(
          timeBlocksWeekProvider('m-1', _monday(0)),
          (_, _) {},
        );
        addTearDown(sub.close);
        await _visit(r.c, 'm-1', _monday(0));
        r.repo.gate = Completer<void>();

        // Nobody listens to the writer, exactly as in the sheet (`ref.read`).
        final Future<void> pending = r.c
            .read(timeBlockWriterProvider.notifier)
            .save(masterId: 'm-1', startsAt: s, endsAt: e, description: 'x');
        // Let an auto-dispose of an unlistened provider run, if it would.
        for (int i = 0; i < 5; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        r.repo.gate!.complete();

        await pending; // UnmountedRefException without keepAlive.
        await _visit(r.c, 'm-1', _monday(0));
        expect(
          r.repo.lists,
          hasLength(2),
          reason: 'week refetched after write',
        );
      },
    );

    test('audit S2: a save or delete with an unknown outcome refetches, the '
        'error still surfaces', () async {
      final r = await _boot();
      final sub = r.c.listen(
        timeBlocksWeekProvider('m-1', _monday(0)),
        (_, _) {},
      );
      addTearDown(sub.close);
      await _visit(r.c, 'm-1', _monday(0));
      r.repo.writeError = const NetworkFailure();
      final w = r.c.read(timeBlockWriterProvider.notifier);

      await expectLater(
        w.save(masterId: 'm-1', startsAt: s, endsAt: e, description: 'x'),
        throwsA(isA<NetworkFailure>()),
      );
      await _visit(r.c, 'm-1', _monday(0));
      expect(r.repo.lists, hasLength(2), reason: 'after save');

      await expectLater(
        w.delete(masterId: 'm-1', id: 'n9'),
        throwsA(isA<NetworkFailure>()),
      );
      await _visit(r.c, 'm-1', _monday(0));
      expect(r.repo.lists, hasLength(3), reason: 'after delete');
    });

    test('a rejected input throws, and refetches nothing', () async {
      final r = await _boot();
      final sub = r.c.listen(
        timeBlocksWeekProvider('m-1', _monday(0)),
        (_, _) {},
      );
      addTearDown(sub.close);
      await _visit(r.c, 'm-1', _monday(0));
      r.repo.writeError = const ValidationFailure(
        fieldErrors: <String, String>{},
      );

      await expectLater(
        r.c
            .read(timeBlockWriterProvider.notifier)
            .save(masterId: 'm-1', startsAt: s, endsAt: e, description: 'x'),
        throwsA(isA<ValidationFailure>()),
      );
      await Future<void>.delayed(Duration.zero);

      expect(r.repo.lists, hasLength(1));
    });
  });
}

TimeBlock _blk() =>
    TimeBlock(id: 'n1', startsAt: _at(8), endsAt: _at(9), description: 'x');
