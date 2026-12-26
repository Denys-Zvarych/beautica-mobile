// Phase 2.7 — Tests for RefreshInterceptor behaviour.
//
// RefreshInterceptor receives a Riverpod [Ref] which is available only inside
// a Riverpod provider context. To obtain a real [Ref] in tests, we create a
// dummy provider that captures its [Ref] and expose it for use in the test.
//
// Covered scenarios:
//   1. 401 → refresh → retry with new Bearer token (exactly one refresh call).
//   2. 401 with X-No-Retry set → no second refresh attempt; handler.next called.
//   3. Multiple concurrent 401s → exactly one /auth/refresh call (single-flight).
//   4. Refresh rejected → logoutForced(); network / 5xx / 429 → session kept.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/refresh_dio_provider.dart';
import 'package:beautica_mobile/core/network/refresh_interceptor.dart';
import 'package:beautica_mobile/core/network/token_refresh_lock.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../helpers/fakes/fake_auth_repository.dart';
import '../../helpers/fakes/fake_secure_storage.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

part 'refresh_interceptor_test.g.dart';

// ---------------------------------------------------------------------------
// Mocks
// ---------------------------------------------------------------------------

class MockDio extends Mock implements Dio {}

class MockInterceptorHandler extends Mock implements ErrorInterceptorHandler {}

// ---------------------------------------------------------------------------
// Recording lock
//
// A [TokenRefreshLock] subclass that records the object passed to the claimed
// completer's `completeError`. This is the deterministic seam used to assert
// EXACTLY what `_runRefresh` surfaces to concurrent waiters (and rethrows):
// the regression we guard requires it to ALWAYS be a typed [Failure], never a
// raw [TypeError]/[CastError]/[Error] escaping from the cast-based body parse.
//
// The production [claim] creates a `Completer<AuthTokens>` and `_runRefresh`
// calls `completer.completeError(failure, st)` on it. We attach a listener to
// that completer's future so we capture the error object verbatim, with its
// real runtime type intact (the `onError` catch later swallows it).
class _RecordingRefreshLock extends TokenRefreshLock {
  /// The error object the most recent in-flight completer failed with, if any.
  Object? capturedError;

  @override
  Completer<AuthTokens> claim() {
    final completer = super.claim();
    // Observe the terminal error without consuming it for real waiters.
    completer.future.then<void>(
      (_) {},
      onError: (Object e, StackTrace _) => capturedError = e,
    );
    return completer;
  }
}

/// Real [AuthNotifier] (cold start unchanged) that records WHICH logout entry
/// point was invoked. `logoutForced` is overridden WITHOUT `super`, so it does
/// not also register as a plain `logout`.
class _RecordingAuth extends AuthNotifier {
  final List<String> calls = <String>[];

  @override
  Future<void> logout() async => calls.add('logout');

  @override
  Future<void> logoutForced() async => calls.add('logoutForced');
}

/// Real [AuthNotifier] that only counts `logoutForced`.
class _ForcedCountingAuth extends AuthNotifier {
  int forced = 0;

  @override
  Future<void> logoutForced() {
    forced++;
    return super.logoutForced();
  }
}

// ---------------------------------------------------------------------------
// Ref-capture provider
//
// A keepAlive provider whose sole job is to expose its [Ref] so we can pass
// it to [RefreshInterceptor] in tests. In production, [RefreshInterceptor] is
// constructed inside [dioProvider] which already has a real [Ref].
// ---------------------------------------------------------------------------

@Riverpod(keepAlive: true)
Ref testRef(Ref ref) => ref;

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

RequestOptions _opts(String path, {Map<String, dynamic>? headers}) =>
    RequestOptions(
      path: path,
      baseUrl: 'https://api.beautica.test',
      headers: headers ?? {},
    );

DioException make401(RequestOptions opts) => DioException(
  requestOptions: opts,
  response: Response(requestOptions: opts, statusCode: 401),
  type: DioExceptionType.badResponse,
);

Map<String, dynamic> refreshEnvelope({
  String access = 'new-access',
  String refresh = 'new-refresh',
}) => {
  'data': {'accessToken': access, 'refreshToken': refresh},
};

ProviderContainer makeContainer({
  required FakeSecureStorage storage,
  required FakeAuthRepository repo,
  required Dio refreshDio,
  TokenRefreshLock? lock,
  List<Override> extraOverrides = const <Override>[],
}) {
  final container = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: [
      secureStorageProvider.overrideWith((_) => storage),
      authRepositoryProvider.overrideWith((_) => repo),
      refreshDioProvider.overrideWith((_) => refreshDio),
      if (lock != null) tokenRefreshLockProvider.overrideWith((_) => lock),
      ...extraOverrides,
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Stubs the `/auth/refresh` POST to return a 200 with a malformed [body] —
/// the transient empty/mistyped envelope that used to throw a raw
/// `TypeError`/`CastError` from the `as Map`/`as String` casts in `_runRefresh`.
void _stubMalformedRefresh(MockDio refreshDio, Map<String, dynamic>? body) {
  when(
    () => refreshDio.post<Map<String, dynamic>>(
      '/api/v1/auth/refresh',
      data: any(named: 'data'),
    ),
  ).thenAnswer(
    (_) async => Response(
      requestOptions: _opts('/api/v1/auth/refresh'),
      statusCode: 200,
      data: body,
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  setUpAll(() {
    registerFallbackValue(RequestOptions(path: '/'));
    registerFallbackValue(
      Response<dynamic>(requestOptions: RequestOptions(path: '/')),
    );
    registerFallbackValue(
      DioException(requestOptions: RequestOptions(path: '/')),
    );
  });

  // -------------------------------------------------------------------------
  // Test 1 — Retry once on 401 with new token
  // -------------------------------------------------------------------------
  test('should retry once on 401 with new access token', () async {
    final storage = FakeSecureStorage();
    await storage.writeRefreshToken('stored-refresh');
    final repo = FakeAuthRepository();
    final refreshDio = MockDio();
    final mainDio = MockDio();

    when(
      () => refreshDio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: any(named: 'data'),
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: _opts('/api/v1/auth/refresh'),
        statusCode: 200,
        data: refreshEnvelope(),
      ),
    );

    when(() => mainDio.fetch<dynamic>(any())).thenAnswer(
      (_) async => Response(
        requestOptions: _opts('/protected'),
        statusCode: 200,
        data: 'ok',
      ),
    );

    final container = makeContainer(
      storage: storage,
      repo: repo,
      refreshDio: refreshDio,
    );

    final ref = container.read(testRefProvider);
    // Allow authProvider cold-start to settle (no stored RT → Unauthenticated).
    await container.read(authProvider.future);

    final handler = MockInterceptorHandler();
    final interceptor = RefreshInterceptor(ref, mainDio);

    // M6 (MEDIUM-2): `onError` awaits `(_refreshing ??= _runRefresh()).future`
    // and only then resolves/forwards the handler, so awaiting onError is the
    // interceptor's actual completion signal — no timer sleep needed.
    await interceptor.onError(make401(_opts('/protected')), handler);

    // Exactly one refresh call.
    verify(
      () => refreshDio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: any(named: 'data'),
      ),
    ).called(1);

    // Retry was issued.
    final fetched = verify(() => mainDio.fetch<dynamic>(captureAny())).captured;
    expect(fetched, hasLength(1));

    final retriedOpts = fetched.first as RequestOptions;
    expect(retriedOpts.headers['X-No-Retry'], equals('true'));
    expect(retriedOpts.headers['Authorization'], equals('Bearer new-access'));

    // handler.resolve was called; handler.next must NOT have been called.
    verify(() => handler.resolve(any())).called(1);
    verifyNever(() => handler.next(any()));
  });

  // -------------------------------------------------------------------------
  // FormData (single-use body) -> refresh, but NO replay; original 401 forwarded
  // -------------------------------------------------------------------------
  test(
    'FormData body: refreshes once, does not replay, forwards the 401',
    () async {
      final storage = FakeSecureStorage();
      await storage.writeRefreshToken('stored-refresh');
      final repo = FakeAuthRepository();
      final refreshDio = MockDio();
      final mainDio = MockDio();

      when(
        () => refreshDio.post<Map<String, dynamic>>(
          '/api/v1/auth/refresh',
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: _opts('/api/v1/media/avatar'),
          statusCode: 200,
          data: refreshEnvelope(),
        ),
      );

      final container = makeContainer(
        storage: storage,
        repo: repo,
        refreshDio: refreshDio,
      );
      final ref = container.read(testRefProvider);
      await container.read(authProvider.future);

      final handler = MockInterceptorHandler();
      final interceptor = RefreshInterceptor(ref, mainDio);
      final opts = _opts('/api/v1/media/avatar')
        ..data = FormData.fromMap(<String, Object>{'k': 'v'});
      final err = make401(opts);

      await interceptor.onError(err, handler);

      verify(
        () => refreshDio.post<Map<String, dynamic>>(
          '/api/v1/auth/refresh',
          data: any(named: 'data'),
        ),
      ).called(1);
      verifyNever(() => mainDio.fetch<dynamic>(any()));
      verifyNever(() => handler.resolve(any()));
      verify(() => handler.next(err)).called(1);
    },
  );

  // Stream (single-use body) -> refresh, but NO replay; original 401 forwarded.
  test(
    'Stream body: refreshes once, does not replay, forwards the 401',
    () async {
      final storage = FakeSecureStorage();
      await storage.writeRefreshToken('stored-refresh');
      final repo = FakeAuthRepository();
      final refreshDio = MockDio();
      final mainDio = MockDio();

      when(
        () => refreshDio.post<Map<String, dynamic>>(
          '/api/v1/auth/refresh',
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: _opts('/api/v1/upload'),
          statusCode: 200,
          data: refreshEnvelope(),
        ),
      );

      final container = makeContainer(
        storage: storage,
        repo: repo,
        refreshDio: refreshDio,
      );
      final ref = container.read(testRefProvider);
      await container.read(authProvider.future);

      final handler = MockInterceptorHandler();
      final interceptor = RefreshInterceptor(ref, mainDio);
      final opts = _opts('/api/v1/upload')
        ..data = Stream<List<int>>.fromIterable(<List<int>>[
          <int>[1, 2, 3],
        ]);
      final err = make401(opts);

      await interceptor.onError(err, handler);

      verify(
        () => refreshDio.post<Map<String, dynamic>>(
          '/api/v1/auth/refresh',
          data: any(named: 'data'),
        ),
      ).called(1);
      verifyNever(() => mainDio.fetch<dynamic>(any()));
      verifyNever(() => handler.resolve(any()));
      verify(() => handler.next(err)).called(1);
    },
  );

  // -------------------------------------------------------------------------
  // Test 2 — X-No-Retry set → no refresh; handler.next called
  // -------------------------------------------------------------------------
  test('should not retry when X-No-Retry is set; calls handler.next', () async {
    final storage = FakeSecureStorage();
    final repo = FakeAuthRepository();
    final refreshDio = MockDio();
    final mainDio = MockDio();

    final container = makeContainer(
      storage: storage,
      repo: repo,
      refreshDio: refreshDio,
    );

    final ref = container.read(testRefProvider);
    final handler = MockInterceptorHandler();
    final interceptor = RefreshInterceptor(ref, mainDio);

    final opts = _opts('/protected', headers: {'X-No-Retry': 'true'});
    await interceptor.onError(make401(opts), handler);

    // handler.next is called; no refresh attempted; handler.resolve not called.
    verify(() => handler.next(any())).called(1);
    verifyNever(() => handler.resolve(any()));
    verifyNever(
      () => refreshDio.post<Map<String, dynamic>>(
        any(),
        data: any(named: 'data'),
      ),
    );
  });

  // Refresh failure must end the session through logoutForced() — the access
  // token is already dead, so the push DELETE (a certain 401) must be skipped.
  // M688 audit-fix: only a REJECTED refresh ends the session.
  for (final (String name, int? status, bool forced) in <(String, int?, bool)>[
    ('connection error', null, false),
    ('503', 503, false),
    ('429', 429, false),
    ('401', 401, true),
    ('400', 400, true),
    ('403', 403, true),
  ]) {
    test('refresh $name → ${forced ? 'one logoutForced()' : 'session kept'}; '
        'the caller sees its 401', () async {
      final storage = FakeSecureStorage();
      await storage.writeRefreshToken('stored-refresh');
      final refreshDio = MockDio();
      final mainDio = MockDio();
      final opts = _opts('/api/v1/auth/refresh');
      when(
        () => refreshDio.post<Map<String, dynamic>>(
          '/api/v1/auth/refresh',
          data: any(named: 'data'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: opts,
          type: status == null
              ? DioExceptionType.connectionError
              : DioExceptionType.badResponse,
          response: status == null
              ? null
              : Response<dynamic>(requestOptions: opts, statusCode: status),
        ),
      );
      final auth = _RecordingAuth();
      final container = makeContainer(
        storage: storage,
        repo: FakeAuthRepository(),
        refreshDio: refreshDio,
        extraOverrides: [authProvider.overrideWith(() => auth)],
      );
      final ref = container.read(testRefProvider);
      await container.read(authProvider.future);
      // Cold start used the stored token: put a known one back.
      await storage.writeRefreshToken('stored-refresh');

      final handler = MockInterceptorHandler();
      final err = make401(_opts('/protected'));
      await RefreshInterceptor(ref, mainDio).onError(err, handler);

      expect(auth.calls, forced ? <String>['logoutForced'] : <String>[]);
      expect(await storage.readRefreshToken(), 'stored-refresh');
      verify(() => handler.next(err)).called(1);
      verifyNever(() => handler.resolve(any()));
      verifyNever(() => mainDio.fetch<dynamic>(any()));
    });
  }

  test('a logout while the refresh is in flight: storage stays empty, one '
      'server logout', () async {
    final storage = FakeSecureStorage();
    await storage.writeRefreshToken('stored-refresh');
    final repo = FakeAuthRepository();
    final refreshDio = MockDio();
    final gate = Completer<void>();
    when(
      () => refreshDio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async {
      await gate.future;
      return Response(
        requestOptions: _opts('/api/v1/auth/refresh'),
        statusCode: 200,
        data: refreshEnvelope(),
      );
    });
    final container = makeContainer(
      storage: storage,
      repo: repo,
      refreshDio: refreshDio,
    );
    final ref = container.read(testRefProvider);
    await container.read(authProvider.future);
    await storage.writeRefreshToken('stored-refresh');

    final mainDio = MockDio();
    final handler = MockInterceptorHandler();
    final Future<void> pending = RefreshInterceptor(
      ref,
      mainDio,
    ).onError(make401(_opts('/protected')), handler);
    await pumpEventQueue();
    await container.read(authProvider.notifier).logout();
    gate.complete();
    await pending;

    expect(await storage.readRefreshToken(), isNull);
    expect(repo.logoutCallCount, 1);
    verify(() => handler.next(any())).called(1);
    verifyNever(() => mainDio.fetch<dynamic>(any()));
  });

  test('logout then sign-in while the refresh is in flight: the new token '
      'stays, the old pair is never adopted, no second logout', () async {
    final storage = FakeSecureStorage();
    await storage.writeRefreshToken('rt-a');
    final repo = FakeAuthRepository()
      ..loginResult = (
        const User(id: 'b', role: UserRole.client),
        const AuthTokens(accessToken: 'access-b', refreshToken: 'rt-b'),
      );
    final refreshDio = MockDio();
    final gate = Completer<void>();
    when(
      () => refreshDio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async {
      await gate.future;
      return Response(
        requestOptions: _opts('/api/v1/auth/refresh'),
        statusCode: 200,
        data: refreshEnvelope(access: 'access-a2', refresh: 'rt-a2'),
      );
    });
    final lock = _RecordingRefreshLock();
    final container = makeContainer(
      storage: storage,
      repo: repo,
      refreshDio: refreshDio,
      lock: lock,
    );
    final ref = container.read(testRefProvider);
    await container.read(authProvider.future);
    await storage.writeRefreshToken('rt-a');

    final mainDio = MockDio();
    final handler = MockInterceptorHandler();
    final Future<void> pending = RefreshInterceptor(
      ref,
      mainDio,
    ).onError(make401(_opts('/protected')), handler);
    await pumpEventQueue();
    final AuthNotifier auth = container.read(authProvider.notifier);
    await auth.logout();
    await auth.login('b@b.test', 'Passw0rd!');
    expect(await storage.readRefreshToken(), 'rt-b');
    gate.complete();
    await pending;

    expect(await storage.readRefreshToken(), 'rt-b');
    expect(auth.lastKnownAccessToken, 'access-b');
    // Stale owner: joiners are told to take their own turn.
    expect(lock.capturedError, isA<TokenLockAbandoned>());
    expect(repo.logoutCallCount, 1);
    expect(container.read(authProvider).value, isA<Authenticated>());
    verify(() => handler.next(any())).called(1);
    verifyNever(() => mainDio.fetch<dynamic>(any()));
  });

  // Both rows: a new-session 401 joins the old session's held refresh.
  for (final bool rejected in <bool>[true, false]) {
    test('a new-session 401 joining a stale refresh that '
        '${rejected ? 'is rejected' : 'returns a pair'}: it refreshes with the '
        'new token and replays; no logoutForced', () async {
      final storage = FakeSecureStorage();
      final repo = FakeAuthRepository()
        ..loginResult = (
          const User(id: 'b', role: UserRole.client),
          const AuthTokens(accessToken: 'access-b', refreshToken: 'rt-b'),
        );
      final refreshDio = MockDio();
      final gate = Completer<void>();
      final sent = <String>[];
      final opts = _opts('/api/v1/auth/refresh');
      when(
        () => refreshDio.post<Map<String, dynamic>>(
          '/api/v1/auth/refresh',
          data: any(named: 'data'),
        ),
      ).thenAnswer((invocation) async {
        final data = invocation.namedArguments[#data] as Map<String, dynamic>;
        final String rt = data['refreshToken'] as String;
        sent.add(rt);
        if (rt == 'rt-a') {
          await gate.future;
          if (rejected) {
            throw DioException(
              requestOptions: opts,
              response: Response<dynamic>(
                requestOptions: opts,
                statusCode: 401,
              ),
              type: DioExceptionType.badResponse,
            );
          }
        }
        return Response(
          requestOptions: opts,
          statusCode: 200,
          data: refreshEnvelope(access: '$rt-access', refresh: '$rt-next'),
        );
      });
      final mainDio = MockDio();
      when(() => mainDio.fetch<dynamic>(any())).thenAnswer(
        (_) async => Response(requestOptions: _opts('/b'), statusCode: 200),
      );
      final auth = _ForcedCountingAuth();
      final container = makeContainer(
        storage: storage,
        repo: repo,
        refreshDio: refreshDio,
        extraOverrides: [authProvider.overrideWith(() => auth)],
      );
      final ref = container.read(testRefProvider);
      await container.read(authProvider.future);
      await storage.writeRefreshToken('rt-a');
      final interceptor = RefreshInterceptor(ref, mainDio);

      final oldHandler = MockInterceptorHandler();
      final Future<void> old = interceptor.onError(
        make401(_opts('/a')),
        oldHandler,
      );
      await pumpEventQueue();
      await auth.logout();
      await auth.login('b@b.test', 'Passw0rd!');
      final newHandler = MockInterceptorHandler();
      final Future<void> joined = interceptor.onError(
        make401(_opts('/b')),
        newHandler,
      );
      await pumpEventQueue();
      expect(sent, <String>['rt-a']);
      gate.complete();
      await Future.wait(<Future<void>>[old, joined]);

      expect(sent, <String>['rt-a', 'rt-b']);
      expect(await storage.readRefreshToken(), 'rt-b-next');
      verify(() => newHandler.resolve(any())).called(1);
      verify(() => oldHandler.next(any())).called(1);
      expect(auth.forced, 0);
    });
  }

  // -------------------------------------------------------------------------
  // Test 3 — Concurrent 401s → single-flight (exactly one refresh)
  // -------------------------------------------------------------------------
  test('concurrent 401s trigger exactly one refresh call', () async {
    final storage = FakeSecureStorage();
    await storage.writeRefreshToken('stored-refresh');
    final repo = FakeAuthRepository();
    final refreshDio = MockDio();
    final mainDio = MockDio();

    when(
      () => refreshDio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return Response(
        requestOptions: _opts('/api/v1/auth/refresh'),
        statusCode: 200,
        data: refreshEnvelope(),
      );
    });

    when(() => mainDio.fetch<dynamic>(any())).thenAnswer(
      (_) async => Response(
        requestOptions: _opts('/protected'),
        statusCode: 200,
        data: 'ok',
      ),
    );

    final container = makeContainer(
      storage: storage,
      repo: repo,
      refreshDio: refreshDio,
    );

    final ref = container.read(testRefProvider);
    // Settle authProvider's cold-start background restore BEFORE running the
    // interceptor. With a stored refresh token present, the background task
    // (build() → _restoreSessionInBackground) writes `state` asynchronously;
    // settling it here keeps that write inside the test rather than racing
    // container disposal at tearDown (which would throw "Ref ... disposed").
    await container.read(authProvider.future);
    final interceptor = RefreshInterceptor(ref, mainDio);

    final handlers = List.generate(3, (_) => MockInterceptorHandler());
    // M6 (MEDIUM-2): Future.wait resolves only after all three onError calls
    // complete — each awaits the shared single-flight Completer — so this is
    // the deterministic completion signal. No trailing timer sleep needed.
    await Future.wait(
      List.generate(
        3,
        (i) => interceptor.onError(make401(_opts('/protected')), handlers[i]),
      ),
    );

    verify(
      () => refreshDio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: any(named: 'data'),
      ),
    ).called(1);
  });

  test('a 401 on /auth/logout: no refresh, no logout (M688 D4)', () async {
    final refreshDio = MockDio();
    final container = makeContainer(
      storage: FakeSecureStorage(),
      repo: FakeAuthRepository(),
      refreshDio: refreshDio,
    );
    final handler = MockInterceptorHandler();

    await RefreshInterceptor(
      container.read(testRefProvider),
      MockDio(),
    ).onError(make401(_opts('/api/v1/auth/logout')), handler);

    verify(() => handler.next(any())).called(1);
    verifyZeroInteractions(refreshDio);
  });

  // -------------------------------------------------------------------------
  // Test 5 — null refresh token path
  // -------------------------------------------------------------------------
  test(
    'null refresh token → UnauthorizedFailure thrown; logout called; handler.next called',
    () async {
      // Storage is empty — no refresh token written.
      final storage = FakeSecureStorage();
      final repo = FakeAuthRepository();
      final refreshDio = MockDio();
      final mainDio = MockDio();

      final container = makeContainer(
        storage: storage,
        repo: repo,
        refreshDio: refreshDio,
      );
      final ref = container.read(testRefProvider);
      await container.read(authProvider.future);

      final handler = MockInterceptorHandler();
      final interceptor = RefreshInterceptor(ref, mainDio);

      // M6 (MEDIUM-2): awaiting onError is deterministic — the null-token path
      // throws inside _runRefresh, the catch awaits logout(), then handler.next.
      await interceptor.onError(make401(_opts('/protected')), handler);

      // The interceptor forces a logout on any refresh failure; with no stored
      // refresh token there is nothing to revoke, so no server call (M688 D4).
      expect(repo.logoutCallCount, equals(0));

      // handler.next must be called (not handler.resolve — the request failed).
      verify(() => handler.next(any())).called(1);
      verifyNever(() => handler.resolve(any()));
      verifyNever(() => mainDio.fetch<dynamic>(any()));
    },
  );

  // -------------------------------------------------------------------------
  // Regression — malformed refresh body must surface a Failure, never a raw
  // TypeError/CastError. (Profile-save flaky errUnknown root cause.)
  //
  // Before the fix, `_runRefresh` parsed the body with
  // `response.data!['data'] as Map` + `as String`. A transient 200 with an
  // empty/mistyped body threw a raw TypeError that escaped _runRefresh,
  // propagated to concurrent waiters via completeError, and bubbled past the
  // repository's `on DioException` arm out to the screen as errUnknown.
  // -------------------------------------------------------------------------
  group('malformed refresh body guard (regression)', () {
    // The malformed shapes that previously triggered raw cast errors.
    final malformedBodies = <String, Map<String, dynamic>?>{
      'null body': null,
      'empty map': <String, dynamic>{},
      'null data': {'data': null},
      'data is not a map (String)': {'data': 'not-a-map'},
      'data missing tokens': {'data': <String, dynamic>{}},
      'tokens are wrong type (int)': {
        'data': {'accessToken': 1, 'refreshToken': 2},
      },
      'empty token strings': {
        'data': {'accessToken': '', 'refreshToken': ''},
      },
    };

    for (final entry in malformedBodies.entries) {
      test(
        '_runRefresh surfaces a Failure (not a raw Error) for ${entry.key}',
        () async {
          final storage = FakeSecureStorage();
          await storage.writeRefreshToken('stored-refresh');
          final repo = FakeAuthRepository();
          final refreshDio = MockDio();
          final mainDio = MockDio();
          final lock = _RecordingRefreshLock();

          _stubMalformedRefresh(refreshDio, entry.value);

          final container = makeContainer(
            storage: storage,
            repo: repo,
            refreshDio: refreshDio,
            lock: lock,
          );
          final ref = container.read(testRefProvider);
          await container.read(authProvider.future);

          final handler = MockInterceptorHandler();
          final interceptor = RefreshInterceptor(ref, mainDio);

          await interceptor.onError(make401(_opts('/protected')), handler);

          // The error the in-flight completer failed with — i.e. exactly what
          // `_runRefresh` rethrew and what a concurrent waiter would receive.
          final captured = lock.capturedError;
          expect(
            captured,
            isNotNull,
            reason: 'the refresh must fail on a malformed body',
          );
          expect(
            captured,
            isA<Failure>(),
            reason: 'a malformed refresh body must surface a typed Failure',
          );
          expect(
            captured,
            isA<UnauthorizedFailure>(),
            reason: 'malformed refresh body is treated as an auth failure',
          );
          // The crux of the regression: NEVER a raw runtime Error/TypeError.
          expect(
            captured,
            isNot(isA<Error>()),
            reason: 'a raw TypeError/CastError must never escape _runRefresh',
          );
          expect(captured, isNot(isA<TypeError>()));

          // Behavioural guarantee: the failed refresh logs the user out and
          // forwards the original error (never resolves the request).
          expect(repo.logoutCallCount, equals(1));
          verify(() => handler.next(any())).called(1);
          verifyNever(() => handler.resolve(any()));
          verifyNever(() => mainDio.fetch<dynamic>(any()));
        },
      );
    }

    test(
      'concurrent waiter on malformed refresh receives a Failure, not a raw error',
      () async {
        final storage = FakeSecureStorage();
        await storage.writeRefreshToken('stored-refresh');
        final repo = FakeAuthRepository();
        final refreshDio = MockDio();
        final mainDio = MockDio();
        final lock = _RecordingRefreshLock();

        // Delay so the second onError arrives while the first holds the lock
        // and is awaiting the (malformed) refresh response — exercising the
        // `lock.pending != null` concurrent-waiter branch in onError.
        when(
          () => refreshDio.post<Map<String, dynamic>>(
            '/api/v1/auth/refresh',
            data: any(named: 'data'),
          ),
        ).thenAnswer((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return Response(
            requestOptions: _opts('/api/v1/auth/refresh'),
            statusCode: 200,
            // Malformed: empty envelope → typed UnauthorizedFailure.
            data: const <String, dynamic>{},
          );
        });

        final container = makeContainer(
          storage: storage,
          repo: repo,
          refreshDio: refreshDio,
          lock: lock,
        );
        final ref = container.read(testRefProvider);
        await container.read(authProvider.future);

        final interceptor = RefreshInterceptor(ref, mainDio);
        final handlers = List.generate(2, (_) => MockInterceptorHandler());

        // Both onError calls await the single shared completer. The waiter
        // (handler[1]) receives the SAME terminal error as the claimant.
        await Future.wait(
          List.generate(
            2,
            (i) =>
                interceptor.onError(make401(_opts('/protected')), handlers[i]),
          ),
        );

        // Exactly one refresh issued (single-flight preserved).
        verify(
          () => refreshDio.post<Map<String, dynamic>>(
            '/api/v1/auth/refresh',
            data: any(named: 'data'),
          ),
        ).called(1);

        // The error shared with the concurrent waiter is a typed Failure.
        expect(lock.capturedError, isA<UnauthorizedFailure>());
        expect(
          lock.capturedError,
          isNot(isA<Error>()),
          reason:
              'concurrent waiter must never receive a raw TypeError/CastError',
        );
      },
    );
  });
}
