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
// and — ticket only — when the app goes to the background
// (`AppLifecycleState.paused`, AUTH-123): the sign-up DRAFT survives (the user
// is mid-wizard); the final submit re-runs the provider's sheet in place
// (AuthNotifier.socialRegister).
//
// Single flight (D14): [exchange] refuses a second call while one is running.
// A used ID token or ticket is never resent: every re-tap re-runs
// `SocialSignInService.authenticate` for a FRESH token (D6).

import 'dart:async';
import 'dart:developer';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/errors/failures.dart';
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

  /// The social ticket — `null` when idle, or after the app was backgrounded
  /// mid sign-up (the draft stays; the final submit re-runs the sheet).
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

  @override
  SocialFlowState build() {
    ref.onDispose(_stopObserving);
    return const SocialFlowState();
  }

  /// `true` while an [exchange] runs (the buttons show their loading state).
  bool get inFlight => _inFlight;

  // ── Provider exchange (single flight) ──────────────────────────────────────

  /// Runs the provider's interactive sheet, then `POST /auth/social/{provider}`
  /// with the FRESH ID token. Never resends a used token: a network error means
  /// the next tap calls this again.
  ///
  /// Does NOT change the flow state — the caller dispatches the outcome
  /// ([beginSignup] / [beginLink] / a session) so an invite screen can reuse
  /// the exchange without entering the login flows.
  Future<SocialAttempt> exchange() async {
    if (_inFlight) return const SocialAttemptBusy();
    _inFlight = true;
    try {
      final SocialAuthAttempt attempt = await ref
          .read(socialSignInServiceProvider)
          .authenticate();
      switch (attempt) {
        case SocialSignInCancelled():
          return const SocialAttemptCancelled();
        case SocialSignInUnavailable():
          return const SocialAttemptError(
            SocialAuthFailure(code: SocialAuthErrorCode.deviceUnavailable),
          );
        case SocialSignInFailed(:final String code):
          log('social sheet failed: $code', name: 'auth.social', level: 900);
          return const SocialAttemptError(
            SocialAuthFailure(code: SocialAuthErrorCode.failed),
          );
        case SocialCredential(:final SocialProvider provider, :final token):
          final SocialSignInResult result = await ref
              .read(authRepositoryProvider)
              .socialSignIn(provider: provider, idToken: token);
          return SocialAttemptResult(result);
      }
    } on Failure catch (f) {
      return SocialAttemptError(f);
    } on Object catch (e) {
      log('social exchange failed: ${e.runtimeType}', name: 'auth.social');
      return const SocialAttemptError(
        SocialAuthFailure(code: SocialAuthErrorCode.failed),
      );
    } finally {
      _inFlight = false;
    }
  }

  // ── Flow state ─────────────────────────────────────────────────────────────

  /// A `SIGNUP_REQUIRED` outcome: the register wizard runs in social mode.
  void beginSignup(SocialSignupRequired r) {
    _startObserving();
    state = SocialFlowState(
      phase: SocialFlowPhase.signup,
      ticket: _liveTicket(r.ticket),
      firstName: r.firstName,
      lastName: r.lastName,
      maskedEmail: r.maskedEmail,
    );
  }

  /// An `ACCOUNT_EXISTS` outcome (an email match): the login screen enters link
  /// mode. The identifier is NOT locked — only the masked address is known.
  void beginLink(SocialAccountExists r) {
    _startObserving();
    state = SocialFlowState(
      phase: SocialFlowPhase.link,
      ticket: _liveTicket(r.ticket),
      maskedEmail: r.maskedEmail,
    );
  }

  /// AUTH-E08: the SMS step proved a phone that already has an account — the
  /// server promoted the sign-up ticket to an `ACCOUNT_EXISTS` one bound to
  /// that account. Link mode with [phone] as the locked identifier.
  ///
  /// Returns `false` (a no-op) when there is no ticket — `paused` dropped it
  /// while the verify ran: the caller must then [abandon] before routing.
  bool promoteToLink({required String phone}) {
    final String? ticket = state.ticket;
    if (ticket == null) return false;
    state = SocialFlowState(
      phase: SocialFlowPhase.link,
      ticket: ticket,
      maskedEmail: state.maskedEmail,
      linkIdentifier: phone,
    );
    return true;
  }

  /// Stores the fresh sign-up outcome [r] (the in-place re-run) keeping the
  /// phase and the draft: its ticket (not kept while backgrounded), its masked
  /// email, and its suggested names only where the draft's are still empty.
  void replaceTicket(SocialSignupRequired r) {
    if (state.isIdle) return;
    _startObserving();
    final SocialFlowState next = state.copyWith(
      ticket: _liveTicket(r.ticket),
      clearTicket: _isBackgrounded,
      firstName: state.firstName.isEmpty ? r.firstName : null,
      lastName: state.lastName.isEmpty ? r.lastName : null,
      maskedEmail: r.maskedEmail,
    );
    state = next;
  }

  /// `true` while the app is `paused` / `hidden` (AUTH-123): a ticket that
  /// arrives now must not be kept in memory.
  bool get _isBackgrounded => isBackgroundedNow;

  /// `true` while the app is `paused` / `hidden` (AUTH-123). Shared with the
  /// invite screen's own Google path so both use one background check.
  static bool get isBackgroundedNow {
    final AppLifecycleState? lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden;
  }

  String? _liveTicket(String ticket) => _isBackgrounded ? null : ticket;

  /// Drops the ticket only — `SOCIAL_TICKET_INVALID`, or the app was
  /// backgrounded. The sign-up draft stays.
  void dropTicket() {
    if (state.ticket == null) return;
    state = state.copyWith(clearTicket: true);
  }

  /// The flow ended normally (success, logout): ticket + phase dropped, NO
  /// provider sign-out (the caller owns it — logout does it after the wipe).
  void clear() {
    _stopObserving();
    if (state.isIdle && state.ticket == null) return;
    state = const SocialFlowState();
  }

  /// The user left the flow (back out of the role screen, «Скасувати», the
  /// exists dialog, an invite refusal): ticket + phase dropped AND the
  /// provider's device sign-in state cleared (D6, D8), best effort.
  Future<void> abandon() async {
    clear();
    await _signOutBestEffort();
  }

  /// Best-effort `signOut` of the provider (never throws).
  Future<void> signOutProvider() => _signOutBestEffort();

  Future<void> _signOutBestEffort() async {
    try {
      await ref.read(socialSignInServiceProvider).signOut();
    } on Object catch (e) {
      log('social signOut failed: ${e.runtimeType}', name: 'auth.social');
    }
  }

  // ── Background → drop the ticket (AUTH-123) ────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      dropTicket();
    }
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
