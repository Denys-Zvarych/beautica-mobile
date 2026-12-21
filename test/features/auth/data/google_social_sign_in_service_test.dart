// Phase 676 (D1, D3, D10) — GoogleSocialSignInService through a fake adapter.
import 'package:beautica_mobile/features/auth/data/google_sign_in_adapter.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements GoogleSignInAdapter {
  int initializeCalls = 0;
  String? initializedWith;
  final List<String> events = <String>[];
  Object? authenticateError;
  String? idToken = 'id-token-1';
  Object? signOutError;
  Object? disconnectError;
  Object? initializeError;
  String? initializedClientId;

  @override
  Future<void> initialize({
    required String serverClientId,
    String? clientId,
  }) async {
    initializeCalls++;
    initializedWith = serverClientId;
    initializedClientId = clientId;
    events.add('initialize');
    final Object? e = initializeError;
    if (e != null) throw e;
  }

  @override
  Future<String?> authenticate() async {
    events.add('authenticate');
    final Object? e = authenticateError;
    if (e != null) throw e;
    return idToken;
  }

  @override
  Future<void> signOut() async {
    events.add('signOut');
    final Object? e = signOutError;
    if (e != null) throw e;
  }

  @override
  Future<void> disconnect() async {
    events.add('disconnect');
    final Object? e = disconnectError;
    if (e != null) throw e;
  }
}

GoogleSocialSignInService _service(_FakeAdapter a) => GoogleSocialSignInService(
  adapter: a,
  serverClientId: 'web-client.apps.googleusercontent.com',
);

void main() {
  late _FakeAdapter adapter;
  late GoogleSocialSignInService service;

  setUp(() {
    adapter = _FakeAdapter();
    service = _service(adapter);
  });

  group('initialize', () {
    test('runs once across authenticate, signOut and disconnect', () async {
      await service.authenticate();
      await service.signOut();
      await service.disconnect();
      await service.authenticate();

      expect(adapter.initializeCalls, 1);
      expect(adapter.initializedWith, 'web-client.apps.googleusercontent.com');
    });

    test('signOut before any authenticate initialises first', () async {
      await service.signOut();

      expect(adapter.events, <String>['initialize', 'signOut']);
    });

    test('concurrent first calls share ONE initialize', () async {
      await Future.wait(<Future<Object?>>[
        service.authenticate(),
        service.signOut(),
        service.disconnect(),
      ]);

      expect(adapter.initializeCalls, 1);
    });

    test('a failed initialize is retried by the next call', () async {
      adapter.initializeError = StateError('boom');
      final SocialAuthAttempt first = await service.authenticate();
      expect(first, isA<SocialSignInFailed>());

      adapter.initializeError = null;
      final SocialAuthAttempt second = await service.authenticate();

      expect(second, isA<SocialCredential>());
      expect(adapter.initializeCalls, 2);
    });
  });

  group('authenticate', () {
    test('returns the Google credential with the ID token', () async {
      final SocialAuthAttempt r = await service.authenticate();

      expect(r, isA<SocialCredential>());
      final SocialCredential c = r as SocialCredential;
      expect(c.provider, SocialProvider.google);
      expect(c.token, 'id-token-1');
      expect(c.toString(), isNot(contains('id-token-1')));
    });

    test('a null idToken is a failure, not a credential', () async {
      adapter.idToken = null;
      expect(await service.authenticate(), isA<SocialSignInFailed>());
    });

    test('an empty idToken is a failure', () async {
      adapter.idToken = '';
      expect(await service.authenticate(), isA<SocialSignInFailed>());
    });

    test('canceled -> SocialSignInCancelled', () async {
      adapter.authenticateError = const GoogleAdapterException(
        GoogleAdapterErrorCode.canceled,
      );
      expect(await service.authenticate(), isA<SocialSignInCancelled>());
    });

    test('providerConfigurationError -> SocialSignInUnavailable', () async {
      adapter.authenticateError = const GoogleAdapterException(
        GoogleAdapterErrorCode.providerConfigurationError,
      );
      expect(await service.authenticate(), isA<SocialSignInUnavailable>());
    });

    for (final String detail in <String>[
      '[10] dismissed',
      '[16] reauth failed',
      'error 28444',
      'user cancelled the request',
    ]) {
      test('unknownError with Credential Manager cancel detail "$detail" '
          '-> cancelled', () async {
        adapter.authenticateError = GoogleAdapterException(
          GoogleAdapterErrorCode.unknownError,
          detail: detail,
        );
        expect(await service.authenticate(), isA<SocialSignInCancelled>());
      });
    }

    test('unknownError with another detail -> failed(unknownError)', () async {
      adapter.authenticateError = const GoogleAdapterException(
        GoogleAdapterErrorCode.unknownError,
        detail: '[7] network',
      );
      final SocialAuthAttempt r = await service.authenticate();

      expect(r, isA<SocialSignInFailed>());
      expect((r as SocialSignInFailed).code, 'unknownError');
    });

    for (final GoogleAdapterErrorCode code in <GoogleAdapterErrorCode>[
      GoogleAdapterErrorCode.interrupted,
      GoogleAdapterErrorCode.clientConfigurationError,
      GoogleAdapterErrorCode.uiUnavailable,
      GoogleAdapterErrorCode.userMismatch,
    ]) {
      test('${code.name} -> failed with the code NAME only', () async {
        adapter.authenticateError = GoogleAdapterException(
          code,
          detail: 'secret user@example.com text',
        );
        final SocialAuthAttempt r = await service.authenticate();

        expect(r, isA<SocialSignInFailed>());
        expect((r as SocialSignInFailed).code, code.name);
      });
    }

    test('a non-adapter exception never escapes: failed(type)', () async {
      adapter.authenticateError = StateError('platform exploded');
      final SocialAuthAttempt r = await service.authenticate();

      expect(r, isA<SocialSignInFailed>());
      expect((r as SocialSignInFailed).code, isNot(contains('exploded')));
    });
  });

  group('signOut / disconnect', () {
    test('signOut errors are swallowed', () async {
      adapter.signOutError = StateError('x');
      await expectLater(service.signOut(), completes);
    });

    test('disconnect errors are swallowed', () async {
      adapter.disconnectError = StateError('x');
      await expectLater(service.disconnect(), completes);
    });

    test('an initialize failure inside signOut is swallowed', () async {
      adapter.initializeError = StateError('x');
      await expectLater(service.signOut(), completes);
    });

    test('signOut and disconnect reach the adapter', () async {
      await service.signOut();
      await service.disconnect();

      expect(adapter.events, <String>['initialize', 'signOut', 'disconnect']);
    });
  });

  group('S-Q2: iOS without GOOGLE_IOS_CLIENT_ID', () {
    GoogleSocialSignInService iosService(String? clientId) =>
        GoogleSocialSignInService(
          adapter: adapter,
          serverClientId: 'web-client.apps.googleusercontent.com',
          clientId: clientId,
          requireClientId: true,
        );

    test('never initialises: authenticate is unavailable, signOut and '
        'disconnect do nothing', () async {
      for (final String? empty in <String?>[null, '']) {
        final GoogleSocialSignInService s = iosService(empty);
        expect(await s.authenticate(), isA<SocialSignInUnavailable>());
        await s.signOut();
        await s.disconnect();
      }
      expect(adapter.initializeCalls, 0);
      expect(adapter.events, isEmpty);
    });

    test('with a client id it initialises with it', () async {
      final GoogleSocialSignInService s = iosService(
        'ios.apps.googleusercontent.com',
      );
      await s.authenticate();
      expect(adapter.initializedClientId, 'ios.apps.googleusercontent.com');
    });
  });
}
