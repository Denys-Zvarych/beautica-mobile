// Phase 2.5 — Login screen — VelvetTouch neumorphic redesign.
//
// Replaces the old glassmorphism design (dark espresso bg, BackdropFilter glass
// cards, gradient CTA) with the VelvetTouch light-mode neumorphic system:
//   - AuthScaffold from presentation/widgets/ (base #E6DDD0, no blur).
//   - VelvetHeader (logo pillow + wordmark).
//   - NeumorphicTextField for email and password.
//   - NeumorphicButton for the primary CTA.
//   - AuthBanner for inline EMAIL_NOT_VERIFIED feedback.
//   - No Form wrapper — validation is inline via errorText params.
//   - No BackdropFilter, no glassmorphism, no AuthGradientBackground.
//
// Business logic and navigation are unchanged:
//   1. Validate fields locally; show errorText on each NeumorphicTextField.
//   2. Call authProvider.notifier.login(identifier, password). M515 (AUTH-46):
//      one «Телефон або email» field — «@» → email, else normalised to
//      `+380…`; a non-UA-mobile value is refused inline before any request.
//      The field keeps its `login_email` key (49 test / E2E finders).
//   3. On success → context.go(RouteNames.home).
//   4. On EMAIL_NOT_VERIFIED → show inline AuthBanner; banner action navigates
//      to /verification.
//   5. On any other error → VelvetSnack (error variant) with localised message.
//
// ScreenProtector is kept for security (mobile-security MS-1).
// All user-facing strings go through AppLocalizations.

import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';

import '../../../core/errors/failures.dart';
import '../../../core/security/screen_protection.dart';
import '../../../core/theme/brand_colors.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../core/widgets/neumorphic.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/role_home.dart';
import '../../../routing/route_names.dart';
import '../../../shared/feedback/show_velvet_snack.dart';
import '../../../shared/widgets/prompt_link_text.dart';
import '../../../shared/validators/identifier_classifier.dart';
import '../../../shared/validators/password_validator.dart';
import '../domain/social_provider.dart';
import '../domain/social_sign_in_result.dart';
import '../domain/user_role.dart';
import '../state/login_notice_notifier.dart';
import '../state/register_draft_notifier.dart';
import 'auth_notifier.dart';
import 'auth_selectors.dart';
import 'social_flow_provider.dart';
import 'social_buttons_provider.dart';
import 'social_providers_provider.dart';
import 'widgets/auth_scaffold.dart';
import 'widgets/social_account_exists_dialog.dart';
import 'widgets/social_error_banner.dart';
import 'widgets/social_link_banner.dart';
import 'widgets/social_sign_in_button.dart';

// ---------------------------------------------------------------------------
// LoginScreen
// ---------------------------------------------------------------------------

/// Login screen — VelvetTouch neumorphic design.
///
/// Submits to [AuthNotifier.login]. On [AuthSession.authenticated] navigates
/// to [RouteNames.home]. On EMAIL_NOT_VERIFIED shows an inline [AuthBanner]
/// instead of a snack. On all other errors surfaces [Failure.userMessage]
/// via [showErrorSnack].
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  // ---------------------------------------------------------------------------
  // Controllers & field-level error state
  // ---------------------------------------------------------------------------

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  String? _emailError;
  String? _passwordError;

  bool _showUnverified = false;
  String? _unverifiedEmail;

  // Invite-accept post-success design (2026-09-01): a one-shot hand-off
  // notice from a spent/unreachable invite (or verify) flow, read once on
  // mount and cleared on the first frame so a later, unrelated login never
  // re-shows it.
  LoginNoticeState? _notice;

  // Phase 676 — Google sign-in: the button's busy flag and the last failure
  // (null = none; a dismissed sheet never sets it).
  bool _googleLoading = false;
  bool _appleLoading = false;

  /// M678 — the provider of the latest social tap (the banner's retry).
  SocialProvider _lastSocial = SocialProvider.google;
  Failure? _socialError;

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  // Captured in initState so dispose() never touches `ref` — under Riverpod
  // 3.x using `ref` in dispose() throws. Hold the keepAlive manager instead.
  late final ScreenProtectionManager _screenProtection;

  // Same capture pattern as [_screenProtection]: grabbed once here so the
  // post-frame callback below (see [initState]) can clear the notice
  // without going through `ref`, which is unsafe once this State may have
  // been disposed.
  late final LoginNotice _loginNotice;

  @override
  void initState() {
    super.initState();
    // SEC MEDIUM: ref-counted screenshot guard (single app-wide owner;
    // the manager is internally !kDebugMode-guarded).
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
    _loginNotice = ref.read(loginNoticeProvider.notifier);

    _notice = ref.read(loginNoticeProvider);
    final noticeEmail = _notice?.email;
    if (noticeEmail != null && noticeEmail.isNotEmpty) {
      // LOW (2026-09-01 audit pass) — considered and accepted: the prefilled
      // address stays in _emailController for the screen's lifetime after
      // the one-shot notice above is cleared. No code change: this is not
      // materially different from the exposure of a normal login screen
      // once a person has typed their own address into it — both leave
      // plaintext in a visible TextField for as long as the screen is
      // mounted, and obscuring only the invite-prefilled case would defeat
      // the prefill's purpose (letting the invited user complete login)
      // without closing a real gap, since typing it manually leaves the
      // same exposure.
      _emailController.text = noticeEmail;
    }

    // LOW (2026-09-01 audit pass) — backstop for a mount disposed before its
    // first frame paints. [WidgetsBinding.addPostFrameCallback] fires after
    // the next drawn frame at the BINDING level, independent of whether
    // *this* State has since been disposed — the callback here closes over
    // `_loginNotice` (a plain captured object), not over `ref`/`context`, so
    // it keeps running even if this widget is gone by then. Because
    // `loginNoticeProvider` is `keepAlive` and has no other invalidation
    // path, without this a notice (reason + email) from a mount that never
    // painted would otherwise leak into a later, unrelated LoginScreen
    // mount. [LoginNotice.clear] is idempotent, so an unconditional call is
    // safe.
    //
    // Two alternatives were tried and rejected — both break this file's own
    // widget-test suite, confirmed by running it:
    //   - Calling `_loginNotice.clear()` synchronously in `dispose()`
    //     throws: Riverpod's `_debugCanModifyProviders` guard treats
    //     widget-tree teardown as still "building" and raises "Tried to
    //     modify a provider while the widget tree was building".
    //   - Deferring that dispose()-time call via `Future(() {...})` —
    //     Riverpod's own suggested workaround for the error above — trades
    //     the crash for a `Timer` (`Future(...)` is `Timer.run` under the
    //     hood) that `flutter_test` flags as a leaked pending timer across
    //     the test boundary.
    // Keeping the clear here, unconditional on `mounted`, reaches the same
    // outcome through a path both Riverpod and flutter_test already
    // support — no `dispose()`-time provider mutation at all.
    WidgetsBinding.instance.addPostFrameCallback((_) => _loginNotice.clear());

    // Phase 676 (AUTH-E08) — arriving in link mode with the full identifier
    // already known (the sign-up wizard promoted its ticket): prefill it.
    _prefillLinkIdentifier(ref.read(socialFlowProvider));
  }

  void _prefillLinkIdentifier(SocialFlowState flow) {
    final String? identifier = flow.isLink ? flow.linkIdentifier : null;
    if (identifier != null && _emailController.text != identifier) {
      _emailController.text = identifier;
    }
  }

  @override
  void dispose() {
    _screenProtection.release();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Submit logic
  // ---------------------------------------------------------------------------

  /// Synchronous single-flight guard for the WHOLE [_submit], set before the
  /// first `await`. The CTA's `onPressedAsync` busy flag guards only taps on
  /// the button: the password field's keyboard `onSubmitted` calls [_submit]
  /// directly, so Enter plus a same-frame tap started two concurrent logins —
  /// the second overwrote the stored refresh token and orphaned the first.
  bool _submitInFlight = false;

  /// M688 (M-P1) — a provider sheet / exchange is running: no password login
  /// and no leaving the screen.
  bool get _socialBusy => _googleLoading || _appleLoading;

  /// M691 (D11) — the busy flags are cleared just before a session is adopted,
  /// so a second tap or the keyboard's done key in the same frame is refused
  /// by the auth state itself.
  bool get _sessionBusy => ref.read(authProvider).isLoading;

  /// M691 (D11) — drops a social flow and a sign-up draft left over from an
  /// unfinished sign-up (or link mode), so neither reaches what comes next.
  void _dropSocialLeftovers() {
    if (!ref.read(socialFlowProvider).isIdle) {
      unawaited(ref.read(socialFlowProvider.notifier).abandon());
    }
    ref.read(registerDraftProvider.notifier).reset();
  }

  /// M691 (D11) — the user's own exits from link mode empty the form: the
  /// password, and the identifier when it is the locked phone of that account.
  /// Call BEFORE `abandon()`. Not in the `ref.listen`: a failed fallback login
  /// also ends link mode and must keep what was typed.
  void _clearLinkForm() {
    final SocialFlowState flow = ref.read(socialFlowProvider);
    if (!flow.isLink) return;
    _passwordController.clear();
    if (_emailController.text == flow.linkIdentifier) _emailController.clear();
  }

  /// «Зареєструватися»: the role screen opens with no role chosen and no flow.
  void _openSignup() {
    if (_socialBusy || _submitInFlight || _sessionBusy) return;
    _clearLinkForm();
    _dropSocialLeftovers();
    unawaited(context.pushOnce(RouteNames.registerRole));
  }

  Future<void> _submit() async {
    if (_submitInFlight || _socialBusy || _sessionBusy) return;
    _submitInFlight = true;
    try {
      await _runSubmit();
    } finally {
      _submitInFlight = false;
    }
  }

  Future<void> _runSubmit() async {
    final l10n = AppLocalizations.of(context);

    // Inline validation — sets errorText on each NeumorphicTextField.
    final emailErr = validateIdentifier(_emailController.text, l10n);
    final passwordErr = validatePassword(_passwordController.text, l10n);
    if (emailErr != null || passwordErr != null) {
      setState(() {
        _emailError = emailErr;
        _passwordError = passwordErr;
      });
      return;
    }

    // Clear previous errors and unverified banner before a new attempt.
    setState(() {
      _emailError = null;
      _passwordError = null;
      _socialError = null;
      if (_showUnverified) _showUnverified = false;
    });

    final email = normalizeIdentifier(_emailController.text);
    final password = _passwordController.text;

    // Phase 676 — link mode: the same credentials, but the server also links
    // the Google identity of the ticket (`/auth/social/link-login`).
    final bool linking = ref.read(socialFlowProvider).isLink;
    // M691 (D11) — a password login ends an unfinished social sign-up. With no
    // sign-up flow the draft stays (the email-code path still reads it).
    if (ref.read(socialFlowProvider).isSignup) _dropSocialLeftovers();
    final String linkedName = socialProviderName(
      l10n,
      ref.read(socialFlowProvider).provider,
    );
    SocialLinkOutcome? outcome;
    if (linking) {
      outcome = await ref
          .read(authProvider.notifier)
          .socialLinkLogin(identifier: email, password: password);
    } else {
      await ref.read(authProvider.notifier).login(email, password);
    }

    if (!mounted) return;

    final authState = ref.read(authProvider);
    authState.when(
      data: (_) {
        // The link snack outlives this screen: a CLIENT lands under the shell's
        // bottom nav, every other role does not.
        final double snackInset =
            ref.read(currentUserProvider)?.role == UserRole.client
            ? VelvetSizes.bottomNavClearanceClient
            : 0;
        switch (outcome) {
          case SocialLinkOutcome.linked:
            showSuccessSnack(
              context,
              l10n.socialLinkedSnack(linkedName),
              bottomInset: snackInset,
            );
          case SocialLinkOutcome.signedInNotLinked:
            showInfoSnack(
              context,
              l10n.socialSignedInNotLinked(linkedName),
              bottomInset: snackInset,
            );
          case SocialLinkOutcome.signedInProviderInUse:
            showInfoSnack(
              context,
              l10n.socialSignedInProviderInUse(linkedName),
              bottomInset: snackInset,
            );
          case null:
            break;
        }
        _goToRoleHome();
      },
      loading: () {
        // Still loading — shouldn't happen right after await; guard only.
      },
      error: (e, _) {
        // EMAIL_NOT_VERIFIED: show inline banner instead of SnackBar.
        // MEDIUM-2 (mobile-security 2026-05-24): use the typed `emailNotVerified`
        // field set by ErrorMapperInterceptor — never probe `cause.toString()` for
        // the sub-code because that couples UI to the internal DioException shape.
        if (e is UnauthorizedFailure && e.emailNotVerified) {
          setState(() {
            _showUnverified = true;
            _unverifiedEmail = email;
          });
          return;
        }
        // M688 (D2) — the account has no password yet: stay in link mode and
        // explain inline.
        if (e is SocialAuthFailure &&
            e.code == SocialAuthErrorCode.passwordNotSet) {
          setState(() => _socialError = e);
          return;
        }
        final message = e is Failure ? e.userMessage(context) : l10n.errUnknown;
        showErrorSnack(context, message);
      },
    );
  }

  /// Lands on the role's home after a session was established (password login,
  /// link login or a Google sign-in).
  void _goToRoleHome({bool savePassword = true}) {
    if (kDebugMode) {
      log('Login screen: navigating to home', name: 'auth.login', level: 800);
    }
    // Signal the OS password manager to save the credential — never after a
    // provider sign-in (M688 M-E10): no password was used.
    TextInput.finishAutofillContext(shouldSave: savePassword);
    final role = ref.read(currentUserProvider)?.role;
    // Phase 13.1 — resolve the landing path through the shared [roleHomePath]
    // helper, the single source of truth shared with the authenticated-on-auth-
    // route gate in auth_redirect.dart. CLIENT lands on the 5-tab client shell
    // at /home. A null role (no current user) falls back to the home shell.
    final destination = role == null ? RouteNames.home : roleHomePath(role);
    context.go(destination);
  }

  // ---------------------------------------------------------------------------
  // Phase 676 — Google sign-in
  // ---------------------------------------------------------------------------

  /// «Google» tap: provider sheet → `POST /auth/social/google` → dispatch the
  /// three outcomes. Single flight (D14); a dismissed sheet is silent (D10).
  Future<void> _onGoogle() => _onSocial(SocialProvider.google);

  /// M678 — the iPhone Apple button (live only when the server enables Apple).
  Future<void> _onApple() => _onSocial(SocialProvider.apple);

  Future<void> _onSocial(SocialProvider provider) async {
    if (_socialBusy || _submitInFlight || _sessionBusy) return;
    setState(() {
      _lastSocial = provider;
      if (provider == SocialProvider.apple) {
        _appleLoading = true;
      } else {
        _googleLoading = true;
      }
      _socialError = null;
    });
    final SocialAttempt attempt = await ref
        .read(socialFlowProvider.notifier)
        .exchange(provider: provider);
    if (!mounted) return;
    setState(() {
      _googleLoading = false;
      _appleLoading = false;
    });
    switch (attempt) {
      case SocialAttemptBusy() || SocialAttemptCancelled():
        return;
      case SocialAttemptError(:final Failure failure):
        if (SocialErrorBanner.isSilent(failure)) return;
        setState(() => _socialError = failure);
        if (failure is SocialAuthFailure &&
            failure.code == SocialAuthErrorCode.providerDisabled) {
          // The kill-switch flipped: re-read the flags so the button follows.
          unawaited(ref.read(socialProvidersProvider.notifier).refresh());
        }
      case SocialAttemptResult(:final SocialSignInResult result):
        await _dispatchSocialResult(result);
    }
  }

  Future<void> _dispatchSocialResult(SocialSignInResult result) async {
    final l10n = AppLocalizations.of(context);
    // M691 (D11) — the user moved to another way in: an old sign-up draft (it
    // can hold a phone and a typed password) goes, before any `await`.
    ref.read(registerDraftProvider.notifier).reset();
    switch (result) {
      case SocialSignedIn(:final user, :final tokens):
        await ref.read(authProvider.notifier).adoptSocialSession(user, tokens);
        if (!mounted) return;
        ref
            .read(authProvider)
            .when(
              data: (_) => _goToRoleHome(savePassword: false),
              loading: () {},
              error: (e, _) => showErrorSnack(
                context,
                e is Failure ? e.userMessage(context) : l10n.errUnknown,
              ),
            );
      case SocialSignupRequired():
        ref.read(socialFlowProvider.notifier).beginSignup(result);
        unawaited(context.pushOnce(RouteNames.registerRole));
      case SocialAccountExists(:final maskedEmail):
        ref.read(socialFlowProvider.notifier).beginLink(result);
        final SocialExistsChoice choice = await showSocialAccountExistsDialog(
          context,
          match: SocialExistsMatch.email,
          target: maskedEmail,
          provider: _lastSocial,
        );
        if (!mounted) return;
        await _onExistsChoice(choice);
    }
  }

  Future<void> _onExistsChoice(SocialExistsChoice choice) async {
    switch (choice) {
      case SocialExistsChoice.signInWithPassword:
        break; // the screen is already in link mode
      case SocialExistsChoice.forgotPassword:
        unawaited(context.pushOnce(RouteNames.forgotPassword));
      case SocialExistsChoice.cancel:
        await _leaveLinkMode();
    }
  }

  /// «×» / «Скасувати» in link mode: the ticket and the provider's device
  /// sign-in state are dropped (D6, D8) and the form returns to password mode.
  Future<void> _leaveLinkMode() async {
    _clearLinkForm();
    // M691 (D11) — the inline error goes with link mode (the `ref.listen` in
    // [build]), not after the provider sign-out.
    await ref.read(socialFlowProvider.notifier).abandon();
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authProvider);
    final isLoading = authState.isLoading;
    // Perf P-7: only the fields this build reads, never the whole state (the
    // ticket changes on `paused` and must not rebuild the screen).
    final bool linkMode = ref.watch(
      socialFlowProvider.select((SocialFlowState s) => s.isLink),
    );
    final String? linkIdentifier = ref.watch(
      socialFlowProvider.select((SocialFlowState s) => s.linkIdentifier),
    );
    final SocialProvider flowProvider = ref.watch(
      socialFlowProvider.select((SocialFlowState s) => s.provider),
    );
    final String flowProviderName = socialProviderName(l10n, flowProvider);
    final String flowMaskedEmail = ref.watch(
      socialFlowProvider.select((SocialFlowState s) => s.maskedEmail),
    );
    // M691 (D2) — «або» follows the buttons, not the error: with no button the
    // banner (if any) stands alone above the form.
    final bool hasButtons =
        !linkMode && ref.watch(socialButtonsProvider).isNotEmpty;
    final Failure? shownError =
        !linkMode &&
            _socialError != null &&
            !SocialErrorBanner.isSilent(_socialError!)
        ? _socialError
        : null;
    // Only an AUTH-E08 phone is a full identifier; an email match gives the
    // server's masked address, which cannot authenticate — the user types it.
    final bool identifierLocked = linkMode && linkIdentifier != null;
    ref.listen<SocialFlowState>(socialFlowProvider, (prev, next) {
      _prefillLinkIdentifier(next);
      // Link mode ended (whatever ended it, M691 D11), or its ticket died
      // (background / expired): back to a normal login.
      final bool linkEnded = (prev?.isLink ?? false) && !next.isLink;
      final bool ticketDied =
          next.isLink && next.ticket == null && prev?.ticket != null;
      if (linkEnded || ticketDied) setState(() => _socialError = null);
    });

    return AuthScaffold(
      showBack: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // ── Logo pillow + wordmark — vertically aligned with wizard icon tiles.
          // No top offset (VelvetHeader.topSpacing removed); SizedBox.lg matches
          // the gap used by role_selection, step_1, step_2, step_3, verification.
          const Center(child: VelvetLogo(compact: true)),
          const SizedBox(height: VelvetSpacing.lg),

          // ── Heading
          Text(
            l10n.loginHeadline,
            style: VelvetText.heading(),
            textAlign: TextAlign.center,
          ),

          const SizedBox(height: VelvetSpacing.sm),

          // ── Sub-text
          Text(
            l10n.loginSubText,
            style: VelvetText.feedback(BrandColors.textSecondary),
            textAlign: TextAlign.center,
          ),

          const SizedBox(height: VelvetSpacing.xl),

          // ── Phase 676 / M691 (D1) — Google / Apple come first, then «або»,
          //    then the form. Hidden in link mode: the user is mid-link.
          if (hasButtons)
            SocialSignInRow(
              showDivider: false,
              googleKey: const ValueKey<String>('login-google'),
              googleLoading: _googleLoading,
              appleKey: const ValueKey<String>('login-apple'),
              appleLoading: _appleLoading,
              enabled: !isLoading,
              onGoogle: _onGoogle,
              onApple: _onApple,
            ),
          // Under the buttons, so the button just tapped does not move.
          if (shownError != null) ...<Widget>[
            if (hasButtons) const SizedBox(height: VelvetSpacing.md),
            SocialErrorBanner(
              failure: shownError,
              onRetry: () => _onSocial(_lastSocial),
            ),
          ],
          if (hasButtons) ...<Widget>[
            const SizedBox(height: VelvetSpacing.md),
            const OrDivider(),
            const SizedBox(height: VelvetSpacing.md),
          ] else if (shownError != null)
            const SizedBox(height: VelvetSpacing.lg),

          // ── Invite-accept hand-off notice (invite-accept post-success
          //    design, 2026-09-01). No action button — the login form below
          //    IS the action. Copy comes from the single
          //    InviteHandoffFailure.userMessage mapping so this banner and
          //    the invite screen's own fallback renderer cannot diverge.
          if (_notice != null) ...<Widget>[
            AuthBanner(
              icon: Icons.info_outline_rounded,
              color: BrandColors.accent,
              message: InviteHandoffFailure(
                reason: _notice!.reason,
              ).userMessage(context),
            ),
            const SizedBox(height: VelvetSpacing.lg),
          ],

          // ── Phase 676 — link-mode banner (Google «G» + the masked email)
          if (linkMode) ...<Widget>[
            SocialLinkBanner(
              provider: flowProvider,
              maskedEmail: flowMaskedEmail,
              onCancel: _leaveLinkMode,
            ),
            const SizedBox(height: VelvetSpacing.lg),
          ],

          // ── EMAIL_NOT_VERIFIED inline banner
          if (_showUnverified) ...<Widget>[
            AuthBanner(
              key: const Key('login-email-not-verified-banner'),
              icon: Icons.mark_email_unread_outlined,
              color: BrandColors.accent,
              message: l10n.loginUnverifiedMessage,
              actionLabel: l10n.loginUnverifiedAction,
              onAction: () => context.pushOnce(
                RouteNames.verification,
                extra: _unverifiedEmail ?? _emailController.text.trim(),
              ),
            ),
            const SizedBox(height: VelvetSpacing.lg),
          ],

          // ── Credential fields — wrapped in AutofillGroup so the OS password
          //    manager can correctly associate email + password as a pair and
          //    offer to save/fill the credential on submit (MASVS-PLATFORM).
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // ── Identifier field — «Телефон або email» (M515, AUTH-46)
                NeumorphicTextField(
                  key: const ValueKey<String>('login_email'),
                  label: l10n.loginIdentifierLabel,
                  controller: _emailController,
                  hintText: l10n.loginIdentifierHint,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  maxLength: 255,
                  prefixIcon: Icon(
                    identifierLocked
                        ? Icons.lock_outline_rounded
                        : Icons.person_outline_rounded,
                  ),
                  helperText: linkMode
                      ? (!identifierLocked && flowMaskedEmail.isNotEmpty
                            ? l10n.socialLinkIdentifierHelperEmail(
                                flowMaskedEmail,
                                flowProviderName,
                              )
                            : l10n.socialLinkIdentifierHelper(flowProviderName))
                      : null,
                  autofillHints: const <String>[
                    AutofillHints.username,
                    AutofillHints.telephoneNumber,
                    AutofillHints.email,
                  ],
                  errorText: _emailError,
                  enabled: !isLoading && !identifierLocked,
                  onChanged: (_) {
                    if (_emailError != null) setState(() => _emailError = null);
                  },
                ),

                const SizedBox(height: VelvetSpacing.md),

                // ── Password field
                NeumorphicTextField(
                  key: const ValueKey<String>('login_password'),
                  label: l10n.loginPasswordLabel,
                  controller: _passwordController,
                  hintText: '••••••••',
                  obscureToggle: true,
                  maxLength: 128,
                  textInputAction: TextInputAction.done,
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  autofillHints: const <String>[AutofillHints.password],
                  errorText: _passwordError,
                  enabled: !isLoading,
                  onChanged: (_) {
                    if (_passwordError != null) {
                      setState(() => _passwordError = null);
                    }
                  },
                  onSubmitted: isLoading ? null : (_) => _submit(),
                ),
              ],
            ),
          ),

          const SizedBox(height: VelvetSpacing.sm),

          // ── Forgot password — right-aligned link
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              key: const ValueKey<String>('login_forgot'),
              onTap: isLoading || _socialBusy
                  ? null
                  : () => context.pushOnce(RouteNames.forgotPassword),
              child: Padding(
                padding: const EdgeInsets.all(VelvetSpacing.xs),
                child: Text(l10n.loginForgotPassword, style: VelvetText.link()),
              ),
            ),
          ),

          const SizedBox(height: VelvetSpacing.lg),

          // ── Primary CTA
          NeumorphicButton(
            key: const ValueKey<String>('login_submit'),
            label: linkMode
                ? l10n.socialLinkSubmit(flowProviderName)
                : l10n.loginSubmit,
            loading: isLoading,
            onPressed: null,
            onPressedAsync: isLoading || _socialBusy ? null : _submit,
          ),

          // M688 (D2) — link mode's inline error (`PASSWORD_NOT_SET`).
          if (linkMode && _socialError != null) ...<Widget>[
            const SizedBox(height: VelvetSpacing.md),
            SocialErrorBanner(failure: _socialError!),
          ],

          const SizedBox(height: VelvetSpacing.lg),

          // ── Sign-up link row — baseline-aligned, wraps at 320 dp / 1.3×.
          PromptLinkText(
            prompt: l10n.loginNoAccount,
            linkLabel: l10n.loginCreateAccount,
            linkKey: const ValueKey<String>('login_signup'),
            onTap: isLoading || _socialBusy ? null : _openSignup,
          ),
        ],
      ),
    );
  }
}
