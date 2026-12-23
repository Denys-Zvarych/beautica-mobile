// M688 (D9, cycle 4) — `refreshAndStore`, the one refresh path.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/refresh_and_store.dart';
import 'package:beautica_mobile/core/network/token_refresh_lock.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes/fake_secure_storage.dart';

const AuthTokens _fresh = AuthTokens(accessToken: 'a2', refreshToken: 'r2');

final class _SlowStorage extends FakeSecureStorage {
  Completer<void>? writeGate;
  Object? writeError;
  int writes = 0;
  void Function()? onWrite;

  @override
  Future<void> writeRefreshToken(String token) async {
    final Completer<void>? gate = writeGate;
    if (gate != null) await gate.future;
    final Object? e = writeError;
    if (e != null) throw e;
    writes++;
    await super.writeRefreshToken(token);
    onWrite?.call();
  }
}

void main() {
  late TokenRefreshLock lock;
  late _SlowStorage storage;
  late List<String> adopted;

  setUp(() async {
    lock = TokenRefreshLock();
    storage = _SlowStorage();
    adopted = <String>[];
    await storage.writeRefreshToken('r1');
  });

  Future<AuthTokens> run(
    Future<AuthTokens> Function(String) send, {
    bool Function()? canStore,
  }) => refreshAndStore(
    lock: lock,
    storage: storage,
    send: send,
    adopt: adopted.add,
    canStore: canStore ?? () => true,
  );

  test('a waiter resumes only after the token is stored and adopted', () async {
    storage.writeGate = Completer<void>();
    var sends = 0;
    final Future<AuthTokens> owner = run((_) async {
      sends++;
      return _fresh;
    });
    String? seenStored;
    List<String>? seenAdopted;
    final Future<void> waiter = run((_) async => fail('second send')).then((
      _,
    ) async {
      seenStored = await storage.readRefreshToken();
      seenAdopted = List<String>.of(adopted);
    });
    await pumpEventQueue();

    // The write is held: the lock is still owned and nobody has resumed.
    expect(lock.pending, isNotNull);
    expect(seenStored, isNull);

    storage.writeGate!.complete();
    await Future.wait(<Future<void>>[owner, waiter]);

    expect(seenStored, 'r2');
    expect(seenAdopted, <String>['a2']);
    expect(sends, 1);
    expect(lock.pending, isNull);
  });

  test('a lock abandoned once is re-acquired', () async {
    final Completer<AuthTokens> other = lock.claim();
    final Future<AuthTokens> result = run((_) async => _fresh);
    other.completeError(const TokenLockAbandoned());
    lock.release(other);

    expect((await result).accessToken, 'a2');
    expect(lock.pending, isNull);
  });

  test('abandoned twice rethrows, without a send', () async {
    final Completer<AuthTokens> first = lock.claim();
    final Future<AuthTokens> result = run((_) async => fail('send'));
    final Future<void> check = expectLater(
      result,
      throwsA(isA<TokenLockAbandoned>()),
    );
    lock.release(first);
    final Completer<AuthTokens> second = lock.claim();
    first.completeError(const TokenLockAbandoned());
    await pumpEventQueue();
    second.completeError(const TokenLockAbandoned());
    lock.release(second);
    await check;
  });

  test('a Failure from send passes through as the same instance', () async {
    const Failure failure = NetworkFailure();

    await expectLater(run((_) async => throw failure), throwsA(same(failure)));
    expect(await storage.readRefreshToken(), 'r1');
    expect(adopted, isEmpty);
    expect(lock.pending, isNull);
  });

  test('a throwing storage write is an UnknownFailure; lock freed', () async {
    storage.writeError = StateError('keystore');

    await expectLater(run((_) async => _fresh), throwsA(isA<UnknownFailure>()));
    expect(adopted, isEmpty);
    expect(lock.pending, isNull);
  });

  test('a logout before the write: no write, no adopt, the waiter gets '
      'UnauthorizedFailure', () async {
    storage.writes = 0;
    var out = false;
    final Completer<AuthTokens> gate = Completer<AuthTokens>();
    final Future<void> owner = expectLater(
      run((_) => gate.future, canStore: () => !out),
      throwsA(isA<UnauthorizedFailure>()),
    );
    final Future<void> waiter = expectLater(
      // A caller of the same ended session: it must not send the token.
      run((_) async => fail('second send'), canStore: () => false),
      throwsA(isA<UnauthorizedFailure>()),
    );
    await pumpEventQueue();
    out = true;
    gate.complete(_fresh);
    await Future.wait(<Future<void>>[owner, waiter]);

    expect(storage.writes, 0);
    expect(adopted, isEmpty);
    expect(lock.pending, isNull);
  });

  test('stale on entry with the lock free: no claim, no send', () async {
    final Future<void> failed = expectLater(
      run((_) async => fail('send'), canStore: () => false),
      throwsA(isA<UnauthorizedFailure>()),
    );
    expect(lock.pending, isNull);
    await failed;
    expect(await storage.readRefreshToken(), 'r1');
  });

  test('a logout during the write: the token is deleted, no adopt', () async {
    var loggedOut = false;
    storage.writes = 0;
    storage.onWrite = () => loggedOut = true;

    await expectLater(
      run((_) async => _fresh, canStore: () => !loggedOut),
      throwsA(isA<UnauthorizedFailure>()),
    );

    expect(storage.writes, 1);
    expect(await storage.readRefreshToken(), isNull);
    expect(adopted, isEmpty);
    expect(lock.pending, isNull);
  });

  // The owner's session ends (logout, new sign-in) while its refresh is held; a
  // caller of the NEW session has joined it.
  for (final (String name, bool rejected) in <(String, bool)>[
    ('is rejected', true),
    ('returns a pair', false),
  ]) {
    test('a stale owner whose refresh $name: the joiner refreshes with the '
        'new token', () async {
      var stale = false;
      final Completer<AuthTokens> gate = Completer<AuthTokens>();
      final Future<void> owner = expectLater(
        run((_) => gate.future, canStore: () => !stale),
        throwsA(isA<UnauthorizedFailure>()),
      );
      await pumpEventQueue();
      stale = true;
      await storage.writeRefreshToken('rt-b');
      String? sent;
      final Future<AuthTokens> joiner = run((rt) async {
        sent = rt;
        return const AuthTokens(accessToken: 'b2', refreshToken: 'rt-b2');
      });

      if (rejected) {
        gate.completeError(const UnauthorizedFailure());
      } else {
        gate.complete(_fresh);
      }
      await owner;

      expect((await joiner).accessToken, 'b2');
      expect(sent, 'rt-b');
      expect(await storage.readRefreshToken(), 'rt-b2');
      expect(adopted, <String>['b2']);
      expect(lock.pending, isNull);
    });
  }

  test('a current owner whose refresh is rejected: the joiner gets the same '
      'UnauthorizedFailure, without a send', () async {
    const Failure rejection = UnauthorizedFailure();
    final Completer<AuthTokens> gate = Completer<AuthTokens>();
    final Future<void> owner = expectLater(
      run((_) => gate.future),
      throwsA(same(rejection)),
    );
    final Future<void> joiner = expectLater(
      run((_) async => fail('second send')),
      throwsA(same(rejection)),
    );
    await pumpEventQueue();
    gate.completeError(rejection);
    await Future.wait(<Future<void>>[owner, joiner]);
  });

  test('no stored token is an UnauthorizedFailure', () async {
    await storage.deleteAll();

    await expectLater(
      run((_) async => fail('send')),
      throwsA(isA<UnauthorizedFailure>()),
    );
    expect(lock.pending, isNull);
  });
}
