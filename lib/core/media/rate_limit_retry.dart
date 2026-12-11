// M623 (D2) — the ONE 429-retry helper (MED-54), promoted from
// `portfolio_edit_controller.dart`'s private `_uploadWithRateLimitRetry`
// so the portfolio gallery batch and the client-note save queue share it
// (REUSE-FIRST — never a second copy).
//
// A call answered 429 waits `Retry-After` (capped at [kRateLimitMaxWait];
// [kRateLimitDefaultWait] when missing / invalid) and is resent, at most
// `maxAttempts` sends in total.

import 'dart:async';

import 'package:beautica_mobile/core/media/upload/upload_failure.dart';

/// A call answered 429 is sent at most this many times in total.
const int kRateLimitMaxAttempts = 3;

/// Longest wait honoured from a `Retry-After`.
const Duration kRateLimitMaxWait = Duration(seconds: 60);

/// Wait when `Retry-After` is missing / unparsable / not positive (one token
/// of the per-user upload bucket).
const Duration kRateLimitDefaultWait = Duration(seconds: 20);

/// The wait for a 429 carrying [retryAfterSeconds]: capped at
/// [kRateLimitMaxWait], else [kRateLimitDefaultWait].
Duration rateLimitWaitSeconds(int? retryAfterSeconds) {
  final int? s = retryAfterSeconds;
  if (s == null || s <= 0) return kRateLimitDefaultWait;
  final Duration d = Duration(seconds: s);
  return d > kRateLimitMaxWait ? kRateLimitMaxWait : d;
}

/// The wait for [failure].
Duration rateLimitWait(UploadRateLimitedFailure failure) =>
    rateLimitWaitSeconds(failure.retryAfterSeconds);

/// The sleep behind a 429 wait: completes after `d`, or as soon as
/// `cancelled` completes.
typedef RateLimitSleep =
    Future<void> Function(Duration d, Future<void> cancelled);

/// Default [RateLimitSleep]: a real [Timer] that is CANCELLED when the wait is
/// ended, so no up-to-60 s timer lingers after logout / dispose.
Future<void> cancellableRateLimitSleep(Duration d, Future<void> cancelled) {
  final Completer<void> done = Completer<void>();
  final Timer timer = Timer(d, () {
    if (!done.isCompleted) done.complete();
  });
  unawaited(
    cancelled.then((_) {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    }),
  );
  return done.future;
}

/// Runs [send] up to [maxAttempts] times while it reports a 429.
///
/// * [retryAfterOf] maps a result to the 429's wait (`null` = not a 429, the
///   result is final).
/// * [send] gets `holdOnRateLimit` = true on every attempt but the last, so
///   the caller can keep its pending state while it waits.
/// * [wait] sleeps (ended early by logout / dispose).
/// * [alive] false after the wait → [onCancelled] is returned.
Future<T> retryOnRateLimit<T>({
  required int maxAttempts,
  required Future<T> Function(bool holdOnRateLimit) send,
  required Duration? Function(T result) retryAfterOf,
  required Future<void> Function(Duration d) wait,
  required bool Function() alive,
  required Future<T> Function() onCancelled,
}) async {
  var attempt = 1;
  while (true) {
    final bool lastAttempt = attempt >= maxAttempts;
    final T r = await send(!lastAttempt);
    final Duration? d = retryAfterOf(r);
    if (lastAttempt || d == null) return r;
    if (alive()) await wait(d);
    if (!alive()) return onCancelled();
    attempt++;
  }
}
