// Phase 665 (D1) — device-local, per-user «hide the compact setup card» flag
// (MAS-52), under ONE secure-storage key ([StorageKeys.setupHubHidden],
// device-scoped: survives logout). Built on the shared [UserKeyedJsonStore]
// like [EmailPromptStore]; the entry is `{"hidden": true}`.
//
// Best-effort: an unreadable / corrupt store reads as «not hidden» (the card
// shows) and a failed write is logged; neither ever blocks a screen. Never
// cleared automatically.

import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/core/diagnostics/crash_reporting_enabled_provider.dart';
import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/core/storage/storage_keys.dart';

import '../../auth/data/user_keyed_json_store.dart';

part 'setup_hub_hidden_store.g.dart';

/// Reads / writes the hidden flag per user id.
final class SetupHubHiddenStore {
  SetupHubHiddenStore(DiagnosticsStore kv)
    : _store = UserKeyedJsonStore(
        kv,
        key: StorageKeys.setupHubHidden,
        label: 'setup hub hidden flag',
        logName: 'feature.master.setup_hub',
      );

  final UserKeyedJsonStore _store;

  /// Whether [userId] hid the card (`false` when absent, corrupt or unreadable).
  Future<bool> isHidden(String userId) async {
    final Object? entry = await _store.read(userId);
    return entry is Map && entry['hidden'] == true;
  }

  /// Persists «hidden» for [userId], keeping every other account's entry. A
  /// single read-modify-write (via [UserKeyedJsonStore.write]).
  Future<void> hide(String userId) =>
      _store.write(userId, const <String, Object?>{'hidden': true});
}

@Riverpod(keepAlive: true)
SetupHubHiddenStore setupHubHiddenStore(Ref ref) =>
    SetupHubHiddenStore(ref.watch(diagnosticsStoreProvider));

/// Whether [userId] hid the compact setup card; [hide] flips it.
@riverpod
class SetupHubHidden extends _$SetupHubHidden {
  @override
  Future<bool> build(String userId) =>
      ref.watch(setupHubHiddenStoreProvider).isHidden(userId);

  /// Writes the flag, then publishes it (the card animates out).
  Future<void> hide() async {
    await ref.read(setupHubHiddenStoreProvider).hide(userId);
    if (!ref.mounted) return;
    state = const AsyncData<bool>(true);
  }
}
