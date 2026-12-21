// Phase 676 (D4, ruling X4) — which social sign-in buttons the SERVER enables.
//
// `GET /api/v1/app/config` carries `socialProviders` (upper-case enabled
// providers). This is a DEDICATED provider: it does not reuse the update gate
// (`update_gate_provider.dart` returns null on error and must never depend on
// this field — ruling X4: `socialProviders` is NOT_REQUIRED in OpenAPI, so
// it regenerates nullable; null / absent == an empty list) and not the
// compile-time `app_config.dart`.
//
// Resolution (never throws; the state is always `AsyncData`):
//   * build        → the last-known-good copy (EMPTY when none) at once, then
//                    the fetch already started before the seed read (rulings
//                    P-3 seed, P-2a cold-start merge);
//   * success      → the parsed set (unknown values dropped, case-insensitive)
//                    replaces the state seamlessly; the last-known-good copy
//                    is rewritten ONLY when the set changed (ruling P-1);
//   * any failure  → the current value stays (the seed / last success);
//   * app resume   → a silent re-fetch, only when the last SUCCESS is older
//                    than [kSocialProvidersRecheckInterval] (ruling P-1);
//                    concurrent calls share one request; an explicit
//                    `refresh()` is never throttled.
//
// The request goes through `appConfigFetchProvider` (ruling P-2).
//
// The last-known-good copy lives in the secure-storage key-value seam
// (`StorageKeys.socialProvidersLkg`, public data, no PII). Not
// SharedPreferences: `forbid_shared_preferences.sh` bans it in lib/features
// and it is not a dependency.

import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/app_version/app_config_fetch.dart';
import '../../../core/diagnostics/crash_reporting_enabled_provider.dart';
import '../../../core/diagnostics/install_id.dart';
import '../../../core/storage/storage_keys.dart';
import '../../../core/time/clock_provider.dart';
import '../domain/social_provider.dart';

part 'social_providers_provider.g.dart';

/// Minimum age of the last successful fetch before a resume re-fetches (same
/// value and rule as `kUpdateGateRecheckInterval`).
const Duration kSocialProvidersRecheckInterval = Duration(hours: 1);

/// The server-enabled social providers (see the file header).
@Riverpod(keepAlive: true)
class SocialProviders extends _$SocialProviders with WidgetsBindingObserver {
  Future<void>? _inFlight;
  DateTime? _lastSuccessAt;

  /// The set currently stored as the last-known-good copy.
  Set<SocialProvider> _stored = const <SocialProvider>{};

  @override
  Future<Set<SocialProvider>> build() async {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(this));
    // Ruling P-2a: start the request BEFORE the first await so it overlaps the
    // update gate's fetch (merged in `appConfigFetchProvider`: one GET per cold
    // start). `_fetch` catches every error, so this future never fails.
    final Future<Set<SocialProvider>?> first = _fetch();
    // `_inFlight` is set BEFORE the seed read so a `refresh()` / resume issued
    // meanwhile joins this request (no second call). It waits for the seed so
    // the seed is the state before a result replaces it, then defers one
    // event-loop turn.
    final Completer<void> seedReady = Completer<void>();
    _inFlight = seedReady.future
        .then(
          (_) => Future<void>(() {
            if (!ref.mounted) return null;
            return _revalidate(first);
          }),
        )
        .whenComplete(() {
          _inFlight = null;
        });
    final Set<SocialProvider> seed = await _lastKnownGood(
      ref.read(diagnosticsStoreProvider),
    );
    _stored = seed;
    seedReady.complete();
    return seed;
  }

  /// Re-fetches on app resume when the last success is older than
  /// [kSocialProvidersRecheckInterval] (or there was none, or the clock moved
  /// backwards); the previous value stays visible meanwhile.
  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle != AppLifecycleState.resumed) return;
    final DateTime? last = _lastSuccessAt;
    if (last != null) {
      final Duration elapsed = ref.read(clockProvider)().difference(last);
      if (!elapsed.isNegative && elapsed < kSocialProvidersRecheckInterval) {
        return;
      }
    }
    unawaited(refresh());
  }

  /// Re-reads the server flags (`SOCIAL_PROVIDER_DISABLED`, resume). Never
  /// throttled; concurrent calls share one request. Seamless: the state is
  /// replaced without an intermediate `AsyncLoading`.
  Future<void> refresh() => _inFlight ??= _revalidate().whenComplete(() {
    _inFlight = null;
  });

  Future<void> _revalidate([Future<Set<SocialProvider>?>? prefetched]) async {
    final Set<SocialProvider>? fetched = await (prefetched ?? _fetch());
    if (!ref.mounted || fetched == null) return;
    _lastSuccessAt = ref.read(clockProvider)();
    if (!setEquals(state.value, fetched)) {
      state = AsyncData<Set<SocialProvider>>(fetched);
    }
    if (!setEquals(_stored, fetched)) {
      _stored = fetched;
      await _persist(ref.read(diagnosticsStoreProvider), fetched);
    }
  }

  /// The parsed server set, or `null` when the fetch failed.
  Future<Set<SocialProvider>?> _fetch() async {
    try {
      final response = await ref.read(appConfigFetchProvider)();
      final config = response.data?.data;
      if (response.statusCode != 200 || config == null) return null;
      // null / absent `socialProviders` == empty (ruling X4).
      return SocialProvider.parse(config.socialProviders);
    } on Object catch (e) {
      // The type only — never a URL or body.
      log(
        'social providers fetch failed: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
      return null;
    }
  }

  Future<Set<SocialProvider>> _lastKnownGood(DiagnosticsStore store) async {
    try {
      final String? raw = await store.read(StorageKeys.socialProvidersLkg);
      if (raw == null || raw.isEmpty) return const <SocialProvider>{};
      return SocialProvider.parse(raw.split(','));
    } on Object {
      return const <SocialProvider>{};
    }
  }

  Future<void> _persist(DiagnosticsStore store, Set<SocialProvider> set) async {
    try {
      final List<String> names = set.map((SocialProvider p) => p.wire).toList()
        ..sort();
      await store.write(StorageKeys.socialProvidersLkg, names.join(','));
    } on Object {
      // Best effort: the LKG copy is a convenience, never a requirement.
    }
  }
}
