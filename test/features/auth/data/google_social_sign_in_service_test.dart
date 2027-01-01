// Phase 676 (D1, D3, D10) — GoogleSocialSignInService through a fake adapter.
import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:beautica_mobile/features/auth/data/google_sign_in_adapter.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:flutter/foundation.dart';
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
    GoogleSocialSignInService.debugResetReports();
    adapter = _FakeAdapter();
    service = _service(adapter);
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

    test('source pin: the Google service never logs the nonce or the plugin '
        'text', () {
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
        expect(call, isNot(contains('detail')));
        // `_classify` copies the plugin text into these locals.
        expect(call, isNot(matches(RegExp(r'\b(text|words|match)\b'))));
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

  group('dismissal or refusal (M698)', () {
    late List<(String, Map<String, String>)> reports;
    late GoogleSocialSignInService reporting;

    setUp(() {
      reports = <(String, Map<String, String>)>[];
      reporting = GoogleSocialSignInService(
        adapter: adapter,
        serverClientId: 'web-client.apps.googleusercontent.com',
        random: Random(42),
        report: (String message, Map<String, String> tags) async =>
            reports.add((message, tags)),
      );
    });

    Future<SocialAuthAttempt> run(
      String detail, {
      GoogleAdapterErrorCode code = GoogleAdapterErrorCode.canceled,
    }) {
      adapter.authenticateError = GoogleAdapterException(code, detail: detail);
      return reporting.authenticate();
    }

    void expectFailed(SocialAuthAttempt r, String code) {
      expect(r, isA<SocialSignInFailed>());
      expect((r as SocialSignInFailed).code, code);
    }

    void expectReport(String message, String code) {
      expect(reports, hasLength(1));
      expect(reports.single.$1, message);
      expect(reports.single.$2, <String, String>{
        'provider': 'google',
        'code': code,
      });
    }

    for (final String detail in <String>[
      '',
      ' ',
      'activity is cancelled by the user. ',
      'User cancelled the selector',
      '[16] Cancelled by user.',
      'Sign in canceled by user.',
      '16: ',
      '[16]',
    ]) {
      test('canceled "$detail" -> silent, no event', () async {
        expect(await run(detail), isA<SocialSignInCancelled>());
        expect(reports, isEmpty);
      });
    }

    for (final (String detail, String status) in <(String, String)>[
      ('[16] Account reauth failed.', '16'),
      ('16: Account reauth failed.', '16'),
      (
        'During get sign-in intent, failure response from one tap: '
            '16: Account reauth failed.',
        '16',
      ),
      ('No credential available: [16] x', '16'),
      (
        '16: Caller has been temporarily blocked due to too many canceled '
            'sign-in prompts.',
        '16',
      ),
      ('[28444]', '28444'),
      ('[28444] Developer console is not set up correctly.', '28444'),
      ('[7] network', '7'),
      ('[12345] x', '12345'),
      ('[123456] x', 'none'),
      ('[380501112233] x', 'none'),
      ('[-1] x', 'none'),
      ('[16 x', 'none'),
      ('Something Google never said before', 'none'),
      // The status counts only at the head, behind a known prefix (D6).
      ('Account reauth failed [16]', 'none'),
      ('Some other prefix: [10] x', 'none'),
    ]) {
      test('canceled "$detail" -> refused, code $status', () async {
        expectFailed(await run(detail), 'refused');
        expectReport(kGoogleSignInRefusedEvent, status);
      });
    }

    for (final GoogleAdapterErrorCode code in <GoogleAdapterErrorCode>[
      GoogleAdapterErrorCode.canceled,
      GoogleAdapterErrorCode.unknownError,
    ]) {
      for (final String detail in <String>['[10] x', '10: x']) {
        test('${code.name} "$detail" -> developerError only', () async {
          expectFailed(await run(detail, code: code), 'developerError');
          expectReport(kGoogleDeveloperErrorEvent, '10');
        });
      }
    }

    for (final (String detail, String status) in <(String, String)>[
      ('[16] reauth failed', '16'),
      ('[28444] x', '28444'),
    ]) {
      test('unknownError "$detail" -> refused, code $status', () async {
        expectFailed(
          await run(detail, code: GoogleAdapterErrorCode.unknownError),
          'refused',
        );
        expectReport(kGoogleSignInRefusedEvent, status);
      });
    }

    test('unknownError "user cancelled the request" -> silent', () async {
      expect(
        await run(
          'user cancelled the request',
          code: GoogleAdapterErrorCode.unknownError,
        ),
        isA<SocialSignInCancelled>(),
      );
      expect(reports, isEmpty);
    });

    for (final String detail in <String>['[16]', '16: ']) {
      test('unknownError "$detail" -> silent, no event', () async {
        expect(
          await run(detail, code: GoogleAdapterErrorCode.unknownError),
          isA<SocialSignInCancelled>(),
        );
        expect(reports, isEmpty);
      });
    }

    for (final String detail in <String>[
      'error 28444',
      'PlatformException at StreamSubscription.cancelOnError (x.dart:1)',
      '[7] network',
      ' ',
    ]) {
      test(
        'unknownError "$detail" -> failed(unknownError), no event',
        () async {
          expectFailed(
            await run(detail, code: GoogleAdapterErrorCode.unknownError),
            'unknownError',
          );
          expect(reports, isEmpty);
        },
      );
    }

    test('iOS: a canceled refusal text stays silent, no event', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(
        await run('[16] Account reauth failed.'),
        isA<SocialSignInCancelled>(),
      );
      expect(reports, isEmpty);
    });

    test('iOS: unknownError with a sentence -> failed(unknownError)', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expectFailed(
        await run(
          'The operation could not be completed.',
          code: GoogleAdapterErrorCode.unknownError,
        ),
        'unknownError',
      );
      expect(reports, isEmpty);
    });

    test('two refusals -> one event; a dismissal -> none', () async {
      await run('User cancelled the selector');
      expect(reports, isEmpty);

      await run('[16] Account reauth failed.');
      await run('[16] Account reauth failed.');

      expectReport(kGoogleSignInRefusedEvent, '16');
    });

    test('once per process: a second service instance sends nothing', () async {
      await run('[16] Account reauth failed.');
      await GoogleSocialSignInService(
        adapter: adapter,
        serverClientId: 'web-client.apps.googleusercontent.com',
        report: (String message, Map<String, String> tags) async =>
            reports.add((message, tags)),
      ).authenticate();

      expectReport(kGoogleSignInRefusedEvent, '16');
    });

    test('status 10, then 16, then both again: each message once', () async {
      await run('[10] x');
      await run('[16] Account reauth failed.');
      await run('[10] x');
      await run('[16] Account reauth failed.');

      expect(
        <String>[for (final (String, Map<String, String>) r in reports) r.$1],
        <String>[kGoogleDeveloperErrorEvent, kGoogleSignInRefusedEvent],
      );
    });

    test('no plugin text leaves the service', () async {
      const String email = 'olena@example.com';
      const String jwt = 'eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiIxIn0.c2ln';

      expectFailed(await run('[16] $email $jwt'), 'refused');

      final String sent =
          '${reports.single.$1} ${reports.single.$2.values.join(' ')}';
      expect(sent, isNot(contains(email)));
      expect(sent, isNot(contains(jwt)));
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
