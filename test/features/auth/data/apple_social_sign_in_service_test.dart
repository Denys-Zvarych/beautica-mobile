// Phase 678 (D2, D3, D7; R-MQ12) — AppleSocialSignInService through a fake
// adapter, and the AUTH-E10 name cache (injected clock).
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'dart:math';

import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/core/storage/storage_keys.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/data/apple_name_cache.dart';
import 'package:beautica_mobile/features/auth/data/apple_sign_in_adapter.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/presentation/social_flow_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';

final class _MemStore implements DiagnosticsStore {
  final Map<String, String> data = <String, String>{};
  Object? writeError;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    final Object? e = writeError;
    if (e != null) throw e;
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async => data.remove(key);
}

final class _FakeAdapter implements AppleSignInAdapter {
  final List<String> hashedNonces = <String>[];
  AppleAdapterCredential credential = const AppleAdapterCredential(
    identityToken: 'id-token',
    authorizationCode: 'auth-code',
  );
  AppleAdapterException? error;
  Object? rawError;

  @override
  Future<AppleAdapterCredential> getCredential({
    required String hashedNonce,
  }) async {
    hashedNonces.add(hashedNonce);
    final Object? raw = rawError;
    if (raw != null) throw raw;
    final AppleAdapterException? e = error;
    if (e != null) throw e;
    return credential;
  }
}

void main() {
  late _MemStore store;
  late _FakeAdapter adapter;
  late DateTime now;
  Object? nonceError;
  late AppleNameCache cache;
  late AppleSocialSignInService service;
  late int nonceFetches;

  setUp(() {
    nonceFetches = 0;
    store = _MemStore();
    adapter = _FakeAdapter();
    now = DateTime.utc(2026, 12, 21, 10);
    nonceError = null;
    cache = AppleNameCache(store: store, clock: () => now);
    service = AppleSocialSignInService(
      adapter: adapter,
      random: Random(7),
      fetchNonce: () async {
        nonceFetches++;
        final Object? e = nonceError;
        if (e != null) throw e;
        return 'raw-nonce';
      },
      nameCache: cache,
    );
  });

  group('nonce (D2)', () {
    test('SHA-256 hex against a known vector', () {
      // sha256("abc")
      expect(
        AppleSocialSignInService.hashNonce('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('Apple gets the HASH, the credential carries the RAW nonce', () async {
      final SocialAuthAttempt a = await service.authenticate();

      expect(
        adapter.hashedNonces.single,
        AppleSocialSignInService.hashNonce('raw-nonce'),
      );
      final SocialCredential c = a as SocialCredential;
      expect(c.provider, SocialProvider.apple);
      expect(c.token, 'id-token');
      expect(c.authorizationCode, 'auth-code');
      expect(c.rawNonce, 'raw-nonce');
      expect(c.toString(), isNot(contains('id-token')));
    });

    test(
      'a nonce endpoint failure is an error and Apple is NOT called',
      () async {
        nonceError = const NetworkFailure(cause: 'down');

        final SocialAuthAttempt a = await service.authenticate();

        expect(a, isA<SocialSignInFailed>());
        expect(adapter.hashedNonces, isEmpty);
      },
    );

    // M688 (M-E7) — the kill switch and "offline" keep their typed failure (so
    // the screen shows their copy); anything else stays generic.
    for (final (String name, Object thrown, bool typed)
        in <(String, Object, bool)>[
          ('offline', const NetworkFailure(), true),
          (
            '403 SOCIAL_PROVIDER_DISABLED',
            const SocialAuthFailure(
              code: SocialAuthErrorCode.providerDisabled,
              provider: SocialProvider.apple,
            ),
            true,
          ),
          ('a 500', const ServerFailure(statusCode: 500), false),
        ]) {
      test(
        'nonce $name → ${typed ? 'the typed failure' : 'generic'}',
        () async {
          nonceError = thrown;

          final SocialAuthAttempt a = await service.authenticate();

          expect(
            (a as SocialSignInFailed).failure,
            typed ? same(thrown) : isNull,
          );
          expect(adapter.hashedNonces, isEmpty);
        },
      );
    }
  });

  group('step-up (MS-Q1, AUTH-108)', () {
    test('uses a LOCAL nonce: never calls the nonce endpoint', () async {
      nonceError = StateError('nonce endpoint must not be called');

      final SocialAuthAttempt a = await service.authenticateForReauth();

      expect(nonceFetches, 0);
      expect(a, isA<SocialCredential>());
      expect((a as SocialCredential).token, 'id-token');
    });

    test('hashed nonce is 64 hex chars and differs between calls', () async {
      await service.authenticateForReauth();
      await service.authenticateForReauth();

      expect(adapter.hashedNonces, hasLength(2));
      for (final String h in adapter.hashedNonces) {
        expect(h, matches(RegExp(r'^[0-9a-f]{64}$')));
      }
      expect(adapter.hashedNonces[0], isNot(adapter.hashedNonces[1]));
    });

    test(
      'returns the identity token only and never writes the name cache',
      () async {
        adapter.credential = const AppleAdapterCredential(
          identityToken: 't',
          authorizationCode: 'code',
          givenName: 'Олена',
          familyName: 'Коваль',
        );

        final SocialCredential c =
            await service.authenticateForReauth() as SocialCredential;

        expect(c.token, 't');
        expect(c.authorizationCode, isNull);
        expect(c.rawNonce, isNull);
        expect(c.givenName, isNull);
        expect(store.data, isEmpty);
      },
    );

    test('a cancel is silent', () async {
      adapter.error = const AppleAdapterException(
        AppleAdapterErrorCode.canceled,
      );

      expect(
        await service.authenticateForReauth(),
        isA<SocialSignInCancelled>(),
      );
    });
  });

  group('sheet outcomes', () {
    test('cancel is silent', () async {
      adapter.error = const AppleAdapterException(
        AppleAdapterErrorCode.canceled,
        name: 'canceled',
      );

      expect(await service.authenticate(), isA<SocialSignInCancelled>());
    });

    test('a failed sheet is a typed failure with the code name only', () async {
      adapter.error = const AppleAdapterException(
        AppleAdapterErrorCode.failed,
        name: 'unknown',
      );

      final SocialAuthAttempt a = await service.authenticate();

      expect((a as SocialSignInFailed).code, 'unknown');
    });

    test('unsupported device is «unavailable»', () async {
      adapter.error = const AppleAdapterException(
        AppleAdapterErrorCode.notSupported,
      );

      expect(await service.authenticate(), isA<SocialSignInUnavailable>());
    });

    test('a blank identity token is a failure', () async {
      adapter.credential = const AppleAdapterCredential(identityToken: '');

      expect(await service.authenticate(), isA<SocialSignInFailed>());
    });

    test('an unexpected throw never escapes', () async {
      adapter.rawError = StateError('boom');

      expect(await service.authenticate(), isA<SocialSignInFailed>());
    });
  });

  group('name cache (D3, AUTH-E10)', () {
    test('authenticate() itself NEVER writes the cache (sign-in does, on a '
        'sign-up ticket only)', () async {
      adapter.credential = const AppleAdapterCredential(
        identityToken: 't',
        givenName: 'Олена',
        familyName: 'Коваль',
      );

      final SocialCredential c =
          await service.authenticate() as SocialCredential;

      expect(c.givenName, 'Олена');
      expect(store.data, isEmpty);
    });

    test('a name is only for the identifier that wrote it (M688)', () async {
      await cache.write(userIdentifier: 'apple-user', givenName: 'Олена');

      expect(await cache.read(userIdentifier: 'other-user'), isNull);
    });

    test(
      'no identifier → nothing stored; the raw id is never stored',
      () async {
        await cache.write(userIdentifier: null, givenName: 'Олена');
        expect(store.data, isEmpty);

        await cache.write(userIdentifier: 'apple-user', givenName: 'Олена');
        expect(store.data.values.single, isNot(contains('apple-user')));
        expect(
          store.data.values.single,
          contains(sha256.convert(utf8.encode('apple-user')).toString()),
        );
      },
    );

    test('a negative age (future timestamp) counts as expired', () async {
      await cache.write(
        userIdentifier: 'apple-user',
        givenName: 'Олена',
        familyName: 'Коваль',
      );
      now = now.subtract(const Duration(hours: 1));

      expect(await cache.read(userIdentifier: 'apple-user'), isNull);
      expect(store.data, isEmpty);
    });

    test('write() keeps a name and a blank one never overwrites it', () async {
      await cache.write(
        userIdentifier: 'apple-user',
        givenName: 'Олена',
        familyName: 'Коваль',
      );
      await cache.write(userIdentifier: 'apple-user');

      expect(await cache.read(userIdentifier: 'apple-user'), (
        firstName: 'Олена',
        lastName: 'Коваль',
      ));
      expect(
        store.data.containsKey(StorageKeys.socialPendingNameApple),
        isTrue,
      );
    });

    test('a blank name does not overwrite the cache', () async {
      await cache.write(
        userIdentifier: 'apple-user',
        givenName: 'Олена',
        familyName: 'Коваль',
      );
      await cache.write(
        userIdentifier: 'apple-user',
        givenName: ' ',
        familyName: '',
      );

      expect(await cache.read(userIdentifier: 'apple-user'), (
        firstName: 'Олена',
        lastName: 'Коваль',
      ));
    });

    test('the key is the locked one', () {
      expect(StorageKeys.socialPendingNameApple, 'social_pending_name_apple');
    });

    test('expires after 24 h (injected clock) and is deleted', () async {
      await cache.write(
        userIdentifier: 'apple-user',
        givenName: 'Олена',
        familyName: 'Коваль',
      );

      now = now.add(const Duration(hours: 23, minutes: 59));
      expect(await cache.read(userIdentifier: 'apple-user'), isNotNull);

      now = now.add(const Duration(minutes: 1));
      expect(await cache.read(userIdentifier: 'apple-user'), isNull);
      expect(store.data, isEmpty);
    });

    test('a failed cache write never throws', () async {
      store.writeError = StateError('keychain');

      await cache.write(userIdentifier: 'apple-user', givenName: 'Олена');

      expect(store.data, isEmpty);
    });

    test(
      'Apple signOut is a no-op (D7); disconnect (deletion) clears it',
      () async {
        await cache.write(userIdentifier: 'apple-user', givenName: 'Олена');

        await service.signOut();
        expect(await cache.read(userIdentifier: 'apple-user'), isNotNull);

        await service.disconnect();
        expect(await cache.read(userIdentifier: 'apple-user'), isNull);
      },
    );

    group('cleared when the flow resolves / on logout', () {
      late ProviderContainer container;

      setUp(() {
        container = ProviderContainer(
          overrides: [
            appleNameCacheProvider.overrideWithValue(cache),
            authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
            socialServiceForProvider(
              SocialProvider.apple,
            ).overrideWithValue(FakeSocialSignInService()),
          ],
        );
        addTearDown(container.dispose);
      });

      test(
        'SocialFlow.clear (success / logout) drops the cached name',
        () async {
          await cache.write(
            userIdentifier: 'apple-user',
            givenName: 'Олена',
            familyName: 'Коваль',
          );

          container.read(socialFlowProvider.notifier).clear();
          await Future<void>.delayed(Duration.zero);

          expect(await cache.read(userIdentifier: 'apple-user'), isNull);
        },
      );

      group('name cache write is confined to sign-up-ticket paths', () {
        Future<(ProviderContainer, FakeAuthRepository)> setup(
          SocialSignInResult result,
        ) async {
          final FakeAuthRepository repo = FakeAuthRepository()
            ..socialSignInResult = result;
          final FakeSocialSignInService apple = FakeSocialSignInService()
            ..fallback = const SocialCredential(
              provider: SocialProvider.apple,
              userIdentifier: 'apple-user',
              token: 'tok',
              rawNonce: 'raw',
              givenName: 'Олена',
              familyName: 'Коваль',
            );
          final ProviderContainer c = ProviderContainer(
            overrides: [
              appleNameCacheProvider.overrideWithValue(cache),
              authRepositoryProvider.overrideWithValue(repo),
              appleSocialSignInServiceProvider.overrideWithValue(apple),
            ],
          );
          addTearDown(c.dispose);
          return (c, repo);
        }

        test('sign-in ending in SIGNUP_REQUIRED writes it', () async {
          final (ProviderContainer c, _) = await setup(
            const SocialSignInResult.signupRequired(
              ticket: 't',
              firstName: '',
              lastName: '',
              maskedEmail: 'x@privaterelay.appleid.com',
            ),
          );

          await c
              .read(socialFlowProvider.notifier)
              .exchange(provider: SocialProvider.apple);

          expect(await cache.read(userIdentifier: 'apple-user'), (
            firstName: 'Олена',
            lastName: 'Коваль',
          ));
        });

        test('a returning user (no sign-up ticket) writes nothing', () async {
          final (ProviderContainer c, _) = await setup(
            const SocialSignInResult.accountExists(
              ticket: 't',
              maskedEmail: 'x@privaterelay.appleid.com',
            ),
          );

          await c
              .read(socialFlowProvider.notifier)
              .exchange(provider: SocialProvider.apple);

          expect(store.data, isEmpty);
        });
      });

      test('abandon keeps it (D3 lists no abandon)', () async {
        await cache.write(
          userIdentifier: 'apple-user',
          givenName: 'Олена',
          familyName: 'Коваль',
        );

        await container.read(socialFlowProvider.notifier).abandon();

        expect(await cache.read(userIdentifier: 'apple-user'), isNotNull);
      });

      test('an Apple SIGNUP_REQUIRED with no ticket name is pre-filled from '
          'the cache; a ticket name wins', () async {
        await cache.write(
          userIdentifier: 'apple-user',
          givenName: 'Олена',
          familyName: 'Коваль',
        );
        final FakeAuthRepository repo = FakeAuthRepository();
        final FakeSocialSignInService apple = FakeSocialSignInService()
          ..fallback = const SocialCredential(
            provider: SocialProvider.apple,
            userIdentifier: 'apple-user',
            token: 'tok',
            rawNonce: 'raw',
          );
        final ProviderContainer c = ProviderContainer(
          overrides: [
            appleNameCacheProvider.overrideWithValue(cache),
            authRepositoryProvider.overrideWithValue(repo),
            appleSocialSignInServiceProvider.overrideWithValue(apple),
          ],
        );
        addTearDown(c.dispose);
        repo.socialSignInResult = const SocialSignInResult.signupRequired(
          ticket: 't',
          firstName: '',
          lastName: '',
          maskedEmail: 'x@privaterelay.appleid.com',
        );

        final SocialAttempt a = await c
            .read(socialFlowProvider.notifier)
            .exchange(provider: SocialProvider.apple);

        final SocialSignupRequired r =
            (a as SocialAttemptResult).result as SocialSignupRequired;
        expect(r.firstName, 'Олена');
        expect(r.lastName, 'Коваль');
        expect(repo.socialSignInCalls.single.provider, SocialProvider.apple);
        expect(repo.appleSignInExtras.single.rawNonce, 'raw');

        repo.socialSignInResult = const SocialSignInResult.signupRequired(
          ticket: 't2',
          firstName: 'Марія',
          lastName: '',
          maskedEmail: 'x@privaterelay.appleid.com',
        );
        final SocialAttempt b = await c
            .read(socialFlowProvider.notifier)
            .exchange(provider: SocialProvider.apple);
        expect(
          ((b as SocialAttemptResult).result as SocialSignupRequired).firstName,
          'Марія',
        );
      });
    });
  });
}
