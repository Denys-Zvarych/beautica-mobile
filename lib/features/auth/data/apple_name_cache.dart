// Phase 678 (D3, AUTH-E10, R-MS24) — the device-local cache of the Apple name.
//
// Apple returns the name only on the FIRST authorization of an Apple ID for the
// app. If the social ticket then expires before sign-up finishes, a later
// authorization carries no name, so the name is kept here and pre-fills the
// name step.
//
// M688 (M-E12): the entry is keyed by the SHA-256 hex of the Apple user
// identifier, so a shared device never pre-fills another Apple account's name.
// Without an identifier nothing is stored.
//
// ONE secure-storage entry ([StorageKeys.socialPendingNameApple]) over the
// app's key-value seam ([DiagnosticsStore]) — not the `SecureStorage` interface
// every fake implements. It is PII: not device-scoped (a logout wipe takes it),
// cleared when the ticket resolves, on logout, on account deletion and after
// [kAppleNameTtl] (checked against the injected clock). Best-effort: a store
// error reads as "no name" and a failed write is logged; neither ever throws.

import 'dart:convert';
import 'dart:developer';

import 'package:crypto/crypto.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/diagnostics/crash_reporting_enabled_provider.dart';
import '../../../core/diagnostics/install_id.dart';
import '../../../core/storage/storage_keys.dart';
import '../../../core/time/clock_provider.dart';

part 'apple_name_cache.g.dart';

/// How long a cached name lives.
const Duration kAppleNameTtl = Duration(hours: 24);

/// A cached Apple name (either part may be empty, never both).
typedef AppleName = ({String firstName, String lastName});

final class AppleNameCache {
  AppleNameCache({
    required DiagnosticsStore store,
    required DateTime Function() clock,
  }) : _store = store,
       _clock = clock;

  final DiagnosticsStore _store;
  final DateTime Function() _clock;

  /// Stores the name when [givenName] / [familyName] carry one; a blank name
  /// NEVER overwrites an existing entry (a later authorization has none).
  Future<void> write({
    required String? userIdentifier,
    String? givenName,
    String? familyName,
  }) async {
    final String? key = _keyOf(userIdentifier);
    if (key == null) return;
    final String first = (givenName ?? '').trim();
    final String last = (familyName ?? '').trim();
    if (first.isEmpty && last.isEmpty) return;
    try {
      await _store.write(
        StorageKeys.socialPendingNameApple,
        jsonEncode(<String, String>{
          'u': key,
          'f': first,
          'l': last,
          // instant-ok: an absolute expiry instant, not a calendar day.
          't': _clock().toUtc().toIso8601String(),
        }),
      );
    } on Object catch (e) {
      log(
        'apple name not cached: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
    }
  }

  /// The cached name, or `null` when absent, unreadable or older than
  /// [kAppleNameTtl] (an expired entry is deleted).
  Future<AppleName?> read({required String? userIdentifier}) async {
    final String? key = _keyOf(userIdentifier);
    if (key == null) return null;
    try {
      final String? raw = await _store.read(StorageKeys.socialPendingNameApple);
      if (raw == null || raw.isEmpty) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        await clear();
        return null;
      }
      final DateTime? at = DateTime.tryParse('${decoded['t']}');
      // instant-ok: compares two absolute instants (the 24 h expiry).
      // A future timestamp (negative age: clock skew / tampering) is expired.
      final Duration? age = at == null ? null : _clock().toUtc().difference(at);
      if (age == null || age.isNegative || age >= kAppleNameTtl) {
        await clear();
        return null;
      }
      if (decoded['u'] != key) return null;
      final String first = '${decoded['f'] ?? ''}'.trim();
      final String last = '${decoded['l'] ?? ''}'.trim();
      if (first.isEmpty && last.isEmpty) return null;
      return (firstName: first, lastName: last);
    } on Object catch (e) {
      log(
        'apple name unreadable: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
      return null;
    }
  }

  static String? _keyOf(String? userIdentifier) {
    final String id = (userIdentifier ?? '').trim();
    return id.isEmpty ? null : sha256.convert(utf8.encode(id)).toString();
  }

  /// Deletes the entry. Never throws.
  Future<void> clear() async {
    try {
      await _store.delete(StorageKeys.socialPendingNameApple);
    } on Object catch (e) {
      log(
        'apple name not cleared: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
    }
  }
}

@Riverpod(keepAlive: true)
AppleNameCache appleNameCache(Ref ref) => AppleNameCache(
  store: ref.watch(diagnosticsStoreProvider),
  clock: ref.watch(clockProvider),
);
