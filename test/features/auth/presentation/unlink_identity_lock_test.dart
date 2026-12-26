// M688 (D9) — `AuthNotifier.unlinkIdentity` under the token lock, on the REAL
// Dio chain (auth + refresh + error-map interceptors) with a scripted adapter.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/dio_provider.dart';
import 'package:beautica_mobile/core/network/refresh_and_store.dart';
import 'package:beautica_mobile/core/network/refresh_dio_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/core/network/token_refresh_lock.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/step_up.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';

const User _user = User(
  id: 'u1',
  email: 'a@b.test',
  role: UserRole.client,
  firstName: 'A',
  lastName: 'B',
);

/// Every write of a rotated token fails once armed.
final class _FailingStorage extends FakeSecureStorage {
  bool fail = false;

  @override
  Future<void> writeRefreshToken(String token) async {
    if (fail) throw StateError('keystore');
    await super.writeRefreshToken(token);
  }
}

/// A Keystore-slow write, so a waiter that resumed too early would show.
final class _SlowStorage extends FakeSecureStorage {
  @override
  Future<void> writeRefreshToken(String token) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await super.writeRefreshToken(token);
  }
}

class _Seeded extends AuthNotifier {
  int forced = 0;

  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _user, accessToken: 'a1');

  @override
  Future<void> logoutForced() async => forced++;
}

typedef _Reply = ({int status, Object? body});

_Reply _ok(Object? data) => (status: 200, body: {'data': data});
_Reply _tokens(String n) => _ok({'accessToken': 'a$n', 'refreshToken': 'r$n'});
_Reply _error(int status, [String? code]) => (
  status: status,
  body: {
    'success': false,
    'message': 'x',
    'data': ?(code == null ? null : {'code': code}),
  },
);

/// Routes by path; records `METHOD path Authorization X-No-Retry`.
final class _Adapter implements HttpClientAdapter {
  final List<String> wire = <String>[];
  final List<_Reply> unlink = <_Reply>[];
  _Reply refresh = _tokens('2');

  /// `GET /users/me` answers, in order; the last one repeats.
  final List<_Reply> me = <_Reply>[];

  /// Holds the FIRST `me` answer / the logout answer.
  Completer<void>? meGate;
  Completer<void>? logoutGate;

  List<String> get meWire =>
      wire.where((l) => l.contains('/users/me ')).toList();

  /// Holds the FIRST unlink answer.
  Completer<void>? unlinkGate;

  /// Holds the refresh answer.
  Completer<void>? refreshGate;

  /// Fails the unlink / refresh at the transport (no response).
  bool unlinkDrops = false;
  bool refreshDrops = false;

  /// Run while the first unlink is in flight.
  int get unlinkCalls => wire.where((l) => l.contains('identities')).length;
  int get refreshCalls => wire.where((l) => l.contains('/auth/refresh')).length;
  List<String> get protected =>
      wire.where((l) => l.contains('/protected')).toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final Object? bearer = options.headers['Authorization'];
    final Object? noRetry = options.headers['X-No-Retry'];
    wire.add('${options.method} ${options.path} $bearer $noRetry');
    final _Reply reply;
    if (options.path.endsWith('/users/me')) {
      final Completer<void>? gate = meGate;
      meGate = null;
      // Chosen on arrival: a held answer stays the first one.
      reply = me.length > 1 ? me.removeAt(0) : me.single;
      if (gate != null) await gate.future;
    } else if (options.path.endsWith('/auth/logout')) {
      await logoutGate?.future;
      reply = _ok(null);
    } else if (options.path.endsWith('/auth/login')) {
      reply = _ok({
        'accessToken': 'b1',
        'refreshToken': 'rt-b',
        'userId': 'u2',
        'email': 'b@b.test',
        'role': 'CLIENT',
      });
    } else if (options.path.contains('identities')) {
      final Completer<void>? gate = unlinkGate;
      unlinkGate = null;
      if (gate != null) await gate.future;
      if (unlinkDrops) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'lost',
        );
      }
      reply = unlink.removeAt(0);
    } else if (options.path.contains('/auth/refresh')) {
      await refreshGate?.future;
      if (refreshDrops) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      }
      reply = refresh;
    } else {
      reply = bearer == 'Bearer a1' ? _error(401) : _ok('fine');
    }
    return ResponseBody.fromString(
      jsonEncode(reply.body),
      reply.status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Adapter adapter;
  late FakeSecureStorage storage;
  late ProviderContainer container;
  late _Seeded auth;

  setUp(() async {
    adapter = _Adapter();
    storage = _SlowStorage();
    await storage.writeRefreshToken('r1');
    auth = _Seeded();
    container = ProviderContainer(
      retry: beauticaProviderRetry,
      overrides: [
        secureStorageProvider.overrideWith((_) => storage),
        authProvider.overrideWith(() => auth),
      ],
    );
    addTearDown(container.dispose);
    container.read(dioProvider).httpClientAdapter = adapter;
    container.read(refreshDioProvider).httpClientAdapter = adapter;
    await container.read(authProvider.future);
  });

  Future<void> unlink() => container
      .read(authProvider.notifier)
      .unlinkIdentity(
        provider: SocialProvider.google,
        stepUp: const PasswordStepUp('Password1'),
      );

  Future<Response<dynamic>> protected() =>
      container.read(dioProvider).get<dynamic>('/api/v1/protected');

  TokenRefreshLock lock() => container.read(tokenRefreshLockProvider);

  test('401 while holding the lock: one refresh, one retry with the new '
      'Bearer, X-No-Retry on both', () async {
    adapter.unlink.addAll([_error(401), _tokens('3')]);

    await unlink();

    expect(adapter.refreshCalls, 1);
    final List<String> calls = adapter.wire
        .where((l) => l.contains('identities'))
        .toList();
    expect(calls, hasLength(2));
    expect(calls[0], endsWith('Bearer a1 true'));
    expect(calls[1], endsWith('Bearer a2 true'));
    expect(await storage.readRefreshToken(), 'r3');
    expect(lock().pending, isNull);
    expect(auth.forced, 0);
  });

  test('an UnauthorizedFailure with status 403 is not retried', () async {
    final RequestOptions options = RequestOptions(path: '/unlink');
    final FakeAuthRepository repo = FakeAuthRepository()
      ..unlinkFailure = UnauthorizedFailure(
        emailNotVerified: true,
        cause: DioException(
          requestOptions: options,
          response: Response<dynamic>(requestOptions: options, statusCode: 403),
        ),
      );
    final ProviderContainer c = ProviderContainer(
      retry: beauticaProviderRetry,
      overrides: [
        secureStorageProvider.overrideWith((_) => storage),
        authRepositoryProvider.overrideWith((_) => repo),
        authProvider.overrideWith(_Seeded.new),
      ],
    );
    addTearDown(c.dispose);
    await c.read(authProvider.future);

    await expectLater(
      c
          .read(authProvider.notifier)
          .unlinkIdentity(
            provider: SocialProvider.google,
            stepUp: const PasswordStepUp('Password1'),
          ),
      throwsA(isA<UnauthorizedFailure>()),
    );

    expect(repo.unlinkCalls, hasLength(1));
    expect(c.read(tokenRefreshLockProvider).pending, isNull);
  });

  test('a second 401 gives up: two unlink requests, no third', () async {
    adapter.unlink.addAll([_error(401), _error(401)]);

    await expectLater(unlink(), throwsA(isA<UnauthorizedFailure>()));

    expect(adapter.unlinkCalls, 2);
    expect(adapter.refreshCalls, 1);
    expect(lock().pending, isNull);
  });

  test('403 EMAIL_NOT_VERIFIED is not retried', () async {
    adapter.unlink.add(_error(403, 'EMAIL_NOT_VERIFIED'));

    await expectLater(unlink(), throwsA(isA<Failure>()));

    expect(adapter.unlinkCalls, 1);
    expect(adapter.refreshCalls, 0);
    expect(lock().pending, isNull);
  });

  test('unlink 200 with a parallel 401: replayed with the NEW Bearer on the '
      'wire, stored first, no refresh', () async {
    final Completer<void> gate = adapter.unlinkGate = Completer<void>();
    adapter.unlink.add(_tokens('2'));

    final Future<void> pending = unlink();
    await pumpEventQueue();
    final Future<Response<dynamic>> other = protected();
    await pumpEventQueue();
    gate.complete();
    await pending;
    expect((await other).statusCode, 200);

    expect(adapter.refreshCalls, 0);
    expect(adapter.protected.last, contains('Bearer a2'));
    expect(await storage.readRefreshToken(), 'r2');
  });

  test('unlink 400 with a parallel 401: the waiter refreshes itself, no '
      'logout', () async {
    final Completer<void> gate = adapter.unlinkGate = Completer<void>();
    adapter.unlink.add(_error(400));

    final Future<void> pending = unlink();
    final Future<void> failed = expectLater(pending, throwsA(isA<Failure>()));
    await pumpEventQueue();
    final Future<Response<dynamic>> other = protected();
    await pumpEventQueue();
    gate.complete();
    await failed;
    expect((await other).statusCode, 200);

    expect(adapter.refreshCalls, 1);
    expect(auth.forced, 0);
    expect(lock().pending, isNull);
  });

  test('a 401 while a refresh is already in flight (the cold-start path) '
      'joins it: no second refresh', () async {
    final Completer<AuthTokens> gate = Completer<AuthTokens>();
    final Future<AuthTokens> coldStart = refreshAndStore(
      lock: lock(),
      storage: storage,
      send: (_) => gate.future,
      adopt: container.read(authProvider.notifier).setAccessToken,
      canStore: () => true,
    );
    final Future<Response<dynamic>> other = protected();
    await pumpEventQueue();
    gate.complete(const AuthTokens(accessToken: 'a2', refreshToken: 'r2'));
    await coldStart;

    expect((await other).statusCode, 200);
    expect(adapter.refreshCalls, 0);
    expect(adapter.protected.last, contains('Bearer a2'));
  });

  for (final (int status, int forced) in [(500, 0), (401, 1), (400, 1)]) {
    test(
      'refresh after the 401 answers $status → $forced forced logout(s)',
      () async {
        adapter.unlink.add(_error(401));
        adapter.refresh = _error(status);

        await expectLater(unlink(), throwsA(isA<Failure>()));

        expect(auth.forced, forced);
        expect(adapter.unlinkCalls, 1);
        expect(await storage.readRefreshToken(), 'r1');
      },
    );
  }

  test('a logout while the unlink is in flight: nothing is written', () async {
    final Completer<void> gate = adapter.unlinkGate = Completer<void>();
    adapter.unlink.add(_tokens('2'));
    final Future<void> pending = unlink();
    final Future<void> failed = expectLater(
      pending,
      throwsA(isA<UnauthorizedFailure>()),
    );
    await pumpEventQueue();

    final Future<void> logout = container.read(authProvider.notifier).logout();
    await pumpEventQueue();
    gate.complete();
    await failed;
    await logout;

    expect(await storage.readRefreshToken(), isNull);
  });

  test('logout + another sign-in during the unlink HTTP call: the refresh '
      'after the 401 sends nothing', () async {
    final Completer<void> gate = Completer<void>();
    final FakeAuthRepository repo = FakeAuthRepository()
      ..loginResult = (
        _user,
        const AuthTokens(accessToken: 'b1', refreshToken: 'rt-b'),
      )
      ..meResult = _user
      ..unlinkDelay = gate.future
      ..unlinkFailure = UnauthorizedFailure(
        cause: DioException(
          requestOptions: RequestOptions(path: '/unlink'),
          response: Response<dynamic>(
            requestOptions: RequestOptions(path: '/unlink'),
            statusCode: 401,
          ),
        ),
      );
    final ProviderContainer c = ProviderContainer(
      retry: beauticaProviderRetry,
      overrides: [
        secureStorageProvider.overrideWith((_) => storage),
        authRepositoryProvider.overrideWith((_) => repo),
        authProvider.overrideWith(_Seeded.new),
      ],
    );
    addTearDown(c.dispose);
    await c.read(authProvider.future);
    final AuthNotifier notifier = c.read(authProvider.notifier);

    final Future<void> failed = expectLater(
      notifier.unlinkIdentity(
        provider: SocialProvider.google,
        stepUp: const PasswordStepUp('Password1'),
      ),
      throwsA(isA<UnauthorizedFailure>()),
    );
    await pumpEventQueue();
    await notifier.logout();
    await notifier.login('b@b.test', 'Password1');
    gate.complete();
    await failed;

    expect(repo.refreshCallCount, 0);
    expect(await storage.readRefreshToken(), 'rt-b');
    expect(c.read(tokenRefreshLockProvider).pending, isNull);
  });

  test('offline on the refresh after the 401: NetworkFailure, session and '
      'token kept', () async {
    adapter.unlink.add(_error(401));
    adapter.refreshDrops = true;

    await expectLater(unlink(), throwsA(isA<NetworkFailure>()));

    expect(auth.forced, 0);
    expect(await storage.readRefreshToken(), 'r1');
    expect(lock().pending, isNull);
  });

  test('unlink 401 joining an interceptor refresh that fails offline: '
      'NetworkFailure, no logout', () async {
    final Completer<void> unlinkGate = adapter.unlinkGate = Completer<void>();
    final Completer<void> refreshGate = adapter.refreshGate = Completer<void>();
    adapter.unlink.add(_error(401));
    adapter.refreshDrops = true;

    final Future<void> failed = expectLater(
      unlink(),
      throwsA(isA<NetworkFailure>()),
    );
    await pumpEventQueue();
    // The parallel 401 queues behind the unlink's lock, then owns the refresh.
    final Future<void> other = expectLater(
      protected(),
      throwsA(isA<DioException>()),
    );
    await pumpEventQueue();
    unlinkGate.complete();
    for (var i = 0; i < 100 && adapter.refreshCalls == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(adapter.refreshCalls, 1);
    await pumpEventQueue();
    refreshGate.complete();
    await failed;
    await other;

    expect(adapter.refreshCalls, 1);
    expect(auth.forced, 0);
    expect(await storage.readRefreshToken(), 'r1');
  });

  test('a pending refresh that FAILS: no claim, no unlink request', () async {
    final Completer<AuthTokens> held = lock().claim();
    final Future<void> failed = expectLater(
      unlink(),
      throwsA(isA<UnauthorizedFailure>()),
    );

    held.completeError(const UnauthorizedFailure());
    lock().release(held);
    await failed;

    expect(adapter.unlinkCalls, 0);
  });

  test('the unlink response is lost with a parallel 401: the waiter refresh '
      'is refused → exactly one forced logout (accepted, D9)', () async {
    final Completer<void> gate = adapter.unlinkGate = Completer<void>();
    adapter.unlinkDrops = true;
    adapter.refresh = _error(401);

    final Future<void> failed = expectLater(unlink(), throwsA(isA<Failure>()));
    await pumpEventQueue();
    final Future<void> other = expectLater(
      protected(),
      throwsA(isA<DioException>()),
    );
    await pumpEventQueue();
    gate.complete();
    await failed;
    await other;

    expect(auth.forced, 1);
    expect(lock().pending, isNull);
  });

  test('the rotated token cannot be written: the unlink fails, the lock is '
      'freed, a parallel 401 does not hang', () async {
    final _FailingStorage failing = _FailingStorage();
    await failing.writeRefreshToken('r1');
    failing.fail = true;
    final ProviderContainer c = ProviderContainer(
      retry: beauticaProviderRetry,
      overrides: [
        secureStorageProvider.overrideWith((_) => failing),
        authProvider.overrideWith(_Seeded.new),
      ],
    );
    addTearDown(c.dispose);
    c.read(dioProvider).httpClientAdapter = adapter;
    c.read(refreshDioProvider).httpClientAdapter = adapter;
    await c.read(authProvider.future);
    final Completer<void> gate = adapter.unlinkGate = Completer<void>();
    adapter.unlink.add(_tokens('2'));

    final Future<void> failed = expectLater(
      c
          .read(authProvider.notifier)
          .unlinkIdentity(
            provider: SocialProvider.google,
            stepUp: const PasswordStepUp('Password1'),
          ),
      throwsA(isA<UnknownFailure>()),
    );
    await pumpEventQueue();
    final Future<Object?> other = c
        .read(dioProvider)
        .get<dynamic>('/api/v1/protected')
        .then<Object?>((r) => r, onError: (Object e) => e);
    await pumpEventQueue();
    gate.complete();
    await failed;
    await other;

    expect(c.read(tokenRefreshLockProvider).pending, isNull);
  });

  group('forced refreshUser after a 401 of me() (AUTH-143)', () {
    final _Reply fresh = _ok({
      'id': 'u1',
      'role': 'CLIENT',
      'email': 'a@b.test',
      'firstName': 'Fresh',
      'hasPassword': true,
    });

    Future<void> read({bool force = true}) =>
        container.read(authProvider.notifier).refreshUser(force: force);

    Authenticated session() =>
        container.read(authProvider).value! as Authenticated;

    Future<void> expectKept() async {
      expect(auth.forced, 0);
      expect(session().accessToken, 'a1');
      expect(await storage.readRefreshToken(), 'r1');
      expect(lock().pending, isNull);
    }

    test('refresh rejected: one refresh, logoutForced once', () async {
      adapter.me.add(_error(401));
      adapter.refresh = _error(401);

      await read();

      expect(adapter.refreshCalls, 1);
      expect(auth.forced, 1);
    });

    test('refresh OK: me() again with the new Bearer, user updated', () async {
      adapter.me.addAll([_error(401), fresh]);

      await read();

      expect(adapter.meWire, hasLength(2));
      expect(adapter.meWire.last, endsWith('Bearer a2 true'));
      expect(session().user.firstName, 'Fresh');
      expect(await storage.readRefreshToken(), 'r2');
      expect(auth.forced, 0);
    });

    for (final (String name, int? status) in <(String, int?)>[
      ('offline', null),
      ('500', 500),
      ('429', 429),
    ]) {
      test('refresh $name: session and stored token kept', () async {
        adapter.me.add(_error(401));
        if (status == null) {
          adapter.refreshDrops = true;
        } else {
          adapter.refresh = _error(status);
        }

        await read();

        expect(adapter.refreshCalls, 1);
        await expectKept();
      });
    }

    for (final int status in <int>[403, 429, 500]) {
      test('me() $status: no refresh, session kept', () async {
        adapter.me.add(_error(status));

        await read();

        expect(adapter.refreshCalls, 0);
        await expectKept();
      });
    }

    test('a second 401: one refresh, two reads, no logout', () async {
      adapter.me.add(_error(401));

      await read();

      expect(adapter.refreshCalls, 1);
      expect(adapter.meWire, hasLength(2));
      expect(auth.forced, 0);
    });

    test('not forced: a 401 changes nothing', () async {
      adapter.me.add(_error(401));

      await read(force: false);

      expect(adapter.refreshCalls, 0);
      await expectKept();
    });

    test('logout and a new sign-in while me() runs: no refresh, the new '
        'session is untouched', () async {
      final Completer<void> gate = adapter.meGate = Completer<void>();
      adapter.me.addAll([_error(401), fresh]);
      final Future<void> pending = read();
      await pumpEventQueue();
      final AuthNotifier notifier = container.read(authProvider.notifier);
      await notifier.logout();
      await notifier.login('b@b.test', 'Password1');
      gate.complete();
      await pending;

      expect(adapter.refreshCalls, 0);
      expect(auth.forced, 0);
      expect(session().accessToken, 'b1');
      expect(await storage.readRefreshToken(), 'rt-b');
    });

    test('a logout running when the 401 arrives: the call completes only '
        'after it', () async {
      final Completer<void> meGate = adapter.meGate = Completer<void>();
      final Completer<void> logoutGate = adapter.logoutGate = Completer<void>();
      adapter.me.add(_error(401));
      bool done = false;
      final Future<void> pending = read().then((_) => done = true);
      await pumpEventQueue();
      final Future<void> logout = container
          .read(authProvider.notifier)
          .logout();
      await pumpEventQueue();
      meGate.complete();
      await pumpEventQueue();
      expect(done, isFalse);

      logoutGate.complete();
      await logout;
      await pending;
      expect(adapter.refreshCalls, 0);
    });

    test('a token renewed by another request while me() runs: no second '
        'refresh, user updated', () async {
      final Completer<void> gate = adapter.meGate = Completer<void>();
      adapter.me.addAll([_error(401), fresh]);
      final Future<void> pending = read();
      await pumpEventQueue();
      await protected();
      gate.complete();
      await pending;

      expect(adapter.refreshCalls, 1);
      expect(session().user.firstName, 'Fresh');
      expect(auth.forced, 0);
    });
  });
}
