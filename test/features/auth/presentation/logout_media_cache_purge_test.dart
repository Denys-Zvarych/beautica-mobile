// mobile-security MEDIUM-1 regression — logout must empty the shared media
// disk cache (2026-07-24, authored by mobile-qa for the consolidated fix round).
//
// ## THE DEFECT THIS PINS
//
// The shared media loader (core/media/beautica_image.dart) disk-caches remote
// avatars/photos for 7 days through `beauticaImageCacheManager`. `logout()`
// wipes secure storage, the register draft, the day-timeline PII cache and the
// screen-protection latch — but does NOT purge that media cache. So after a
// user signs out (or is force-logged-out on a failed refresh) the cached FACES
// of the clients that account viewed survive on disk for up to a week, readable
// by the next account to use the device. Client photos are PII; a sign-out must
// not leave them behind.
//
// ## STATUS: GREEN — RESOLVED (fix shipped in f35b8a3)
//
// `AuthNotifier.logout()` now purges the media cache through the OVERRIDE-AWARE
// active manager (`_activeMediaCacheManager.emptyCache()` in beautica_image.dart),
// NOT the raw `beauticaImageCacheManager` directly, so this test passes against
// the current tree. It remains as a regression pin: if a future change drops
// the purge from `logout()`, this goes red again.
//
// WHY THE OVERRIDE-AWARE PATH IS PART OF THE CONTRACT: the real
// `beauticaImageCacheManager` is backed by path_provider + sqflite and CANNOT
// run under `flutter test`. The only seam a test can observe the purge through
// is `debugMediaCacheManager` — the same seam every other media test uses. A
// fix that calls `beauticaImageCacheManager.emptyCache()` directly would both
// be untestable here AND throw `MissingPluginException` the first time it runs
// in a widget test. So "purge the ACTIVE manager" is the testable, correct
// shape — this test asserts exactly that.

import 'dart:async';
import 'dart:convert';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

// ---------------------------------------------------------------------------
// A cache manager that records emptyCache() — the purge the fix must trigger.
//
// Deliberately NOT the shared FakeMediaCacheManager (which throws on every
// method but getFileStream): logout does not fetch, so getFileStream is never
// hit; emptyCache is the ONE method under test and it must record, not throw.
// ---------------------------------------------------------------------------
class _SpyMediaCacheManager implements BaseCacheManager {
  _SpyMediaCacheManager({this.throwOnEmpty = false});

  /// Runs inside [emptyCache], to see the state at that moment.
  Future<void> Function()? onEmpty;

  /// Makes the disk purge fail (a wedged sqflite store).
  final bool throwOnEmpty;
  int emptyCacheCalls = 0;

  @override
  Future<void> emptyCache() async {
    emptyCacheCalls++;
    await onEmpty?.call();
    if (throwOnEmpty) throw StateError('disk cache wedged');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    '_SpyMediaCacheManager.${invocation.memberName} is not wired for this test',
  );
}

// ---------------------------------------------------------------------------
// Fixtures (mirrors logout_flow_test.dart)
// ---------------------------------------------------------------------------

const _testUser = User(
  id: 'u1',
  email: 'master@beautica.test',
  role: UserRole.independentMaster,
  firstName: 'Test',
  lastName: 'User',
);

const _testTokens = AuthTokens(
  accessToken: 'access-token',
  refreshToken: 'refresh-token',
);

Future<(ProviderContainer, FakeAuthRepository)>
_makeAuthenticatedContainer() async {
  final storage = FakeSecureStorage();
  await storage.writeRefreshToken('stored-refresh');

  final repo = FakeAuthRepository()
    ..refreshResult = _testTokens
    ..meResult = _testUser;

  final container = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: [
      secureStorageProvider.overrideWith((_) => storage),
      authRepositoryProvider.overrideWith((_) => repo),
    ],
  );
  addTearDown(container.dispose);

  // Background restore flips state to Authenticated — drain it.
  await container.read(authProvider.future);
  await pumpEventQueue();

  return (container, repo);
}

/// The keystore refuses every token write once [failWrites] is set.
class _FailingWriteStorage extends FakeSecureStorage {
  bool failWrites = false;

  @override
  Future<void> writeRefreshToken(String token) {
    if (failWrites) throw StateError('keystore unavailable');
    return super.writeRefreshToken(token);
  }
}

/// A start-up over a stored [token]; [refresh] is what `/auth/refresh` answers.
Future<(ProviderContainer, FakeAuthRepository, FakeSecureStorage)> _started({
  String? token,
  Object? refresh,
  FakeSecureStorage? store,
}) async {
  final storage = store ?? FakeSecureStorage();
  if (token != null) await storage.writeRefreshToken(token);
  final repo = FakeAuthRepository()
    ..refreshResult = refresh
    ..meResult = _testUser;
  final container = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: [
      secureStorageProvider.overrideWith((_) => storage),
      authRepositoryProvider.overrideWith((_) => repo),
    ],
  );
  addTearDown(container.dispose);
  await container.read(authProvider.future);
  await pumpEventQueue();
  return (container, repo, storage);
}

void main() {
  // S1 reads PaintingBinding.instance.imageCache.
  TestWidgetsFlutterBinding.ensureInitialized();
  late _SpyMediaCacheManager spy;

  setUp(() {
    spy = _SpyMediaCacheManager();
    debugMediaCacheManager = spy;
  });

  tearDown(() {
    debugMediaCacheManager = null;
  });

  group('AuthNotifier.logout — media cache purge (MEDIUM-1)', () {
    test('logout() empties the shared media disk cache so cached client faces do '
        'not survive sign-out [RED until the purge is added]', () async {
      final (container, _) = await _makeAuthenticatedContainer();
      expect(container.read(authProvider).value, isA<Authenticated>());
      expect(
        spy.emptyCacheCalls,
        0,
        reason: 'precondition: nothing has purged the media cache yet',
      );

      await container.read(authProvider.notifier).logout();
      // Tolerate a fire-and-forget purge (unawaited) as well as an awaited one.
      await pumpEventQueue();

      expect(
        spy.emptyCacheCalls,
        greaterThanOrEqualTo(1),
        reason:
            'logout() must purge the active media cache manager — the '
            'client photos this account viewed are PII cached on disk for 7 '
            'days and must not survive sign-out (mobile-security MEDIUM-1). '
            'Route the purge through _activeMediaCacheManager.emptyCache() '
            'so it respects debugMediaCacheManager and never touches sqflite '
            'in tests.',
      );
    });

    test('the purge still runs when the server-side logout call fails — the '
        'local wipe (tokens, draft, media) is unconditional', () async {
      final storage = FakeSecureStorage();
      await storage.writeRefreshToken('stored-refresh');
      final repo = FakeAuthRepository()
        ..refreshResult = _testTokens
        ..meResult = _testUser
        ..logoutThrows = true; // server revocation 4xx — tolerated

      final container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: [
          secureStorageProvider.overrideWith((_) => storage),
          authRepositoryProvider.overrideWith((_) => repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authProvider.future);
      await pumpEventQueue();

      await container.read(authProvider.notifier).logout();
      await pumpEventQueue();

      expect(
        container.read(authProvider).value,
        equals(const AuthSession.unauthenticated()),
      );
      expect(
        spy.emptyCacheCalls,
        greaterThanOrEqualTo(1),
        reason:
            'like the token wipe, the media purge must be best-effort and '
            'unconditional: a failed server revocation must not leave the '
            'previous account\'s cached faces on disk.',
      );
    });
    // Phase 407 audit S1 — the disk purge alone left the decoded copies of the
    // previous account's photos in Flutter's in-memory ImageCache.
    test('logout() also drops decoded images from the in-memory ImageCache '
        '(cached AND live entries)', () async {
      final ImageCache cache = PaintingBinding.instance.imageCache;
      addTearDown(cache.clear);
      const Object key = 'previous-account-face';
      final ImageStreamCompleter? decoded = cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future),
      );
      expect(decoded, isNotNull);
      // A listener = an Image widget still showing it (a LIVE entry).
      decoded?.addListener(ImageStreamListener((ImageInfo _, bool _) {}));
      expect(cache.containsKey(key), isTrue, reason: 'precondition');
      expect(cache.liveImageCount, greaterThan(0), reason: 'precondition');

      final (container, _) = await _makeAuthenticatedContainer();
      await container.read(authProvider.notifier).logout();
      await pumpEventQueue();

      expect(cache.containsKey(key), isFalse);
      expect(cache.pendingImageCount, 0);
      expect(cache.liveImageCount, 0);
      expect(spy.emptyCacheCalls, greaterThanOrEqualTo(1));
    });

    // The in-memory purge has its OWN best-effort guard (auth_notifier.dart):
    // a failing disk purge must not skip it — the decoded faces would stay
    // resident even though the disk copy was the one that failed.
    test('a FAILING disk purge does not skip the in-memory purge', () async {
      spy = _SpyMediaCacheManager(throwOnEmpty: true);
      debugMediaCacheManager = spy;
      final ImageCache cache = PaintingBinding.instance.imageCache;
      addTearDown(
        () => cache
          ..clear()
          ..clearLiveImages(),
      );
      // Its own key: the S1 test above leaves a LIVE entry behind on a
      // mutant, which a shared key would pick up here.
      const Object key = 'face-behind-a-failed-disk-purge';
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future),
      );
      expect(cache.containsKey(key), isTrue, reason: 'precondition');

      final (container, _) = await _makeAuthenticatedContainer();
      await container.read(authProvider.notifier).logout();
      await pumpEventQueue();

      expect(spy.emptyCacheCalls, 1, reason: 'the disk purge was attempted');
      expect(cache.containsKey(key), isFalse);
      expect(
        container.read(authProvider).value,
        equals(const AuthSession.unauthenticated()),
      );
    });
  });

  // Phase 758 - every other way a session ends or is replaced.
  group('session end / replacement - media cache purge', () {
    test('expired refresh token at start-up', () async {
      final String payload = base64Url
          .encode(utf8.encode('{"sub":"u1","exp":1}'))
          .replaceAll('=', '');
      await _started(token: 'h.$payload.s');
      expect(spy.emptyCacheCalls, 1);
    });

    test('refused refresh token at start-up', () async {
      await _started(token: 'stored', refresh: const UnauthorizedFailure());
      expect(spy.emptyCacheCalls, 1);
    });

    test('a normal start-up with a valid session does NOT purge', () async {
      final (container, _, _) = await _started(token: 'stored');
      expect(container.read(authProvider).value, isA<Authenticated>());
      expect(spy.emptyCacheCalls, 0);
    });

    test('a start-up with no stored token purges', () async {
      await _started();
      expect(spy.emptyCacheCalls, 1);
    });

    test('a sign-in with nothing kept adds no purge', () async {
      final (container, _, _) = await _started();
      await container.read(authProvider.notifier).login('a@b.test', 'pass123');
      expect(container.read(authProvider).value, isA<Authenticated>());
      expect(spy.emptyCacheCalls, 1, reason: 'the start-up one only');
    });

    test('a failed token save at verification drops the kept token', () async {
      final store = _FailingWriteStorage();
      final (container, _, _) = await _started(
        token: 'kept',
        refresh: const ServerFailure(statusCode: 503),
        store: store,
      );
      store.failWrites = true;
      await container
          .read(authProvider.notifier)
          .verifyEmail(email: 'a@b.test', otp: '123456');
      expect(container.read(authProvider).value, isA<Authenticated>());
      expect(await store.readRefreshToken(), isNull);
    });

    final Map<String, Future<void> Function(AuthNotifier, FakeAuthRepository)>
    signIns = <String, Future<void> Function(AuthNotifier, FakeAuthRepository)>{
      'password login': (n, _) => n.login('a@b.test', 'pass123'),
      'registration with a session': (n, repo) async {
        repo.registerResult = (_testUser, _testTokens);
        await n.register(
          email: 'a@b.test',
          password: 'pass1234',
          firstName: 'A',
          lastName: 'B',
        );
      },
      'social session': (n, _) => n.adoptSocialSession(_testUser, _testTokens),
      'email verification': (n, _) =>
          n.verifyEmail(email: 'a@b.test', otp: '123456'),
      'invite acceptance': (n, _) => n.acceptInvite(
        token: 'invite',
        password: 'pass1234',
        firstName: 'A',
        lastName: 'B',
      ),
    };
    for (final entry in signIns.entries) {
      test('${entry.key} over a kept session purges first', () async {
        // Start-up failed without a rejection: the old token stays.
        final (container, repo, storage) = await _started(
          token: 'kept',
          refresh: const ServerFailure(statusCode: 503),
        );
        expect(spy.emptyCacheCalls, 0, reason: 'precondition');
        final List<String?> storedAtPurge = <String?>[];
        spy.onEmpty = () async =>
            storedAtPurge.add(await storage.readRefreshToken());

        await entry.value(container.read(authProvider.notifier), repo);
        await pumpEventQueue();

        expect(storedAtPurge, <String?>['kept']);
        expect(container.read(authProvider).value, isA<Authenticated>());
      });
    }

    test('a failing purge does not block the sign-in', () async {
      spy = _SpyMediaCacheManager(throwOnEmpty: true);
      debugMediaCacheManager = spy;
      final (container, _, _) = await _started(
        token: 'kept',
        refresh: const ServerFailure(statusCode: 503),
      );
      await container.read(authProvider.notifier).login('a@b.test', 'pass123');
      expect(spy.emptyCacheCalls, 1);
      expect(container.read(authProvider).value, isA<Authenticated>());
    });
  });
}
