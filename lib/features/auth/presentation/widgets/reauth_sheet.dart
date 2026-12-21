// Phase 677 (D4, AUTH-108) — the step-up sheet «Підтвердіть, що це ви».
//
// Ported from `docs/signup-designs/SocialSignIn/lib/screens/sign_in_sheets.dart`
// (`StepUpSheet`), on the shipped [VelvetSheetChrome]. Two modes, decided by
// [hasPassword] (a password account NEVER gets Google step-up, B672 D8):
//   password — a password field, «Забули пароль?», «Підтвердити»;
//   Google   — «Підтвердити через Google».
//
// TIMING (R-MS12): the Google `authenticate()` runs AT SUBMIT, never when the
// sheet opens, and its token is never cached — it is at most a few seconds old
// at the server (AUTH-108 allows 5 min). The caller supplies [onSubmit]: it
// performs the guarded action with the proof. The sheet renders the two
// failures it can recover from IN PLACE and stays open:
//   `CURRENT_PASSWORD_INVALID` → the wrong-password copy under the field;
//   `REAUTH_INVALID`           → «Оберіть Google-акаунт o***@…».
// Any other failure closes the sheet and is rethrown by [showReauthSheet] for
// the caller to render. Single flight: a second submit while one runs is
// ignored.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/feedback/show_velvet_snack.dart';
import '../../../../shared/widgets/velvet_banner.dart';
import '../../../../shared/widgets/velvet_sheet.dart';
import '../../data/social_sign_in_service.dart';
import '../../domain/social_provider.dart';
import '../../domain/step_up.dart';
import '../change_password_entry.dart';
import 'social_sign_in_button.dart';

/// Opens the step-up sheet. Resolves `true` once [onSubmit] succeeded, `false`
/// when the user cancelled (or left through «Забули пароль?», which opens the
/// signed-in change-password code flow, never `/forgot-password`). Throws the
/// [Failure] [onSubmit] threw when the sheet could not render it itself.
///
/// [purpose] is the localised «щоб …» tail (e.g. `reauthPurposeUnlink`);
/// [linkedMaskedEmail] feeds the wrong-account banner.
Future<bool> showReauthSheet(
  BuildContext context, {
  required bool hasPassword,
  required String purpose,
  required Future<void> Function(StepUp stepUp) onSubmit,
  String? linkedMaskedEmail,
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
    ),
  );
  switch (result) {
    case _ReauthFailed(:final Failure failure):
      throw failure;
    case _ReauthForgot():
      if (!context.mounted) return false;
      try {
        await startChangePasswordFlow(context, create: false);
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
  });

  final bool hasPassword;
  final String purpose;
  final Future<void> Function(StepUp stepUp) onSubmit;
  final String? linkedMaskedEmail;

  @override
  ConsumerState<ReauthSheet> createState() => _ReauthSheetState();
}

class _ReauthSheetState extends ConsumerState<ReauthSheet> {
  final TextEditingController _password = TextEditingController();
  String? _passwordError;
  bool _wrongAccount = false;
  String? _googleError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _password.addListener(_onPasswordChanged);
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

  bool get _canSubmit =>
      !_busy && (!widget.hasPassword || _password.text.isNotEmpty);

  Future<void> _submit() async {
    if (_busy) return;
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
          .read(socialSignInServiceProvider)
          .authenticate();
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
            _googleError = l10n.socialErrUnavailableDevice;
          });
          return;
        case SocialSignInFailed():
          setState(() {
            _busy = false;
            _googleError = l10n.socialErrFailed;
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
        _busy = false;
        _passwordError = l10n.errCurrentPasswordInvalid;
      });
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
    final String? email = widget.linkedMaskedEmail;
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
            ] else ...<Widget>[
              if (_wrongAccount) ...<Widget>[
                VelvetBanner(
                  key: const ValueKey<String>('step_up_wrong_account'),
                  icon: Icons.person_off_outlined,
                  color: BrandColors.error,
                  message: email == null
                      ? l10n.reauthWrongAccountNoEmail
                      : l10n.reauthWrongAccount(email),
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
                provider: SocialProvider.google,
                label: l10n.reauthConfirmWithGoogle,
                surfaceKey: const ValueKey<String>('reauth-google'),
                loading: _busy,
                onPressed: _busy ? null : _submit,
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
