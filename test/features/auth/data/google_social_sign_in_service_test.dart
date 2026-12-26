// Phase 676 (D1, D3, D10) — GoogleSocialSignInService through a fake adapter.
import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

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
  Completer<void>? initializeHold;

  /// The nonces of the `initialize` calls, `null` for a no-nonce one.
  final List<String?> nonces = <String?>[];

  @override
  Future<void> initialize({
    required String serverClientId,
    String? clientId,
    String? nonce,
  }) async {
    initializeCalls++;
    initializedWith = serverClientId;
    initializedClientId = clientId;
    nonces.add(nonce);
    events.add('initialize:${nonce ?? 'none'}');
    await initializeHold?.future;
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
  random: Random(42),
);

/// `socialNonce(Random(1))` as Apple's `_localNonce` produced it before M681.
const String _kAppleNonceForSeed1 =
    'pHP_e7PNyJmgTeoPvTCnLpXwzy-U4OBQNPJKHYmfGW0=';

void main() {
  late _FakeAdapter adapter;
  late GoogleSocialSignInService service;

  setUp(() {
    adapter = _FakeAdapter();
    service = _service(adapter);
  });

  test('[10] (DEVELOPER_ERROR) twice: failed twice, ONE report', () async {
    GoogleSocialSignInService.debugResetDeveloperErrorReport();
    final List<String> reports = <String>[];
    final GoogleSocialSignInService reporting = GoogleSocialSignInService(
      adapter: adapter,
      serverClientId: 'web-client.apps.googleusercontent.com',
      random: Random(42),
      report: (String message, Map<String, String> tags) async =>
          reports.add('$message ${tags.keys.join(',')}'),
    );
    adapter.authenticateError = const GoogleAdapterException(
      GoogleAdapterErrorCode.unknownError,
      detail: '[10] dismissed',
    );

    expect(await reporting.authenticate(), isA<SocialSignInFailed>());
    expect(await reporting.authenticate(), isA<SocialSignInFailed>());

    expect(reports, <String>['$kGoogleDeveloperErrorEvent provider,code']);
  });

  group('initialize', () {
    test(
      'each authenticate inits with a nonce right before the sheet',
      () async {
        await service.authenticate();

        final String nonce = adapter.nonces.single!;
        expect(nonce, hasLength(44));
        expect(adapter.events, <String>['initialize:$nonce', 'authenticate']);
        expect(
          adapter.initializedWith,
          'web-client.apps.googleusercontent.com',
        );
      },
    );

    test('three sheets carry three distinct nonces', () async {
      await service.authenticate();
      await service.authenticate();
      await service.authenticate();

      expect(adapter.nonces, hasLength(3));
      expect(adapter.nonces.toSet(), hasLength(3));
      expect(adapter.nonces, everyElement(isNotNull));
      expect(adapter.events, <String>[
        for (final String? n in adapter.nonces) ...<String>[
          'initialize:$n',
          'authenticate',
        ],
      ]);
    });

    test('authenticateForReauth re-inits with a fresh nonce', () async {
      await service.authenticate();
      await service.authenticateForReauth();

      expect(adapter.nonces, hasLength(2));
      expect(adapter.nonces[1], isNotNull);
      expect(adapter.nonces[1], isNot(adapter.nonces[0]));
    });

    for (final GoogleAdapterErrorCode code in <GoogleAdapterErrorCode>[
      GoogleAdapterErrorCode.canceled,
      GoogleAdapterErrorCode.unknownError,
    ]) {
      test('a ${code.name} sheet, then a retry: a different nonce', () async {
        adapter.authenticateError = GoogleAdapterException(code);
        await service.authenticate();
        adapter.authenticateError = null;
        await service.authenticate();

        expect(adapter.nonces, hasLength(2));
        expect(adapter.nonces[1], isNot(adapter.nonces[0]));
      });
    }

    test('authenticate inits once with a nonce; signOut and disconnect after '
        'it do not init', () async {
      await service.authenticate();
      await service.signOut();
      await service.disconnect();

      expect(adapter.events, <String>[
        'initialize:${adapter.nonces.single}',
        'authenticate',
        'signOut',
        'disconnect',
      ]);
    });

    test('signOut before any authenticate initialises first', () async {
      await service.signOut();

      expect(adapter.events, <String>['initialize:none', 'signOut']);
    });

    test(
      'concurrent first calls share ONE initialize, the nonce one',
      () async {
        final Completer<void> hold = adapter.initializeHold = Completer<void>();
        final Future<Object?> all = Future.wait(<Future<Object?>>[
          service.authenticate(),
          service.signOut(),
          service.disconnect(),
        ]);
        await pumpEventQueue();
        hold.complete();
        await all;

        expect(adapter.initializeCalls, 1);
        expect(adapter.nonces.single, isNotNull);
      },
    );

    test('a failed initialize is retried by the next call', () async {
      adapter.initializeError = StateError('boom');
      final SocialAuthAttempt first = await service.authenticate();
      expect(first, isA<SocialSignInFailed>());

      adapter.initializeError = null;
      final SocialAuthAttempt second = await service.authenticate();

      expect(second, isA<SocialCredential>());
      expect(adapter.initializeCalls, 2);
    });

    test('a failed nonce init fails the sheet; the next one re-inits with a '
        'new nonce', () async {
      adapter.initializeError = StateError('boom');
      final SocialAuthAttempt first = await service.authenticate();

      expect((first as SocialSignInFailed).code, 'StateError');
      expect(adapter.events, <String>['initialize:${adapter.nonces.single}']);

      adapter.initializeError = null;
      await service.authenticate();

      expect(adapter.nonces, hasLength(2));
      expect(adapter.nonces[1], isNotNull);
      expect(adapter.nonces[1], isNot(adapter.nonces[0]));
    });

    test('a failed sheet init is dropped, so signOut inits again and still '
        'clears the sheet state', () async {
      adapter.initializeError = StateError('boom');
      await service.authenticate();
      adapter.initializeError = null;
      adapter.events.clear();

      await service.signOut();

      expect(adapter.events, <String>['initialize:none', 'signOut']);
    });

    test('a failed no-nonce init is retried by the next disconnect', () async {
      adapter.initializeError = StateError('boom');
      await service.signOut();
      adapter.initializeError = null;
      adapter.events.clear();

      await service.disconnect();

      expect(adapter.events, <String>['initialize:none', 'disconnect']);
    });
  });

  group('nonce (M681 D4)', () {
    test('never reaches the credential', () async {
      final SocialCredential c =
          await service.authenticate() as SocialCredential;

      expect(c.provider, SocialProvider.google);
      expect(c.token, 'id-token-1');
      expect(c.rawNonce, isNull);
      expect(c.authorizationCode, isNull);
      expect(c.givenName, isNull);
      expect(c.familyName, isNull);
      expect(c.toString(), isNot(contains(adapter.nonces.single!)));
    });

    test('source pin: the Google service never logs the nonce', () {
      final String src = File(
        'lib/features/auth/data/social_sign_in_service.dart',
      ).readAsStringSync();
      final int start = src.indexOf('class GoogleSocialSignInService');
      final int end = src.indexOf('class AppleSocialSignInService');
      expect(start, isNonNegative);
      expect(end, greaterThan(start));
      final List<String> logs = <String>[
        for (final RegExpMatch m in RegExp(
          r'\blog\(([\s\S]*?)\);',
        ).allMatches(src.substring(start, end)))
          m.group(1)!,
      ];

      expect(logs, isNotEmpty, reason: 'the slice must hold the log calls');
      for (final String call in logs) {
        expect(call.toLowerCase(), isNot(contains('nonce')));
      }
    });

    test('socialNonce: 44 base64url chars, distinct per call', () {
      final Random random = Random.secure();
      final List<String> all = <String>[
        for (int i = 0; i < 100; i++) socialNonce(random),
      ];

      expect(all, everyElement(matches(RegExp(r'^[A-Za-z0-9_-]{43}=$'))));
      expect(all.toSet(), hasLength(100));
    });

    test('socialNonce matches the pre-M681 Apple step-up nonce', () {
      expect(socialNonce(Random(1)), _kAppleNonceForSeed1);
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

      expect(adapter.events, <String>[
        'initialize:none',
        'signOut',
        'disconnect',
      ]);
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
      expect(adapter.nonces.single, isNotNull);
    });
  });
}
