// Phase 2.3 — StorageKeys value-pinning tests.
//
// These tests assert the exact string values of each [StorageKeys] constant.
// They exist to prevent accidental renames that would silently corrupt
// existing user sessions on device (the key string IS the lookup key in the
// platform Keystore — renaming it makes previously-stored values unreadable).
//
// If a key rename is intentional, a migration strategy must be in place first,
// and THEN these tests may be updated.

import 'package:beautica_mobile/core/storage/storage_keys.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StorageKeys — value pinning', () {
    test('refreshToken key has expected value', () {
      expect(StorageKeys.refreshToken, 'BEAUTICA_REFRESH_TOKEN');
    });

    test('userJson key has expected value', () {
      expect(StorageKeys.userJson, 'BEAUTICA_USER_JSON');
    });

    // Phase 286 — same rationale as the two pins above: the key string IS
    // the platform Keystore lookup key, so an accidental rename (e.g.
    // copy-pasting a neighbouring key's literal) would silently strand
    // stored values. Nothing else in the suite pins this literal — the
    // round-trip tests in secure_storage_test.dart go through the constant
    // on both sides of the assertion and would stay green even if the
    // constant's value were wrong.
    test('lastSalon key has expected value', () {
      expect(StorageKeys.lastSalon, 'BEAUTICA_LAST_SALON');
    });

    test('pushPermissionAsked key has expected value', () {
      expect(StorageKeys.pushPermissionAsked, 'BEAUTICA_PUSH_PERMISSION_ASKED');
    });

    test('pushRevokePending key has expected value', () {
      expect(StorageKeys.pushRevokePending, 'BEAUTICA_PUSH_REVOKE_PENDING');
    });

    test('deviceScoped lists exactly the keys that survive deleteAll', () {
      expect(StorageKeys.deviceScoped, <String>[
        StorageKeys.pushPermissionAsked,
        StorageKeys.pushRevokePending,
        StorageKeys.diagnosticsInstallId,
        StorageKeys.diagnosticsEnabled,
        StorageKeys.emailPrompts,
        StorageKeys.passwordLockout,
        StorageKeys.setupHubHidden,
      ]);
    });

    test('setupHubHidden key has the phase 665 value', () {
      expect(StorageKeys.setupHubHidden, 'BEAUTICA_SETUP_HUB_HIDDEN');
    });

    test('emailPrompts key has the M517 value', () {
      expect(StorageKeys.emailPrompts, 'BEAUTICA_EMAIL_PROMPTS');
    });

    test('passwordLockout key has the M517 value', () {
      expect(StorageKeys.passwordLockout, 'BEAUTICA_PASSWORD_LOCKOUT');
    });

    test('diagnostics keys have the phase-410 values', () {
      expect(StorageKeys.diagnosticsInstallId, 'diagnostics.install_id');
      expect(StorageKeys.diagnosticsEnabled, 'diagnostics.enabled');
    });
  });
}
