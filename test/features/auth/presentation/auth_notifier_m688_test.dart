// M688 — AuthNotifier: D3 (`hasPassword` on envelope users) and D4 (the logout
// call carries the stored refresh token; none stored → no call).
import 'dart:async';

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/refresh_and_store.dart';
import 'package:beautica_mobile/core/network/token_refresh_lock.dart';
import 'package:beautica_mobile/features/auth/domain/register_result.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/social_flow_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';

const User _envelope = User(id: 'u1', role: UserRole.client, hasPassword: true);
const AuthTokens _tokens = AuthTokens(accessToken: 'a', refreshToken: 'rt-1');

typedef _H = ({
  ProviderContainer container,
  FakeAuthRepository repo,
  FakeSecureStorage storage,
});

/// [meFails] keeps the envelope's (optimistically mapped) user on screen, so the
/// flag asserted is the one the adoption set, not the one `me()` returned.
Future<_H> _boot({bool meFails = true}) async {
  final FakeAuthRepository repo = FakeAuthRepository()
    ..acceptInviteResult = (_envelope, _tokens);
  if (meFails) repo.meResult = const NetworkFailure();
  final FakeSecureStorage storage = FakeSecureStorage();
  final ProviderContainer container = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: [
      authRepositoryProvider.overrideWith((_) => repo),
      secureStorageProvider.overrideWith((_) => storage),
      socialSignInServiceProvider.overrideWithValue(FakeSocialSignInService()),
    ],
  );
  addTearDown(container.dispose);
  await container.read(authProvider.future);
  return (container: container, repo: repo, storage: storage);
}

User _user(ProviderContainer c) =>
    (c.read(authProvider).value! as Authenticated).user;

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('D3 — hasPassword on envelope users', () {
    test('a social sign-up has no password', () async {
      final _H h = await _boot();
      h.repo.socialRegisterResult = (_envelope, _tokens);
      h.container
          .read(socialFlowProvider.notifier)
          .beginSignup(
            const SocialSignupRequired(
              ticket: 't-up',
              firstName: 'О',
              lastName: 'К',
              maskedEmail: 'o***@gmail.com',
            ),
          );

      await h.container
          .read(authProvider.notifier)
          .socialRegister(
            registrationTicket: 'reg',
            draftPhone: '+380671234567',
            role: UserRole.client,
            firstName: 'О',
            lastName: 'К',
            termsAccepted: true,
          );
      await _settle();

      expect(_user(h.container).hasPassword, isFalse);
      expect(h.repo.meCallCount, 2, reason: 'me() failed → one re-read');
    });

    test('a social SIGNED_IN keeps the mapper value', () async {
      final _H h = await _boot();

      await h.container
          .read(authProvider.notifier)
          .adoptSocialSession(_envelope, _tokens);
      await _settle();

      expect(_user(h.container).hasPassword, isTrue);
      expect(h.repo.meCallCount, 2, reason: 'me() failed → one re-read');
    });

    for (final (String name, String? ticket, bool expected)
        in <(String, String?, bool)>[
          ('with a social ticket', 't-invite', false),
          ('with a password', null, true),
        ]) {
      test('invite accept $name → hasPassword $expected, me() scheduled and '
          'its failure ignored', () async {
        final _H h = await _boot();

        await h.container
            .read(authProvider.notifier)
            .acceptInvite(
              token: 'inv',
              password: ticket == null ? 'Passw0rd!' : null,
              socialTicket: ticket,
              firstName: 'О',
              lastName: 'К',
              termsAccepted: true,
            );
        await _settle();

        expect(_user(h.container).hasPassword, expected);
        expect(h.repo.meCallCount, 1, reason: 'the one emailVerified read');
        expect(h.container.read(authProvider).hasError, isFalse);
      });
    }
  });

  group('D3 — the profile is re-read only when the envelope user was used', () {
    for (final String path in <String>['SIGNED_IN', 'register', 'link login']) {
      for (final bool firstFails in <bool>[false, true]) {
        test(
          '$path, me() ${firstFails ? 'fails then succeeds → 2 calls' : 'succeeds → 1 call'}',
          () async {
            final _H h = await _boot(meFails: false);
            const User loaded = _envelope;
            h.repo
              ..meResult = loaded
              ..meFailuresBeforeResult = firstFails ? 1 : 0
              ..socialRegisterResult = (_envelope, _tokens)
              ..socialLinkLoginResult = (_envelope, _tokens);
            final AuthNotifier auth = h.container.read(authProvider.notifier);
            final SocialFlow flow = h.container.read(
              socialFlowProvider.notifier,
            );
            const SocialSignupRequired signup = SocialSignupRequired(
              ticket: 't-up',
              firstName: 'О',
              lastName: 'К',
              maskedEmail: 'o***@gmail.com',
            );

            switch (path) {
              case 'SIGNED_IN':
                await auth.adoptSocialSession(_envelope, _tokens);
              case 'register':
                flow.beginSignup(signup);
                await auth.socialRegister(
                  registrationTicket: 'reg',
                  draftPhone: '+380671234567',
                  role: UserRole.client,
                  firstName: 'О',
                  lastName: 'К',
                  termsAccepted: true,
                );
              default:
                flow.beginLink(
                  const SocialAccountExists(
                    ticket: 't-link',
                    maskedEmail: 'o***@gmail.com',
                  ),
                );
                await auth.socialLinkLogin(
                  identifier: 'a@b.test',
                  password: 'Passw0rd!',
                );
            }
            await _settle();

            expect(h.repo.meCallCount, firstFails ? 2 : 1);
            expect(_user(h.container).hasPassword, loaded.hasPassword);
          },
        );
      }
    }
  });

  group('D4 — logout carries the stored refresh token', () {
    for (final (String name, String? stored, List<String> sent)
        in <(String, String?, List<String>)>[
          ('a stored token', 'rt-stored', <String>['rt-stored']),
          ('no stored token', null, <String>[]),
          ('a blank stored token', '   ', <String>[]),
        ]) {
      for (final bool forced in <bool>[false, true]) {
        test('${forced ? 'forced ' : ''}logout with $name → '
            '${sent.length} server call(s)', () async {
          final _H h = await _boot(meFails: false);
          await h.container
              .read(authProvider.notifier)
              .adoptSocialSession(_envelope, _tokens);
          await _settle();
          if (stored == null) {
            await h.storage.deleteAll();
          } else {
            await h.storage.writeRefreshToken(stored);
          }
          final AuthNotifier auth = h.container.read(authProvider.notifier);

          await (forced ? auth.logoutForced() : auth.logout());

          expect(h.repo.logoutTokens, sent);
          expect(h.container.read(authProvider).value, isA<Unauthenticated>());
          expect(await h.storage.readRefreshToken(), isNull);
        });
      }
    }
  });

  // Cold start offline keeps RT_A; a refresh started under it must never
  // overwrite the token of the session signed in afterwards.
  group('a new session makes an older refresh stale', () {
    const AuthTokens b = AuthTokens(accessToken: 'b', refreshToken: 'rt-b');

    for (final String path in <String>[
      'login',
      'register',
      'social',
      'verify email',
      'invite',
      'login during the old write',
    ]) {
      test(path, () async {
        final FakeAuthRepository repo = FakeAuthRepository()
          ..refreshResult = const NetworkFailure()
          ..meResult = _envelope
          ..loginResult = (_envelope, b)
          ..verifyEmailResult = (_envelope, b)
          ..acceptInviteResult = (_envelope, b)
          ..registerResult = const AuthenticatedRegisterResult(
            user: _envelope,
            tokens: b,
          );
        final _GatedStorage storage = _GatedStorage();
        await storage.writeRefreshToken('rt-a');
        final ProviderContainer container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: [
            authRepositoryProvider.overrideWith((_) => repo),
            secureStorageProvider.overrideWith((_) => storage),
            socialSignInServiceProvider.overrideWithValue(
              FakeSocialSignInService(),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authProvider.future);
        expect(await storage.readRefreshToken(), 'rt-a');

        final AuthNotifier auth = container.read(authProvider.notifier);
        final Completer<AuthTokens> held = Completer<AuthTokens>();
        final List<String> adopted = <String>[];
        final bool midWrite = path == 'login during the old write';
        final Completer<void> write = Completer<void>();
        final Future<void> stale = expectLater(
          refreshAndStore(
            lock: container.read(tokenRefreshLockProvider),
            storage: storage,
            send: (_) => held.future,
            adopt: adopted.add,
            canStore: auth.storeGuard(),
          ),
          throwsA(isA<UnauthorizedFailure>()),
        );
        const AuthTokens a2 = AuthTokens(
          accessToken: 'a2',
          refreshToken: 'rt-a2',
        );
        if (midWrite) {
          storage.gate = write;
          held.complete(a2);
          await _settle();
        }

        switch (path) {
          case 'register':
            await auth.register(
              password: 'Passw0rd!',
              firstName: 'О',
              lastName: 'К',
              registrationTicket: 'reg',
            );
          case 'social':
            await auth.adoptSocialSession(_envelope, b);
          case 'verify email':
            await auth.verifyEmail(email: 'a@b.test', otp: '123456');
          case 'invite':
            await auth.acceptInvite(
              token: 'inv',
              password: 'Passw0rd!',
              firstName: 'О',
              lastName: 'К',
              termsAccepted: true,
            );
          default:
            await auth.login('a@b.test', 'Passw0rd!');
        }
        if (midWrite) {
          write.complete();
        } else {
          held.complete(a2);
        }
        await stale;

        expect(await storage.readRefreshToken(), 'rt-b');
        expect(adopted, isEmpty);
      });
    }
  });
}

/// The next write after [gate] is set lands at once but returns only when it
/// completes.
final class _GatedStorage extends FakeSecureStorage {
  Completer<void>? gate;

  @override
  Future<void> writeRefreshToken(String token) async {
    final Completer<void>? held = gate;
    gate = null;
    await super.writeRefreshToken(token);
    await held?.future;
  }
}
