// Phase 677 (D4, AUTH-108) — the step-up sheet «Підтвердіть, що це ви».
//
// Ported from `docs/signup-designs/SocialSignIn/lib/screens/sign_in_sheets.dart`
// (`StepUpSheet`), on the shipped [VelvetSheetChrome]. Two modes, decided by
// [hasPassword] (a password account NEVER gets provider step-up, B672 D8):
//   password — a password field, «Забули пароль?», «Підтвердити»;
//   provider — «Підтвердити через Google» / «… через Apple».
// M678 (ruling Q2, AUTH-108): the provider is picked from the account's LINKED
// identities (an Apple-only no-password account steps up with Apple, never
// Google): the caller may pass [provider]; otherwise the sheet reads the list.
//
// TIMING (R-MS12): the Google `authenticate()` runs AT SUBMIT, never when the
// sheet opens, and its token is never cached — it is at most a few seconds old
// at the server (AUTH-108 allows 5 min). The caller supplies [onSubmit]: it
// performs the guarded action with the proof. The sheet renders the two
// failures it can recover from IN PLACE and stays open:
//   `CURRENT_PASSWORD_INVALID` → the wrong-password copy under the field;
//   `REAUTH_INVALID`           → «Оберіть Google-акаунт o***@…».
// Any other failure closes the sheet and is rethrown by [showReauthSheet] for
// the caller to render. After a refused password the sheet re-reads the user
// (AUTH-143: the tenth refusal ends the session server-side but answers like
// the other nine) and says why if the session is gone. Single flight: a second submit while one runs is
// ignored.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../core/widgets/pressable_surface.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/feedback/show_velvet_snack.dart';
import '../../../../shared/widgets/velvet_banner.dart';
import '../../../../shared/widgets/velvet_sheet.dart';
import '../../data/auth_repository_provider.dart';
import '../../data/social_sign_in_service.dart';
import '../../domain/auth_session.dart';
import '../../domain/linked_identity.dart';
import '../../domain/social_provider.dart';
import '../../domain/step_up.dart';
import '../auth_notifier.dart';
import '../change_password_entry.dart';
import 'social_sign_in_button.dart';

/// Opens the step-up sheet. Resolves `true` once [onSubmit] succeeded, `false`
/// when the user cancelled (or left through «Забули пароль?», which opens the
/// signed-in change-password code flow, never `/forgot-password`). Throws the
/// [Failure] [onSubmit] threw when the sheet could not render it itself.
///
/// [purpose] is the localised «щоб …» tail (e.g. `reauthPurposeUnlink`);
/// [linkedMaskedEmail] feeds the wrong-account banner. [provider] pins the
/// step-up provider of a no-password account (`null` = read the linked
/// identities; Google when none is known).
Future<bool> showReauthSheet(
  BuildContext context, {
  required bool hasPassword,
  required String purpose,
  required Future<void> Function(StepUp stepUp) onSubmit,
  String? linkedMaskedEmail,
  SocialProvider? provider,
}) async {
  final Object? result = await showVelvetSheet<Object>(
    context,
    isScrollControlled: true,
    // No swipe-away: a drag pops past PopScope while onSubmit may be in flight.
    enableDrag: false,
    builder: (_) => ReauthSheet(
      hasPassword: hasPassword,
      purpose: purpose,
      onSubmit: onSubmit,
      linkedMaskedEmail: linkedMaskedEmail,
      provider: provider,
    ),
  );
  switch (result) {
    case _ReauthFailed(:final Failure failure):
      throw failure;
    case _ReauthForgot():
    case _ReauthCreatePassword():
      // «Забули пароль?» → change-password code flow; MS-Q2 «Створити пароль»
      // → the same AUTH-107 code flow in its create variant (no step-up).
      if (!context.mounted) return false;
      try {
        await startChangePasswordFlow(
          context,
          create: result is _ReauthCreatePassword,
        );
      } on Object catch (e) {
        if (context.mounted) {
          showErrorSnack(
            context,
            e is Failure
                ? e.userMessage(context)
                : AppLocalizations.of(context).errUnknown,
          );
        }
      }
      return false;
    case _ReauthDone():
      return true;
    default:
      return false;
  }
}

sealed class _ReauthResult {
  const _ReauthResult();
}

final class _ReauthDone extends _ReauthResult {
  const _ReauthDone();
}

final class _ReauthForgot extends _ReauthResult {
  const _ReauthForgot();
}

final class _ReauthCreatePassword extends _ReauthResult {
  const _ReauthCreatePassword();
}

final class _ReauthFailed extends _ReauthResult {
  const _ReauthFailed(this.failure);

  final Failure failure;
}

/// The step-up sheet body (see the file header).
class ReauthSheet extends ConsumerStatefulWidget {
  const ReauthSheet({
    super.key,
    required this.hasPassword,
    required this.purpose,
    required this.onSubmit,
    this.linkedMaskedEmail,
    this.provider,
  });

  final bool hasPassword;
  final String purpose;
  final Future<void> Function(StepUp stepUp) onSubmit;
  final String? linkedMaskedEmail;

  /// The step-up provider (no-password account); `null` = decided from the
  /// linked identities.
  final SocialProvider? provider;

  @override
  ConsumerState<ReauthSheet> createState() => _ReauthSheetState();
}

class _ReauthSheetState extends ConsumerState<ReauthSheet> {
  final TextEditingController _password = TextEditingController();
  String? _passwordError;
  bool _wrongAccount = false;
  String? _googleError;
  bool _busy = false;

  /// A password was refused in this sheet / the «too many attempts» notice ran.
  bool _passwordRefused = false;
  bool _endNoticeShown = false;

  /// Masked address of the identity the sheet itself resolved.
  String? _resolvedMaskedEmail;

  /// How long the after-refusal session check may hold the button.
  static const Duration _sessionCheckLimit = Duration(seconds: 3);

  /// The provider a no-password account steps up with (M678, ruling Q2).
  SocialProvider _provider = SocialProvider.google;

  /// A no-password account's linked identities are still being read (or the
  /// read failed): the provider button stays inert until they resolve.
  bool _resolving = false;
  bool _resolveFailed = false;

  @override
  void initState() {
    super.initState();
    _provider = widget.provider ?? SocialProvider.google;
    _password.addListener(_onPasswordChanged);
    if (!widget.hasPassword && widget.provider == null) {
      _resolving = true;
      _resolveProvider();
    }
  }

  /// AUTH-108: the token must be of a provider LINKED to this account — Google
  /// when it is linked, Apple only when it is the sole linked one. The button
  /// stays disabled until this resolves; a failed read shows the error with a
  /// retry — never a silent Google default.
  Future<void> _resolveProvider() async {
    setState(() {
      _resolving = true;
      _resolveFailed = false;
      _googleError = null;
    });
    try {
      final List<LinkedIdentity> list = await ref
          .read(authRepositoryProvider)
          .identities();
      if (!mounted) return;
      final bool google = list.any(
        (LinkedIdentity i) => i.provider == SocialProvider.google,
      );
      final bool apple = list.any(
        (LinkedIdentity i) => i.provider == SocialProvider.apple,
      );
      setState(() {
        _resolving = false;
        if (apple && !google) _provider = SocialProvider.apple;
        for (final LinkedIdentity i in list) {
          if (i.provider == _provider) _resolvedMaskedEmail = i.maskedEmail;
        }
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _resolveFailed = true;
        _googleError = AppLocalizations.of(context).socialErrFailed(
          socialProviderName(AppLocalizations.of(context), _provider),
        );
      });
    }
  }

  @override
  void dispose() {
    _password
      ..removeListener(_onPasswordChanged)
      ..dispose();
    super.dispose();
  }

  void _onPasswordChanged() {
    // Submit enablement follows the field; an old error clears on typing.
    setState(() => _passwordError = null);
  }

  /// MS-Q2 (AUTH-D33): Android + Apple-only account with no password — no
  /// Apple flow exists, so the sheet offers only «Створити пароль».
  bool get _applePasswordNeeded =>
      !widget.hasPassword &&
      _provider == SocialProvider.apple &&
      defaultTargetPlatform == TargetPlatform.android;

  bool get _canSubmit =>
      !_busy && (!widget.hasPassword || _password.text.isNotEmpty);

  Future<void> _submit() async {
    if (_busy || ref.read(authProvider.notifier).logoutInFlight) return;
    if (!widget.hasPassword && (_resolving || _resolveFailed)) return;
    // MS-Q2: no Apple flow on Android (AUTH-D33) — the plugin is never called
    // there; the sheet shows «Створити пароль» instead.
    if (_applePasswordNeeded) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (widget.hasPassword && _password.text.isEmpty) {
      setState(() => _passwordError = l10n.reauthPasswordRequired);
      return;
    }
    setState(() {
      _busy = true;
      _wrongAccount = false;
      _googleError = null;
    });
    final StepUp stepUp;
    if (widget.hasPassword) {
      stepUp = PasswordStepUp(_password.text);
    } else {
      // AT SUBMIT (R-MS12): a fresh token, used once, never cached.
      final SocialAuthAttempt attempt = await ref
          .read(socialServiceForProvider(_provider))
          .authenticateForReauth();
      if (!mounted) return;
      switch (attempt) {
        case SocialCredential(:final SocialProvider provider, :final token):
          stepUp = ReauthStepUp(provider: provider, token: token);
        case SocialSignInCancelled():
          setState(() => _busy = false);
          return;
        case SocialSignInUnavailable():
          setState(() {
            _busy = false;
            _googleError = l10n.socialErrUnavailableDevice(
              socialProviderName(l10n, _provider),
            );
          });
          return;
        case SocialSignInFailed():
          setState(() {
            _busy = false;
            _googleError = l10n.socialErrFailed(
              socialProviderName(l10n, _provider),
            );
          });
          return;
      }
    }
    try {
      await widget.onSubmit(stepUp);
      if (!mounted) return;
      ModalRoute.of(context)?.navigator?.pop<Object>(const _ReauthDone());
    } on CurrentPasswordInvalidFailure {
      if (!mounted) return;
      setState(() {
        _passwordRefused = true;
        _passwordError = l10n.errCurrentPasswordInvalid;
      });
      // Still busy: an ended session is rejected here and signs out.
      final AuthNotifier auth = ref.read(authProvider.notifier);
      final Future<void> check = auth.refreshUser(force: true);
      await check.timeout(_sessionCheckLimit, onTimeout: () {});
      if (!mounted) return;
      // The limit is for the check, never for a logout: stay busy (and closed
      // to back / swipe) so the notice is not lost. It has limits of its own.
      if (auth.logoutInFlight) {
        await check;
        if (!mounted) return;
      }
      setState(() => _busy = false);
    } on SocialAuthFailure catch (f) {
      if (!mounted) return;
      if (f.isSilent) {
        // The user dismissed Google's own picker (link flow): nothing to say,
        // the sheet stays open.
        setState(() => _busy = false);
        return;
      }
      if (f.code == SocialAuthErrorCode.reauthInvalid) {
        setState(() {
          _busy = false;
          _wrongAccount = true;
        });
        return;
      }
      ModalRoute.of(context)?.navigator?.pop<Object>(_ReauthFailed(f));
    } on Failure catch (f) {
      if (!mounted) return;
      ModalRoute.of(context)?.navigator?.pop<Object>(_ReauthFailed(f));
    } on Object {
      // A non-Failure throw (e.g. a PlatformException from secure storage):
      // never leave the sheet spinning; the raw error is neither shown nor
      // logged (it may carry token material).
      if (!mounted) return;
      ModalRoute.of(
        context,
      )?.navigator?.pop<Object>(const _ReauthFailed(UnknownFailure()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? known = widget.linkedMaskedEmail ?? _resolvedMaskedEmail;
    final String? email = known == null || known.isEmpty ? null : known;
    ref.listen<AsyncValue<AuthSession>>(authProvider, (_, next) {
      if (_passwordRefused &&
          !_endNoticeShown &&
          next.value is Unauthenticated) {
        _endNoticeShown = true;
        // The root overlay keeps the notice on screen over sign-in.
        showErrorSnack(context, l10n.reauthTooManyAttempts);
      }
    });
    return PopScope(
      // Audit LOW: never dismissible while onSubmit is in flight — a server
      // success must reach the caller (disconnect, refresh, snackbar).
      canPop: !_busy,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: VelvetSheetChrome(
          key: const ValueKey<String>('step_up_sheet'),
          title: l10n.reauthTitle,
          subtitle: l10n.reauthSubtitle(widget.purpose),
          children: <Widget>[
            if (widget.hasPassword) ...<Widget>[
              NeumorphicTextField(
                key: const ValueKey<String>('step_up_password'),
                label: l10n.reauthPasswordLabel,
                controller: _password,
                hintText: '••••••••',
                obscureToggle: true,
                maxLength: 128,
                textInputAction: TextInputAction.done,
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                autofillHints: const <String>[AutofillHints.password],
                errorText: _passwordError,
                onSubmitted: (_) => _submit(),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey<String>('step_up_forgot'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _busy
                      ? null
                      : () => ModalRoute.of(
                          context,
                        )?.navigator?.pop<Object>(const _ReauthForgot()),
                  child: Text(
                    l10n.loginForgotPassword,
                    style: VelvetText.link(),
                  ),
                ),
              ),
              NeumorphicButton(
                key: const ValueKey<String>('reauth-submit'),
                label: l10n.reauthConfirm,
                loading: _busy,
                onPressed: _canSubmit ? _submit : null,
              ),
            ] else if (_applePasswordNeeded) ...<Widget>[
              Text(
                l10n.reauthApplePasswordNeeded,
                key: const ValueKey<String>('step_up_apple_password_needed'),
                style: VelvetText.body(),
              ),
              const SizedBox(height: VelvetSpacing.sm),
              NeumorphicButton(
                key: const ValueKey<String>('step_up_create_password'),
                label: l10n.reauthCreatePassword,
                onPressed: () => ModalRoute.of(
                  context,
                )?.navigator?.pop<Object>(const _ReauthCreatePassword()),
              ),
            ] else if (_resolving) ...<Widget>[
              // Provider not known yet: no button until the read resolves
              // (never a Google button that flips to Apple).
              const SizedBox(
                key: ValueKey<String>('step_up_resolving'),
                height: VelvetSizes.cta,
                child: Center(child: ActionSpinner()),
              ),
            ] else ...<Widget>[
              if (_wrongAccount) ...<Widget>[
                VelvetBanner(
                  key: const ValueKey<String>('step_up_wrong_account'),
                  icon: Icons.person_off_outlined,
                  color: BrandColors.error,
                  message: _provider == SocialProvider.apple
                      ? (email == null
                            ? l10n.reauthWrongAccountAppleNoEmail
                            : l10n.reauthWrongAccountApple(email))
                      : (email == null
                            ? l10n.reauthWrongAccountNoEmail
                            : l10n.reauthWrongAccount(email)),
                ),
                const SizedBox(height: VelvetSpacing.xs),
              ],
              if (_googleError != null) ...<Widget>[
                VelvetBanner(
                  key: const ValueKey<String>('step_up_google_error'),
                  icon: Icons.error_outline_rounded,
                  color: BrandColors.error,
                  message: _googleError!,
                ),
                const SizedBox(height: VelvetSpacing.xs),
              ],
              SocialSignInButton(
                provider: _provider,
                label: _provider == SocialProvider.apple
                    ? l10n.reauthConfirmWithApple
                    : l10n.reauthConfirmWithGoogle,
                surfaceKey: ValueKey<String>('reauth-${_provider.name}'),
                loading: _busy,
                onPressed: _busy || _resolveFailed ? null : _submit,
              ),
              if (_resolveFailed)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const ValueKey<String>('step_up_retry'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: _resolveProvider,
                    child: Text(l10n.retryLabel, style: VelvetText.link()),
                  ),
                ),
            ],
            const SizedBox(height: VelvetSpacing.xs),
            Center(
              child: TextButton(
                key: const ValueKey<String>('step_up_cancel'),
                onPressed: _busy
                    ? null
                    : () =>
                          ModalRoute.of(context)?.navigator?.pop<Object>(null),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: Text(
                  l10n.cancel,
                  style: VelvetText.link().copyWith(color: BrandColors.muted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
