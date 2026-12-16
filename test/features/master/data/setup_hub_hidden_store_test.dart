// Phase 665 (D1) — SetupHubHiddenStore: the device-local, per-user «hide the
// compact setup card» flag. Layer: Unit.

import 'dart:convert';

import 'package:beautica_mobile/core/storage/storage_keys.dart';
import 'package:beautica_mobile/features/master/data/setup_hub_hidden_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_diagnostics_store.dart';

void main() {
  late FakeDiagnosticsStore kv;
  late SetupHubHiddenStore store;

  setUp(() {
    kv = FakeDiagnosticsStore();
    store = SetupHubHiddenStore(kv);
  });

  test('absent entry reads as not hidden', () async {
    expect(await store.isHidden('u1'), isFalse);
  });

  test(
    'hide() persists {"hidden": true} under the device-scoped key',
    () async {
      await store.hide('u1');

      expect(await store.isHidden('u1'), isTrue);
      expect(
        jsonDecode(kv.values[StorageKeys.setupHubHidden]!),
        <String, Object?>{
          'u1': <String, Object?>{'hidden': true},
        },
      );
    },
  );

  test('user A hiding leaves user B unhidden (account isolation)', () async {
    await store.hide('u1');

    expect(await store.isHidden('u1'), isTrue);
    expect(await store.isHidden('u2'), isFalse);
  });

  test('hide(u2) keeps the existing u1 entry (read-modify-write)', () async {
    await store.hide('u1');
    await store.hide('u2');

    expect(await store.isHidden('u1'), isTrue);
    expect(await store.isHidden('u2'), isTrue);
    expect(
      jsonDecode(kv.values[StorageKeys.setupHubHidden]!),
      <String, Object?>{
        'u1': <String, Object?>{'hidden': true},
        'u2': <String, Object?>{'hidden': true},
      },
    );
  });

  test('the key is device-scoped, so SecureStorage.deleteAll keeps it', () {
    // `deleteAll` restores exactly `StorageKeys.deviceScoped`; the store never
    // clears itself, so a re-login finds the flag.
    expect(StorageKeys.deviceScoped, contains(StorageKeys.setupHubHidden));
  });

  test('corrupt JSON reads as not hidden (the card shows)', () async {
    kv.values[StorageKeys.setupHubHidden] = '{not json';
    expect(await store.isHidden('u1'), isFalse);
  });

  test('a non-map entry reads as not hidden', () async {
    kv.values[StorageKeys.setupHubHidden] = jsonEncode(<String, Object?>{
      'u1': true,
      'u2': <String, Object?>{'hidden': 'yes'},
    });
    expect(await store.isHidden('u1'), isFalse);
    expect(await store.isHidden('u2'), isFalse);
  });

  test(
    'an unreadable store reads as not hidden and a failed write does not throw',
    () async {
      kv.failReads = true;
      expect(await store.isHidden('u1'), isFalse);

      kv
        ..failReads = false
        ..failWrites = true;
      await store.hide('u1');
      expect(await store.isHidden('u1'), isFalse);
    },
  );
}
