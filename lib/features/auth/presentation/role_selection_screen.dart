// Phase 2.16 — Role selection screen (wizard entry gate). VelvetTouch redesign.
//
// The user picks one of three roles (Client / Salon Owner / Independent Master);
// the choice is written into `registerDraftProvider` via [start] and the wizard
// advances to `/register` (Step 1 — credentials).
//
// This screen is OUTSIDE the wizard ShellRoute — it has its own VelvetHeader +
// headline + login link, and does NOT show the two-dot step progress (the dots
// only appear once the user is inside the wizard).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/failures.dart';
import '../../../core/navigation/single_flight.dart';
import '../../../core/security/screen_protection.dart';
import '../../../core/theme/brand_colors.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../core/widgets/neumorphic.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/route_names.dart';
import '../../../routing/role_home.dart';
import '../../../shared/widgets/velvet_banner.dart';
import '../domain/social_provider.dart';
import '../domain/social_sign_in_result.dart';
import '../domain/user_role.dart';
import '../state/register_draft_notifier.dart';
import 'auth_notifier.dart';
import 'auth_selectors.dart';
import 'social_buttons_provider.dart';
import 'social_flow_provider.dart';
import 'social_providers_provider.dart';
import 'user_role_l10n.dart';
import 'widgets/auth_scaffold.dart';
import 'widgets/social_account_exists_dialog.dart';
import 'widgets/social_error_banner.dart';
import 'widgets/social_sign_in_button.dart';

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

class RoleSelectionScreen extends ConsumerStatefulWidget {
  const RoleSelectionScreen({super.key});

  @override
  ConsumerState<RoleSelectionScreen> createState() =>
      _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends ConsumerState<RoleSelectionScreen> {
  UserRole? _selectedRole;

  // Phase 676 — Google from the role screen: busy flag + last failure.
  bool _googleLoading = false;
  bool _appleLoading = false;

  /// M678 — the provider of the latest social tap (the banner's retry).
  SocialProvider _lastSocial = SocialProvider.google;
  Failure? _socialError;

  // Captured in initState so dispose() never touches `ref` — under Riverpod
  // 3.x using `ref` in dispose() throws. Hold the keepAlive manager instead.
  late final ScreenProtectionManager _screenProtection;

  @override
  void initState() {
    super.initState();
    // SEC MEDIUM: ref-counted screenshot guard (single app-wide owner;
    // the manager is internally !kDebugMode-guarded).
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
    // Preselect the role from the draft when the user returns here via the
    // Step 1 "← Назад" link (the draft survives a single-step back). On a
    // fresh entry the draft is null, so _selectedRole stays null and Continue
    // stays disabled until the user picks.
    _selectedRole = ref.read(registerDraftProvider)?.role;
  }

  @override
  void dispose() {
    _screenProtection.release();
    super.dispose();
  }

  void _continue() {
    final role = _selectedRole;
    if (role == null) return;
    ref.read(registerDraftProvider.notifier).start(role);
    context.go(RouteNames.register);
  }

  // ---------------------------------------------------------------------------
  // Phase 676 — Google sign-up / sign-in from the role screen
  // ---------------------------------------------------------------------------

  /// D-dev2b — social mode follows the sign-up draft (`isSignup`), not the
  /// ticket: `paused` drops the ticket but never ends the draft.
  static bool _isSocialMode(SocialFlowState flow) => flow.isSignup;

  /// A plain role tap: a STALE social flow (a link-mode / ACCOUNT_EXISTS
  /// leftover, no sign-up draft) is abandoned first, so it can never leak into
  /// this password sign-up. A sign-up draft (social mode) is kept.
  void _pickRole(UserRole role) {
    final SocialFlowState flow = ref.read(socialFlowProvider);
    if (!flow.isIdle && !_isSocialMode(flow)) {
      unawaited(ref.read(socialFlowProvider.notifier).abandon());
    }
    setState(() => _selectedRole = role);
  }

  /// Abandons a social sign-up (ticket + provider device state dropped, D6/D8)
  /// and returns to the login screen.
  void _abandonToLogin() {
    unawaited(ref.read(socialFlowProvider.notifier).abandon());
    context.go(RouteNames.login);
  }

  Future<void> _onGoogle() => _onSocial(SocialProvider.google);

  /// M678 — the iPhone Apple button (live only when the server enables Apple).
  Future<void> _onApple() => _onSocial(SocialProvider.apple);

  /// M688 (M-P2) — one social action at a time, until the session is adopted.
  bool get _socialBusy => _googleLoading || _appleLoading;

  void _releaseBusy() {
    if (!mounted || !_socialBusy) return;
    setState(() {
      _googleLoading = false;
      _appleLoading = false;
    });
  }

  Future<void> _onSocial(SocialProvider provider) async {
    if (_socialBusy || _selectedRole == null) return;
    setState(() {
      _lastSocial = provider;
      if (provider == SocialProvider.apple) {
        _appleLoading = true;
      } else {
        _googleLoading = true;
      }
      _socialError = null;
    });
    try {
      final SocialAttempt attempt = await ref
          .read(socialFlowProvider.notifier)
          .exchange(provider: provider);
      if (!mounted) return;
      switch (attempt) {
        case SocialAttemptBusy() || SocialAttemptCancelled():
          return;
        case SocialAttemptError(:final Failure failure):
          if (!SocialErrorBanner.isSilent(failure)) {
            setState(() => _socialError = failure);
          }
          if (failure is SocialAuthFailure &&
              failure.code == SocialAuthErrorCode.providerDisabled) {
            unawaited(ref.read(socialProvidersProvider.notifier).refresh());
          }
        case SocialAttemptResult(:final SocialSignInResult result):
          // Only a sign-in stays busy: the other outcomes open a page / dialog.
          if (result is! SocialSignedIn) _releaseBusy();
          await _dispatch(result);
      }
    } finally {
      _releaseBusy();
    }
  }

  Future<void> _dispatch(SocialSignInResult result) async {
    switch (result) {
      case SocialSignedIn(:final user, :final tokens):
        // The Google account already has a Beautica account: just sign in.
        await ref.read(authProvider.notifier).adoptSocialSession(user, tokens);
        if (!mounted) return;
        // M688 (M-E10): no password was used, so nothing to save.
        TextInput.finishAutofillContext(shouldSave: false);
        final role = ref.read(currentUserProvider)?.role;
        context.go(role == null ? RouteNames.home : roleHomePath(role));
      case SocialSignupRequired():
        ref.read(socialFlowProvider.notifier).beginSignup(result);
        _continue();
      case SocialAccountExists(:final maskedEmail):
        ref.read(socialFlowProvider.notifier).beginLink(result);
        final SocialExistsChoice choice = await showSocialAccountExistsDialog(
          context,
          match: SocialExistsMatch.email,
          target: maskedEmail,
          provider: ref.read(socialFlowProvider.notifier).provider,
        );
        if (!mounted) return;
        switch (choice) {
          case SocialExistsChoice.signInWithPassword:
            context.go(RouteNames.login);
          case SocialExistsChoice.forgotPassword:
            context.go(RouteNames.login);
            unawaited(context.pushOnce(RouteNames.forgotPassword));
          case SocialExistsChoice.cancel:
            await ref.read(socialFlowProvider.notifier).abandon();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Perf P-7: select the fields this build reads, not the whole state.
    final bool socialMode = ref.watch(
      socialFlowProvider.select((SocialFlowState s) => _isSocialMode(s)),
    );
    final String maskedEmail = ref.watch(
      socialFlowProvider.select((SocialFlowState s) => s.maskedEmail),
    );
    final bool showSocialRow =
        !socialMode &&
        (ref.watch(socialButtonsProvider).isNotEmpty || _socialError != null);

    return PopScope(
      // The system back from a social sign-up abandons it (the ticket must not
      // outlive the screen, D6); everywhere else it pops as before.
      canPop: !socialMode,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && socialMode) _abandonToLogin();
      },
      child: _scaffold(context, l10n, maskedEmail, socialMode, showSocialRow),
    );
  }

  Widget _scaffold(
    BuildContext context,
    AppLocalizations l10n,
    String maskedEmail,
    bool socialMode,
    bool showSocialRow,
  ) {
    return AuthScaffold(
      showBack: true,
      onBack: socialMode ? _abandonToLogin : () => context.go(RouteNames.login),
      bottomBar: NeumorphicButton(
        key: const ValueKey<String>('role_continue'),
        label: l10n.registerContinue,
        onPressed: _selectedRole != null && !_socialBusy ? _continue : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // ── Role icon tile (72×72 neumorphic, same chrome as other auth screens)
          Center(
            child: Container(
              height: 72,
              width: 72,
              decoration: const BoxDecoration(
                color: BrandColors.base,
                borderRadius: BorderRadius.all(
                  Radius.circular(VelvetRadii.logoTile),
                ),
                boxShadow: VelvetShadows.extrudedSmall,
              ),
              child: const Icon(
                Icons.manage_accounts_outlined,
                color: BrandColors.accent,
                size: 30,
              ),
            ),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          Text(
            l10n.roleSelectHeadline,
            style: VelvetText.heading(),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: VelvetSpacing.sm),
          Text(l10n.registerSubText, style: VelvetText.body()),
          const SizedBox(height: VelvetSpacing.md),
          // Phase 676 — a Google sign-up in progress names the account.
          if (socialMode) ...<Widget>[
            VelvetBanner(
              key: const ValueKey<String>('google_ticket_banner'),
              icon: Icons.verified_user_outlined,
              color: BrandColors.accent,
              message: l10n.socialTicketBanner(
                socialProviderName(
                  l10n,
                  ref.read(socialFlowProvider.notifier).provider,
                ),
                maskedEmail,
              ),
            ),
            const SizedBox(height: VelvetSpacing.md),
          ],
          NeumorphicTile(
            key: const ValueKey<String>('role_client'),
            icon: Icons.spa_rounded,
            title: UserRole.client.label(l10n),
            subtitle: l10n.intentClientDesc,
            selected: _selectedRole == UserRole.client,
            onTap: () => _pickRole(UserRole.client),
          ),
          const SizedBox(height: VelvetSpacing.sm),
          NeumorphicTile(
            key: const ValueKey<String>('role_salon_owner'),
            icon: Icons.storefront_rounded,
            title: UserRole.salonOwner.label(l10n),
            subtitle: l10n.intentSalonDesc,
            selected: _selectedRole == UserRole.salonOwner,
            onTap: () => _pickRole(UserRole.salonOwner),
          ),
          const SizedBox(height: VelvetSpacing.sm),
          NeumorphicTile(
            key: const ValueKey<String>('role_master'),
            icon: Icons.auto_awesome_rounded,
            title: UserRole.independentMaster.label(l10n),
            subtitle: l10n.intentIndependentDesc,
            selected: _selectedRole == UserRole.independentMaster,
            onTap: () => _pickRole(UserRole.independentMaster),
          ),
          // Phase 676 — Google (enabled once a role is chosen).
          if (showSocialRow) ...<Widget>[
            const SizedBox(height: VelvetSpacing.lg),
            if (_socialError != null) ...<Widget>[
              SocialErrorBanner(
                failure: _socialError!,
                onRetry: () => _onSocial(_lastSocial),
                shortProviderCopy: true,
              ),
              const SizedBox(height: VelvetSpacing.md),
            ],
            SocialSignInRow(
              googleKey: const ValueKey<String>('role-google'),
              googleLoading: _googleLoading,
              appleKey: const ValueKey<String>('role-apple'),
              appleLoading: _appleLoading,
              enabled: _selectedRole != null && !_socialBusy,
              onGoogle: _onGoogle,
              onApple: _onApple,
            ),
            if (_selectedRole == null)
              Padding(
                padding: const EdgeInsets.only(top: VelvetSpacing.sm),
                child: Text(
                  l10n.socialSelectRoleFirst,
                  style: VelvetText.feedbackMutedSm,
                  textAlign: TextAlign.center,
                ),
              ),
          ],
          const SizedBox(height: VelvetSpacing.md),
          // "Вже є акаунт? Увійти" login link.
          Center(
            child: GestureDetector(
              key: const ValueKey<String>('role_login_link'),
              onTap: () {
                // Security — clear any in-flight draft (e.g. the user came here
                // from Step 1 via the back link). The wizard hasn't filled
                // credentials yet on this screen, but the role choice itself is
                // part of the draft and must not survive a "let me log in
                // instead" detour.
                ref.read(registerDraftProvider.notifier).reset();
                // Phase 676 — a Google sign-up in progress is abandoned too.
                if (socialMode) {
                  unawaited(ref.read(socialFlowProvider.notifier).abandon());
                }
                context.go(RouteNames.login);
              },
              child: Padding(
                padding: const EdgeInsets.all(VelvetSpacing.xs),
                child: Text.rich(
                  TextSpan(
                    children: <TextSpan>[
                      TextSpan(
                        text: l10n.registerHaveAccount,
                        style: VelvetText.body(),
                      ),
                      const TextSpan(text: ' '),
                      TextSpan(
                        text: l10n.registerSignIn,
                        style: VelvetText.link(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
