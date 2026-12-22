// Phase 2.13 — Reset Password (set new password) screen — VelvetTouch redesign.
//
// SOURCE OF TRUTH:
//   docs/signup-designs/VelvetTouchDesign/lib/screens/reset_password_screen.dart
//
// VelvetTouch neumorphic light-mode replaces the retired glassmorphism layer.
// No BackdropFilter, no dart:ui, no AuthGradientBackground, no google_fonts
// inline, no AppSpacing, no PasswordCriteriaRow (retired glassmorphism widget).
//
// Business logic preserved from the old implementation:
//   - ConsumerStatefulWidget + ConsumerState
//   - final String token constructor param
//   - _ResetState enum (form, success, invalid)
//   - ScreenProtector lifecycle (has password fields)
//   - AuthNotifier.confirmPasswordReset(token, newPassword) call
//   - on ResetTokenInvalidFailure catch → _state = _ResetState.invalid
//   - Generic error catch → _inlineError (stays on form for retry)
//   - _passwordController.clear(); _confirmController.clear() on success
//   - _goToLogin() via context.go(RouteNames.login)
//   - _requestNewLink() via context.go(RouteNames.forgotPassword)
//   - validateNewPassword(v, l10n) on the password field
//   - Confirm-field mismatch guard
//
// Widget keys (ValueKey<String>):
//   'reset_password'    — new password NeumorphicTextField
//   'reset_confirm'     — confirm password NeumorphicTextField
//   'reset_submit'      — submit CTA (form state)
//   'reset_back_login'  — "Увійти" CTA (success state)
//   'reset_invalid_cta' — "Запросити нове посилання" CTA (invalid state)

import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/failures.dart';
import '../../../core/security/screen_protection.dart';
import '../../../core/theme/brand_colors.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../core/widgets/neumorphic.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/route_names.dart';
import '../../../shared/feedback/show_velvet_snack.dart';
import '../../../shared/validators/password_validator.dart';
import 'auth_notifier.dart';
import 'widgets/auth_scaffold.dart';
import 'widgets/password_checklist.dart';

// ---------------------------------------------------------------------------
// Local state machine for the screen.
// ---------------------------------------------------------------------------

enum _ResetState { form, success, invalid }

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

/// Reset-password screen — Phase 2.13 VelvetTouch; Beautica OTP task Phase B4
/// (email-link → OTP flow).
///
/// [resetTicket] is the single-use reset ticket minted by
/// `POST /auth/verify-password-reset-otp` and handed off via in-app
/// navigation (`GoRouterState.extra`) from `ResetOtpVerificationScreen` — NOT
/// a deep-link query parameter anymore (there is no more emailed link). It is
/// never displayed or editable. A missing/empty ticket still renders the
/// form; the first submit then surfaces the backend's generic 400 as the
/// invalid-link state.
///
/// [fromChangePassword] distinguishes the two flows that land here:
///   - `false` (forgot-password, unauthenticated) — success shows this
///     screen's own in-screen success state + "Увійти" CTA.
///   - `true` (settings change-password, authenticated) — success instead
///     proactively logs the user out (the backend revokes the caller's own
///     refresh token on any password reset) and routes straight to /login
///     with a "please sign in again" message, skipping the normal success
///     state entirely.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({
    super.key,
    required this.resetTicket,
    this.fromChangePassword = false,
    this.create = false,
  });

  /// Single-use reset ticket minted by `POST /auth/verify-password-reset-otp`.
  final String resetTicket;

  /// `true` when this screen was reached from the settings change-password
  /// flow rather than the forgot-password flow.
  final bool fromChangePassword;

  /// M677 (D3) — the flow creates a FIRST password (a social-only account):
  /// only the headline and sub-text change.
  final bool create;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  _ResetState _state = _ResetState.form;
  bool _submitting = false;
  String? _inlineError;

  /// Drives the live PasswordChecklist. Updated via onChanged so the checklist
  /// rebuilds per keystroke without rebuilding the full screen tree.
  String _passwordValue = '';

  /// Drives the confirm-field mismatch error. Updated via onChanged.
  String _confirmValue = '';

  /// Per-field inline error for the password field (validator result on submit).
  String? _passwordError;

  /// Password policy rules — initialised once in [didChangeDependencies] to
  /// allow l10n key lookup (AppLocalizations requires a BuildContext, which is
  /// unavailable at field-initialisation time).
  List<PasswordRule>? _rules;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rules ??= passwordRules(AppLocalizations.of(context));
  }

  // Captured in initState so dispose() never touches `ref` — under Riverpod
  // 3.x using `ref` in dispose() throws. Hold the keepAlive manager instead.
  late final ScreenProtectionManager _screenProtection;

  @override
  void initState() {
    super.initState();
    // SEC MEDIUM: ref-counted screenshot guard (single app-wide owner;
    // the manager is internally !kDebugMode-guarded).
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
  }

  @override
  void dispose() {
    _screenProtection.release();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  // ── Derived state ──────────────────────────────────────────────────────

  /// Returns a mismatch error string only once both fields have content AND
  /// they differ. Returns null when the confirm field is empty (do not nag
  /// before the user has typed anything in it) or when the passwords match.
  String? _getConfirmError(AppLocalizations l10n) {
    if (_confirmValue.isEmpty) return null;
    return _confirmValue == _passwordValue ? null : l10n.errPasswordsMismatch;
  }

  // ── Actions ─────────────────────────────────────────────────────────────

  Future<void> _submit() async {
    if (_submitting) return;

    final l10n = AppLocalizations.of(context);

    // Validate the new password field first.
    final pwdErr = validateNewPassword(_passwordController.text, l10n);
    if (pwdErr != null) {
      setState(() => _passwordError = pwdErr);
      return;
    }

    // Client-side mismatch guard — backend only takes a single password field.
    if (_confirmValue != _passwordValue) return;

    setState(() {
      _submitting = true;
      _inlineError = null;
    });

    // SECURITY (mobile-security MEDIUM): capture the notifier — and every
    // value derived from `widget`/controllers that we need after the first
    // `await` — synchronously, BEFORE any await. `ref.read()` throws once
    // this widget is disposed (Riverpod's `_assertNotDisposed`), so grabbing
    // the notifier now (while still guaranteed mounted, since `_submit` only
    // runs from a live button tap) lets us still call `logout()`
    // unconditionally later even if the widget disposes while
    // `confirmPasswordReset()` is in flight (backgrounded app, swipe-back,
    // slow network). `AuthNotifier` is `keepAlive` and outlives this widget,
    // so calling methods on the captured reference after disposal is safe.
    final authNotifier = ref.read(authProvider.notifier);
    final newPassword = _passwordController.text;
    final resetTicket = widget.resetTicket;
    final fromChangePassword = widget.fromChangePassword;

    try {
      await authNotifier.confirmPasswordReset(
        resetTicket: resetTicket,
        newPassword: newPassword,
      );

      if (fromChangePassword) {
        // Beautica OTP task Phase B5: the backend revokes the CALLER'S OWN
        // refresh token on any password reset (including this authenticated
        // entry point), so proactively log out here rather than waiting for
        // the passive 401 → silent-refresh-fail → auto-logout path.
        //
        // SECURITY: this MUST run unconditionally — even if the widget has
        // already disposed by the time confirmPasswordReset() resolves —
        // otherwise the local refresh token would survive a server-side
        // revocation and the in-app session would stay Authenticated. Only
        // the UI-facing effects below (snackbar, navigation) are gated on
        // `mounted`.
        await authNotifier.logout();
      }

      if (!mounted) return;
      // Clear password fields from memory now that they are no longer needed.
      _passwordController.clear();
      _confirmController.clear();

      if (fromChangePassword) {
        // Skip the normal in-screen success state entirely — go straight to
        // /login with a forced-logout message. Warning, not error/success: the
        // password change itself succeeded, but the session termination is a
        // state change the user did not explicitly ask for.
        final l10nLogout = AppLocalizations.of(context);
        showWarningSnack(context, l10nLogout.changePasswordForcedLogoutMessage);
        context.go(RouteNames.login);
        if (kDebugMode) {
          log(
            'Reset-password (change-password flow): forced logout → /login',
            name: 'auth.reset',
            level: 800,
          );
        }
        return;
      }

      // No auto-login — show the success state; user taps "Увійти" to /login.
      setState(() {
        _submitting = false;
        _state = _ResetState.success;
      });
      if (kDebugMode) {
        log('Reset-password: success state', name: 'auth.reset', level: 800);
      }
    } on ResetTokenInvalidFailure {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _state = _ResetState.invalid;
      });
      if (kDebugMode) {
        log(
          'Reset-password: invalid-token state',
          name: 'auth.reset',
          level: 800,
        );
      }
    } catch (e) {
      if (!mounted) return;
      final l10n2 = AppLocalizations.of(context);
      final message = e is Failure ? e.userMessage(context) : l10n2.errUnknown;
      setState(() {
        _submitting = false;
        _inlineError = message;
      });
    }
  }

  void _goToLogin() => context.go(RouteNames.login);

  void _requestNewLink() => context.go(RouteNames.forgotPassword);

  /// Back returns to where the flow started. The screen is reached by `go`, so
  /// there is nothing to pop. Ignored while the new password is being saved.
  void _back() {
    if (_submitting) return;
    context.go(
      widget.fromChangePassword
          ? RouteNames.settingsSignInMethods
          : RouteNames.login,
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) _back();
      },
      child: switch (_state) {
        _ResetState.form => _buildForm(l10n),
        _ResetState.success => _buildSuccess(l10n),
        _ResetState.invalid => _buildInvalid(l10n),
      },
    );
  }

  // ── Form state ──────────────────────────────────────────────────────────

  Widget _buildForm(AppLocalizations l10n) {
    return AuthScaffold(
      showBack: true,
      onBack: _back,
      bottomBar: NeumorphicButton(
        key: const ValueKey<String>('reset_submit'),
        label: l10n.resetPasswordSubmit,
        loading: _submitting,
        onPressed: _submitting ? null : _submit,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const VelvetHeader(),
          Text(
            widget.create
                ? l10n.resetPasswordHeadlineCreate
                : l10n.resetPasswordHeadline,
            style: VelvetText.heading(),
          ),
          const SizedBox(height: VelvetSpacing.sm),
          Text(
            widget.create
                ? l10n.resetPasswordSubTextCreate
                : l10n.resetPasswordSubText,
            style: VelvetText.body(),
          ),
          const SizedBox(height: VelvetSpacing.xl),
          NeumorphicTextField(
            key: const ValueKey<String>('reset_password'),
            label: l10n.resetPasswordNewLabel,
            controller: _passwordController,
            obscureToggle: true,
            toggleKey: const Key('reset_password_toggle'),
            maxLength: 128,
            textInputAction: TextInputAction.next,
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            autofillHints: const <String>[AutofillHints.newPassword],
            errorText: _passwordError,
            enabled: !_submitting,
            onChanged: (String v) {
              setState(() {
                _passwordValue = v;
                if (_passwordError != null) _passwordError = null;
              });
            },
          ),
          const SizedBox(height: VelvetSpacing.sm),
          // _rules is guaranteed non-null after didChangeDependencies runs.
          PasswordChecklist(value: _passwordValue, rules: _rules!),
          const SizedBox(height: VelvetSpacing.lg),
          NeumorphicTextField(
            key: const ValueKey<String>('reset_confirm'),
            label: l10n.resetPasswordConfirmLabel,
            controller: _confirmController,
            obscureToggle: true,
            toggleKey: const Key('reset_confirm_toggle'),
            maxLength: 128,
            textInputAction: TextInputAction.done,
            prefixIcon: const Icon(Icons.lock_reset_rounded),
            errorText: _getConfirmError(l10n),
            enabled: !_submitting,
            onChanged: (String v) => setState(() => _confirmValue = v),
            onSubmitted: _submitting ? null : (_) => _submit(),
          ),
          if (_inlineError != null) ...<Widget>[
            const SizedBox(height: VelvetSpacing.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                _inlineError!,
                style: VelvetText.feedback(BrandColors.error),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Success state ────────────────────────────────────────────────────────

  Widget _buildSuccess(AppLocalizations l10n) {
    return AuthScaffold(
      showBack: false,
      bottomBar: NeumorphicButton(
        key: const ValueKey<String>('reset_back_login'),
        label: l10n.resetPasswordSuccessCta,
        onPressed: _goToLogin,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // VelvetHeader (logo + wordmark) intentionally omitted on the SUCCESS
          // state only — the verified tile is the sole focal point here. The
          // `form` and `invalid` states keep the header, and VelvetHeader
          // itself is untouched (it is shared by six other auth screens).
          // Top breathing room in place of the logo header, matching
          // DoneScreen's identical omission. Read off VelvetHeader's OWN
          // bottomSpacing rather than repeating its current literal, so the
          // gap above the tile tracks the header the other two states still
          // render instead of silently drifting from it.
          const SizedBox(height: VelvetHeader.bottomSpacing),
          Center(
            child: Container(
              height: 72,
              width: 72,
              decoration: const BoxDecoration(
                color: BrandColors.base,
                shape: BoxShape.circle,
                boxShadow: VelvetShadows.extrudedSmall,
              ),
              child: const Icon(
                Icons.verified_rounded,
                color: BrandColors.success,
                size: 30,
              ),
            ),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          Text(
            l10n.resetPasswordSuccessTitle,
            style: VelvetText.heading(),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: VelvetSpacing.sm),
          Text(
            l10n.resetPasswordSuccessDesc,
            style: VelvetText.body(),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // ── Invalid state ────────────────────────────────────────────────────────

  Widget _buildInvalid(AppLocalizations l10n) {
    return AuthScaffold(
      showBack: true,
      onBack: _back,
      bottomBar: NeumorphicButton(
        key: const ValueKey<String>('reset_invalid_cta'),
        label: l10n.resetPasswordInvalidCta,
        onPressed: _requestNewLink,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const VelvetHeader(),
          Center(
            child: Container(
              height: 72,
              width: 72,
              decoration: const BoxDecoration(
                color: BrandColors.base,
                shape: BoxShape.circle,
                boxShadow: VelvetShadows.extrudedSmall,
              ),
              child: const Icon(
                Icons.error_outline,
                color: BrandColors.error,
                size: 30,
              ),
            ),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          Text(
            l10n.resetPasswordInvalidTitle,
            style: VelvetText.heading(),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: VelvetSpacing.sm),
          Text(
            l10n.resetPasswordInvalidDesc,
            style: VelvetText.body(),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
