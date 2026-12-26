// M688 (D9) — the ONE refresh path: every refresh (`RefreshInterceptor`, cold
// start, `AuthNotifier.unlinkIdentity`) goes through [refreshAndStore], the only
// owner of [TokenRefreshLock] besides the unlink itself.
//
// Order is load-bearing: store the new refresh token → adopt the access token →
// complete the lock → release. A waiter that resumes therefore replays with the
// NEW Bearer and never reuses the rotated-away refresh token.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/storage/secure_storage.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';

import 'token_refresh_lock.dart';

/// Joins the refresh in flight, or runs one: reads the stored refresh token,
/// [send]s it, stores the new one, [adopt]s the new access token.
///
/// A [Failure] from [send] passes through unchanged; any other error becomes an
/// [UnknownFailure]. [canStore] is `false` once a logout has started: see
/// [storeAndAdopt]. A lock that ends with [TokenLockAbandoned] (an unlink that
/// produced no pair) is not a refresh failure: it is re-acquired once; a second
/// one is rethrown, so a caller never loops and never logs out on it. An owner
/// that fails after its [canStore] turned false abandons the lock the same way.
Future<AuthTokens> refreshAndStore({
  required TokenRefreshLock lock,
  required SecureStorage storage,
  required Future<AuthTokens> Function(String refreshToken) send,
  required void Function(String accessToken) adopt,
  required bool Function() canStore,
}) async {
  var abandoned = 0;
  var pending = lock.pending;
  while (pending != null) {
    try {
      return await pending.future;
    } on TokenLockAbandoned {
      if (++abandoned >= 2) rethrow;
    }
    pending = lock.pending;
  }

  // A stale caller (on entry, or after an abandoned owner) must not send: the
  // stored token is now the next session's, and rotating it without storing
  // kills it.
  if (!canStore()) {
    throw const UnauthorizedFailure(cause: 'logged out meanwhile');
  }

  final completer = lock.claim();
  // Silence "unhandled future error" when no waiter is subscribed; the error
  // still reaches any listener that IS attached.
  completer.future.ignore();
  try {
    final String? rt = await storage.readRefreshToken();
    if (rt == null) {
      throw const UnauthorizedFailure(
        cause: 'No refresh token in secure storage',
      );
    }
    final AuthTokens tokens = await send(rt);
    await storeAndAdopt(
      storage: storage,
      tokens: tokens,
      adopt: adopt,
      canStore: canStore,
    );
    completer.complete(tokens);
    return tokens;
  } catch (e, st) {
    final Failure failure = e is Failure ? e : UnknownFailure(cause: e);
    // A stale owner's failure says nothing about the joiners' session: they
    // take their own turn.
    if (!completer.isCompleted) {
      completer.completeError(
        canStore() ? failure : const TokenLockAbandoned(),
        st,
      );
    }
    throw failure;
  } finally {
    lock.release(completer);
  }
}

/// Stores the rotated refresh token, then [adopt]s the new access token. The
/// one place a rotated pair is written (refresh and unlink).
///
/// [canStore] is asked right before the write and again after it: a logout
/// wipes the store, so nothing may be left there (or adopted) once it started.
/// A new sign-in's token is never removed. Throws [UnauthorizedFailure] then.
Future<void> storeAndAdopt({
  required SecureStorage storage,
  required AuthTokens tokens,
  required void Function(String accessToken) adopt,
  required bool Function() canStore,
}) async {
  const Failure loggedOut = UnauthorizedFailure(cause: 'logged out meanwhile');
  if (!canStore()) throw loggedOut;
  await storage.writeRefreshToken(tokens.refreshToken);
  if (!canStore()) {
    // Delete only our own write: a new sign-in may have stored its token since.
    if (await storage.readRefreshToken() == tokens.refreshToken) {
      await storage.deleteRefreshToken();
    }
    throw loggedOut;
  }
  adopt(tokens.accessToken);
}
