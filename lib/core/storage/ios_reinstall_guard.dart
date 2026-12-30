// Phase 641 — iOS: clear the stale Keychain session after a reinstall.
//
// Keychain items survive app deletion on iOS (Android wipes them with the
// app). A zero-byte marker file in the application-support directory DOES
// die with the app, so "marker missing" == "first launch after install":
// wipe secure storage once, then write the marker.
//
// M678 (ruling S-Q2, AUTH-112): after a REAL wipe the guard also clears the
// provider's own device sign-in state — a best-effort Google `signOut()` (the
// Google account state outlives the app on iPhone like the Keychain does), so
// the next sign-in shows the account picker. Container-free, never throws,
// never blocks start (fire-and-forget), never on Android, never when the
// marker exists. Apple has no device sign-out.
//
// The wipe takes the cached Apple name (`StorageKeys.socialPendingNameApple`,
// M678 D3) with everything else: `wipeForReinstall` deletes the whole namespace.
//
// Order is delete -> marker: a crash between the two leaves no marker and the
// next launch retries. Never SharedPreferences (forbid_shared_preferences.sh).

import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'secure_storage.dart';

/// File name of the install marker inside the application-support directory.
const String kIosInstallMarkerName = 'beautica_installed';

/// "Has this install run before?" seam — keeps the guard free of `dart:io`
/// paths (and of the dev-only `package:file` in tests' memory FS).
abstract interface class InstallMarker {
  Future<bool> exists();
  Future<void> create();
}

/// Production [InstallMarker]: a zero-byte file under the directory returned
/// by [supportDirPath] (`getApplicationSupportDirectory().path`).
final class FileInstallMarker implements InstallMarker {
  const FileInstallMarker(
    this.supportDirPath, {
    this.name = kIosInstallMarkerName,
  });

  final Future<String> Function() supportDirPath;

  /// ADDITIVE (phase 758): the marker's file name; other one-time marks pass
  /// their own.
  final String name;

  Future<File> _file() async {
    final String dir = await supportDirPath();
    return File('$dir${Platform.pathSeparator}$name');
  }

  @override
  Future<bool> exists() async => (await _file()).exists();

  @override
  Future<void> create() async => (await _file()).create(recursive: true);
}

/// On iOS, wipes [storage] once on the first launch after an install.
///
/// - Not iOS: returns immediately; neither [marker] nor [storage] is touched.
/// - Marker present: no-op (one stat).
/// - Marker missing: `wipeForReinstall()` (device-scoped flags too) then create the marker.
///
/// Never throws: any I/O or Keychain error is logged (generic message, no
/// paths / token values) and swallowed so app start is never blocked. A failed
/// wipe leaves no marker, so the next launch retries.
///
/// [storage] is a factory so Android never even constructs the storage.
///
/// [signOutProvider] (M678, S-Q2) runs once, detached, after the wipe + marker
/// succeeded; its error is swallowed.
Future<void> clearStaleKeychainOnFreshInstall({
  required InstallMarker marker,
  required SecureStorage Function() storage,
  TargetPlatform? platform,
  Future<void> Function()? signOutProvider,
}) async {
  if ((platform ?? defaultTargetPlatform) != TargetPlatform.iOS) return;
  try {
    if (await marker.exists()) return;
    await storage().wipeForReinstall();
    await marker.create();
    log('Fresh iOS install: stale session wiped', name: 'core.storage');
    _signOutDetached(signOutProvider);
  } on Object catch (e) {
    log(
      'iOS reinstall guard failed (${e.runtimeType})',
      name: 'core.storage',
      level: 900,
    );
  }
}

/// Fire-and-forget [signOut]: a hung or throwing call never delays or breaks
/// app start (AUTH-112, best effort).
void _signOutDetached(Future<void> Function()? signOut) {
  if (signOut == null) return;
  try {
    unawaited(
      signOut().catchError((Object e) {
        log(
          'iOS reinstall provider signOut failed (${e.runtimeType})',
          name: 'core.storage',
          level: 900,
        );
      }),
    );
  } on Object catch (e) {
    // A synchronous throw is ignored too.
    log(
      'iOS reinstall provider signOut failed (${e.runtimeType})',
      name: 'core.storage',
      level: 900,
    );
  }
}
