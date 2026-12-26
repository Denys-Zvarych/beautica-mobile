// Phase 676 (D6, D8, D14; AUTH-112, AUTH-123) — the in-memory state of ONE
// social sign-in / sign-up flow.
//
// The social ticket is a credential. It lives ONLY here:
//   * never in a go_router path, query or `extra`;
//   * never persisted (no storage, no draft);
//   * never logged (the state's `toString` is redacted).
//
// Clearing rules (D6) — the ticket and the flow phase are dropped, and the
// provider's device sign-in state is cleared (`signOut`, best effort), on:
//   back out of the role screen / leaving the flow  → [abandon]
//   «Скасувати» in link mode / the exists dialog    → [abandon]
//   success (signed in / registered / linked)       → [clear]
//   logout (any path)                               → [clear] (+ AuthNotifier's signOut)
//   SOCIAL_TICKET_INVALID                           → [dropTicket] / [abandon]
// and — ticket only — once it is 15 min old (M688 D1, AUTH-123): checked on
// `resumed` and before every use ([SocialFlow.liveTicket]). Going to the
// background KEEPS it (the SMS code, the password reset). The sign-up DRAFT
// survives a dropped ticket; the final submit re-runs the provider's sheet in
// place (AuthNotifier.socialRegister).
//
// Single flight (D14): [exchange] refuses a second call while one is running.
// A used ID token or ticket is never resent: every re-tap re-runs
// `SocialSignInService.authenticate` for a FRESH token (D6).

import 'dart:async';
import 'dart:developer';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/errors/failures.dart';
import '../../../core/time/social_ticket_clock.dart';
import '../data/apple_name_cache.dart';
import '../data/auth_repository_provider.dart';
import '../data/social_sign_in_service.dart';
import '../domain/social_provider.dart';
import '../domain/social_sign_in_result.dart';

part 'social_flow_provider.g.dart';

/// Which social flow is active.
enum SocialFlowPhase {
  /// No social flow (the default; password screens render as always).
  idle,

  /// A `SIGNUP_REQUIRED` ticket: the register wizard runs in social mode.
  signup,

  /// An `ACCOUNT_EXISTS` ticket: the login screen is in link mode.
  link,
}

/// Immutable snapshot of the flow. Plain value class (no codegen): the
/// credential must stay out of any generated `toString`.
@immutable
final class SocialFlowState {
  const SocialFlowState({
    this.phase = SocialFlowPhase.idle,
    this.provider = SocialProvider.google,
    this.ticket,
    this.firstName = '',
    this.lastName = '',
    this.maskedEmail = '',
    this.linkIdentifier,
  });

  final SocialFlowPhase phase;
  final SocialProvider provider;

  /// The social ticket — `null` when idle, or once it was dropped (refused /
  /// 15 min old; the draft stays). Read it through [SocialFlow.liveTicket].
  final String? ticket;

  /// The provider's suggested name (pre-fills the name step).
  final String firstName;
  final String lastName;

  /// The provider account's MASKED email (`o***@gmail.com`) — display only.
  final String maskedEmail;

  /// Link mode only: the FULL identifier the ticket is bound to when it is
  /// known (the phone of an AUTH-E08 collision). `null` for an email match: the
  /// server only gives the masked address, so the user types the real one.
  final String? linkIdentifier;

  bool get isIdle => phase == SocialFlowPhase.idle;
  bool get isSignup => phase == SocialFlowPhase.signup;
  bool get isLink => phase == SocialFlowPhase.link;

  SocialFlowState copyWith({
    String? ticket,
    bool clearTicket = false,
    String? firstName,
    String? lastName,
    String? maskedEmail,
  }) => SocialFlowState(
    phase: phase,
    provider: provider,
    ticket: clearTicket ? null : (ticket ?? this.ticket),
    firstName: firstName ?? this.firstName,
    lastName: lastName ?? this.lastName,
    maskedEmail: maskedEmail ?? this.maskedEmail,
    linkIdentifier: linkIdentifier,
  );

  /// Credentials never print.
  @override
  String toString() =>
      'SocialFlowState(phase: ${phase.name}, ticket: '
      '${ticket == null ? '<none>' : '<redacted>'})';
}

/// The result of one provider-sheet + backend exchange ([SocialFlow.exchange]).
sealed class SocialAttempt {
  const SocialAttempt();
}

/// The backend answered with one of the three outcomes.
final class SocialAttemptResult extends SocialAttempt {
  const SocialAttemptResult(this.result);

  final SocialSignInResult result;
}

/// The user dismissed the sheet: nothing to show (D10).
final class SocialAttemptCancelled extends SocialAttempt {
  const SocialAttemptCancelled();
}

/// A localisable failure ([SocialAuthFailure] / [NetworkFailure] / …).
final class SocialAttemptError extends SocialAttempt {
  const SocialAttemptError(this.failure);

  final Failure failure;
}

/// Another exchange is already running (D14): the tap is ignored.
final class SocialAttemptBusy extends SocialAttempt {
  const SocialAttemptBusy();
}

@Riverpod(keepAlive: true)
class SocialFlow extends _$SocialFlow with WidgetsBindingObserver {
  bool _inFlight = false;
  bool _observing = false;

  /// The provider of the latest [exchange]: the flow state it starts
  /// ([beginSignup] / [beginLink]) is that provider's.
  SocialProvider _lastProvider = SocialProvider.google;

  /// The age of the ticket in [state] (M688 D1); `null` without one.
  SocialTicketAge? _ticketAge;

  @override
  SocialFlowState build() {
    ref.onDispose(_stopObserving);
    return const SocialFlowState();
  }

  /// The provider of the current flow state (the exists dialog's copy + mark).
  SocialProvider get provider => state.provider;

  /// `true` while an [exchange] runs (the buttons show their loading state).
  bool get inFlight => _inFlight;

  // ── Provider exchange (single flight) ──────────────────────────────────────

  /// Runs [provider]'s interactive sheet (Google by default; an in-place re-run
  /// passes the flow's own provider), then `POST /auth/social/{provider}` with
  /// the FRESH ID token. Never resends a used token: a network error means the
  /// next tap calls this again.
  ///
  /// Does NOT change the flow state — the caller dispatches the outcome
  /// ([beginSignup] / [beginLink] / a session) so an invite screen can reuse
  /// the exchange without entering the login flows.
  Future<SocialAttempt> exchange({
    SocialProvider provider = SocialProvider.google,
  }) async {
    if (_inFlight) return const SocialAttemptBusy();
    _inFlight = true;
    _lastProvider = provider;
    try {
      final SocialAuthAttempt attempt = await ref
          .read(socialServiceForProvider(provider))
          .authenticate();
      switch (attempt) {
        case SocialSignInCancelled():
          return const SocialAttemptCancelled();
        case SocialSignInUnavailable():
          return SocialAttemptError(
            SocialAuthFailure(
              code: SocialAuthErrorCode.deviceUnavailable,
              provider: provider,
            ),
          );
        case SocialSignInFailed(:final String code, :final Failure? failure):
          log('social sheet failed: $code', name: 'auth.social', level: 900);
          return SocialAttemptError(
            _named(
              failure ??
                  const SocialAuthFailure(code: SocialAuthErrorCode.failed),
              provider,
            ),
          );
        case SocialCredential() when attempt.provider == provider:
          final SocialSignInResult result = await ref
              .read(authRepositoryProvider)
              .socialSignIn(
                provider: attempt.provider,
                idToken: attempt.token,
                authorizationCode: attempt.authorizationCode,
                rawNonce: attempt.rawNonce,
                givenName: attempt.givenName,
                familyName: attempt.familyName,
              );
          // AUTH-E10: the name is cached ONLY on a path that ends in a sign-up
          // ticket (never for link / step-up).
          if (provider == SocialProvider.apple &&
              result is SocialSignupRequired) {
            await ref
                .read(appleNameCacheProvider)
                .write(
                  userIdentifier: attempt.userIdentifier,
                  givenName: attempt.givenName,
                  familyName: attempt.familyName,
                );
          }
          return SocialAttemptResult(
            await _withCachedName(provider, attempt.userIdentifier, result),
          );
        case SocialCredential():
          // A service answering for another provider than asked: never send it.
          return SocialAttemptError(
            SocialAuthFailure(
              code: SocialAuthErrorCode.failed,
              provider: provider,
            ),
          );
      }
    } on Failure catch (f) {
      return SocialAttemptError(_named(f, provider));
    } on Object catch (e) {
      log('social exchange failed: ${e.runtimeType}', name: 'auth.social');
      return SocialAttemptError(
        SocialAuthFailure(code: SocialAuthErrorCode.failed, provider: provider),
      );
    } finally {
      _inFlight = false;
    }
  }

  static Failure _named(Failure f, SocialProvider p) =>
      f is SocialAuthFailure ? f.withProvider(p) : f;

  /// AUTH-E10 (D3): an Apple `SIGNUP_REQUIRED` whose ticket carries no name
  /// (a later authorization — Apple sends the name once) pre-fills the name step
  /// from the 24 h device cache; the ticket's own suggested name wins.
  Future<SocialSignInResult> _withCachedName(
    SocialProvider provider,
    String? userIdentifier,
    SocialSignInResult result,
  ) async {
    if (provider != SocialProvider.apple) return result;
    if (result is! SocialSignupRequired) return result;
    if (result.firstName.isNotEmpty || result.lastName.isNotEmpty) {
      return result;
    }
    try {
      final AppleName? cached = await ref
          .read(appleNameCacheProvider)
          .read(userIdentifier: userIdentifier);
      if (cached == null) return result;
      return SocialSignInResult.signupRequired(
        ticket: result.ticket,
        firstName: cached.firstName,
        lastName: cached.lastName,
        maskedEmail: result.maskedEmail,
      );
    } on Object {
      return result;
    }
  }

  // ── Flow state ─────────────────────────────────────────────────────────────

  /// The ticket, or `null` when there is none or it is 15 min old (then it is
  /// dropped, M688 D1). The ONLY way to use it.
  String? liveTicket() {
    final SocialTicketAge? age = _ticketAge;
    if (age != null && age.isExpired) dropTicket();
    return state.ticket;
  }

  SocialTicketAge _startAge() =>
      SocialTicketAge.start(ref.read(socialTicketClockProvider));

  /// A `SIGNUP_REQUIRED` outcome: the register wizard runs in social mode.
  void beginSignup(SocialSignupRequired r) {
    _startObserving();
    _ticketAge = _startAge();
    state = SocialFlowState(
      phase: SocialFlowPhase.signup,
      provider: _lastProvider,
      ticket: r.ticket,
      firstName: r.firstName,
      lastName: r.lastName,
      maskedEmail: r.maskedEmail,
    );
  }

  /// An `ACCOUNT_EXISTS` outcome (an email match): the login screen enters link
  /// mode. The identifier is NOT locked — only the masked address is known.
  void beginLink(SocialAccountExists r) {
    _startObserving();
    _ticketAge = _startAge();
    state = SocialFlowState(
      phase: SocialFlowPhase.link,
      provider: _lastProvider,
      ticket: r.ticket,
      maskedEmail: r.maskedEmail,
    );
  }

  /// AUTH-E08: the SMS step proved a phone that already has an account — the
  /// server promoted the sign-up ticket to an `ACCOUNT_EXISTS` one bound to
  /// that account. Link mode with [phone] as the locked identifier.
  ///
  /// Returns `false` (a no-op) when there is no live ticket: the caller must
  /// then [abandon] before routing.
  bool promoteToLink({required String phone}) {
    final String? ticket = liveTicket();
    if (ticket == null) return false;
    state = SocialFlowState(
      phase: SocialFlowPhase.link,
      provider: state.provider,
      ticket: ticket,
      maskedEmail: state.maskedEmail,
      linkIdentifier: phone,
    );
    return true;
  }

  /// Stores the fresh sign-up outcome [r] (the in-place re-run) keeping the
  /// phase and the draft: its ticket, its masked email, and its suggested names
  /// only where the draft's are still empty.
  void replaceTicket(SocialSignupRequired r) {
    if (state.isIdle) return;
    _startObserving();
    _ticketAge = _startAge();
    state = state.copyWith(
      ticket: r.ticket,
      firstName: state.firstName.isEmpty ? r.firstName : null,
      lastName: state.lastName.isEmpty ? r.lastName : null,
      maskedEmail: r.maskedEmail,
    );
  }

  /// Drops the ticket only — `SOCIAL_TICKET_INVALID` or the client TTL. The
  /// sign-up draft stays.
  void dropTicket() {
    _ticketAge = null;
    if (state.ticket == null) return;
    state = state.copyWith(clearTicket: true);
  }

  /// The flow ended normally (success, logout): ticket + phase dropped, NO
  /// provider sign-out (the caller owns it — logout does it after the wipe).
  /// The cached Apple name goes too (M678 D3: the ticket resolved / logout) —
  /// but not on [abandon]: the user may come back within the 24 h.
  void clear() {
    _reset();
    unawaited(_clearAppleName());
  }

  void _reset() {
    _ticketAge = null;
    _stopObserving();
    if (state.isIdle && state.ticket == null) return;
    state = const SocialFlowState();
  }

  Future<void> _clearAppleName() async {
    try {
      await ref.read(appleNameCacheProvider).clear();
    } on Object {
      // Best effort: the entry also expires after 24 h and dies with the wipe.
    }
  }

  /// The user left the flow (back out of the role screen, «Скасувати», the
  /// exists dialog, an invite refusal): ticket + phase dropped AND the
  /// provider's device sign-in state cleared (D6, D8), best effort.
  Future<void> abandon() async {
    final SocialProvider provider = state.provider;
    _reset();
    await _signOutBestEffort(provider);
  }

  /// Best-effort `signOut` of the provider (never throws). [provider] defaults
  /// to the flow's own.
  Future<void> signOutProvider([SocialProvider? provider]) =>
      _signOutBestEffort(provider ?? state.provider);

  Future<void> _signOutBestEffort(SocialProvider provider) async {
    try {
      // M691 (D13) — bounded: the step 3 submit waits for [abandon].
      await ref
          .read(socialServiceForProvider(provider))
          .signOut()
          .timeout(const Duration(seconds: 3));
    } on Object catch (e) {
      log('social signOut failed: ${e.runtimeType}', name: 'auth.social');
    }
  }

  // ── Resume → enforce the ticket TTL (M688 D1) ───────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) liveTicket();
  }

  void _startObserving() {
    if (_observing) return;
    WidgetsBinding.instance.addObserver(this);
    _observing = true;
  }

  void _stopObserving() {
    if (!_observing) return;
    WidgetsBinding.instance.removeObserver(this);
    _observing = false;
  }
}
