// Phase 694 (D6) — every outcome of a save and whether it reloads.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/state/write_then_refresh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int refreshed;
  setUp(() => refreshed = 0);

  Future<String> run(Future<String> Function() write) =>
      writeThenRefresh(write, refresh: () => refreshed++);

  test('success: one reload, the result is returned', () async {
    expect(await run(() async => 'ok'), 'ok');
    expect(refreshed, 1);
  });

  test('ValidationFailure: no reload, rethrown', () async {
    await expectLater(
      run(
        () async =>
            throw const ValidationFailure(fieldErrors: <String, String>{}),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    expect(refreshed, 0);
  });

  for (final (String name, Object error) in <(String, Object)>[
    ('receive timeout', const NetworkFailure()),
    ('5xx', const ServerFailure(statusCode: 500)),
    ('connection error', const NetworkFailure(cause: 'connection refused')),
    ('unexpected exception', StateError('boom')),
  ]) {
    test('$name: one reload, rethrown', () async {
      await expectLater(run(() async => throw error), throwsA(same(error)));
      expect(refreshed, 1);
    });
  }

  test('success waits for an async refresh', () async {
    final Completer<void> gate = Completer<void>();
    bool done = false;
    final Future<void> save = writeThenRefresh(
      () async {},
      refresh: () => gate.future,
    ).then((_) => done = true);
    await pumpEventQueue();
    expect(done, isFalse);
    gate.complete();
    await save;
    expect(done, isTrue);
  });

  test('a failed write does not wait for the refresh', () async {
    await expectLater(
      writeThenRefresh<void>(
        () async => throw const NetworkFailure(),
        refresh: () => Completer<void>().future,
      ),
      throwsA(isA<NetworkFailure>()),
    );
  });
}
