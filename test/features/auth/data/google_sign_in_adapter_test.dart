// M681 D2 — the real PluginGoogleSignInAdapter's serialised init chain, over a
// fake platform and the real app-facing `GoogleSignIn.instance`.
import 'dart:async';

import 'package:beautica_mobile/features/auth/data/google_sign_in_adapter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import '../../../helpers/fakes/fake_google_sign_in_platform.dart';

const String _server = 'web-client.apps.googleusercontent.com';

void main() {
  const PluginGoogleSignInAdapter adapter = PluginGoogleSignInAdapter();
  late FakeGoogleSignInPlatform platform;
  late GoogleSignInPlatform original;

  setUp(() {
    original = GoogleSignInPlatform.instance;
    platform = FakeGoogleSignInPlatform();
    GoogleSignInPlatform.instance = platform;
    PluginGoogleSignInAdapter.resetForTesting();
  });

  tearDown(() {
    PluginGoogleSignInAdapter.resetForTesting();
    GoogleSignInPlatform.instance = original;
  });

  Future<void> init({String? nonce, String? clientId}) => adapter.initialize(
    serverClientId: _server,
    clientId: clientId,
    nonce: nonce,
  );

  List<String?> nonces() => <String?>[
    for (final InitParameters p in platform.inits) p.nonce,
  ];

  Future<GoogleAdapterException> failedSheet({String? description}) async {
    platform.authenticateError = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: description,
    );
    try {
      await adapter.authenticate();
    } on GoogleAdapterException catch (e) {
      return e;
    }
    fail('the sheet must fail');
  }

  test('a canceled sheet keeps its description in detail', () async {
    final GoogleAdapterException e = await failedSheet(
      description: '[16] Account reauth failed.',
    );

    expect(e.code, GoogleAdapterErrorCode.canceled);
    expect(e.detail, contains('[16] Account reauth failed.'));
  });

  test('no description and no details -> a blank detail', () async {
    final GoogleAdapterException e = await failedSheet();

    expect(e.detail.trim(), isEmpty);
  });

  test('two no-nonce calls -> one platform init', () async {
    await init();
    await init();

    expect(nonces(), <String?>[null]);
  });

  test('nonce calls re-init each time with the same client ids', () async {
    await init(nonce: 'a', clientId: 'ios-client');
    await init(nonce: 'b', clientId: 'ios-client');

    expect(nonces(), <String?>['a', 'b']);
    for (final InitParameters p in platform.inits) {
      expect(p.serverClientId, _server);
      expect(p.clientId, 'ios-client');
    }
  });

  test('an empty clientId is passed as null on both paths', () async {
    await init(clientId: '');
    await init(nonce: 'a', clientId: '');

    expect(platform.inits, hasLength(2));
    for (final InitParameters p in platform.inits) {
      expect(p.clientId, isNull);
    }
  });

  test('no-nonce after a completed nonce call -> no extra init', () async {
    await init(nonce: 'a');
    await init();

    expect(nonces(), <String?>['a']);
  });

  test('no-nonce in flight, then nonce -> the nonce init waits', () async {
    final Completer<void> hold = platform.holdNextInit();
    final Future<void> first = init();
    final Future<void> second = init(nonce: 'a');
    await pumpEventQueue();

    expect(nonces(), <String?>[null], reason: 'not started before the first');
    hold.complete();
    await Future.wait(<Future<void>>[first, second]);
    expect(nonces(), <String?>[null, 'a']);
  });

  test('nonce in flight, then no-nonce -> joins it (S-M1)', () async {
    final Completer<void> hold = platform.holdNextInit();
    final Future<void> first = init(nonce: 'a');
    final Future<void> second = init();
    await pumpEventQueue();
    hold.complete();
    await Future.wait(<Future<void>>[first, second]);

    expect(nonces(), <String?>['a']);
    expect(platform.inits.last.nonce, isNotNull);
  });

  test('a failed nonce init resets the head', () async {
    platform.failNextInit(StateError('boom'));
    await expectLater(init(nonce: 'a'), throwsStateError);

    await init();

    expect(nonces(), <String?>['a', null]);
  });

  test(
    'a queued nonce call still runs after the in-flight init fails',
    () async {
      final Completer<void> hold = platform.holdNextInit();
      final Future<void> first = init();
      final Future<void> second = init(nonce: 'a');
      final Future<void> firstFails = expectLater(first, throwsStateError);
      await pumpEventQueue();
      hold.completeError(StateError('boom'));

      await firstFails;
      await second;
      expect(nonces(), <String?>[null, 'a']);
    },
  );

  test('a late failure does not clear a newer chain head', () async {
    final Completer<void> hold = platform.holdNextInit();
    final Future<void> first = init(nonce: 'a');
    final Future<void> second = init(nonce: 'b');
    final Future<void> firstFails = expectLater(first, throwsStateError);
    await pumpEventQueue();
    hold.completeError(StateError('boom'));
    await firstFails;
    await second;

    await init();

    expect(nonces(), <String?>['a', 'b']);
  });

  test('no-nonce during an in-flight nonce init completes with it', () async {
    final Completer<void> hold = platform.holdNextInit();
    final List<String> done = <String>[];
    final Future<void> first = init(nonce: 'a').then((_) => done.add('nonce'));
    final Future<void> second = init().then((_) => done.add('none'));
    await pumpEventQueue();

    expect(done, isEmpty, reason: 'both wait on the same platform init');
    hold.complete();
    await Future.wait(<Future<void>>[first, second]);
    expect(done, unorderedEquals(<String>['nonce', 'none']));
    expect(platform.inits, hasLength(1));
  });
}
