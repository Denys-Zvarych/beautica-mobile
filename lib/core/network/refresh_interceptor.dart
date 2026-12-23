// Phase 2.7 — Refresh interceptor (single-flight 401 handler).
// MEDIUM-1   — Shared TokenRefreshLock replaces the instance-local
//             _refreshing Completer so the single-flight guard is shared with
//             HttpAuthRepository.refresh() (mobile-perf 2026-05-28).
//
// Responsibilities:
//   - On HTTP 401: attempt a silent token refresh via POST /auth/refresh.
//   - Single-flight: if multiple requests 401 concurrently, exactly one
//     refresh is issued; others await the same Completer via
//     [TokenRefreshLock]. The lock is also consulted by
//     [HttpAuthRepository.refresh] so the cold-start AuthNotifier path and
//     the 401-triggered interceptor path can never overlap.
//   - On successful refresh: update the in-memory access token via
//     authProvider.notifier.setAccessToken() and retry the failed request
//     with the new token.
//   - On a REJECTED refresh (expired/revoked RT): call logoutForced() to wipe
//     the session; offline / 5xx / 429 keeps it.
//   - X-No-Retry header: set on the retried request to prevent the interceptor
//     from looping on a second 401 from the retry itself.
//
// CRITICAL: Uses [refreshDioProvider] (no interceptors) — never [dioProvider]
// for the refresh call. Using the auth-wired Dio for the refresh would cause
// circular request loops.

import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';

import 'package:beautica_mobile/core/errors/auth_rejection.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_paths.dart';
import 'error_mapper_interceptor.dart';
import 'refresh_and_store.dart';
import 'refresh_dio_provider.dart';
import 'token_refresh_lock.dart';

/// Dio interceptor that handles 401 responses with a silent token refresh.
///
/// Injected into [dioProvider]'s interceptor chain **before**
/// [ErrorMapperInterceptor] — the mapper ends the error flow with
/// `handler.reject`, so anything behind it never runs (see the ordering note in
/// `dio_provider.dart`). Consequently this interceptor sees the RAW
/// [DioException] and must branch on `err.response?.statusCode`, never on a
/// mapped [Failure]. Constructed with the enclosing [Ref] and the parent [Dio]
/// instance (so it can replay failed requests via `_dio.fetch`).
///
/// Thread safety: Dio interceptors run on the same isolate as the initiating
/// request. The [TokenRefreshLock]-based single-flight guard is therefore safe.
/// The lock is shared with [HttpAuthRepository] via the Riverpod provider graph,
/// preventing simultaneous cross-path refreshes.
final class RefreshInterceptor extends Interceptor {
  RefreshInterceptor(this._ref, this._dio);

  final Ref _ref;

  /// The [Dio] instance whose interceptor chain this object belongs to.
  /// Used to replay failed requests after a successful token refresh.
  final Dio _dio;

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final opts = err.requestOptions;

    // Only handle 401. Skip if X-No-Retry is set (prevents retry loops) or
    // if the error is not an HTTP response error (network errors, etc.).
    if (err.response?.statusCode != 401 ||
        opts.headers['X-No-Retry'] == 'true') {
      return handler.next(err);
    }

    // Never treat a 401 from an UNAUTHENTICATED endpoint as an expired-token
    // signal. [AuthInterceptor.onRequest] does not attach a Bearer token to
    // these paths, so their 401 is a business answer — bad credentials,
    // `EMAIL_NOT_VERIFIED`, an invalid/rotated refresh token, an expired invite
    // — that a refresh cannot change. Without this guard a failed login would
    // burn a refresh round-trip and then call `logout()` below, wiping an
    // unrelated live session. `/api/v1/auth/refresh` itself is in [kAuthPaths],
    // which is the second line of defence against refresh recursion (the first
    // being that the locked refresh issues it on the interceptor-free
    // [refreshDioProvider]). Mirrors the skip-lists in [AuthInterceptor].
    if (kAuthPaths.contains(opts.path) ||
        kOptionalAuthPaths.contains(opts.path) ||
        kPublicPathPrefixes.any(opts.path.startsWith)) {
      return handler.next(err);
    }

    final AuthTokens tokens;
    // Captured now: a logout (and even a new sign-in) from here on makes this
    // refresh stale.
    final bool Function() canStore = _ref
        .read(authProvider.notifier)
        .storeGuard();
    try {
      // Joins a refresh already in flight (HttpAuthRepository.refresh(), a
      // concurrent 401 or an unlink), else runs one: see refresh_and_store.dart.
      tokens = await refreshAndStore(
        lock: _ref.read(tokenRefreshLockProvider),
        storage: _ref.read(secureStorageProvider),
        send: _postRefresh,
        adopt: _ref.read(authProvider.notifier).setAccessToken,
        canStore: canStore,
      );
    } on TokenLockAbandoned {
      // Abandoned twice (two unlink attempts): the caller sees its own 401,
      // the session is untouched.
      handler.next(err);
      return;
    } catch (e, st) {
      if (kDebugMode) {
        log(
          'Token refresh failed',
          name: 'auth.refresh',
          level: 1000,
          error: e.runtimeType,
          stackTrace: st,
        );
      }
      // Only a REJECTED refresh is a dead session (wipe; the router guard
      // redirects to /login). Offline / 5xx / 429 keeps it: the caller just
      // sees its 401.
      // A stale refresh never logs out: that session is already gone.
      if (canStore() && isAuthRejection(e, includeValidation: true)) {
        await _ref.read(authProvider.notifier).logoutForced();
      }
      handler.next(err);
      return;
    }

    // A single-use body cannot be replayed: `FormData` is finalised on first
    // send, so `_dio.fetch(opts)` would throw a StateError (surfacing as
    // DioException.unknown) and the caller would never see the real 401. The
    // token IS refreshed (above); hand the original 401 back so the caller —
    // which owns the file and can rebuild a fresh body, e.g.
    // `HttpMediaUploadRepository` — re-sends once with the new token. JSON
    // bodies (Map/String/null) are replayable and take the normal path below.
    if (opts.data is FormData || opts.data is Stream) {
      handler.next(err);
      return;
    }

    // Replay the original request with the updated token.
    //
    // NOTE — this header is authoritative only for paths [AuthInterceptor]
    // skips or cannot resolve a token for. On every normal path the `_dio.fetch`
    // below re-enters [AuthInterceptor.onRequest], which OVERWRITES it from
    // `AuthNotifier.lastKnownAccessToken`. The two agree because
    // `setAccessToken` (called by the locked refresh) writes the new token durably —
    // including while the notifier is still [AsyncLoading] on cold start. If
    // that durability is ever removed, this line silently loses to a stale
    // token again; see `setAccessToken`'s doc comment for the measured failure.
    opts.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
    // Mark so that a second 401 on the retry doesn't loop.
    opts.headers['X-No-Retry'] = 'true';

    try {
      // `Dio.fetch` re-enters the FULL interceptor chain (dio_mixin.dart:378
      // builds the same request flow), so the replay is logged with the same
      // redaction and its own failures are mapped by [ErrorMapperInterceptor]
      // behind us. The `X-No-Retry` header set above is what stops the replay
      // from re-entering this branch.
      final retried = await _dio.fetch<dynamic>(opts);
      handler.resolve(retried);
    } on DioException catch (e) {
      // The refresh SUCCEEDED and the replay failed on its own merits (5xx,
      // timeout, a genuine 401 for this resource). That is NOT a dead session:
      // logging out here would sign the user out on any transient server error
      // that happened to follow a token expiry. Forward the replay's own error
      // so the caller sees what actually failed rather than the stale 401.
      handler.next(e);
    } catch (e, st) {
      if (kDebugMode) {
        log(
          'Replay after refresh failed with a non-Dio error',
          name: 'auth.refresh',
          level: 1000,
          error: e,
          stackTrace: st,
        );
      }
      handler.next(err);
    }
  }

  /// `POST /auth/refresh` on the interceptor-free [refreshDioProvider] — never
  /// this interceptor's own Dio, which would recurse. No response is a
  /// [NetworkFailure], 5xx / 429 a [ServerFailure]; every other status and a
  /// malformed body is an [UnauthorizedFailure] (the session is dead).
  Future<AuthTokens> _postRefresh(String refreshToken) async {
    try {
      final response = await _ref
          .read(refreshDioProvider)
          .post<Map<String, dynamic>>(
            '/api/v1/auth/refresh',
            data: {'refreshToken': refreshToken},
          );

      // Null-safe extraction: a malformed / empty body must surface as a typed
      // Failure, never a raw TypeError.
      final data = response.data?['data'];
      final newRefreshToken = data is Map<String, dynamic>
          ? data['refreshToken']
          : null;
      final newAccessToken = data is Map<String, dynamic>
          ? data['accessToken']
          : null;
      if (newRefreshToken is! String ||
          newAccessToken is! String ||
          newRefreshToken.isEmpty ||
          newAccessToken.isEmpty) {
        throw const UnauthorizedFailure(cause: 'Malformed refresh response');
      }
      return AuthTokens(
        accessToken: newAccessToken,
        refreshToken: newRefreshToken,
      );
    } on Failure {
      rethrow;
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status == null) {
        final Failure mapped = mapDioError(e);
        throw mapped is NetworkFailure ? mapped : NetworkFailure(cause: e);
      }
      if (status == 429 || status >= 500) {
        throw ServerFailure(statusCode: status, cause: e);
      }
      throw UnauthorizedFailure(cause: e);
    } on Object catch (e) {
      throw UnauthorizedFailure(cause: e);
    }
  }
}
