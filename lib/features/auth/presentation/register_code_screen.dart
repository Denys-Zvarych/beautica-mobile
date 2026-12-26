// M515 (AUTH-41) — step 2 of the phone-first registration wizard: the SMS code
// for the phone entered on step 1. The shared [PhoneCodeStep] with the wizard
// header in its `header` slot (preview `RegisterCodeStep`,
// docs/signup-designs/PhoneFirstAuth/lib/screens/register_flow.dart).
//
// «Підтвердити» → `POST /auth/register/phone/otp/verify` → the single-use
// registration ticket is stored in the in-memory draft → /register/password.
//   400 INVALID_CODE              → inline banner under the resend row.
//   409 PHONE_ALREADY_REGISTERED  → back to step 1 with the «Увійти» banner
//                                   (the backend answers it only after the
//                                   code proved ownership, AUTH-42).
// «Надіслати знову» re-sends through the same App Check-guarded endpoint; a
// 429 keeps the cooldown running ([resendCooldownFor], shared with
// ContactVerifyScreen).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/failures.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/role_home.dart';
import '../../../routing/route_names.dart';
import '../../../shared/feedback/show_velvet_snack.dart';
import '../../../shared/formatters/ua_phone_input_formatter.dart';
import '../../../shared/util/mask_phone.dart';
import '../domain/auth_tokens.dart';
import '../domain/social_sign_in_result.dart';
import '../domain/user.dart';
import '../domain/user_role.dart';
import '../state/register_draft_notifier.dart';
import 'auth_notifier.dart';
import 'auth_selectors.dart';
import 'phone_code_resend_cooldown.dart';
import 'register_flow_shell.dart';
import 'social_flow_provider.dart';
import 'widgets/auth_icon_tile.dart';
import 'widgets/social_account_exists_dialog.dart';
import 'widgets/social_error_banner.dart';
import 'widgets/phone_code_step.dart';

/// Step 2 of the phone-first registration wizard — the SMS code.
class RegisterCodeScreen extends ConsumerStatefulWidget {
  const RegisterCodeScreen({super.key});

  @override
  ConsumerState<RegisterCodeScreen> createState() => _RegisterCodeScreenState();
}

class _RegisterCodeScreenState extends ConsumerState<RegisterCodeScreen> {
  String? _codeError;

  String get _phone => ref.read(registerDraftProvider)?.phone ?? '';

  Future<void> _confirm(String code, String _) async {
    final String phone = _phone;
    if (phone.isEmpty) {
      context.go(RouteNames.register);
      return;
    }
    try {
      // D-dev2b — the ticket was dropped (the draft stays): re-run Google
      // in place BEFORE the verify, once per attempt. Null = stay on the step.
      if (!await _ensureSocialTicket()) return;
      // Phase 676 — a Google sign-up sends its ticket so the server can promote
      // it to an account-exists ticket when this phone already has an account
      // (AUTH-E08). Null for every password registration.
      final SocialFlowState flow = ref.read(socialFlowProvider);
      final String? socialTicket = flow.isSignup
          ? ref.read(socialFlowProvider.notifier).liveTicket()
          : null;
      final String ticket = await ref
          .read(authProvider.notifier)
          .verifyRegistrationCode(
            phone: phone,
            code: code,
            socialTicket: socialTicket,
          );
      if (!mounted) return;
      ref.read(registerDraftProvider.notifier).setRegistrationTicket(ticket);
      // A Google sign-up has no password: the name step follows the code.
      context.go(
        flow.isSignup ? RouteNames.registerStep2 : RouteNames.registerPassword,
      );
    } on PhoneIdentityFailure catch (f) {
      if (!mounted) return;
      if (f.code == PhoneIdentityErrorCode.phoneAlreadyRegistered) {
        if (ref.read(socialFlowProvider).isSignup) {
          await _onPhoneHasAccount(phone);
          return;
        }
        // `extra`, never a query param (kSensitiveQueryKeys).
        context.go(RouteNames.register, extra: f.code);
        return;
      }
      setState(() => _codeError = f.userMessage(context));
    } on NetworkFailure catch (f) {
      if (!mounted) return;
      if (f.mayHaveReachedServer) {
        // DC-A: the verify burns the code server-side; a lost response leaves
        // no way forward but a new code. Inline (no snack), never auto-resent.
        setState(
          () => _codeError = AppLocalizations.of(
            context,
          ).registerCodeVerifyInterrupted,
        );
        return;
      }
      showErrorSnack(context, f.userMessage(context));
    } on ServerFailure catch (f) {
      if (!mounted) return;
      if (f.statusCode == 503) {
        // DC-L (AUTH-96): OTP bookkeeping failed server-side and the code
        // stays valid — inline, the entered code is kept so a re-tap retries.
        setState(() => _codeError = f.userMessage(context));
        return;
      }
      showErrorSnack(context, f.userMessage(context));
    } on Failure catch (f) {
      if (!mounted) return;
      showErrorSnack(context, f.userMessage(context));
    }
  }

  /// D-dev2b — returns `true` when the verify may proceed (no social draft, a
  /// live ticket, or a fresh ticket from the in-place re-run). `false` = this
  /// handler is done: stayed on the step (cancel / failure, draft kept),
  /// signed in, or abandoned to the account-exists dialog.
  Future<bool> _ensureSocialTicket() async {
    final SocialFlowState flow = ref.read(socialFlowProvider);
    if (!flow.isSignup ||
        ref.read(socialFlowProvider.notifier).liveTicket() != null) {
      return true;
    }
    final SocialFlow notifier = ref.read(socialFlowProvider.notifier);
    final SocialAttempt attempt = await notifier.exchange(
      provider: flow.provider,
    );
    if (!mounted) return false;
    switch (attempt) {
      case SocialAttemptBusy() || SocialAttemptCancelled():
        return false;
      case SocialAttemptError(:final Failure failure):
        if (!SocialErrorBanner.isSilent(failure)) {
          showErrorSnack(context, failure.userMessage(context));
        }
        return false;
      case SocialAttemptResult(:final SocialSignInResult result):
        switch (result) {
          case SocialSignupRequired() && final fresh:
            notifier.replaceTicket(fresh);
            return true;
          case SocialSignedIn(:final User user, :final AuthTokens tokens):
            await ref
                .read(authProvider.notifier)
                .adoptSocialSession(user, tokens);
            if (!mounted) return false;
            // The sign-up draft is moot: the identity was already an account.
            ref.read(registerDraftProvider.notifier).reset();
            final UserRole? role = ref.read(currentUserProvider)?.role;
            context.go(role == null ? RouteNames.home : roleHomePath(role));
            return false;
          case SocialAccountExists(:final String maskedEmail) && final exists:
            notifier.beginLink(exists);
            await showSocialAccountExistsAndRoute(
              context,
              flow: notifier,
              draft: ref.read(registerDraftProvider.notifier),
              match: SocialExistsMatch.email,
              target: maskedEmail,
            );
            return false;
        }
    }
  }

  /// AUTH-E08 — the Google sign-up's phone already has an account: offer the
  /// password sign-in that connects Google to it (the ticket was promoted
  /// server-side), instead of the plain «already registered» redirect.
  Future<void> _onPhoneHasAccount(String phone) async {
    final SocialFlow flow = ref.read(socialFlowProvider.notifier);
    // The ticket may have expired while the verify ran: promote is
    // then a no-op, so the flow is abandoned before the dialog routes (not
    // awaited, M691 D12: only the provider sign-out runs on).
    if (!flow.promoteToLink(phone: phone)) unawaited(flow.abandon());
    await showSocialAccountExistsAndRoute(
      context,
      flow: flow,
      draft: ref.read(registerDraftProvider.notifier),
      match: SocialExistsMatch.phone,
      target: maskPhoneForDisplay(phone),
    );
  }

  Future<int?> _resend() async {
    final String phone = _phone;
    try {
      await ref.read(authProvider.notifier).sendRegistrationCode(phone: phone);
      if (mounted) setState(() => _codeError = null);
      return kPhoneCodeResendCooldownSeconds;
    } on Failure catch (f) {
      if (mounted) setState(() => _codeError = f.userMessage(context));
      // M1 (AUTH-D27 a): a throttled resend keeps the link disabled.
      return resendCooldownFor(f);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final String phone =
        ref.watch(registerDraftProvider.select((d) => d?.phone)) ?? '';
    return PhoneCodeStep(
      onBack: () => context.go(RouteNames.register),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const AuthIconTile(icon: Icons.sms_outlined),
          const SizedBox(height: VelvetSpacing.lg),
          WizardStepChrome(
            step: 2,
            headline: l10n.phoneCodeHeadline,
            totalSteps: kPhoneFirstRegisterSteps,
          ),
        ],
      ),
      description: l10n.phoneCodeSmsDescription,
      target: const UaPhoneInputFormatter()
          .formatEditUpdate(
            TextEditingValue.empty,
            TextEditingValue(text: phone),
          )
          .text,
      codeError: _codeError,
      onCodeChanged: (_) {
        if (_codeError != null) setState(() => _codeError = null);
      },
      onConfirm: _confirm,
      onResend: _resend,
    );
  }
}
