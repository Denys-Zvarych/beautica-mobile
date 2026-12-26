// Phase 641 (D4) — the guard wired to the PRODUCTION pieces: the real
// FlutterSecureStorageImpl (platform channel mocked, in-memory Keychain) and
// the real FileInstallMarker on a real temp dir. ios_reinstall_guard_test.dart
// covers the guard logic over fakes; this pins what it cannot see: the
// production wipe clears all seven device-scoped keys, the marker lands on the
// real file path, a Keychain failure leaves no marker (retry), and the
// crash-reporting install id is regenerated afterwards.

import 'dart:io' as io;

import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/core/storage/ios_reinstall_guard.dart';
import 'package:beautica_mobile/core/storage/secure_storage.dart';
import 'package:beautica_mobile/core/storage/storage_keys.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String _staleId = '0123456789abcdef0123456789abcdef';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late Map<String, String> keychain;
  late bool failDeleteAll;
  late io.Directory tmp;
  late FileInstallMarker marker;

  setUp(() {
    keychain = <String, String>{};
    failDeleteAll = false;
    tmp = io.Directory.systemTemp.createTempSync('guard641');
    marker = FileInstallMarker(() async => '${tmp.path}/support');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
          switch (call.method) {
            case 'read':
              return keychain[args['key'] as String];
            case 'write':
              keychain[args['key'] as String] = args['value'] as String;
              return null;
            case 'delete':
              keychain.remove(args['key'] as String);
              return null;
            case 'deleteAll':
              if (failDeleteAll) throw PlatformException(code: 'keychain');
              keychain.clear();
              return null;
            case 'readAll':
              return Map<String, String>.from(keychain);
            case 'containsKey':
              return keychain.containsKey(args['key'] as String);
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    tmp.deleteSync(recursive: true);
  });

  Future<void> launch() => clearStaleKeychainOnFreshInstall(
    marker: marker,
    storage: FlutterSecureStorageImpl.new,
    platform: TargetPlatform.iOS,
  );

  io.File markerFile() => io.File('${tmp.path}/support/$kIosInstallMarkerName');

  test('first launch wipes the refresh token and all seven device-scoped keys, '
      'creates the marker on the real path', () async {
    keychain[StorageKeys.refreshToken] = 'stale-rt';
    for (final String k in StorageKeys.deviceScoped) {
      keychain[k] = k == StorageKeys.diagnosticsInstallId ? _staleId : 'x';
    }
    expect(StorageKeys.deviceScoped, hasLength(7));

    await launch();

    expect(keychain, isEmpty);
    expect(markerFile().existsSync(), isTrue);
    expect(markerFile().lengthSync(), 0);
  });

  test('M678 D3 (R-MS24): the cached Apple name is wiped by the reinstall '
      'guard', () async {
    keychain[StorageKeys.socialPendingNameApple] = '{"f":"О","l":"К","t":"x"}';

    await launch();

    expect(keychain, isEmpty);
  });

  test('M678 S-Q2: the provider signOut runs once after the real wipe, on the '
      'production wiring', () async {
    var signOuts = 0;
    keychain[StorageKeys.refreshToken] = 'stale-rt';

    await clearStaleKeychainOnFreshInstall(
      marker: marker,
      storage: FlutterSecureStorageImpl.new,
      platform: TargetPlatform.iOS,
      signOutProvider: () async => signOuts++,
    );
    await Future<void>.delayed(Duration.zero);

    expect(keychain, isEmpty);
    expect(signOuts, 1);
  });

  test('second launch with the marker present wipes nothing', () async {
    await launch();
    keychain[StorageKeys.refreshToken] = 'live-rt';
    keychain[StorageKeys.diagnosticsInstallId] = _staleId;

    await launch();

    expect(keychain[StorageKeys.refreshToken], 'live-rt');
    expect(keychain[StorageKeys.diagnosticsInstallId], _staleId);
  });

  test('Keychain wipe failure leaves no marker, next launch retries and '
      'succeeds', () async {
    keychain[StorageKeys.refreshToken] = 'stale-rt';
    failDeleteAll = true;

    await launch();
    expect(markerFile().existsSync(), isFalse);
    expect(keychain[StorageKeys.refreshToken], 'stale-rt');

    failDeleteAll = false;
    await launch();
    expect(keychain, isEmpty);
    expect(markerFile().existsSync(), isTrue);
  });

  test('crash-reporting install id from the old install is gone after the '
      'guard (a fresh id is minted)', () async {
    keychain[StorageKeys.diagnosticsInstallId] = _staleId;
    keychain[StorageKeys.diagnosticsEnabled] = 'false';

    await launch();

    const store = SecureDiagnosticsStore();
    expect(await readCrashReportingOptIn(store), isTrue);
    final String fresh = await InstallId(store).read();
    expect(fresh, isNot(_staleId));
  });
}
