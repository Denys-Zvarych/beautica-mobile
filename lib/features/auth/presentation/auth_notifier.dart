// Phase 2.4 — Real AuthNotifier replacing the Phase 2.2 stub.
//
// Owns the sealed [AuthSession] state for the entire app lifecycle. Kept alive
// because the auth interceptor, router guard, and all feature screens need it.
//
// Cold-start flow (build()):
//   build() is async and stays in AsyncLoading until the session is known:
//   1. Read refresh token from SecureStorage (~1–5 ms).
//      If absent → return Unauthenticated immediately (no network call).
//   2. If present → call repo.refresh() then repo.me() (~200–2000 ms).
//      - Success → state briefly set to Authenticated(sentinel) so AuthInterceptor
//        can inject the Bearer header on /users/me, then return Authenticated(user).
//      - Failure → wipe storage, return Unauthenticated.
//   While build() is in-flight, Riverpod emits AsyncLoading — the go_router
//   auth guard parks the user on /splash until the session resolves (no /login flash).
//
// Action methods (login, register, logout) follow the AsyncNotifier pattern:
//   - Set state to AsyncLoading before the async work.
//   - Use AsyncValue.guard() so any Failure is captured in AsyncError — the
//     screen's .when(error:) handler surfaces it to the user.
//
// Security invariants (mobile-security MS-1 / MS-2 / HIGH-1):
//   - Only the refresh token is written to SecureStorage.
//   - The access token lives exclusively in the [Authenticated] state in memory.
//   - Never pass the access token to writeRefreshToken — they are different keys.
//   - HttpAuthRepository.refresh() sends X-No-Retry: true so RefreshInterceptor
//     cannot intercept a failed cold-start refresh and loop (HIGH-1 fix).
//   - After repo.refresh() succeeds, state is immediately set to Authenticated
//     (sentinel user) so AuthInterceptor injects the Bearer token into the
//     subsequent repo.me() call — preventing a RefreshInterceptor loop on me().

import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/errors/auth_rejection.dart';
import '../../../core/errors/failures.dart';
import '../../../core/media/beautica_image.dart';
import '../../../core/media/pick/media_pick_service.dart';
import '../../../core/media/portfolio/photo_upload_progress.dart';
import '../../../core/network/refresh_and_store.dart';
import '../../../core/network/token_refresh_lock.dart';
import '../../../core/push/push_session_hooks.dart';
import '../../../core/security/screen_protection.dart';
import '../../../core/state/settled_value.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/storage/secure_storage.dart';
import '../../../core/storage/secure_storage_provider.dart';
import '../../../shared/util/e164_ua_phone.dart';
import '../../../shared/util/mask_email.dart';
// Deliberate, narrow exception to "auth never imports another feature"
// (mobile-security HIGH, 2026-07-19): the day-timeline cache's bounded
// `keepAlive()` pool cannot be reached by the ordinary `ref.watch(authProvider)`
// cascade every OTHER per-user cache uses to self-clear — see
// `bookings_day_notifier.dart`'s file header ("Session-boundary PII") for the
// full defence-in-depth reasoning. This is a plain method call, not
// `ref.invalidate(...)`, and `dayKeepAliveLruProvider` does not watch
// `authProvider` back, so it cannot reopen the CircularDependencyError the
// NOTE further down in [logout] warns about.
import '../../booking/application/bookings_day_notifier.dart';
import '../../booking/application/bookings_week_notifier.dart';
import '../../booking/application/time_blocks_week_notifier.dart';
import '../../booking/application/master_bookings_view_mode.dart';
// Deliberate, narrow exception to "auth never imports another feature"
// (phase 347 audit, security LOW) — same shape as the two above:
// `settlementSearchCacheProvider` is a `keepAlive` cache of typed search terms
// that watches nothing (so it cannot self-clear via the auth cascade, and
// cannot watch `authProvider` back). A plain `clear()` call in [logout].
import '../../location/state/location_providers.dart';
// Deliberate, narrow exception to "auth never imports another feature"
// (mobile-perf HIGH + mobile-security MEDIUM, 2026-09-26) — same shape as the
// `settlementSearchCacheProvider` import above: `searchSuggestionCacheProvider`
// is a `keepAlive` cache of typed search terms + chosen place that watches
// nothing (so it cannot self-clear via the auth cascade, and cannot watch
// `authProvider` back). A plain `clear()` call in [logout]. Imported from its
// own small file (NOT `search_suggestions_provider.dart`, which transitively
// imports THIS file via `search_filters_controller.dart` — a genuine import
// cycle; see that file's header) so this stays a one-way dependency, same as
// `location_providers.dart` above.
import '../../discovery/data/search_suggestion_cache_provider.dart';
// Deliberate, narrow exception to "auth never imports another feature"
// (mobile-perf P2-1, 2026-09-07) — same shape as the `bookings_day_notifier
// .dart` import above: `weeklyScheduleProvider`/`effectiveScheduleProvider`
// are `ScheduleScope`-keyed `keepAlive` caches that do NOT watch
// `authProvider` (traced through `scheduleRepositoryProvider` →
// `masterApiProvider` → `dioProvider` — none of which watch it either), so
// they cannot self-clear via the ordinary cascade. These are plain method/
// function calls, not a `ref.watch`, and neither watches `authProvider`
// back, so this cannot reopen the CircularDependencyError the NOTE further
// down in [logout] warns about.
import '../../schedule/presentation/effective_schedule_notifier.dart';
import '../../schedule/presentation/overrides_notifier.dart';
import '../../schedule/presentation/overrides_revision_provider.dart';
import '../../salon/application/salon_service_catalog_notifier.dart';
import '../../schedule/presentation/salon_effective_schedule_notifier.dart';
import '../../schedule/presentation/salon_schedule_keep_alive_lru.dart';
import '../../schedule/presentation/weekly_schedule_notifier.dart';
import '../data/auth_repository.dart';
import '../data/auth_repository_provider.dart';
import '../data/social_sign_in_service.dart';
import '../domain/auth_session.dart';
import '../domain/auth_tokens.dart';
import '../domain/linked_identity.dart';
import '../domain/register_result.dart';
import '../domain/social_provider.dart';
import '../domain/social_sign_in_result.dart';
import '../domain/step_up.dart';
import '../domain/user.dart';
import '../domain/user_role.dart';
import '../state/register_draft_notifier.dart';
import 'social_flow_provider.dart';
import 'social_providers_provider.dart';

part 'auth_notifier.g.dart';

/// M688 (D2) — what a link-mode sign-in ended as.
enum SocialLinkOutcome {
  /// Signed in and the provider is connected.
  linked,

  /// Signed in with the password alone; the provider is not connected.
  signedInNotLinked,

  /// Signed in; the provider account belongs to another profile.
  signedInProviderInUse,
}

/// M688 (D2) — bound on the identities check after a fallback sign-in.
const Duration kFallbackIdentitiesTimeout = Duration(seconds: 3);

/// The ONE selector every provider that only cares about WHO is signed in
/// passes to `authProvider.select(...)`.
///
/// Returns the authenticated user's id, or `null` for every non-authenticated
/// shape (`Unauthenticated`, and the cold-start `AsyncLoading` whose `.value`
/// is still `null`).
///
/// WHY IT EXISTS (mobile-perf MEDIUM/LOW sweep, 2026-08-31 → 2026-09-01):
/// [AuthNotifier.setAccessToken] is called by `refresh_interceptor.dart` on
/// EVERY silent token refresh and emits a brand-new
/// `AsyncData(Authenticated(...))` carrying the SAME user with a new
/// `accessToken`. A bare `ref.watch(authProvider)` cannot tell that refresh
/// apart from a logout, so every such provider re-ran (refetching its
/// endpoint, or — for the keepAlive state holders — WIPING state the user was
/// mid-flow with). Narrowing to the user id makes the subscription say what it
/// actually means: "rebuild when the signed-in IDENTITY changes".
///
/// PROMOTED, not copied (REUSE-FIRST): the switch below was hand-copied into
/// `master_profile_notifier.dart` and `client_edit_profile_notifier.dart`
/// first, and five more sites needed the identical narrowing. Seven hand-made
/// copies of one `switch` is the drift pattern this repo has been bitten by
/// before, so there is exactly one definition and every site watches through
/// it. `.select` compares the RESULT (`String?`), never the closure identity,
/// so sharing a top-level function is behaviourally identical to inlining it.
///
/// Callers that ALSO need the role, the token, or the whole session must NOT
/// use this — they either watch `authProvider` un-narrowed or write their own
/// `.select` for the field they actually read.
String? authUserIdOrNull(AsyncValue<AuthSession> session) =>
    switch (session.value) {
      Authenticated(:final User user) => user.id,
      Unauthenticated() || null => null,
    };

/// M677 (D2) — whether the signed-in account has a password. `true` when no
/// session is settled (never offer «Створити пароль» on a guess). `.select`
/// compares the `bool`, so a token refresh never rebuilds the caller.
bool authHasPassword(AsyncValue<AuthSession> session) =>
    switch (session.value) {
      Authenticated(:final User user) => user.hasPassword,
      Unauthenticated() || null => true,
    };

/// The selector for a call site that only cares WHAT ROLE is signed in — not
/// the identity, not the token, not the rest of [AuthSession].
///
/// Returns the authenticated user's [UserRole], or `null` for every
/// non-authenticated shape (`Unauthenticated`, and the cold-start
/// `AsyncLoading` whose `.value` is still `null`).
///
/// WHY IT EXISTS (mobile-perf finding, 2026-09-06,
/// `master_schedule_screen.dart` build()): a bare `ref.watch(authProvider)`
/// there was measured (isolated `ProviderContainer` probe, same methodology
/// as [authUserIdOrNull]'s 2026-08-31 sweep) to renotify on every
/// `AuthNotifier.setAccessToken` call — i.e. every silent token refresh —
/// because `Authenticated`'s `@freezed` equality includes `accessToken`
/// (`auth_session.dart`), so a same-user, new-token `AsyncData` compares
/// unequal. That is a real rebuild of the whole calendar screen for the
/// screen's entire session lifetime, on top of its own rebuild triggers. The
/// role, unlike the token, is stable across a refresh (same user, same
/// role), so narrowing the watch to it via `.select` absorbs the churn the
/// same way [authUserIdOrNull] does for identity-only call sites.
///
/// Callers that ALSO need the id, the token, or the whole session must NOT
/// use this — they either watch `authProvider` un-narrowed or write their own
/// `.select` for the field they actually read.
UserRole? authUserRoleOrNull(AsyncValue<AuthSession> session) =>
    switch (session.value) {
      Authenticated(:final User user) => user.role,
      Unauthenticated() || null => null,
    };

/// The selector for a call site that only cares WHICH SALON the signed-in
/// user is bound to (`User.salonId` — meaningful for a SALON_ADMIN /
/// SALON_MASTER only; callers gate on the role first). The LENIENT
/// counterpart of [authUserSalonIdSettledOrNull]: a seamless refresh keeps
/// the previous value instead of reading `null`, so a UI affordance paired
/// with [authUserRoleOrNull] does not flicker off (and tear down what it
/// keeps alive) on every token refresh. Write gates use the settled variant.
String? authUserSalonIdOrNull(AsyncValue<AuthSession> session) =>
    switch (session.value) {
      Authenticated(:final User user) => user.salonId,
      Unauthenticated() || null => null,
    };

/// The STRICT counterpart to [authUserRoleOrNull], for a call site that must
/// treat anything short of a settled, authenticated session as "no role" —
/// a write-gate, not a nav-target pick.
///
/// Returns the authenticated user's [UserRole] only when [session] is
/// currently a settled `AsyncData<AuthSession>` carrying [Authenticated] —
/// the same concrete-subtype gate used by
/// `salon_home_resolver_screen.dart`, `app_router.dart`, and
/// `auth_redirect.dart`'s `resolvedAuth` (never [AsyncValue.value]'s lenient
/// unwrap) AND is not itself in flight. Returns `null` for every other shape:
/// `Unauthenticated`, `AsyncLoading` — including one carrying a
/// `copyWithPrevious`-attached stale `Authenticated` value — and `AsyncError`
/// (ditto).
///
/// THE SUBTYPE CHECK ALONE IS NOT ENOUGH, which is why `!session.isLoading`
/// rides with it (mobile-security MEDIUM, 2026-09-15). A SEAMLESS refresh —
/// `ref.invalidate(authProvider)` / `ref.refresh(authProvider)` from an
/// already-settled session — never materialises an `AsyncLoading` for a
/// subscriber to observe. The element computes `seamless: !ref.isReload`
/// (`riverpod-3.2.1/.../element.dart:50`, fed by `isReload:
/// _didChangeDependency` at `:572`) and hands it to
/// `AsyncLoading.copyWithPrevious(previous, isRefresh: true)`, whose `data`
/// arm returns `AsyncData._(previousValue!, loading: _loading)`
/// (`riverpod-3.2.1/.../async_value.dart:789-796`) — a genuine
/// `AsyncData<AuthSession>` still carrying the STALE `Authenticated`, with
/// `isRefreshing == true`. So `copyWithPrevious`-attached staleness reaches
/// this selector as `AsyncData`, not only as `AsyncLoading`/`AsyncError`, and
/// a gate that stopped at the subtype would keep granting write affordances
/// for the whole re-fetch window. Pinned by
/// `test/features/booking/application/bookings_capability_test.dart` group 2,
/// which asserts the shape (`isA<AsyncData>` + `isRefreshing` + a non-null
/// carried `Authenticated`) before asserting the gate closes.
///
/// WHY THIS MUST NOT COLLAPSE INTO [authUserRoleOrNull] (mobile-security
/// MEDIUM, phase 309–311 track, 2026-09-06): Riverpod 3 auto-applies
/// `copyWithPrevious` to every `Notifier`/`AsyncNotifier` state transition
/// (`riverpod-3.2.1/.../element.dart:66`), so a stale
/// `AsyncData(Authenticated(...))` can ride along attached to a LATER
/// `AsyncLoading` / `AsyncError` — e.g. mid token-refresh, mid-logout, or a
/// failed re-fetch — and `.value` (what [authUserRoleOrNull] reads) still
/// happily returns it. That leniency is exactly right for a NAV-TARGET read
/// like `master_schedule_screen.dart`'s `profileRoute`, where worst case a
/// fallback route is one frame stale — but it is wrong for
/// `schedule_capability.dart`'s `scheduleEditable`, the WRITE-GATE for
/// schedule mutation: resolving an edit affordance from a session that is no
/// longer definitely authenticated is exactly the hazard a write gate exists
/// to close. Use THIS selector for any gate that must fail closed
/// (read-only / no-op) the instant the session is not a settled
/// [Authenticated] `AsyncData`; use [authUserRoleOrNull] for anything that
/// only picks a display/navigation target and can tolerate a one-frame-stale
/// read. Do not "simplify" the two into one — that is the bug this selector
/// exists to prevent.
UserRole? authUserRoleSettledOrNull(AsyncValue<AuthSession> session) {
  // `!session.isLoading` is NOT redundant with the subtype check: a seamless
  // refresh yields an `AsyncData` that is still in flight — see the doc above.
  final AuthSession? settled =
      session is AsyncData<AuthSession> && !session.isLoading
      ? session.value
      : null;
  return settled is Authenticated ? settled.user.role : null;
}

/// The STRICT, `User.salonId`-reading counterpart to [authUserRoleSettledOrNull]
/// — for [scheduleEditable]'s (`schedule_capability.dart`) SALON_ADMIN arm
/// (phase 312, D8): "does the caller manage THIS scope's salon".
///
/// Returns `null` for every session shape that is not a settled, authenticated
/// [AsyncData] — same concrete-subtype-AND-`!isLoading` gate as
/// [authUserRoleSettledOrNull], for the same write-gate reason (never the
/// lenient [AsyncValue.value] unwrap, which can still return a
/// `copyWithPrevious`-attached STALE salonId mid token-refresh / mid-logout /
/// a failed re-fetch — nor the subtype check alone, which a seamless refresh
/// walks straight through; see [authUserRoleSettledOrNull]'s doc). A non-admin
/// authenticated
/// user (whose `User.salonId` is meaningless) also reads `null` here — callers
/// must gate on the role themselves before trusting this value, exactly like
/// `app_router.dart`'s `salonManageGuard` admin arm does with the un-narrowed
/// `session.user.salonId` read it mirrors.
String? authUserSalonIdSettledOrNull(AsyncValue<AuthSession> session) {
  // Same two-part gate as [authUserRoleSettledOrNull] — see its doc for why
  // the `AsyncData` subtype check alone admits an in-flight seamless refresh.
  final AuthSession? settled =
      session is AsyncData<AuthSession> && !session.isLoading
      ? session.value
      : null;
  return settled is Authenticated ? settled.user.salonId : null;
}

/// Overall bound on the best-effort server `POST /auth/logout` — the local
/// wipe must never wait out the Dio connect/receive timeouts on a bad network.
const Duration kServerLogoutTimeout = Duration(seconds: 5);

/// Manages the user's authentication session for the Beautica app lifetime.
///
/// Exposes [AsyncValue<AuthSession>] so that all consumers — interceptors,
/// router guards, and screens — can distinguish between the initial loading
/// state (cold start) and the settled [Authenticated] / [Unauthenticated]
/// states.
///
/// Generated provider name: `authProvider` (Riverpod 3.x strips "Notifier").
@Riverpod(keepAlive: true)
class AuthNotifier extends _$AuthNotifier {
  // HIGH-1 sentinel token (mobile-security 2026-05-24):
  //
  // Riverpod 3's AsyncNotifier completes `provider.future` on the FIRST
  // `state = AsyncData(...)` assignment (or the `build()` return value,
  // whichever comes first). A mid-build `state =` assignment therefore
  // hijacks `provider.future` and causes it to resolve with the sentinel
  // user rather than the real user — breaking `await authProvider.future`
  // in tests and router guards.
  //
  // To preserve the HIGH-1 invariant (Bearer token present on /users/me so
  // RefreshInterceptor cannot issue a second refresh) WITHOUT a mid-build
  // state mutation, we use this plain Dart field. [AuthInterceptor] checks
  // [coldStartAccessToken] when [authProvider.value] is still loading. The
  // field is cleared to null once [build()] returns (either success or
  // failure), at which point the settled state carries the real access token.
  //
  // This field is intentionally NOT part of the Riverpod state graph — it is
  // a lightweight synchronisation primitive purely for the interceptor.
  String? coldStartAccessToken;

  // Last-known access token for the *settled* authenticated session.
  //
  // Unlike [coldStartAccessToken] (a transient sentinel cleared the moment the
  // Authenticated state settles), this field persists for the whole lifetime of
  // the authenticated session and is only cleared on logout / when the session
  // goes Unauthenticated. It exists to harden token resolution in
  // [AuthInterceptor] against the brief window where a watcher of [authProvider]
  // is mid-rebuild (e.g. the delete flow invalidates [masterProfileProvider],
  // which [serviceRepositoryProvider] watches) and `_ref.read(authProvider)` is
  // momentarily not in the `AsyncData(Authenticated)` state. In that window an
  // in-flight request must still carry the last good Bearer token rather than
  // be sent tokenless (which the backend correctly answers with a false 401).
  String? _lastKnownAccessToken;

  // Synchronous "logout in flight" signal (mobile-security MEDIUM-1, Phase 287
  // audit cycle 1, 2026-09-02).
  //
  // `logout()` wipes secure storage (the unconditional `deleteAll()` call)
  // several `await`s BEFORE it flips [state] to `Unauthenticated` — the
  // ordering is deliberate (see `logout()`'s own doc comment) and is not
  // being changed here. Across that multi-frame gap, `ref.read(authProvider)`
  // still resolves to the outgoing `Authenticated` session, so a caller that
  // only checks `session is Authenticated` (e.g. `SalonShellScreen
  // ._writeLastSalon`) can re-populate a just-wiped secure-storage slot with
  // the outgoing user's data. This plain Dart field — same pattern as
  // [coldStartAccessToken] above — lets such a caller detect the in-flight
  // wipe synchronously and skip the write, without reordering `logout()`.
  //
  // Lifecycle: set `true` as the very first statement of `logout()`, before
  // the server call and before the wipe. It stays `true` across a
  // *successful* logout (state settles to `Unauthenticated`, so
  // `is! Authenticated` guards already cover callers from then on) and is
  // reset `false` the next time this SAME notifier instance re-settles to a
  // fresh `Authenticated` session — [login], [register]'s auto-login branch,
  // [verifyEmail], and [acceptInvite] — because `@Riverpod(keepAlive: true)`
  // means the instance is NOT rebuilt between an in-session logout and the
  // next login;
  // without this reset the flag would wedge `_writeLastSalon` off for the
  // rest of the app's process lifetime after the FIRST logout. It is also
  // reset `false` in `logout()`'s own `finally` when the method exits WITHOUT
  // reaching the final state flip (an exception propagated from one of the
  // uncaught cleanup calls) — a failed logout that leaves the session alive
  // must not permanently disable salon-recording either.
  bool _logoutInFlight = false;

  /// Whether an in-flight [logout] call has started (or completed) wiping
  /// secure storage for the current session. See [_logoutInFlight]'s doc
  /// comment for the full race this guards against.
  ///
  /// `ref.read`-only by design — never `watch`/`listen` from a state-holder
  /// notifier or widget; this is a point-in-time synchronous check, not a
  /// reactive signal.
  bool get logoutInFlight => _logoutInFlight;

  /// Bumped by every wipe of the stored tokens and every new session's token
  /// write, so a refresh that started before it stays stale even after a new
  /// sign-in cleared [_logoutInFlight].
  int _sessionEpoch = 0;

  /// The `canStore` of one refresh: call it ONCE when the refresh starts (it
  /// captures the current session), then ask the returned function.
  bool Function() storeGuard() {
    final int epoch = _sessionEpoch;
    return () => !_logoutInFlight && _sessionEpoch == epoch;
  }

  /// The best-available access token for an authenticated user, used by
  /// [AuthInterceptor] as a fallback when [authProvider] is not currently
  /// resolvable to an [Authenticated] [AsyncData] state.
  ///
  /// Resolution order:
  ///   1. the token on the settled [Authenticated] session ([state.value]);
  ///   2. the cold-start sentinel ([coldStartAccessToken]);
  ///   3. the last-known token from the current authenticated session
  ///      ([_lastKnownAccessToken]).
  ///
  /// Returns `null` only when there is genuinely no authenticated session
  /// (cold start with no stored token, or after logout).
  String? get lastKnownAccessToken {
    // `state.value` returns the data when in AsyncData, null while loading /
    // errored — exactly the "momentarily unresolved" window we fall back for.
    final settled = state.value;
    if (settled is Authenticated) return settled.accessToken;
    return coldStartAccessToken ?? _lastKnownAccessToken;
  }

  // ---------------------------------------------------------------------------
  // JWT exp pre-check (MEDIUM-4, mobile-security 2026-05-27)
  // ---------------------------------------------------------------------------

  /// Returns `true` when [jwt]'s `exp` claim is in the past (or within a
  /// 30-second grace window). Used to short-circuit the cold-start network
  /// refresh when the stored refresh token is already known to be expired.
  ///
  /// Signature is NOT verified — this is a UX optimisation only. The server
  /// remains the authoritative arbiter; if clock-skew is extreme or the token
  /// was revoked server-side, the server 401 still handles it correctly.
  ///
  /// Returns `false` (fail-open) on any decode error so the server can decide.
  bool _isTokenExpired(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return false;
      // Normalise the URL-safe base64 segment (no padding) before decoding.
      final normalised = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalised));
      final payload = jsonDecode(decoded) as Map<String, dynamic>;
      final exp = payload['exp'];
      if (exp is! int) return false;
      // Apply a 30-second grace window to account for minor clock skew.
      const kGraceSeconds = 30;
      final nowSeconds =
          ref.read(clockProvider)().millisecondsSinceEpoch ~/ 1000;
      return exp < nowSeconds + kGraceSeconds;
    } catch (_) {
      // Fail-open — let the server decide if we cannot decode the token.
      return false;
    }
  }

  @override
  Future<AuthSession> build() async {
    // Cold-start session restore — Riverpod emits AsyncLoading while this
    // Future is in-flight, parking the router on /splash (auth_redirect.dart
    // isLoading guard) until we know definitively whether the user is
    // authenticated or not.
    //
    // The restore has two phases:
    //   Phase 1 (fast, ~1–5 ms): read the refresh token from SecureStorage.
    //     If absent → return Unauthenticated immediately (no network call).
    //   Phase 2 (network, ~200–2000 ms): exchange the stored token for a new
    //     token pair (repo.refresh) and load the user profile (repo.me).
    //     On success → return Authenticated.
    //     On a credential REJECTION (401/403, or /auth/refresh rejecting the
    //     token) → wipe storage, return Unauthenticated. On any other failure
    //     → keep storage (the next cold start retries), return
    //     Unauthenticated.
    //
    // HIGH-1: before calling repo.me(), write the fresh access token to
    // [coldStartAccessToken] so AuthInterceptor injects it as the Bearer
    // header. This prevents a 401 on /users/me that would trigger a redundant
    // second refresh via RefreshInterceptor. The field is cleared on return
    // because the settled Authenticated state carries the real access token.
    //
    // Why the old "F4 synchronous return" was wrong: Future.value() completes
    // in the same microtask as the observer's first subscription, giving Riverpod
    // zero time to emit AsyncLoading. The auth_redirect isLoading guard was
    // architecturally correct but unreachable. This async build() restores it.
    final storage = ref.read(secureStorageProvider);
    final rt = await storage.readRefreshToken();

    if (rt == null) {
      if (kDebugMode) {
        log(
          'Cold start: no refresh token — unauthenticated',
          name: 'auth',
          level: 800,
        );
      }
      // Phase 758 - no token, yet photos may be left (a killed purge, a reset
      // secure store, a token never saved). Nothing is browsable signed out
      // (`auth_redirect`), so the whole cache goes. Not awaited.
      unawaited(_purgeSessionMedia());
      return const AuthSession.unauthenticated();
    }

    // MEDIUM-4 (mobile-security 2026-05-27): exp pre-check.
    // Skip the refresh network call when the stored refresh token is already
    // known to be expired — saves a full DNS + TLS + server round-trip.
    // The server remains the authoritative arbiter; this is a UX optimisation.
    if (_isTokenExpired(rt)) {
      if (kDebugMode) {
        log(
          'Cold start: refresh token expired — skip network call',
          name: 'auth',
          level: 800,
        );
      }
      _sessionEpoch++;
      await storage.deleteAll(); // clean up stale token
      _dropSocialSignInState();
      _revokePushLocally();
      _wipeMediaScratch();
      // Phase 758 - not awaited: the splash must not wait for the disk.
      unawaited(_purgeSessionMedia());
      return const AuthSession.unauthenticated();
    }

    // Which call failed decides what counts as a rejection: only the refresh
    // endpoint may reject with a 400 (a malformed token) — see
    // [isAuthRejection].
    bool inRefresh = true;
    final bool Function() canStore = storeGuard();
    try {
      final repo = ref.read(authRepositoryProvider);

      // HIGH-1 (mobile-security 2026-05-24): repo.refresh() sends
      // X-No-Retry: true so RefreshInterceptor cannot re-intercept a 401
      // from /auth/refresh and loop with the already-expired token.
      // M688 (D9) — under the shared lock: stored and adopted before any
      // waiter resumes.
      //
      // HIGH-1: the fresh access token goes to the sentinel field so
      // AuthInterceptor can inject the Bearer header on the subsequent
      // repo.me() call while authProvider is still in AsyncLoading, and is
      // kept for the whole session (see [lastKnownAccessToken]).
      void adopt(String access) {
        coldStartAccessToken = access;
        _lastKnownAccessToken = access;
      }

      final tokens = await refreshAndStore(
        lock: ref.read(tokenRefreshLockProvider),
        storage: storage,
        send: repo.refresh,
        adopt: adopt,
        canStore: canStore,
      );
      inRefresh = false;
      // A joined refresh ran someone else's `adopt`.
      adopt(tokens.accessToken);

      final user = await repo.me();

      if (kDebugMode) {
        log(
          'Cold start: session restored for ${user.id}',
          name: 'auth',
          level: 800,
        );
      }

      return AuthSession.authenticated(
        user: user,
        accessToken: tokens.accessToken,
      );
    } catch (e, st) {
      // Catch-all — must not surface as AsyncError; the router handles
      // Unauthenticated states but has no handler for AsyncError on startup.
      //
      // Audit (2026-09-24, security LOW): storage is wiped ONLY when the
      // server REJECTED the credentials (401/403, or the refresh endpoint
      // rejecting the token). A 200 the client could not parse, a 5xx, no
      // network or any non-Failure error says nothing about the credentials:
      // the stored refresh token — already the ROTATED one when the failure
      // came from `repo.me()` — is KEPT, so the next cold start retries and
      // restores the session instead of logging the user out for good. The
      // in-memory state is still Unauthenticated (there is no user to route
      // with), which lands on the login screen; signing in there simply
      // replaces the kept token.
      final bool rejected = isAuthRejection(e, includeValidation: inRefresh);
      if (kDebugMode) {
        log(
          rejected
              ? 'Cold start: credentials rejected — clearing storage'
              : 'Cold start failed without a credential rejection — keeping '
                    'the stored session for the next attempt',
          name: 'auth',
          level: 1000,
          error:
              '${e.runtimeType}${e is ServerFailure ? " (status: ${e.statusCode})" : ""}',
          stackTrace: st,
        );
      }
      // A stale guard: the store now belongs to a later session.
      if (rejected && canStore()) {
        _sessionEpoch++;
        await storage.deleteAll();
        _dropSocialSignInState();
        _revokePushLocally();
        _wipeMediaScratch();
        unawaited(_purgeSessionMedia()); // phase 758, as above
      }
      _lastKnownAccessToken = null;
      return const AuthSession.unauthenticated();
    } finally {
      // Clear the sentinel regardless of outcome — the settled state (or the
      // Unauthenticated return) no longer needs it.
      coldStartAccessToken = null;
    }
  }

  /// Authenticates the user with [identifier] and [password].
  ///
  /// M515 (AUTH-08 / AUTH-46) — [identifier] is an email or a phone already
  /// normalised to `+380…` by the login screen's classifier.
  ///
  /// On success, state becomes [AsyncData<Authenticated>] with the user profile
  /// and a fresh access token. On failure, state becomes [AsyncError] with the
  /// typed [Failure] — the calling screen's `.when(error:)` handler displays it.
  ///
  /// HIGH-1 pattern: while [AsyncValue.guard] holds state in [AsyncLoading],
  /// the access token is written to [coldStartAccessToken] so [AuthInterceptor]
  /// can inject the Bearer header on the [repo.me] call that follows. The
  /// sentinel is cleared unconditionally via try/finally so a failed [repo.me]
  /// does not leave a stale token in memory. This guarantees [firstName] and
  /// [lastName] are populated in the settled [Authenticated] session — callers
  /// such as the home screen and master-profile header see the real name.
  Future<void> login(String identifier, String password) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _loginSession(identifier, password));
  }

  /// The one password-login body: [login] and the M688 (D2) link-mode fallback.
  Future<AuthSession> _loginSession(String identifier, String password) async {
    final repo = ref.read(authRepositoryProvider);
    final storage = ref.read(secureStorageProvider);
    final (_, tokens) = await repo.login(
      identifier: identifier,
      password: password,
    );
    _sessionEpoch++;
    await _purgeKeptSessionMedia();
    await storage.writeRefreshToken(tokens.refreshToken);
    // HIGH-1 pattern: state is AsyncLoading while this guard runs; write the
    // access token to the sentinel so AuthInterceptor injects the Bearer
    // header on repo.me() without triggering RefreshInterceptor.
    coldStartAccessToken = tokens.accessToken;
    _lastKnownAccessToken = tokens.accessToken;
    // mobile-security MEDIUM-1 audit cycle 1 follow-up (2026-09-02): this
    // notifier instance is `keepAlive` and is NOT rebuilt between an
    // in-session logout and the next login, so `_logoutInFlight` (set by
    // [logout]) would otherwise stay wedged `true` forever after the first
    // logout. A fresh Authenticated session starting here means any prior
    // logout is fully behind us.
    _logoutInFlight = false;
    final User fullUser;
    try {
      fullUser = await repo.me();
    } catch (_) {
      coldStartAccessToken = null;
      rethrow;
    }
    if (kDebugMode) {
      log(
        'Login success: user ${fullUser.id} (firstName: ${fullUser.firstName})',
        name: 'auth',
        level: 800,
      );
    }
    // Clear the sentinel AFTER returning the Authenticated value so that
    // AsyncValue.guard sets state = AsyncData(Authenticated) before the next
    // microtask observes coldStartAccessToken == null. Mirrors the fix applied
    // to verifyEmail() (same race window).
    final session = AuthSession.authenticated(
      user: fullUser,
      accessToken: tokens.accessToken,
    );
    coldStartAccessToken = null;
    return session;
  }

  /// Registers a new account with the given [role].
  ///
  /// [role] defaults to [UserRole.independentMaster] for backwards compatibility.
  /// The backend validates eligibility — non-self-registerable roles surface as
  /// a [Failure] that the calling screen displays via snackbar.
  ///
  /// Returns a [RegisterResult] so the caller can branch on whether email
  /// verification is required:
  /// - [VerificationRequired]    — state stays [Unauthenticated]; caller
  ///                                navigates to the OTP screen.
  /// - [AuthenticatedRegisterResult] — refresh token is persisted and state
  ///                                becomes [AsyncData<Authenticated>]; caller
  ///                                may transition straight to the home shell.
  /// - `null` (only when an error occurred) — state becomes [AsyncError] with
  ///   the typed [Failure]; the calling screen's `.when(error:)` handler
  ///   surfaces it via inline field errors / snackbar.
  ///
  /// [termsAccepted] (phase 443) — forwarded to the repository, which sends
  /// the full consent triple when `true` and none of it when `false`.
  ///
  /// M515 (AUTH-41 / AUTH-D11) — pass [registrationTicket] (from
  /// [verifyRegistrationCode]) and no [email] for the phone-first shape: the
  /// backend answers with a session, so this resolves to
  /// [AuthenticatedRegisterResult] and loads the full profile (`GET
  /// /users/me`) before settling, exactly like [login].
  Future<RegisterResult?> register({
    String? email,
    required String password,
    required String firstName,
    required String lastName,
    UserRole role = UserRole.independentMaster,
    String? businessName,
    String? address,
    String? phone,
    bool termsAccepted = false,
    String? registrationTicket,
  }) async {
    state = const AsyncLoading();
    // AsyncValue.guard fixes the [state] for screens that pattern-match on
    // [AsyncValue]; we keep a local handle on the [RegisterResult] so we can
    // return it to the caller (which AsyncValue.guard cannot do).
    RegisterResult? result;
    state = await AsyncValue.guard(() async {
      final outcome = await ref
          .read(authRepositoryProvider)
          .registerIndependentMaster(
            email: email,
            password: password,
            firstName: firstName,
            lastName: lastName,
            role: role,
            businessName: businessName,
            address: address,
            phone: phone,
            termsAccepted: termsAccepted,
            registrationTicket: registrationTicket,
          );
      result = outcome;
      switch (outcome) {
        case AuthenticatedRegisterResult(:final user, :final tokens):
          _sessionEpoch++;
          await _purgeKeptSessionMedia();
          await ref
              .read(secureStorageProvider)
              .writeRefreshToken(tokens.refreshToken);
          if (kDebugMode) {
            log(
              'Registration success (auto-login): user ${user.id}',
              name: 'auth',
              level: 800,
            );
          }
          _lastKnownAccessToken = tokens.accessToken;
          // mobile-security MEDIUM-1 audit cycle 1 follow-up (2026-09-02) —
          // see the identical reset in [login] for why this is needed on
          // every fresh-session establishment, not just [logout]'s own exits.
          _logoutInFlight = false;
          // M515 — the phone-first session: load the full profile (names,
          // phone) like [login] does. HIGH-1 sentinel so AuthInterceptor
          // attaches the Bearer while state is still AsyncLoading. A failed
          // profile load must not undo a created account — fall back to the
          // register envelope's user.
          if (registrationTicket == null) {
            return AuthSession.authenticated(
              user: user,
              accessToken: tokens.accessToken,
            );
          }
          coldStartAccessToken = tokens.accessToken;
          User fullUser;
          try {
            fullUser = await ref.read(authRepositoryProvider).me();
          } on Object catch (e) {
            if (kDebugMode) {
              log(
                'Post-register profile load failed (${e.runtimeType}); '
                'using the register envelope',
                name: 'auth',
                level: 900,
              );
            }
            fullUser = user;
          }
          final session = AuthSession.authenticated(
            user: fullUser,
            accessToken: tokens.accessToken,
          );
          coldStartAccessToken = null;
          return session;
        case VerificationRequired(:final email):
          if (kDebugMode) {
            log(
              // `maskEmail`, never the raw address — the same discipline the
              // eight sibling logs in this file already apply. A debug-mode
              // guard is not a licence to print PII: `flutter run` output is
              // shared in bug reports and screen shares, and this particular
              // line fires on the ONE path where the address is known and the
              // account is not yet verified (mobile-security LOW, 2026-09-20).
              'Registration success (verification-required) for '
              '${maskEmail(email)}',
              name: 'auth',
              level: 800,
            );
          }
          // No session yet — user must verify their email next.
          return const AuthSession.unauthenticated();
      }
    });
    return result;
  }

  // ---------------------------------------------------------------------------
  // Phase 676 — social sign-in (Google)
  // ---------------------------------------------------------------------------

  /// Clears the social flow and the provider's device sign-in state after a
  /// storage wipe that did not go through [_runLogout] (cold-start rejection).
  /// Synchronous and never throws: nothing may stop the wipe's caller.
  void _dropSocialSignInState() {
    try {
      ref.read(socialFlowProvider.notifier).clear();
      _signOutProviderDetached(ref.read(socialSignInServiceProvider));
    } on Object catch (e) {
      if (kDebugMode) {
        log(
          'Social state drop failed (tolerated): ${e.runtimeType}',
          name: 'auth.social',
          level: 900,
        );
      }
    }
  }

  /// Provider `signOut()` on a logout path (D8, ruling P-4): fire-and-forget,
  /// never awaited, every error swallowed — a hung or throwing call can never
  /// delay or break the logout.
  void _signOutProviderDetached(SocialSignInService? service) {
    if (service == null) return;
    try {
      unawaited(
        service.signOut().catchError((Object e) {
          if (kDebugMode) {
            log(
              'Provider signOut failed (ignored): ${e.runtimeType}',
              name: 'auth.social',
              level: 900,
            );
          }
        }),
      );
    } on Object {
      // A synchronous throw is ignored too: nothing may stop the logout.
    }
  }

  /// Establishes a session from a social-auth response: the refresh token is
  /// persisted, the access token rides the HIGH-1 sentinel for `GET /users/me`
  /// and the full profile is loaded before the state settles — the same shape
  /// as [login]. Called inside an `AsyncValue.guard` by every social method.
  Future<AuthSession> _establishSocialSession(
    User user,
    AuthTokens tokens,
  ) async {
    final AuthRepository repo = ref.read(authRepositoryProvider);
    _sessionEpoch++;
    await _purgeKeptSessionMedia();
    await ref
        .read(secureStorageProvider)
        .writeRefreshToken(tokens.refreshToken);
    coldStartAccessToken = tokens.accessToken;
    _lastKnownAccessToken = tokens.accessToken;
    // See the identical reset in [login]: a fresh session ends any prior logout.
    _logoutInFlight = false;
    _socialProfileFromEnvelope = false;
    User fullUser;
    try {
      fullUser = await repo.me();
    } on Object catch (e) {
      // The account / identity link exists already: a failed profile load must
      // not undo it — fall back to the auth envelope's user (as [register]).
      if (kDebugMode) {
        log(
          'Post-social profile load failed (${e.runtimeType}); '
          'using the auth envelope',
          name: 'auth.social',
          level: 900,
        );
      }
      fullUser = user;
      _socialProfileFromEnvelope = true;
    }
    final AuthSession session = AuthSession.authenticated(
      user: fullUser,
      accessToken: tokens.accessToken,
    );
    coldStartAccessToken = null;
    return session;
  }

  /// Adopts the session of a `SIGNED_IN` social outcome (the identity was
  /// already linked): flips [state] to Authenticated and ends the social flow.
  /// Throws nothing: a failure lands in [state] like [login].
  Future<void> adoptSocialSession(User user, AuthTokens tokens) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final AuthSession session = await _establishSocialSession(user, tokens);
      ref.read(socialFlowProvider.notifier).clear();
      return session;
    });
    _scheduleUserRefresh();
  }

  /// Set when [_establishSocialSession] had to use the auth envelope's user.
  bool _socialProfileFromEnvelope = false;

  /// M688 (D3) — a social session built from the auth envelope (`me()` failed;
  /// its `hasPassword` is not authoritative) is re-read once behind the screen.
  /// Failures are tolerated by [refreshUser]; the next cold start corrects them.
  void _scheduleUserRefresh() {
    if (!_socialProfileFromEnvelope) return;
    _socialProfileFromEnvelope = false;
    if (state.value is Authenticated) unawaited(refreshUser());
  }

  /// Completes a Google sign-up (`POST /auth/social/register`) with the phone
  /// proof [registrationTicket]. Mirrors [register]: `AuthenticatedRegisterResult`
  /// on success, `null` when an error landed in [state].
  ///
  /// The social ticket is read from `socialFlowProvider`. When it is gone (the
  /// app was backgrounded, AUTH-123) or the server rejects it
  /// (`SOCIAL_TICKET_INVALID`), the provider's sheet is re-run IN PLACE for a
  /// fresh ticket and the registration retried ONCE: the wizard's draft and
  /// the phone-proof ticket are kept. A cancelled sheet is a silent
  /// [SocialAuthFailure] (see [SocialAuthFailure.isSilent]).
  ///
  /// Returns a [SocialRegisterOutcome] (ruling S-Q1): a re-run that signs in an
  /// existing account is [SocialRegisterSameAccount] ONLY when that account's
  /// phone equals [draftPhone] (both `toE164UaPhone`) AND its role equals
  /// [role]; anything else (a null phone included) is
  /// [SocialRegisterExistingAccount].
  Future<SocialRegisterOutcome?> socialRegister({
    required String registrationTicket,
    required String draftPhone,
    required UserRole role,
    required String firstName,
    required String lastName,
    String? businessName,
    required bool termsAccepted,
  }) async {
    state = const AsyncLoading();
    SocialRegisterOutcome? result;
    state = await AsyncValue.guard(() async {
      final SocialFlow flow = ref.read(socialFlowProvider.notifier);
      final AuthRepository repo = ref.read(authRepositoryProvider);

      // A fresh ticket via the provider's sheet. `null` ticket + a SIGNED_IN
      // answer means the identity got linked meanwhile: that session wins.
      Future<(String?, (User, AuthTokens)?)> rerun() async {
        final SocialAttempt attempt = await flow.exchange(
          provider: ref.read(socialFlowProvider).provider,
        );
        switch (attempt) {
          case SocialAttemptResult(result: final SocialSignInResult outcome):
            switch (outcome) {
              case SocialSignupRequired(:final String ticket) && final fresh:
                flow.replaceTicket(fresh);
                return (ticket, null);
              case SocialSignedIn(:final User user, :final AuthTokens tokens):
                return (null, (user, tokens));
              case SocialAccountExists(:final String maskedEmail) &&
                  final exists:
                // D-dev2c: the account now exists — link mode (drops the
                // sign-up draft, keeps the ticket); the screen shows the dialog.
                flow.beginLink(exists);
                throw SocialAuthFailure(
                  code: SocialAuthErrorCode.identityInUse,
                  maskedEmail: maskedEmail,
                );
            }
          case SocialAttemptCancelled():
            throw const SocialAuthFailure(code: SocialAuthErrorCode.cancelled);
          case SocialAttemptError(:final Failure failure):
            throw failure;
          case SocialAttemptBusy():
            throw const SocialAuthFailure(code: SocialAuthErrorCode.failed);
        }
      }

      Future<(User, AuthTokens)> submit(String ticket) => repo.socialRegister(
        socialTicket: ticket,
        registrationTicket: registrationTicket,
        role: role,
        firstName: firstName,
        lastName: lastName,
        businessName: businessName,
        termsAccepted: termsAccepted,
      );

      // At most ONE Google re-run per submit attempt (D-dev2b). A
      // SOCIAL_TICKET_INVALID right after a fresh ticket ends the sign-up.
      (User, AuthTokens)? pair;
      bool viaSignedIn = false;
      bool reran = false;
      String? ticket = flow.liveTicket();
      if (ticket == null) {
        reran = true;
        final (String? fresh, (User, AuthTokens)? signedIn) = await rerun();
        ticket = fresh;
        pair = signedIn;
        viaSignedIn = signedIn != null;
      }
      if (pair == null && ticket != null) {
        try {
          pair = await submit(ticket);
        } on SocialAuthFailure catch (f) {
          if (f.code != SocialAuthErrorCode.ticketInvalid) rethrow;
          if (reran) {
            await flow.abandon();
            rethrow;
          }
          // Expired / used ticket: one in-place re-run, one retry.
          final (String? fresh, (User, AuthTokens)? signedIn) = await rerun();
          pair = signedIn;
          viaSignedIn = signedIn != null;
          if (pair == null && fresh != null) {
            try {
              pair = await submit(fresh);
            } on SocialAuthFailure catch (f2) {
              if (f2.code == SocialAuthErrorCode.ticketInvalid) {
                await flow.abandon();
              }
              rethrow;
            }
          }
        }
      }
      if (pair == null) {
        throw const SocialAuthFailure(code: SocialAuthErrorCode.failed);
      }
      final (User raw, AuthTokens tokens) = pair;
      // M688 (D3) — a social sign-up has no password; a signed-in existing
      // account keeps what the mapper said.
      final User user = viaSignedIn ? raw : raw.copyWith(hasPassword: false);
      final AuthSession session = await _establishSocialSession(user, tokens);
      // The outcome is decided from the `/users/me` user the session carries:
      // the sign-in response has no phone. When `/users/me` failed the session
      // falls back to the response user (null phone), which is never the same
      // account (S-Q1). `result` is set only after the session exists, so a
      // throw above never yields an outcome next to an error auth state.
      final User accountUser = switch (session) {
        Authenticated(:final User user) => user,
        _ => user,
      };
      final String? rawAccountPhone = accountUser.phoneNumber;
      final String? accountPhone = rawAccountPhone == null
          ? null
          : toE164UaPhone(rawAccountPhone);
      final String? draftE164 = toE164UaPhone(draftPhone);
      final bool sameAccount =
          !viaSignedIn ||
          (accountPhone != null &&
              draftE164 != null &&
              accountPhone == draftE164 &&
              accountUser.role == role);
      result = sameAccount
          ? SocialRegisterSameAccount(
              RegisterResult.authenticated(user: accountUser, tokens: tokens),
            )
          : SocialRegisterExistingAccount(accountUser);
      // The ticket is spent. The flow PHASE stays until the wizard finishes
      // (step 3 clears it after the locality save) so the dots do not jump.
      flow.dropTicket();
      return session;
    });
    _scheduleUserRefresh();
    final Object? error = state.error;
    if (error is SocialAuthFailure && error.isSilent) {
      // A dismissed sheet is not an error: settle back to signed-out.
      state = const AsyncData<AuthSession>(AuthSession.unauthenticated());
    }
    return result;
  }

  /// Link-mode login (`POST /auth/social/link-login`): a password login that
  /// connects the provider identity of the ticket in `socialFlowProvider`.
  ///
  /// M688 (D2): a wrong password, `PASSWORD_NOT_SET`, 429, 5xx and a network
  /// error land in [state] and keep the ticket and the link mode. A ticket that
  /// is gone or refused, an identity already linked / in use, or a disabled
  /// provider drops the link mode and runs exactly one plain password login.
  ///
  /// Returns what to tell the user, or `null` when an error landed in [state].
  Future<SocialLinkOutcome?> socialLinkLogin({
    required String identifier,
    required String password,
  }) async {
    state = const AsyncLoading();
    SocialLinkOutcome? outcome;
    state = await AsyncValue.guard(() async {
      final SocialFlow flow = ref.read(socialFlowProvider.notifier);
      final SocialProvider provider = flow.provider;
      final String? ticket = flow.liveTicket();
      SocialAuthErrorCode? refused;
      if (ticket != null) {
        try {
          final (User, AuthTokens) pair = await ref
              .read(authRepositoryProvider)
              .socialLinkLogin(
                socialTicket: ticket,
                identifier: identifier,
                password: password,
              );
          final AuthSession session = await _establishSocialSession(
            pair.$1,
            pair.$2,
          );
          flow.clear();
          outcome = SocialLinkOutcome.linked;
          return session;
        } on SocialAuthFailure catch (f) {
          switch (f.code) {
            case SocialAuthErrorCode.ticketInvalid ||
                SocialAuthErrorCode.identityAlreadyLinked ||
                SocialAuthErrorCode.identityInUse:
              refused = f.code;
            case SocialAuthErrorCode.providerDisabled:
              refused = f.code;
              // D5: the kill-switch flipped — re-read the flags.
              unawaited(ref.read(socialProvidersProvider.notifier).refresh());
            default:
              throw f.withProvider(provider);
          }
        }
      }
      // The ticket is dropped and link mode left BEFORE the plain login.
      unawaited(flow.abandon());
      final AuthSession session = await _loginSession(identifier, password);
      outcome = refused == SocialAuthErrorCode.identityInUse
          ? SocialLinkOutcome.signedInProviderInUse
          : await _fallbackOutcome(provider);
      return session;
    });
    _scheduleUserRefresh();
    return state.hasError ? null : outcome;
  }

  /// D2 — `linked` only when the identities list proves it (a lost response
  /// whose retry answered 409); a failed or slow read says "not linked".
  Future<SocialLinkOutcome> _fallbackOutcome(SocialProvider provider) async {
    try {
      final List<LinkedIdentity> list = await ref
          .read(authRepositoryProvider)
          .identities()
          .timeout(kFallbackIdentitiesTimeout);
      return list.any((LinkedIdentity i) => i.provider == provider)
          ? SocialLinkOutcome.linked
          : SocialLinkOutcome.signedInNotLinked;
    } on Object catch (e) {
      log(
        'identities check failed: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
      return SocialLinkOutcome.signedInNotLinked;
    }
  }

  /// Verifies the user's email address by submitting the 6-digit [otp] code.
  ///
  /// Backend Phase 1.5 contract: a successful verify-email call returns a full
  /// `AuthResponse` (user + accessToken + refreshToken) — the account is
  /// authenticated as a side-effect of verification.
  ///
  /// On success this method mirrors the [login] / [register] success path:
  ///   - persists the rotated refresh token to [SecureStorage];
  ///   - calls [repo.me] to load the full user profile (firstName/lastName are
  ///     absent from [AuthResponse] — only [/users/me] returns them);
  ///   - flips [state] to `AsyncData(Authenticated(fullUser, accessToken))`.
  /// The router redirect (Phase 2.9) detects the Authenticated state and
  /// forwards the user away from `/verification` to the done screen, where
  /// [_resolveDisplayName] surfaces the real first name in the greeting.
  ///
  /// HIGH-1 pattern: before calling [repo.me], the access token is written to
  /// [coldStartAccessToken] so [AuthInterceptor] injects the Bearer header
  /// while the provider state is still [AsyncData(Unauthenticated)] from the
  /// registration phase. Without this, [/users/me] returns 401 and [firstName]
  /// remains null, causing the done screen to fall back to "друже".
  /// The sentinel is cleared unconditionally via try/finally.
  ///
  /// Throws whatever the underlying [AuthRepository.verifyEmail] throws —
  /// the calling screen wraps the call in `try/catch` to render the inline
  /// error message via [VerificationFailure.userMessage].
  Future<void> verifyEmail({required String email, required String otp}) async {
    // LOW fix: set AsyncLoading immediately so the UI disables the submit
    // button for the full POST /verify-email + GET /users/me window, preventing
    // double-submit on slow networks (~400–1200 ms). Mirrors the pattern used
    // by login() and build().
    state = const AsyncLoading();
    try {
      final repo = ref.read(authRepositoryProvider);
      final (_, tokens) = await repo.verifyEmail(email: email, otp: otp);
      // Invite-accept post-success design (2026-09-01), Q4: generalise the
      // tolerant persist to verifyEmail too — a storage write failure here
      // must not turn an already-completed verification into an apparent
      // error. The login hand-off is deliberately NOT extended to this flow
      // (see the design doc) — verifyEmail self-heals via a plain login.
      final persisted = await _persistRefreshTokenTolerant(tokens.refreshToken);
      // HIGH-1 pattern (same as build()): write the access token to the
      // sentinel field so AuthInterceptor can inject the Bearer header on
      // repo.me() while the provider state is still AsyncData(Unauthenticated)
      // from registration. Without this, /users/me returns 401 and firstName
      // stays null — the done screen greeting falls back to "друже".
      coldStartAccessToken = tokens.accessToken;
      _lastKnownAccessToken = tokens.accessToken;
      // mobile-security MEDIUM-1 audit cycle 1 follow-up (2026-09-02) — see
      // the identical reset in [login] for why this is needed on every
      // fresh-session establishment, not just [logout]'s own exits.
      _logoutInFlight = false;
      final User fullUser;
      try {
        fullUser = await repo.me();
      } catch (_) {
        // Failure-path hygiene: the verify succeeded but the profile load
        // failed, so this session never settles to Authenticated. Clear BOTH
        // in-memory token caches so a half-built session leaves no token for
        // the interceptor to replay, then let the outer catch surface the
        // failure as AsyncError (mirrors build()'s failure path). Without this,
        // a real repo.me() failure would leave the UI in a stale state.
        coldStartAccessToken = null;
        _lastKnownAccessToken = null;
        rethrow;
      }
      // CRITICAL: set the Authenticated state BEFORE clearing coldStartAccessToken.
      //
      // The old finally-block order was:
      //   1. coldStartAccessToken = null   ← sentinel wiped
      //   2. state = AsyncData(Authenticated)  ← state settled
      //
      // Between steps 1 and 2 there is a Dart microtask gap. Any Dio request
      // that fires during that gap (e.g. _saveProviderProfile() → PATCH
      // /independent-masters/me) hits AuthInterceptor while authProvider is
      // still AsyncLoading AND coldStartAccessToken is null → no Bearer token
      // injected → backend returns 401 → RefreshInterceptor triggers logout →
      // "Сесія завершилась" shown.
      //
      // Fix: settle the state first, then clear the sentinel. Once state is
      // AsyncData(Authenticated) the interceptor reads the token from the
      // settled Authenticated session; the sentinel is no longer needed.
      state = AsyncData(
        AuthSession.authenticated(
          user: fullUser,
          accessToken: tokens.accessToken,
          refreshTokenPersisted: persisted,
        ),
      );
      coldStartAccessToken = null;
      if (kDebugMode) {
        log(
          'verifyEmail success for ${maskEmail(email)} — profile loaded '
          '(firstName: ${fullUser.firstName})',
          name: 'auth.verification',
          level: 800,
        );
      }
    } catch (e, st) {
      if (kDebugMode) {
        log(
          'verifyEmail failed for ${maskEmail(email)}',
          name: 'auth.verification',
          level: 900,
          error: e,
          stackTrace: st,
        );
      }
      state = AsyncError(e, st);
      rethrow;
    }
  }

  /// M515 (AUTH-41) — sends the registration SMS code to the normalised
  /// [phone]. Does NOT mutate [state] (like [resendCode]); throws the typed
  /// [Failure] (e.g. [PhoneIdentityFailure]) for the caller to render.
  Future<void> sendRegistrationCode({required String phone}) =>
      ref.read(authRepositoryProvider).sendRegistrationCode(phone: phone);

  /// M515 (AUTH-41) — verifies the registration SMS [code] for [phone] and
  /// returns the single-use registration ticket. Does NOT mutate [state].
  ///
  /// Phase 676 — [socialTicket] (the live Google sign-up ticket, read from
  /// `socialFlowProvider` by the caller) lets the server promote it to an
  /// account-exists ticket when the phone already has an account (AUTH-E08).
  Future<String> verifyRegistrationCode({
    required String phone,
    required String code,
    String? socialTicket,
  }) => ref
      .read(authRepositoryProvider)
      .verifyRegistrationCode(
        phone: phone,
        code: code,
        socialTicket: socialTicket,
      );

  /// Re-sends the verification code to [email].
  ///
  /// Does NOT mutate [state] — the resend call only triggers a side-effect
  /// on the backend. Callers wrap the call in `try/catch` so they can render
  /// [ResendThrottledFailure] (429) inline.
  ///
  /// Throws whatever [AuthRepository.resendVerificationCode] throws.
  Future<void> resendCode({required String email}) async {
    try {
      await ref
          .read(authRepositoryProvider)
          .resendVerificationCode(email: email);
      if (kDebugMode) {
        log(
          'resendCode dispatched for ${maskEmail(email)}',
          name: 'auth.verification',
          level: 800,
        );
      }
    } catch (e, st) {
      if (kDebugMode) {
        log(
          'resendCode failed for ${maskEmail(email)}',
          name: 'auth.verification',
          level: 900,
          error: e,
          stackTrace: st,
        );
      }
      rethrow;
    }
  }

  /// Requests a password-reset link for [email] (backend Phase 11.2).
  ///
  /// Does NOT mutate [state] — the request only triggers a backend side-effect
  /// and always resolves generically (anti-enumeration). The calling screen
  /// wraps this in `try/catch` so it can surface a real transport error inline
  /// while still showing the generic confirmation on success.
  ///
  /// Throws whatever [AuthRepository.requestPasswordReset] throws.
  Future<void> requestPasswordReset(String identifier) async {
    try {
      await ref.read(authRepositoryProvider).requestPasswordReset(identifier);
      if (kDebugMode) {
        log('requestPasswordReset dispatched', name: 'auth.reset', level: 800);
      }
    } catch (e, st) {
      if (kDebugMode) {
        log(
          'requestPasswordReset failed',
          name: 'auth.reset',
          level: 900,
          error: e,
          stackTrace: st,
        );
      }
      rethrow;
    }
  }

  /// Requests a password-reset OTP for the AUTHENTICATED caller (backend
  /// Phase A3 — the "change password from settings" entry point).
  ///
  /// Does NOT mutate [state] — the request only triggers a backend
  /// side-effect (emailing an OTP). The calling screen wraps this in
  /// `try/catch` so it can render [ResendThrottledFailure] (429) inline —
  /// unlike [requestPasswordReset], this authenticated entry point DOES
  /// surface the per-account resend cooldown as a 429.
  ///
  /// Throws whatever [AuthRepository.requestChangePasswordOtp] throws.
  Future<void> requestChangePasswordOtp() async {
    try {
      await ref.read(authRepositoryProvider).requestChangePasswordOtp();
      if (kDebugMode) {
        log(
          'requestChangePasswordOtp dispatched',
          name: 'auth.reset',
          level: 800,
        );
      }
    } catch (e, st) {
      if (kDebugMode) {
        log(
          'requestChangePasswordOtp failed',
          name: 'auth.reset',
          level: 900,
          error: e,
          stackTrace: st,
        );
      }
      rethrow;
    }
  }

  /// Verifies the 6-digit [code] emailed to [email] and returns the
  /// single-use reset ticket to submit to [confirmPasswordReset] (backend
  /// Phase A3). Used by BOTH the forgot-password flow (unauthenticated) and
  /// the authenticated settings change-password flow.
  ///
  /// Does NOT mutate [state] — this is a pure request/response call with no
  /// session side-effect (unlike [verifyEmail], which authenticates the
  /// caller as a side-effect). The calling screen wraps this in `try/catch`
  /// so it can render [PasswordResetOtpFailure] (wrong/expired code) inline.
  ///
  /// Throws whatever [AuthRepository.verifyPasswordResetOtp] throws.
  Future<String> verifyPasswordResetOtp({
    required String identifier,
    required String code,
  }) async {
    try {
      final ticket = await ref
          .read(authRepositoryProvider)
          .verifyPasswordResetOtp(identifier: identifier, code: code);
      if (kDebugMode) {
        log('verifyPasswordResetOtp success', name: 'auth.reset', level: 800);
      }
      return ticket;
    } catch (e, st) {
      if (kDebugMode) {
        log(
          'verifyPasswordResetOtp failed',
          name: 'auth.reset',
          level: 900,
          error: e is Failure ? e.runtimeType.toString() : 'non-Failure error',
          stackTrace: st,
        );
      }
      rethrow;
    }
  }

  /// Confirms a password reset with the single-use [resetTicket] (minted by
  /// [verifyPasswordResetOtp]) and [newPassword] (backend Phase 11.3 / A3).
  ///
  /// Does NOT mutate [state] and does NOT auto-login — by design the backend
  /// issues no session on reset and the caller routes the user to the login
  /// screen. The calling screen wraps this in `try/catch` so it can branch on
  /// [ResetTokenInvalidFailure] (render the invalid-link state) vs. a generic
  /// retryable error.
  ///
  /// Throws whatever [AuthRepository.confirmPasswordReset] throws.
  Future<void> confirmPasswordReset({
    required String resetTicket,
    required String newPassword,
  }) async {
    try {
      await ref
          .read(authRepositoryProvider)
          .confirmPasswordReset(
            resetTicket: resetTicket,
            newPassword: newPassword,
          );
      if (kDebugMode) {
        log('confirmPasswordReset success', name: 'auth.reset', level: 800);
      }
    } catch (e, st) {
      if (kDebugMode) {
        log(
          'confirmPasswordReset failed',
          name: 'auth.reset',
          level: 900,
          // Sanitised — never pass the raw exception (its toString may carry
          // the reset ticket / new password from the request body).
          error: e is Failure ? e.runtimeType.toString() : 'non-Failure error',
          stackTrace: st,
        );
      }
      rethrow;
    }
  }

  /// Writes [rt] to secure storage WITHOUT letting a failure become fatal.
  ///
  /// Invite-accept post-success design (2026-09-01), Q2 — THE CRUX: once the
  /// server has answered 2xx, a local storage failure must never read to the
  /// caller as "the operation failed". [AuthSession.accessToken] is
  /// in-memory-only by design; only the refresh token is persisted, so the
  /// one real cost of a failed write is that the session cannot be silently
  /// restored on the next cold start — [build] already handles a missing
  /// refresh token by routing to `/login`. The failure is tolerated, logged,
  /// and surfaced via the returned `bool` (never a thrown exception) so
  /// [AuthSession.refreshTokenPersisted] can carry it as an assertable,
  /// observable field instead of an invisible no-op.
  ///
  /// Scope (LOW, 2026-09-01 audit pass) — why only [verifyEmail] and
  /// [acceptInvite] route through this tolerant path, while [build]
  /// (cold-start restore) and [login] still call
  /// `storage.writeRefreshToken` directly and stay fatal on failure: the
  /// former two are point-of-no-return flows where a single-use,
  /// server-side mutation (the OTP / the invite token) has already been
  /// consumed by the time this runs, so discarding the session over a local
  /// storage failure would strand the user with no way back — there is no
  /// "just retry" available because the token/OTP is already spent. `build`
  /// and `login` are freely retryable — the user can log in again, or the
  /// app can cold-start again — so a failed persist there is a real,
  /// actionable failure that should surface as `AsyncError`, not be
  /// silently tolerated. Do not widen this method's callers without the
  /// same point-of-no-return justification.
  Future<bool> _persistRefreshTokenTolerant(String rt) async {
    _sessionEpoch++;
    await _purgeKeptSessionMedia(); // never throws
    try {
      await ref.read(secureStorageProvider).writeRefreshToken(rt);
      return true;
    } catch (e, st) {
      // Phase 758 - an older kept token must not reopen the previous account.
      try {
        await ref.read(secureStorageProvider).deleteRefreshToken();
      } on Object {
        // best-effort; nothing below the point of no return may throw
      }
      // LOW (2026-09-01 audit pass): this catch stays deliberately
      // unqualified — narrowing it, or rethrowing when `e is Error`, would
      // reintroduce a throw path AFTER the point of no return, which is
      // exactly the bug this method exists to prevent (see the class doc
      // above). Do NOT "fix" this into a rethrow.
      //
      // Instead, make a genuine programming defect LOUD rather than
      // silently downgraded to "storage write tolerated": an `Error` (a
      // real bug — TypeError, StateError, …) is logged at severity 1000
      // with its stack trace, matching this file's other unexpected-
      // exception branches (e.g. [build]'s cold-start catch-all); an
      // ordinary storage/platform exception is logged at 900, matching the
      // rest of this file's tolerated-failure logging. Either branch still
      // returns `bool` and never throws.
      final isDefect = e is Error;
      if (kDebugMode) {
        log(
          isDefect
              ? 'Refresh-token persist failed (tolerated) — looks like a '
                    'programming defect, not a storage failure'
              : 'Refresh-token persist failed (tolerated): ${e.runtimeType}',
          name: 'auth',
          level: isDefect ? 1000 : 900,
          error: isDefect ? e : null,
          stackTrace: isDefect ? st : null,
        );
      }
      return false;
    }
  }

  /// Maps a [Failure] from [AuthRepository.acceptInvite] onto the
  /// [InviteHandoffReason] it should hand off to `/login` as, or `null` if
  /// the failure has no safe hand-off (e.g. plain connectivity trouble,
  /// where the request never reached the server and a normal retry —
  /// staying on this screen — remains correct).
  ///
  /// See the invite-accept post-success design (2026-09-01), Q3, for why
  /// each case below is one of the three unrecoverable outcomes: the
  /// response arrived but was unusable, the response never arrived after the
  /// request was fully sent, or the server says the invite / phone is already
  /// spent or the salon is inactive.
  static const String _kInviteSalonInactiveCode = 'INVITE_SALON_INACTIVE';

  InviteHandoffReason? _inviteHandoffReason(Failure f) => switch (f) {
    ResponseUnusableFailure() => InviteHandoffReason.accountReady,
    NetworkFailure(:final mayHaveReachedServer) when mayHaveReachedServer =>
      InviteHandoffReason.accountMayBeReady,
    // A 400 WITHOUT a populated field-error map is, on this endpoint, a
    // backend BusinessException (token already used / expired / not found) —
    // never bean validation. Bean-validation 400s always carry a populated
    // `errors` map, so an empty map here is unambiguous.
    ValidationFailure(:final fieldErrors) when fieldErrors.isEmpty =>
      InviteHandoffReason.inviteNoLongerValid,
    // M521 (AUTH-17, AUTH-E03) — each 409 code gets its own copy; a 409
    // `PHONE_ALREADY_REGISTERED` never reaches here (it is a
    // [PhoneIdentityFailure] the screen sends back to the phone step).
    ServerFailure(statusCode: 409, :final errorCode)
        when errorCode == _kInviteSalonInactiveCode =>
      InviteHandoffReason.salonInactive,
    ServerFailure(statusCode: 409) =>
      InviteHandoffReason.phoneAlreadyRegistered,
    EmailAlreadyRegisteredFailure() =>
      InviteHandoffReason.phoneAlreadyRegistered,
    _ => null,
  };

  /// Accepts an invite by completing profile setup. On success, persists the
  /// refresh token (tolerantly) and transitions to [Authenticated] — the
  /// router redirect picks up the state change and routes to home.
  ///
  /// Invite-accept post-success design (2026-09-01): the HTTP 2xx from
  /// [AuthRepository.acceptInvite] is the point of no return — nothing after
  /// it may downgrade a server-side success into an apparent failure. Once
  /// the repository call returns, every remaining step (assigning
  /// [_lastKnownAccessToken], the tolerant persist, and constructing
  /// [AuthSession.authenticated]) is infallible.
  ///
  /// On failure BEFORE the point of no return, state becomes [AsyncError]
  /// with the typed [Failure] — for the three unrecoverable cases identified
  /// by [_inviteHandoffReason] that is an [InviteHandoffFailure] instead of
  /// the underlying [Failure], so the screen can hand off to `/login`
  /// instead of offering a "try again" affordance that can never succeed on
  /// a spent token.
  ///
  /// Phase 676 (AUTH-104) — exactly one of [password] / [socialTicket]: a
  /// `SIGNUP` Google ticket replaces the password (the ticket is not stored
  /// here; the caller keeps it in screen memory).
  Future<void> acceptInvite({
    required String token,
    String? password,
    String? socialTicket,
    required String firstName,
    required String lastName,
    String? phoneNumber,
    bool termsAccepted = false,
    String? registrationTicket,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final (User, AuthTokens) r;
      try {
        r = await ref
            .read(authRepositoryProvider)
            .acceptInvite(
              token: token,
              password: password,
              socialTicket: socialTicket,
              firstName: firstName,
              lastName: lastName,
              phoneNumber: phoneNumber,
              termsAccepted: termsAccepted,
              registrationTicket: registrationTicket,
            );
      } on Failure catch (f) {
        final reason = _inviteHandoffReason(f);
        if (reason != null) {
          throw InviteHandoffFailure(reason: reason, cause: f);
        }
        rethrow;
      }
      // -- POINT OF NO RETURN PASSED — nothing below may throw --
      final (raw, tokens) = r;
      // M688 (D3) — an account created through a provider ticket has no
      // password.
      final User user = socialTicket == null
          ? raw
          : raw.copyWith(hasPassword: false);
      _lastKnownAccessToken = tokens.accessToken;
      // mobile-security MEDIUM-1 audit cycle 1 follow-up (2026-09-02) — see
      // the identical reset in [login] for why this is needed on every
      // fresh-session establishment, not just [logout]'s own exits.
      _logoutInFlight = false;
      final persisted = await _persistRefreshTokenTolerant(tokens.refreshToken);
      if (kDebugMode) {
        log(
          'Invite accepted: user ${user.id} (persisted: $persisted)',
          name: 'auth',
          level: 800,
        );
      }
      return AuthSession.authenticated(
        user: user,
        accessToken: tokens.accessToken,
        refreshTokenPersisted: persisted,
      );
    });
    // The accept-invite response leaves `emailVerified` null (unknown):
    // re-read `/users/me` so the email prompt card sees a concrete value right
    // away. Fire-and-forget — [refreshUser] tolerates a `me()` failure and
    // leaves this Authenticated session in place.
    if (state.value is Authenticated) unawaited(refreshUser());
  }

  /// Updates the in-memory access token without re-fetching the user profile.
  ///
  /// Called by [RefreshInterceptor] after a silent token refresh so that
  /// subsequent requests carry the new access token without requiring a full
  /// session reload.
  ///
  /// The write is DURABLE ACROSS THE COLD-START WINDOW (mobile-qa MEDIUM,
  /// 2026-08-07). This used to no-op unless the settled state was already
  /// [Authenticated], which silently DISCARDED the freshly-refreshed token
  /// whenever the refresh completed while [build] / [login] / [verifyEmail]
  /// still held the provider in [AsyncLoading]. [RefreshInterceptor] then
  /// replayed the failed request through `_dio.fetch`, which re-enters
  /// [AuthInterceptor] — and that re-derives the Bearer header from
  /// [lastKnownAccessToken], i.e. from the STALE cold-start sentinel. So the
  /// replay re-sent the exact token that had just 401'd, `X-No-Retry` stopped
  /// the second round, cold-start [build] read that as a dead session and wiped
  /// storage: a false "session expired" bounce to /login for a user holding
  /// valid credentials. Measured before the fix (throwaway probe):
  ///   `state.value=null lastKnown=stale-access`
  ///   `authHeaders=[Bearer stale-access, Bearer stale-access]`
  /// and after: `authHeaders=[Bearer stale-access, Bearer new-access]`.
  ///
  /// The path was dormant until 2026-08-07: `ErrorMapperInterceptor` ran ahead
  /// of [RefreshInterceptor] and ended the error flow with `handler.reject`, so
  /// no silent refresh ever reached this method. Reordering the chain (see
  /// `dio_provider.dart`'s ORDER IS LOAD-BEARING block) armed it.
  ///
  /// The fix is at the token WRITE, not at the replay: the replay is only one
  /// of the requests that re-derive their Bearer from [lastKnownAccessToken]
  /// during that window, so making `_dio.fetch` carry the token out-of-band
  /// would leave every other in-flight cold-start request on the stale one.
  /// Both slots [lastKnownAccessToken] resolves through are therefore updated,
  /// so the fresh token cannot be shadowed by the stale sentinel:
  ///   - [_lastKnownAccessToken] always;
  ///   - [coldStartAccessToken] only when it is currently non-null. It is a
  ///     transient sentinel owned by whichever flow set it (each clears it in a
  ///     `finally`); planting one here when none is live would leave a token
  ///     nobody is responsible for clearing.
  /// The Riverpod state itself is still rewritten ONLY when settled
  /// [Authenticated] — a mid-[build] `state =` assignment would hijack
  /// `provider.future` (see the [coldStartAccessToken] header).
  ///
  /// No-ops entirely when the settled state is [Unauthenticated]: [logout]
  /// wipes both slots and flips the state, so a refresh landing after that must
  /// not resurrect a Bearer token for a signed-out session.
  void setAccessToken(String token) {
    final s = state.value;
    if (s is Unauthenticated) return;
    // Keep the interceptor's session-lifetime fallback in lock-step with the
    // freshly-refreshed token so a mid-rebuild window never replays a stale one.
    _lastKnownAccessToken = token;
    if (coldStartAccessToken != null) {
      // A cold-start/login flow is mid-flight and its sentinel takes precedence
      // in [lastKnownAccessToken]; refresh it in place rather than let it
      // shadow the token that just replaced it server-side.
      coldStartAccessToken = token;
    }
    if (s is Authenticated) {
      state = AsyncData(
        AuthSession.authenticated(user: s.user, accessToken: token),
      );
    }
  }

  /// Re-fetches the user profile from `GET /users/me` and re-settles the
  /// [Authenticated] session with the fresh [User], preserving the current
  /// access token.
  ///
  /// Called by the client profile-edit save flows after a successful
  /// `PATCH /users/me` so that every consumer deriving from [authProvider]
  /// (e.g. the home-hub profile card via `clientProfile`, and the edit-seed
  /// providers) re-derives from the updated session User instead of the stale
  /// snapshot captured at the last [repo.me] call. Without this, the saved
  /// name / city / phone would only appear after an app restart (cold start).
  ///
  /// Only acts when the settled state is [Authenticated] — there is nothing to
  /// refresh while loading / unauthenticated.
  ///
  /// The access token is taken from the settled session and re-applied to the
  /// new [Authenticated] state, with [_lastKnownAccessToken] kept in lock-step
  /// exactly as [setAccessToken] does, so the interceptor's session-lifetime
  /// fallback never replays a stale token.
  ///
  /// A transient [repo.me] failure is tolerated: it is logged (kDebugMode) and
  /// the prior [Authenticated] session is left intact — a refresh hiccup must
  /// never tear down a valid session.
  ///
  /// Single-flight: a call made while one is pending returns the pending one
  /// ([_refreshUserInFlight]), so overlapping callers trigger one `me()` —
  /// but ONLY when the session still carries the access token that pending
  /// call started with ([_refreshUserInFlightToken]). A call made after the
  /// session changed (logout + re-login as another user, token refresh) starts
  /// its own fetch: joining would hand it a result the stale-result guard
  /// discards, so the new session's user would never be re-fetched.
  ///
  /// Stale-result guard: the fetched user is applied ONLY if, after `me()`,
  /// no logout is in flight and the session is still [Authenticated] with the
  /// SAME access token captured before the call. A logout or token refresh
  /// during `me()` therefore wins — the stale session is never resurrected.
  ///
  /// M690 (D2) — [force]: a caller that needs the server state AFTER its own
  /// write (a link / unlink does not change the access token, so joining an
  /// in-flight `me()` could return the pre-write user) waits for any in-flight
  /// call, then always starts its own; later non-forced callers join that one.
  /// A forced call also handles an HTTP 401 of `me()` itself (see
  /// [_refreshUserForced]) and completes only after a logout it started or met
  /// has ended. It never throws.
  Future<void> refreshUser({bool force = false}) async {
    if (force) {
      // _refreshUserOnce swallows its own errors.
      await _refreshUserInFlight;
    }
    final s = state.value;
    final inFlight = _refreshUserInFlight;
    if (!force &&
        inFlight != null &&
        s is Authenticated &&
        s.accessToken == _refreshUserInFlightToken) {
      return inFlight;
    }
    if (s is! Authenticated) return;
    final run = force
        ? _refreshUserForced(s.accessToken)
        : _refreshUserOnce(s.accessToken);
    _refreshUserInFlight = run;
    _refreshUserInFlightToken = s.accessToken;
    try {
      await run;
    } finally {
      // Identity check: an older call's cleanup must never clear the slot a
      // newer call (started after a session change) now owns.
      if (identical(_refreshUserInFlight, run)) {
        _refreshUserInFlight = null;
        _refreshUserInFlightToken = null;
      }
    }
  }

  Future<void>? _refreshUserInFlight;

  /// Access token [_refreshUserInFlight] started with; a call joins the
  /// pending future only while the session still carries this token.
  String? _refreshUserInFlightToken;

  /// The forced read. `me()` sends `X-No-Retry`, so [RefreshInterceptor] skips
  /// its 401: the refresh, and the logout when the refresh is REJECTED, happen
  /// here. Offline, 5xx, 429 and 403 keep the session.
  Future<void> _refreshUserForced(String accessToken) async {
    // Both captured before `me()`: they name the session the 401 belongs to.
    final bool Function() canStore = storeGuard();
    if (!await _refreshUserOnce(accessToken)) return;
    if (!canStore()) return _awaitLogout();
    try {
      final AuthSession? session = state.value;
      if (session is! Authenticated) return;
      // A newer token: another request already refreshed, only read again.
      if (session.accessToken == accessToken) {
        await refreshAndStore(
          lock: ref.read(tokenRefreshLockProvider),
          storage: ref.read(secureStorageProvider),
          send: ref.read(authRepositoryProvider).refresh,
          adopt: setAccessToken,
          canStore: canStore,
        );
      }
    } on TokenLockAbandoned {
      return;
    } on Failure catch (f) {
      if (canStore() && isAuthRejection(f, includeValidation: true)) {
        try {
          await logoutForced();
        } on Object catch (e) {
          log(
            'refreshUser: logout failed: ${e.runtimeType}',
            name: 'auth',
            level: 900,
          );
        }
        return;
      }
      return _awaitLogout();
    } on Object catch (e) {
      log(
        'refreshUser: refresh failed: ${e.runtimeType}',
        name: 'auth',
        level: 900,
      );
      return;
    }
    if (!canStore()) return _awaitLogout();
    final AuthSession? renewed = state.value;
    // One more read only: a second 401 changes nothing.
    if (renewed is Authenticated) await _refreshUserOnce(renewed.accessToken);
  }

  /// Waits for a logout already running; its failure belongs to its caller.
  Future<void> _awaitLogout() async {
    try {
      await _logoutFuture;
    } on Object catch (e) {
      log(
        'refreshUser: logout failed: ${e.runtimeType}',
        name: 'auth',
        level: 900,
      );
    }
  }

  /// One `me()`, applied only if the session still carries [accessToken].
  /// `true` = the read was answered with HTTP 401.
  Future<bool> _refreshUserOnce(String accessToken) async {
    try {
      final freshUser = await ref.read(authRepositoryProvider).me();
      final current = state.value;
      if (_logoutInFlight ||
          current is! Authenticated ||
          current.accessToken != accessToken) {
        if (kDebugMode) {
          log(
            'refreshUser: session changed during me() — result discarded',
            name: 'auth',
            level: 800,
          );
        }
        return false;
      }
      // Keep the interceptor's session-lifetime fallback in lock-step with the
      // preserved token (mirrors setAccessToken) so a mid-rebuild window never
      // replays a stale one.
      _lastKnownAccessToken = accessToken;
      state = AsyncData(
        AuthSession.authenticated(user: freshUser, accessToken: accessToken),
      );
      if (kDebugMode) {
        log(
          'refreshUser: session user refreshed for ${freshUser.id}',
          name: 'auth',
          level: 800,
        );
      }
      return false;
    } catch (e) {
      // Tolerated — leave the prior Authenticated session in place so a
      // transient /users/me failure does not blow away a valid session.
      if (kDebugMode) {
        log(
          'refreshUser failed (tolerated, session preserved): '
          '${e is Failure ? e.runtimeType.toString() : 'non-Failure error'}',
          name: 'auth',
          level: 900,
        );
      }
      // HTTP status, not the failure type: a 403 maps to
      // [UnauthorizedFailure] too and must not refresh.
      final Object? cause = e is Failure ? e.cause : null;
      return cause is DioException && cause.response?.statusCode == 401;
    }
  }

  // ── M517 — phone add / change + notifications email ─────────────────────

  /// M517 (AUTH-44) — sends the SMS code to the new [phone] (first add or
  /// change). Does NOT mutate [state]; throws the typed [Failure].
  Future<void> sendPhoneCode({required String phone}) =>
      ref.read(authRepositoryProvider).sendPhoneCode(phone: phone);

  /// M517 (AUTH-44, AUTH-D19) — confirms [phone] with [code] (plus the
  /// [currentPassword] on a change). With [refreshSession] (the first add)
  /// it then refreshes the session user, so the router drops the blocking
  /// add-phone step (AUTH-D12). A CHANGE passes `false` and its caller
  /// refreshes after leaving the pushed steps ([refreshUser]). Throws the
  /// typed [Failure] on a rejected verify; a failed refresh is tolerated.
  Future<void> verifyPhoneCode({
    required String phone,
    required String code,
    String? currentPassword,
    String? reauthToken,
    SocialProvider? reauthProvider,
    bool refreshSession = true,
  }) async {
    await ref
        .read(authRepositoryProvider)
        .verifyPhoneCode(
          phone: phone,
          code: code,
          currentPassword: currentPassword,
          reauthToken: reauthToken,
          reauthProvider: reauthProvider,
        );
    if (refreshSession) await refreshUser();
  }

  /// M517 (AUTH-50) — emails a code to the new notifications [email]. Does
  /// NOT mutate [state].
  Future<void> requestNotificationEmailCode({required String email}) => ref
      .read(authRepositoryProvider)
      .requestNotificationEmailCode(email: email);

  /// M517 (AUTH-50, AUTH-D19) — confirms the notifications [email] with
  /// [code] + [currentPassword]; with [refreshSession] it then refreshes the
  /// session user (the profile row and every email prompt read
  /// `emailVerified` from it). The email step passes `false` and refreshes
  /// after leaving (see [verifyPhoneCode]).
  Future<void> verifyNotificationEmailCode({
    required String email,
    required String code,
    String? currentPassword,
    String? reauthToken,
    SocialProvider? reauthProvider,
    bool refreshSession = true,
  }) async {
    await ref
        .read(authRepositoryProvider)
        .verifyNotificationEmailCode(
          email: email,
          code: code,
          currentPassword: currentPassword,
          reauthToken: reauthToken,
          reauthProvider: reauthProvider,
        );
    if (refreshSession) await refreshUser();
  }

  /// Phase 677 / M688 (D9, AUTH-106) — unlinks [provider]. The backend ends
  /// every session of the account and hands this device a new pair, so the
  /// whole exchange runs UNDER the shared [TokenRefreshLock]: nothing may
  /// refresh with the dying token in between.
  ///
  /// One attempt; on an HTTP 401 (expired access token — the step-up token was
  /// not consumed) one refresh and one retry. Throws the typed [Failure].
  Future<void> unlinkIdentity({
    required SocialProvider provider,
    required StepUp stepUp,
  }) async {
    final TokenRefreshLock lock = ref.read(tokenRefreshLockProvider);
    final bool Function() canStore = storeGuard();
    if (await _unlinkAttempt(lock, provider, stepUp, canStore)) return;
    try {
      await refreshAndStore(
        lock: lock,
        storage: ref.read(secureStorageProvider),
        send: ref.read(authRepositoryProvider).refresh,
        adopt: setAccessToken,
        canStore: canStore,
      );
    } on TokenLockAbandoned catch (e) {
      throw UnknownFailure(cause: e);
    } on Failure catch (f) {
      // Only a REJECTED refresh is a dead session; offline / 5xx keeps it.
      if (!canStore() || !isAuthRejection(f, includeValidation: true)) rethrow;
      await logoutForced();
      throw UnauthorizedFailure(cause: f);
    }
    if (await _unlinkAttempt(lock, provider, stepUp, canStore)) return;
    throw const UnauthorizedFailure(cause: 'unlink: 401 after refresh');
  }

  /// One claim, one HTTP unlink, one release. `false` = HTTP 401.
  Future<bool> _unlinkAttempt(
    TokenRefreshLock lock,
    SocialProvider provider,
    StepUp stepUp,
    bool Function() canStore,
  ) async {
    Completer<AuthTokens>? pending = lock.pending;
    while (pending != null) {
      try {
        await pending.future;
      } on TokenLockAbandoned {
        // Another unlink: just take our turn.
      } on Object catch (e) {
        throw UnauthorizedFailure(cause: e);
      }
      pending = lock.pending;
    }
    // No `await` between the loop exit, this guard and [TokenRefreshLock.claim].
    if (!canStore() || settledValueOrNull(state) is! Authenticated) {
      throw const UnauthorizedFailure(cause: 'unlink: no live session');
    }
    final AuthRepository repo = ref.read(authRepositoryProvider);
    final SecureStorage storage = ref.read(secureStorageProvider);
    final Completer<AuthTokens> completer = lock.claim();
    completer.future.ignore();
    try {
      final AuthTokens tokens = await repo.unlinkIdentity(
        provider: provider,
        stepUp: stepUp,
      );
      // Store → set → complete: a waiter's replay must read the new token.
      await storeAndAdopt(
        storage: storage,
        tokens: tokens,
        adopt: setAccessToken,
        canStore: canStore,
      );
      completer.complete(tokens);
      return true;
    } on Failure catch (f) {
      // Branches never release: the single release is in `finally`.
      final Object? cause = f.cause;
      // HTTP status, not the failure type: a 403 EMAIL_NOT_VERIFIED maps to
      // [UnauthorizedFailure] too and must not be retried.
      if (cause is DioException && cause.response?.statusCode == 401) {
        return false;
      }
      rethrow;
    } on Object catch (e) {
      throw UnknownFailure(cause: e);
    } finally {
      if (!completer.isCompleted) {
        completer.completeError(const TokenLockAbandoned());
      }
      lock.release(completer);
    }
  }

  /// M517 (AUTH-D12) — the server phone gate answered 409
  /// `PHONE_NOT_VERIFIED` to some write while the app is open. Re-reads the
  /// profile (`GET /users/me` is never gated), whose `phoneRequiredBy` makes
  /// the router redirect to the blocking add-phone step over the open
  /// screen. Single-flight: a burst of gated 409s refreshes once.
  Future<void> onPhoneNotVerified() =>
      _phoneGateRefresh ??= refreshUser().whenComplete(() {
        _phoneGateRefresh = null;
      });
  Future<void>? _phoneGateRefresh;

  /// Phase 367 — writes the user's own new avatar [url] (null = removed) into
  /// the settled session [User] in place, with no `GET /users/me` refetch.
  ///
  /// Mirrors `MasterProfile.patchAvatarUrl`: `POST`/`DELETE /media/avatar`
  /// already answers with the new state, so a refetch would be pure waste.
  /// The access token is preserved exactly as [refreshUser] does. Returns
  /// `false` (and changes nothing) when the session is not settled
  /// [Authenticated] — there is no user to patch.
  ///
  /// SETTLED means [settledValueOrNull], never the lenient `.value`
  /// (2026-10-05). `.value` keeps a `copyWithPrevious`-attached stale
  /// [Authenticated] through an `AsyncLoading` (mid-login / mid-logout), an
  /// `AsyncError` (a failed re-fetch) and a seamless refresh's in-flight
  /// `AsyncData`; writing a fresh `AsyncData` built from it PROMOTED that
  /// stale session to settled — reopening [authUserRoleSettledOrNull] /
  /// [authUserSalonIdSettledOrNull] for every write gate, and mid-logout
  /// briefly resurrecting the session. An unsettled session is left exactly
  /// as it is: whatever settles it next carries the server's own avatar.
  bool patchAvatarUrl(String? url) {
    final s = settledValueOrNull(state);
    if (s is! Authenticated) return false;
    if (s.user.avatarUrl == url) return true;
    state = AsyncData(
      AuthSession.authenticated(
        user: s.user.copyWith(avatarUrl: url),
        accessToken: s.accessToken,
      ),
    );
    return true;
  }

  /// Clears the session and wipes all tokens from secure storage.
  ///
  /// Makes a best-effort server-side revocation call via the repository before
  /// wiping local state. ANY error from the server call (a [Failure] or an
  /// unmapped error such as a platform exception or [StateError]) is tolerated —
  /// the local wipe always proceeds so a logout never leaves tokens on device
  /// (M5 hardening). Sets state to [AsyncData<Unauthenticated>] so the router
  /// guard (Phase 2.9) redirects to the login screen.
  Future<void> logout() => _logoutFuture ??= _runLogout().whenComplete(() {
    _logoutFuture = null;
    _forcedLogout = false;
  });

  /// [logout] for a session whose access token is already dead (refresh failed,
  /// account deleted): push cleanup skips the DELETE (it could only 401) and
  /// runs just the local `deleteToken()`. Routed through the virtual [logout]
  /// so every existing override / join semantic is unchanged.
  Future<void> logoutForced() {
    _forcedLogout = true;
    return logout();
  }

  /// Read (synchronously) by [_runLogout]; reset when the logout completes.
  bool _forcedLogout = false;

  /// The in-progress [logout], so a concurrent call (e.g. RefreshInterceptor's
  /// forced logout racing a user tap) joins it instead of running it twice.
  Future<void>? _logoutFuture;

  /// Security (phase 071 audit, LOW; Phase 367 audit, LOW) — a picked/cropped
  /// photo that was never `discard`ed (crash / kill mid-upload) sits in
  /// `<tmp>/media_upload/`, and Android's lost-pick record survives too. Every
  /// auth wipe — [logout] AND the two cold-start wipes in [build] (expired or
  /// rejected refresh token) — deletes both, so the next account on a shared
  /// device can neither find nor resume the previous one's photo.
  /// Fire-and-forget: `wipeAll` never throws, and neither caller may gain an
  /// await between the token wipe and the state flip. `mediaPickServiceProvider`
  /// watches only the pick gateway — no `authProvider` back-edge, no cycle.
  void _wipeMediaScratch() {
    unawaited(ref.read(mediaPickServiceProvider).wipeAll());
  }

  /// Phase 758 - the previous account's photos, disk then decoded. Never
  /// throws: no caller may be blocked from signing in, out or starting.
  Future<void> _purgeSessionMedia() async {
    try {
      await purgeBeauticaMediaCache();
    } on Object catch (e) {
      if (kDebugMode) {
        log(
          'Media cache purge failed (tolerated): ${e.runtimeType}',
          name: 'auth',
          level: 900,
        );
      }
    }
    try {
      purgeBeauticaDecodedImages();
    } on Object catch (e) {
      if (kDebugMode) {
        log(
          'Decoded-image purge failed (tolerated): ${e.runtimeType}',
          name: 'auth',
          level: 900,
        );
      }
    }
  }

  /// Phase 758 - a sign-in replacing a session that was KEPT on the device (a
  /// start-up that failed without a rejection) purges its photos first. An
  /// unreadable store counts as kept.
  Future<void> _purgeKeptSessionMedia() async {
    try {
      final String? kept = await ref
          .read(secureStorageProvider)
          .readRefreshToken();
      if (kept == null) return;
    } on Object catch (e) {
      if (kDebugMode) {
        log(
          'Kept-session check failed (purging): ${e.runtimeType}',
          name: 'auth',
          level: 900,
        );
      }
    }
    await _purgeSessionMedia();
  }

  /// Phase 067 — a non-logout auth wipe (expired / rejected refresh token at
  /// cold start) leaves the device holding the previous user's FCM token.
  /// Revoke it locally via the dependency-free [pushSessionHooksProvider]
  /// (`PushRegistration` watches `authProvider`; reading it here would be a
  /// dependency cycle — a debug-only `CircularDependencyError`). Deferred past
  /// [build]. When the handler is not registered yet, the owed revocation is
  /// persisted instead so the next start settles it. Never throws.
  void _revokePushLocally() {
    unawaited(
      Future<void>.microtask(() async {
        try {
          if (!ref.mounted) return;
          // Captured before the await: `ref` is unusable once disposed, and the
          // fallback below must still be able to persist the owed revocation.
          final SecureStorage storage = ref.read(secureStorageProvider);
          final Future<void> Function()? revoke = ref
              .read(pushSessionHooksProvider)
              .onLocalRevoke;
          try {
            if (revoke != null) {
              await revoke();
            } else {
              await storage.writePushRevokePending();
            }
          } catch (e) {
            if (kDebugMode) {
              log(
                'Push local revoke failed (tolerated): ${e.runtimeType}',
                name: 'auth',
                level: 900,
              );
            }
            // A throwing/stale hook falls back like a missing one: persist the
            // owed revocation so the next start settles it (best-effort).
            await _persistPushRevokePending(storage);
          }
        } catch (e) {
          if (kDebugMode) {
            log(
              'Push local revoke failed (tolerated): ${e.runtimeType}',
              name: 'auth',
              level: 900,
            );
          }
        }
      }),
    );
  }

  /// Best-effort persist of the owed push revocation; never throws.
  Future<void> _persistPushRevokePending(SecureStorage storage) async {
    try {
      await storage.writePushRevokePending();
    } catch (e) {
      if (kDebugMode) {
        log(
          'Persisting push revoke flag failed (tolerated): ${e.runtimeType}',
          name: 'auth',
          level: 900,
        );
      }
    }
  }

  Future<void> _runLogout() async {
    // Set BEFORE the server call and BEFORE the wipe — see [_logoutInFlight]'s
    // doc comment. The try/finally below resets it if this method exits
    // without reaching the final state flip (see the finally block's comment)
    // — it does not otherwise change this method's existing control flow.
    _logoutInFlight = true;
    _sessionEpoch++;
    // Phase 617 (MED-50) — stop a running portfolio upload NOW (the in-flight
    // request is cancelled, the rest never starts, the pill hides), not after
    // the up-to-8 s push + server logout below. Plain method call, no
    // `ref.invalidate`; `portfolioUploadAbortsProvider` watches nothing, so
    // this adds no cycle (the progress notifier itself watches auth).
    try {
      ref.read(portfolioUploadAbortsProvider).abortAll();
    } on Object catch (e) {
      // Best effort: nothing may stop the wipe below (M5).
      if (kDebugMode) {
        log(
          'Portfolio upload abort on logout failed (tolerated): '
          '${e.runtimeType}',
          name: 'auth',
          level: 900,
        );
      }
    }
    final bool forced = _forcedLogout;
    // Tracks whether `deleteAll()` below actually completed — the `finally`
    // gates the flag reset on THIS, not on `state`. See the `finally`'s
    // comment for why the two are not interchangeable.
    var wipedStorage = false;
    try {
      // Phase 067 (D4) — deregister this device's FCM token FIRST: the DELETE
      // needs the still-valid access token (skipped when [forced]).
      // `unregisterForLogout()` never throws and is bounded (~3 s), but the
      // guard keeps logout push-proof regardless.
      // Everything `ref`-derived is captured BEFORE the first await: the
      // notifier can be disposed mid-logout (container teardown), after which
      // any `ref.read` throws. The token wipe must still complete.
      final SecureStorage storage = ref.read(secureStorageProvider);
      final AuthRepository repository = ref.read(authRepositoryProvider);
      // Phase 676 (D8, AUTH-112) — a social ticket must not survive logout, and
      // the provider's device sign-in state is cleared so the next Google tap
      // shows the account picker. The ticket is dropped NOW (sync); the
      // provider signOut runs best-effort after the wipe.
      // Security LOW (cycle 1): a throwing read / clear must never skip the
      // wipe below, so both are guarded (the service is then simply absent).
      SocialSignInService? socialService;
      try {
        socialService = ref.read(socialSignInServiceProvider);
      } on Object catch (e) {
        if (kDebugMode) {
          log(
            'Social service read on logout failed (tolerated): '
            '${e.runtimeType}',
            name: 'auth.social',
            level: 900,
          );
        }
      }
      try {
        ref.read(socialFlowProvider.notifier).clear();
      } on Object catch (e) {
        if (kDebugMode) {
          log(
            'Social state drop on logout failed (tolerated): '
            '${e.runtimeType}',
            name: 'auth.social',
            level: 900,
          );
        }
      }
      try {
        final Future<void> Function({required bool forced})? unregister = ref
            .read(pushSessionHooksProvider)
            .onLogout;
        if (unregister != null) {
          await unregister(forced: forced);
        } else {
          // Push not built yet: persist the owed revocation (survives the
          // wipe) so the next start's deleteToken() settles it.
          await storage.writePushRevokePending();
        }
      } catch (e) {
        if (kDebugMode) {
          log(
            'Push deregistration on logout failed (tolerated): ${e.runtimeType}',
            name: 'auth',
            level: 900,
          );
        }
        // A throwing/stale hook falls back like a missing one (best-effort).
        await _persistPushRevokePending(storage);
      }
      try {
        // M688 (D4) — the stored refresh token is the server credential; with
        // none there is nothing to revoke and no call is made.
        final String? refreshToken = await storage.readRefreshToken();
        if (refreshToken != null && refreshToken.trim().isNotEmpty) {
          await repository
              .logout(refreshToken: refreshToken)
              .timeout(kServerLogoutTimeout);
        }
      } on Failure catch (f) {
        if (kDebugMode) {
          log(
            'Logout server call failed (tolerated): ${f.runtimeType}',
            name: 'auth',
            level: 900,
          );
        }
      } catch (e) {
        // M5 hardening: a NON-Failure error (unmapped platform exception, raw
        // StateError, …) must NOT propagate past the wipe — otherwise the user's
        // refresh token would survive an explicit logout. Logout stays best-effort
        // for every error type; the unconditional wipe below always runs.
        if (kDebugMode) {
          log(
            'Logout server call threw non-Failure (tolerated): ${e.runtimeType}',
            name: 'auth',
            level: 900,
          );
        }
      }
      await storage.deleteAll();
      wipedStorage = true;
      _signOutProviderDetached(socialService);
      // Disposed while awaiting: the wipe is done; there is no notifier left to
      // sweep or flip, and any `ref` use would throw.
      if (!ref.mounted) return;
      // Security (mobile-security MEDIUM-1, 2026-07-24) — purge the shared media
      // disk cache. The loader (core/media/beautica_image.dart) disk-caches
      // remote avatars/photos for 7 days; the client faces this account viewed
      // are PII and must not survive an explicit or forced sign-out onto a
      // shared/reassigned device. Best-effort like the rest of the wipe: any
      // error (e.g. a wedged sqflite store) is tolerated so it can never abort
      // the unconditional local wipe below. Routed through the top-level
      // `purgeBeauticaMediaCache()` so it hits the override-aware ACTIVE cache
      // manager (never the raw handle) and stays testable.
      try {
        await purgeBeauticaMediaCache();
      } catch (e) {
        if (kDebugMode) {
          log(
            'Media cache purge on logout failed (tolerated): ${e.runtimeType}',
            name: 'auth',
            level: 900,
          );
        }
      }
      // Security (phase 407 audit S1) — the disk purge leaves the decoded
      // copies of those faces in Flutter's in-memory ImageCache; drop them
      // too. Its own best-effort guard, so a failure here can never skip the
      // disk purge above or the wipe below.
      try {
        purgeBeauticaDecodedImages();
      } catch (e) {
        if (kDebugMode) {
          log(
            'Decoded-image purge on logout failed (tolerated): '
            '${e.runtimeType}',
            name: 'auth',
            level: 900,
          );
        }
      }
      if (!ref.mounted) return; // disposed during the purge await
      // Security (mobile-security MEDIUM) — force-clear the screen-protection
      // reference count and tear down the iOS app-switcher blur. (No FLAG_SECURE
      // is involved: screenshots are allowed by product decision 2026-08-20 —
      // see the header of `lib/core/security/screen_protection.dart`.)
      // Without this, a logout triggered while a PII screen's dialog is still
      // showing above a live `screenProtectionProvider` acquirer (e.g.
      // `RefreshInterceptor` force-logs-out on a failed token refresh while
      // `ClientBookingConflictDialog` is open over `BookingConfirmScreen`)
      // would leave protection latched on past the auth boundary — see
      // `ScreenProtectionManager.reset()`'s doc comment.
      ref.read(screenProtectionProvider).reset();
      // Security (Phase 2.16 HIGH-1) — clear any in-flight registration draft
      // so the password fields it holds in memory do not linger past the user's
      // explicit logout. The draft survives across nav (keepAlive) so without
      // this it would persist until the process is killed.
      ref.read(registerDraftProvider.notifier).reset();
      // Security (mobile-security HIGH, 2026-07-19) — sweep the day-timeline's
      // bounded keepAlive cache's OWN bookkeeping. `BookingsDayNotifier.build`'s
      // `authProvider`-id watch (triggered by the state assignment below)
      // already reclaims every member's PII on its own the instant the
      // identity changes — actively watched or not: Riverpod's
      // `invalidateSelf()` unconditionally severs every `KeepAliveLink` an
      // element holds and queues either its disposal (no active listener) or a
      // rebuild (an active one) for the very next event-loop turn — never left
      // lazily pending on some future read. This call exists because that
      // severing does NOT touch [DayKeepAliveLru]'s own `_links` map: without
      // it, a logged-out query's slot keeps pointing at an already-severed
      // link — a "zombie" entry silently wasting the LRU's bounded budget —
      // until a future cache touch happens to overwrite it. See
      // `bookings_day_notifier.dart`'s file header ("Session-boundary PII") for
      // the full reasoning, including the Riverpod internals this depends on.
      ref.read(dayKeepAliveLruProvider).clear();
      // Phase 480 — the week view's LRU (`bookings_week_notifier.dart`) is the
      // same `KeepAliveLru` class with the same zombie-entry reasoning.
      ref.read(weekKeepAliveLruProvider).clear();
      // Phase 612 — the calendar-notes week LRU (same zombie-entry reasoning).
      ref.read(timeBlocksKeepAliveLruProvider).clear();
      // Phase 485 — the «День / 3 дні» choice is session-scoped: the next
      // account on this device opens on the default «3 дні».
      // keepalive-safe: session-boundary sweep (logout) — a plain keepAlive Notifier with no dependencies; invalidate resets it to its build() default on next read
      // cycle-safe: masterBookingsViewModeProvider watches nothing, so no back-edge into this notifier
      ref.invalidate(masterBookingsViewModeProvider);
      // Security (phase 347 audit, LOW) — the settlement autocomplete's
      // keepAlive result cache is keyed by what the user TYPED. Swept here so
      // the next account on this device cannot read the previous one's search
      // terms back out of it (e.g. through instant provisional rows).
      ref.read(settlementSearchCacheProvider).clear();
      // Security (mobile-perf HIGH + mobile-security MEDIUM, 2026-09-26) —
      // same reasoning, same shape, for the «Пошук» suggestion list's OWN
      // keepAlive LRU (`search_suggestion_repository.dart` /
      // `search_suggestions_provider.dart`, Phase 352 D3): keyed by what the
      // user TYPED plus the chosen place, and — like the settlement cache
      // above — watches nothing, so nothing in the auth cascade reaches it.
      // Swept here so the next account on a shared device cannot read the
      // previous one's typed terms/place back out of it.
      //
      // `searchSuggestionsProvider` itself (the debounced notifier that
      // reads/writes this cache) needs no separate sweep: its `build()`
      // watches `searchQueryDraftControllerProvider` and
      // `searchFiltersControllerProvider` (both auth-watched, self-clearing
      // above via the ordinary cascade — see those notifiers' own `build()`
      // doc comments), and an empty draft short-circuits `_resolve` to
      // cancel any pending debounce/request and return no rows — so its
      // in-flight state clears as a side effect of THAT cascade, same as
      // every other per-session UI notifier in this file that isn't listed
      // in the belt-and-braces NOTE below.
      ref.read(searchSuggestionCacheProvider).clear();
      // Security (phase 071 audit, LOW) — a picked/cropped photo that was never
      // `discard`ed (crash / kill mid-upload) sits in `<tmp>/media_upload/`.
      // Wiped here so the next account on a shared device cannot find it.
      // Fire-and-forget: `wipeAll` never throws and this method must stay
      // free of extra awaits between the token wipe and the state flip.
      _wipeMediaScratch();
      // Security (mobile-perf P2-1, 2026-09-07) — SECOND belt-and-braces
      // sweep, for the same reason the day-timeline one above is needed:
      // `WeeklyScheduleNotifier`/`EffectiveScheduleNotifier` are keyed on
      // `ScheduleScope` (salonId+masterId), NOT on the authenticated
      // identity, and watch neither `authProvider` nor anything that
      // transitively does — see `effective_schedule_notifier.dart`'s
      // `invalidateAllEffectiveScheduleWindows` doc for the full reasoning
      // and why the two families need two different invalidation shapes.
      // `weeklyScheduleProvider` is bare-invalidated: none of its watch
      // sites (`master_schedule_screen.dart`, `salon_staff_profile_
      // screen.dart`) keys it off LOCAL mutable state, and `@Riverpod
      // (keepAlive: true)` never actually disposes on zero listeners, so
      // there is no queued-disposal race a bare invalidate could hit. The
      // readiness chain (`master_nav_setup_hints_provider` →
      // `booking_link_setup_hints_provider`) watched it as a third site until
      // 2026-10-30; it now reads `effectiveScheduleProvider` over the fixed
      // 180-day readiness window instead (also not local mutable state), which
      // the `invalidateAllEffectiveScheduleWindows` sweep below covers, and it
      // returns before any upstream read once the session is
      // `Unauthenticated`.
      // keepalive-safe: session-boundary sweep (logout) — weeklyScheduleProvider is never watched via local mutable state (see comment above) and @Riverpod(keepAlive:true) never disposes on zero listeners, so invalidateSelf's queued-disposal race this guard protects against cannot occur here
      // cycle-safe: weeklyScheduleProvider only watches scheduleRepositoryProvider(scope), which watches masterApiProvider -> dioProvider — none of which watch authProvider, so no back-edge into this notifier, no cycle. Proven on the real graph by provider_cycle_guard_test.dart's "authProvider.notifier.logout() -> weeklyScheduleProvider + effectiveScheduleProvider" entrypoint.
      ref.invalidate(weeklyScheduleProvider);
      // Security (mobile-security MEDIUM, 2026-09-17) — the sweep below
      // MUST run BEFORE `invalidateAllEffectiveScheduleWindows`, and the
      // ordering is the whole point.
      //
      // ORDER-PINNED, not just asserted (cycle-2 finding B3, 2026-09-17): for
      // one day this comment claimed a causal ordering that NOTHING enforced —
      // swapping the two lines left `test/features/schedule/`,
      // `test/features/auth/` and `test/core/` all green, because no existing
      // test combined a COLLIDING `ScheduleScope.salonMaster` key with a live
      // `effectiveScheduleProvider` listener held across the boundary. It is
      // now pinned by the fourth test in `salon_effective_schedule_cross_
      // session_isolation_test.dart` ("pins the invalidate ORDER inside
      // logout()"), which records which session's override rows each
      // effective-schedule resolution ran against: correct order `[1, 2]`,
      // reversed `[1, 1, 2]`. Reorder these three lines and that test reddens.
      //
      // The mechanism: `EffectiveScheduleNotifier.build`
      // `await`s `ref.watch(overridesProvider(scope, range).future)` as its
      // GATING dependency, and `OverridesNotifier.build` pins every member
      // with its own `ref.keepAlive()` + 5-minute `Timer` while watching
      // nothing auth-shaped at any hop. Invalidating the effective-schedule
      // family alone therefore stopped one hop short: the invalidated
      // window immediately re-derived from the OUTGOING session's still-
      // pinned override rows (its `wasPinned` eager `ref.read` re-subscribes
      // to the very same cached overrides member and resolves off it with no
      // wire call).
      //
      // Which key shapes actually collide, precisely: `ScheduleScope.own`
      // self-isolates — its `masterId` is part of the freezed structural
      // identity, so two accounts never share a member and a session flip
      // re-keys on its own. `ScheduleScope.salonMaster(salonId, masterId)`
      // does NOT: on a shared salon device two different owner/admin
      // accounts managing the SAME salon produce a byte-identical scope for
      // the same roster master, so the incoming session lands on the
      // outgoing one's pinned per-date time-off rows — that master's
      // absences are the PII being carried across the boundary.
      //
      // `overridesRevisionProvider` goes with it: it is the one-way
      // recompute counter `EffectiveScheduleNotifier` reads alongside the
      // overrides themselves (its `writtenRange` drives the cross-range
      // skip short-circuit), and a counter left holding the outgoing
      // session's last written range can suppress a legitimate first fetch
      // for the incoming one. Sweeping one without the other leaves half
      // the pair session-bound.
      //
      // BARE (whole-family) invalidates, for the same reason the
      // salon-scoped sweep below is bare: every live member belongs to the
      // outgoing session, so there is no key worth keeping, and the keys are
      // not enumerable here anyway.
      // keepalive-safe: session-boundary sweep (logout) — `overridesProvider`'s only watch sites key it off `(scope, range)` handed in as provider/build parameters (effective_schedule_notifier.dart's build args) or off route- and calendar-derived values in the schedule editors, NEVER off a `_`-prefixed mutable State field that a still-mounted screen swaps between keys, so the pinned-but-unwatched-element disposal race this guard protects against cannot arise here; a member with a live listener rebuilds, one without is disposed outright, and either outcome is the eviction intended.
      // cycle-safe: overridesProvider watches only scheduleRepositoryProvider(scope) -> masterApiProvider -> dioProvider (the SAME chain weeklyScheduleProvider's annotation above enumerates), and overridesRevisionProvider is a plain counter Notifier that watches nothing at all — neither touches authProvider, so invalidating them from inside this notifier records no back-edge and closes no dependency cycle.
      ref.invalidate(overridesProvider);
      // keepalive-safe: session-boundary sweep (logout) — `overridesRevisionProvider` is a plain `@riverpod` counter Notifier with no `ref.keepAlive()` of its own and exactly one watch site (`EffectiveScheduleNotifier.build`, keyed off its own build parameter, never a `_`-prefixed mutable State field), so there is no pinned-but-unwatched element for `invalidateSelf`'s queued disposal to race.
      // cycle-safe: overridesRevisionProvider's build() returns a const OverridesRevisionEvent and watches NOTHING — it is the one-way counter that exists precisely so OverridesNotifier never has to touch effectiveScheduleProvider directly (see overrides_notifier.dart's header). A provider that watches nothing cannot carry a back-edge into this notifier.
      ref.invalidate(overridesRevisionProvider);
      // cycle-safe: invalidateAllEffectiveScheduleWindows only touches effectiveScheduleProvider, which watches overridesProvider + overridesRevisionProvider + scheduleRepositoryProvider — none of which watch authProvider (same chain as weeklyScheduleProvider above), so no back-edge into this notifier, no cycle. Same test coverage as above.
      invalidateAllEffectiveScheduleWindows(ref);
      // Security (mobile-security MEDIUM + mobile-perf LOW, both found it
      // independently, 2026-09-17) — THIRD sweep, and the one whose absence
      // was a real cross-session read rather than a bookkeeping smudge.
      // `SalonEffectiveScheduleNotifier` is keyed on `(salonId, ScheduleRange)`
      // — NEITHER component carries the authenticated identity, and unlike its
      // master-scoped sibling `effectiveScheduleProvider` (whose
      // `ScheduleScope.masterId` differs per account, so a session flip re-keys
      // onto a fresh member all by itself) the SALON id is IDENTICAL across a
      // logout→login on the same salon. Its chain —
      // `salonRosterScheduleRepositoryProvider` → `scheduleSalonApiProvider` →
      // `dioProvider` — contains no `authProvider` watch at any hop, so nothing
      // rebuilds it and nothing evicts it; its own `ref.keepAlive()` then holds
      // the whole roster's hours (186–310 parsed `EffectiveDay`s) for 5 minutes
      // past the session that fetched them. On a shared salon tablet the next
      // sign-in would be served the outgoing session's roster window from
      // memory — no wire call, no server re-check. Pinned by
      // `salon_effective_schedule_cross_session_isolation_test.dart`.
      //
      // BARE (whole-family) invalidate, deliberately: the keys are not
      // enumerable here (no range tracker — see that notifier's header on why
      // it deliberately does not register one) and every live member belongs to
      // the outgoing session, so there is no key worth keeping.
      // keepalive-safe: session-boundary sweep (logout) — the one watch site (salon_bookings_screen.dart:351) keys this family off `salonId` + `ScheduleRange.month(kyivToday(clock))`, both derived from route/clock, NEVER from local mutable widget state, so the swap-key-then-invalidate shape this guard protects against (a pinned-but-unwatched member racing invalidateSelf's queued disposal) cannot arise; a member with a live listener rebuilds, one without is disposed outright, and either outcome is the eviction intended here.
      // cycle-safe: salonEffectiveScheduleProvider watches only salonRosterScheduleRepositoryProvider -> scheduleSalonApiProvider -> dioProvider — grep-proven to contain zero authProvider references (that absence IS the finding being fixed), so invalidating it from inside this notifier records no back-edge and closes no dependency cycle. HOW THAT ABSENCE IS MAINTAINED, precisely: this annotation is grep-enforced by scripts/forbid_provider_self_invalidation.sh (which checks the annotation EXISTS, never that its reason is true), and the chain staying auth-free is a CODE-REVIEW obligation — there is no test that fails if someone adds `ref.watch(authProvider)` to SalonEffectiveScheduleNotifier.build(). provider_cycle_guard_test.dart's "authProvider.notifier.logout() -> weeklyScheduleProvider + effectiveScheduleProvider + salonEffectiveScheduleProvider" entrypoint (extended additively by this fix to subscribe and pre-build this third family) EXERCISES the family on a real container and would surface a genuine CircularDependencyError, but it carries no assertion that discriminates an authProvider back-edge: mobile-build-verifier injected exactly that watch and the guard stayed green 8/8 (2026-09-17). The blind spot is pre-existing and applies equally to weeklyScheduleProvider — do not read that entrypoint as proof of this claim.
      ref.invalidate(salonEffectiveScheduleProvider);
      // Phase 416 (mobile-security INFO) — the salon service catalogue
      // (`GET /salons/{id}/services`) is keyed on `salonId` alone and pins
      // itself 5 minutes with `ref.keepAlive()`; its chain carries no auth
      // watch, so on a shared tablet the next owner/admin of the SAME salon
      // would be served the outgoing session's catalogue from memory. Bare
      // (whole-family) invalidate for the same reason as the sweep above.
      // keepalive-safe: session-boundary sweep (logout) — the family is never watched via local mutable widget state (keyed off route/link `salonId`), and its own `ref.keepAlive()` timer is cancelled by `ref.onDispose`, so invalidateSelf's queued-disposal race cannot arise.
      // cycle-safe: salonServiceCatalogProvider watches only salonRepositoryProvider -> dioProvider — neither watches authProvider, so no back-edge into this notifier, no cycle. Maintained by code review + this grep gate (the cycle-guard logout row builds no catalogue member); the eviction itself is pinned by salon_service_catalog_cross_session_isolation_test.dart.
      ref.invalidate(salonServiceCatalogProvider);
      // …and the LRU that PINS that family's members, for exactly the reason
      // `dayKeepAliveLruProvider.clear()` above exists: the invalidate severs
      // each element's keepAlive links, but it does not touch
      // [SalonScheduleKeepAliveLru]'s own map, so a logged-out window's slot
      // would keep pointing at an already-severed link — a zombie entry
      // silently spending the bounded budget — until some future touch
      // overwrote it. Added 2026-09-20 with that budget; before it the family
      // had no LRU to sweep.
      ref.read(salonScheduleKeepAliveLruProvider).clear();
      // NOTE — this belt-and-braces list is NOT the app's full inventory of
      // keepAlive, user-scoped state, and must not be read as one (mobile-security
      // INFO, 2026-08-17). `clientReviewSignalProvider` (a `keepAlive` set of
      // BOOKING IDS this provider has left client feedback about) is deliberately
      // ABSENT: like `BookingsDayNotifier`, its `build()` watches the
      // authenticated identity itself (`authProvider.select(… user.id …)`), so
      // the state assignment below already rebuilds it to a fresh empty set
      // through the ordinary cascade. Unlike the day cache it holds no external
      // bookkeeping (no LRU, no links map) for that rebuild to miss, so there is
      // nothing left for an explicit sweep to do — adding one would be redundant
      // work on every logout. Pinned by `client_review_signal_provider_test.dart`
      // and by `master_archive_review_flow_test.dart`'s session-boundary scenario,
      // which drives a real logout → login round trip.
      // NOTE — the interceptor's session-lifetime token fallback
      // (`_lastKnownAccessToken` / `coldStartAccessToken`) used to be wiped
      // HERE, as the try block's last two statements. It moved into the
      // `finally` below — see the "TOKEN WIPE LIVES IN THE `finally`" block
      // there for why, and for the ordering guarantee that move preserves.
      // NOTE — do NOT `ref.invalidate(...)` the master profile / service repository
      // / services list here. Each of those providers transitively
      // `ref.watch(authProvider)` (masterProfileProvider directly; serviceRepository
      // and servicesList through it), so invalidating them from INSIDE this notifier
      // records a back-edge that closes a dependency cycle — Riverpod's
      // CircularDependencyError assert (debug/test only) then throws and escapes the
      // state transition below, surfacing a false "logout failed". The cascade
      // already handles teardown: when state flips to Unauthenticated below, those
      // watchers rebuild and clear their stale PII automatically. The manual
      // invalidation was both redundant and the cause of the cycle.
    } finally {
      // ── TOKEN WIPE LIVES IN THE `finally`, ABOVE THE STATE FLIP ─────────
      // Security (mobile-security MEDIUM, audit cycle 3, 2026-09-17).
      //
      // BE ACCURATE ABOUT WHAT CHANGED: the 2026-09-17 restructure that moved
      // the state flip up into this `finally` changed the SHAPE of this
      // exposure, not its existence. The stale token was reachable before
      // too — the wipe has always sat after five uncaught cleanup calls
      // (`screenProtectionProvider.reset()`,
      // `registerDraftProvider.notifier.reset()`,
      // `dayKeepAliveLruProvider.clear()` and the provider sweeps, which this
      // file itself documents can throw `CircularDependencyError`), so a
      // throw from any of them always skipped it. What the restructure added
      // is a state flip that now runs REGARDLESS, so the notifier reports
      // `Unauthenticated` while [lastKnownAccessToken] — which reads
      // `coldStartAccessToken ?? _lastKnownAccessToken` and deliberately does
      // NOT consult [logoutInFlight] — still hands [AuthInterceptor] the
      // outgoing session's bearer token. Wiping in the `finally`, gated on
      // the same `wipedStorage` the flip is gated on, closes both shapes at
      // once: once secure storage is gone the token is dead no matter what
      // threw, and if the wipe never completed the user may still be signed
      // in and the fallback must survive.
      //
      // ABOVE the flip, not below it, and that ordering is load-bearing:
      // flipping to `Unauthenticated` synchronously notifies every listener,
      // and a listener that fires a request in that turn must not find a live
      // token still sitting in the fallback.
      //
      // IT ALSO DEFUSES A SECOND, SUBTLER ORDERING (INFO, same audit).
      // `invalidateAllEffectiveScheduleWindows`'s `wasPinned` eager
      // `ref.read` re-subscribes and re-issues requests during `logout()`.
      // Those go out TOKENLESS and 401 — which is the intended outcome — but
      // only because the wipe runs before their async continuations do. The
      // last `await` in the `try` is `purgeBeauticaMediaCache()`, far above
      // the sweeps, so every statement from the sweeps through this `finally`
      // runs in ONE synchronous turn and the wipe still precedes any
      // microtask an invalidate scheduled. After this move that holds BY
      // CONSTRUCTION — the `finally` always runs, in that same turn — rather
      // than by the luck of the wipe happening to be the try block's last
      // statement.
      if (wipedStorage) {
        _lastKnownAccessToken = null;
        coldStartAccessToken = null;
      }
      // ── THE STATE FLIP LIVES HERE, NOT AT THE END OF THE `try` ──────────
      // Security (mobile-security INFO, 2026-08-17 — closed 2026-09-17).
      // It used to be the try block's last statement, which left a real
      // window: every cleanup call between `deleteAll()` and the flip
      // (`purgeBeauticaMediaCache` is individually try/caught, but
      // `screenProtectionProvider.reset()`, `registerDraftProvider.notifier
      // .reset()`, `dayKeepAliveLruProvider.clear()` and the four provider
      // sweeps are NOT) could throw and escape, leaving secure storage
      // WIPED while the in-memory session still read `Authenticated` — a
      // router guard that keeps rendering authenticated screens against a
      // token store that no longer has a token. The finding was accepted at
      // `mobile-backlog.md:76` while that window held three statements;
      // this session's `overridesProvider`/`overridesRevisionProvider` sweep
      // added two more, so it is closed here rather than widened.
      //
      // Gated on `wipedStorage` for exactly the reason the flag reset below
      // is: if the wipe never completed (the server call or `deleteAll()`
      // itself threw), the user may still be genuinely signed in and
      // tearing down their session would be wrong. Once the wipe HAS
      // completed the session is dead regardless of what threw afterwards,
      // so the flip must happen. A `finally` cannot swallow the in-flight
      // exception — it still propagates to the caller after this runs — so
      // a cleanup failure is still surfaced, it just no longer leaves the
      // notifier lying about the session.
      //
      // Behaviour on the happy path is byte-identical: the flip was already
      // the last thing the try block did.
      if (wipedStorage && ref.mounted) {
        if (kDebugMode) {
          log('Logout: session cleared', name: 'auth', level: 800);
        }
        state = const AsyncData(AuthSession.unauthenticated());
      }
      // Gate on WIPE COMPLETION, not on `state` — the two are not the same
      // thing, and they were even further apart before the flip moved up
      // into this `finally` (see the block directly above). `wipedStorage`
      // flips right after `deleteAll()` returns; several cleanup calls run
      // after that point (`screenProtectionProvider.reset()`,
      // `registerDraftProvider.notifier.reset()`, `dayKeepAliveLruProvider.clear()`,
      // and the four schedule-family sweeps)
      // and are not individually try/caught — if any of them throws, control
      // reaches this `finally` with secure storage already wiped. Gating on
      // `state` READ BEFORE the flip above
      // would then see "session still alive" and wrongly reset the flag,
      // re-enabling `_writeLastSalon` to repopulate the just-wiped
      // `lastSalon` slot with the outgoing session (mobile-security MEDIUM-2
      // audit cycle 2 follow-up, 2026-09-02).
      //
      // If the wipe never completed (the server call or `deleteAll()` itself
      // threw before this point), the user may still be signed in and the
      // writer must be re-enabled — that is the case this reset exists for.
      // Once the wipe HAS completed, the session is effectively dead
      // regardless of what `state` says, so the writer must stay disabled
      // until a genuinely fresh session resets the flag at one of the four
      // login paths.
      if (!wipedStorage) {
        _logoutInFlight = false;
      }
    }
  }
}
