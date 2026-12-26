// Phase 676 (D3) — a scriptable [SocialSignInService]. Installed ONLY through
// `socialSignInServiceProvider.overrideWithValue(fake)`; production code has no
// test-mode check.

import 'dart:async';

import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';

final class FakeSocialSignInService implements SocialSignInService {
  FakeSocialSignInService([List<SocialAuthAttempt>? script])
    : _script = <SocialAuthAttempt>[...?script];

  final List<SocialAuthAttempt> _script;

  /// The attempt returned once the script is exhausted.
  SocialAuthAttempt fallback = const SocialCredential(
    provider: SocialProvider.google,
    token: 'tok-default',
  );

  /// When set, `authenticate()` waits for it (holds the sheet open).
  Completer<void>? hold;

  /// Ordered log of `authenticate` / `signOut` / `disconnect`.
  final List<String> events = <String>[];

  /// `signOut()` throws this when set.
  Object? signOutError;

  /// `signOut()` never completes when `true`.
  bool signOutHangs = false;

  /// `disconnect()` throws this when set.
  Object? disconnectError;

  /// `disconnect()` never completes when `true`.
  bool disconnectHangs = false;

  /// Called at the start of every `authenticate()` (e.g. to flip a backend
  /// answer once Google is re-run).
  void Function()? onAuthenticate;

  /// Called at the start of every `signOut()` (e.g. to snapshot token state).
  void Function()? onSignOut;

  int get authenticateCalls =>
      events.where((String e) => e == 'authenticate').length;
  int get signOutCalls => events.where((String e) => e == 'signOut').length;

  void enqueue(SocialAuthAttempt a) => _script.add(a);

  @override
  Future<SocialAuthAttempt> authenticate() async {
    events.add('authenticate');
    onAuthenticate?.call();
    final Completer<void>? gate = hold;
    if (gate != null) await gate.future;
    return _script.isEmpty ? fallback : _script.removeAt(0);
  }

  /// Step-up shares the script and the `authenticate` log (existing callers
  /// count one call per proof).
  @override
  Future<SocialAuthAttempt> authenticateForReauth() => authenticate();

  @override
  Future<void> signOut() async {
    events.add('signOut');
    onSignOut?.call();
    if (signOutHangs) await Completer<void>().future;
    final Object? e = signOutError;
    if (e != null) throw e;
  }

  @override
  Future<void> disconnect() async {
    events.add('disconnect');
    if (disconnectHangs) await Completer<void>().future;
    final Object? e = disconnectError;
    if (e != null) throw e;
  }
}

/// A Google credential attempt with [token].
SocialCredential googleCredential([String token = 'tok-1']) =>
    SocialCredential(provider: SocialProvider.google, token: token);
