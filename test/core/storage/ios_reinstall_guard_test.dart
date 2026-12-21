import 'dart:async';
import 'dart:io' as io;

import 'package:beautica_mobile/core/storage/ios_reinstall_guard.dart';
import 'package:beautica_mobile/core/storage/storage_keys.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes/fake_secure_storage.dart';

/// Counts `deleteAll` / `wipeForReinstall` calls; optionally throws.
class _CountingStorage extends FakeSecureStorage {
  int deleteAllCalls = 0;
  int wipeCalls = 0;
  bool failDelete = false;

  @override
  Future<void> wipeForReinstall() async {
    wipeCalls++;
    if (failDelete) throw StateError('keychain down');
    await super.wipeForReinstall();
  }

  @override
  Future<void> deleteAll() async {
    deleteAllCalls++;
    if (failDelete) throw StateError('keychain down');
    await super.deleteAll();
  }
}

/// Marker over a `package:file` memory FS.
class _MemoryMarker implements InstallMarker {
  _MemoryMarker(this.fs) : dir = fs.directory('/support')..createSync();
  final FileSystem fs;
  final Directory dir;
  int existsCalls = 0;
  bool failCreate = false;

  File get file => dir.childFile(kIosInstallMarkerName);

  @override
  Future<bool> exists() async {
    existsCalls++;
    return file.exists();
  }

  @override
  Future<void> create() async {
    if (failCreate) throw const FileSystemException('disk full');
    await file.create(recursive: true);
  }
}

void main() {
  late _CountingStorage storage;
  late _MemoryMarker marker;

  setUp(() {
    storage = _CountingStorage();
    marker = _MemoryMarker(MemoryFileSystem());
  });

  Future<void> run(TargetPlatform platform) => clearStaleKeychainOnFreshInstall(
    marker: marker,
    storage: () => storage,
    platform: platform,
  );

  test('iOS + no marker: wipeForReinstall once, marker created', () async {
    await storage.writeRefreshToken('stale');
    await run(TargetPlatform.iOS);

    expect(storage.wipeCalls, 1);
    expect(storage.deleteAllCalls, 0);
    expect(await storage.readRefreshToken(), isNull);
    expect(marker.file.existsSync(), isTrue);
  });

  test('iOS + no marker: device-scoped flags are wiped too', () async {
    await storage.writePushPermissionAsked();
    await storage.writePushRevokePending();
    expect(StorageKeys.deviceScoped, isNotEmpty);
    await run(TargetPlatform.iOS);

    expect(await storage.readPushPermissionAsked(), isFalse);
    expect(await storage.readPushRevokePending(), isFalse);
  });

  test('M678 D3: the cached Apple name is not device-scoped, so the '
      'whole-namespace wipe takes it (see the wiring test)', () {
    expect(StorageKeys.socialPendingNameApple, 'social_pending_name_apple');
    expect(
      StorageKeys.deviceScoped,
      isNot(contains(StorageKeys.socialPendingNameApple)),
    );
  });

  group('M678 S-Q2: best-effort provider signOut after the wipe', () {
    int signOuts = 0;
    Object? signOutError;

    setUp(() {
      signOuts = 0;
      signOutError = null;
    });

    Future<void> runWithSignOut(TargetPlatform platform) =>
        clearStaleKeychainOnFreshInstall(
          marker: marker,
          storage: () => storage,
          platform: platform,
          signOutProvider: () async {
            signOuts++;
            final Object? e = signOutError;
            if (e != null) throw e;
          },
        );

    test('called once, after the wipe + marker, on a real wipe', () async {
      await runWithSignOut(TargetPlatform.iOS);
      await Future<void>.delayed(Duration.zero);

      expect(storage.wipeCalls, 1);
      expect(marker.file.existsSync(), isTrue);
      expect(signOuts, 1);
    });

    test('its error is swallowed and the marker stays', () async {
      signOutError = StateError('google down');

      await runWithSignOut(TargetPlatform.iOS);
      await Future<void>.delayed(Duration.zero);

      expect(signOuts, 1);
      expect(marker.file.existsSync(), isTrue);
    });

    test('a synchronous throw is swallowed too', () async {
      await clearStaleKeychainOnFreshInstall(
        marker: marker,
        storage: () => storage,
        platform: TargetPlatform.iOS,
        signOutProvider: () => throw StateError('sync'),
      );

      expect(marker.file.existsSync(), isTrue);
    });

    test('a hung signOut never blocks start', () async {
      await clearStaleKeychainOnFreshInstall(
        marker: marker,
        storage: () => storage,
        platform: TargetPlatform.iOS,
        signOutProvider: () => Completer<void>().future,
      );

      expect(marker.file.existsSync(), isTrue);
    });

    test('S-Q2: no signOutProvider (Google iOS client id empty) -> wipe + '
        'marker only, nothing else runs', () async {
      await clearStaleKeychainOnFreshInstall(
        marker: marker,
        storage: () => storage,
        platform: TargetPlatform.iOS,
      );
      await Future<void>.delayed(Duration.zero);

      expect(signOuts, 0);
      expect(await marker.exists(), isTrue);
    });

    test('not called on Android', () async {
      await clearStaleKeychainOnFreshInstall(
        marker: marker,
        storage: () => fail('no storage on Android'),
        platform: TargetPlatform.android,
        signOutProvider: () async => signOuts++,
      );

      expect(signOuts, 0);
    });

    test('not called when the marker exists', () async {
      marker.file.createSync();

      await runWithSignOut(TargetPlatform.iOS);
      await Future<void>.delayed(Duration.zero);

      expect(signOuts, 0);
    });

    test('not called when the wipe failed (no real wipe)', () async {
      storage.failDelete = true;

      await runWithSignOut(TargetPlatform.iOS);
      await Future<void>.delayed(Duration.zero);

      expect(signOuts, 0);
    });
  });

  test('iOS + marker present: nothing is deleted', () async {
    marker.file.createSync();
    await storage.writeRefreshToken('live');
    await run(TargetPlatform.iOS);

    expect(storage.wipeCalls, 0);
    expect(storage.deleteAllCalls, 0);
    expect(await storage.readRefreshToken(), 'live');
  });

  test('iOS second launch after first: wipes only once', () async {
    await run(TargetPlatform.iOS);
    await run(TargetPlatform.iOS);
    expect(storage.wipeCalls, 1);
  });

  test('Android: storage and FS are never touched', () async {
    await clearStaleKeychainOnFreshInstall(
      marker: marker,
      storage: () => fail('storage must not be constructed on Android'),
      platform: TargetPlatform.android,
    );
    expect(marker.existsCalls, 0);
    expect(marker.file.existsSync(), isFalse);
  });

  test('defaults to defaultTargetPlatform (override honoured)', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await clearStaleKeychainOnFreshInstall(
      marker: marker,
      storage: () => storage,
    );
    expect(storage.wipeCalls, 0);
    expect(marker.existsCalls, 0);
  });

  test('wipe failure: does not throw, no marker (retries next)', () async {
    storage.failDelete = true;
    await run(TargetPlatform.iOS);
    expect(marker.file.existsSync(), isFalse);
  });

  test('marker create failure: does not throw', () async {
    marker.failCreate = true;
    await run(TargetPlatform.iOS);
    expect(storage.wipeCalls, 1);
  });

  test('marker exists failure: does not throw, no delete', () async {
    await clearStaleKeychainOnFreshInstall(
      marker: _ThrowingMarker(),
      storage: () => storage,
      platform: TargetPlatform.iOS,
    );
    expect(storage.wipeCalls, 0);
  });

  group('FileInstallMarker (real dart:io)', () {
    late io.Directory tmp;
    setUp(() => tmp = io.Directory.systemTemp.createTempSync('marker641'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('absent then present after create', () async {
      final m = FileInstallMarker(() async => '${tmp.path}/support');
      expect(await m.exists(), isFalse);
      await m.create();
      expect(await m.exists(), isTrue);
    });
  });
}

class _ThrowingMarker implements InstallMarker {
  @override
  Future<bool> exists() async => throw const io.FileSystemException('io');
  @override
  Future<void> create() async {}
}
