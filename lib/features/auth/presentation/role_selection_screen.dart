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
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/security/screen_protection.dart';
import '../../../core/theme/brand_colors.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../core/widgets/neumorphic.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/route_names.dart';
import '../../../shared/widgets/velvet_banner.dart';
import '../domain/user_role.dart';
import '../state/register_draft_notifier.dart';
import 'social_flow_provider.dart';
import 'user_role_l10n.dart';
import 'widgets/auth_scaffold.dart';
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
    // M691 (D12) — a preselected role must not carry a stale link ticket into
    // a password sign-up either.
    _dropStaleFlow();
    ref.read(registerDraftProvider.notifier).start(role);
    context.go(RouteNames.register);
  }

  /// D-dev2b — social mode follows the sign-up draft (`isSignup`), not the
  /// ticket: `paused` drops the ticket but never ends the draft.
  static bool _isSocialMode(SocialFlowState flow) => flow.isSignup;

  /// A STALE social flow (a link-mode / ACCOUNT_EXISTS leftover, no sign-up
  /// draft) is abandoned, so it can never leak into this password sign-up.
  /// A sign-up draft (social mode) is kept.
  void _dropStaleFlow() {
    final SocialFlowState flow = ref.read(socialFlowProvider);
    if (!flow.isIdle && !_isSocialMode(flow)) {
      unawaited(ref.read(socialFlowProvider.notifier).abandon());
    }
  }

  void _pickRole(UserRole role) {
    _dropStaleFlow();
    setState(() => _selectedRole = role);
  }

  /// M691 (D12) — every exit to the login screen wipes the draft, AFTER the
  /// navigation.
  void _goToLogin() {
    context.go(RouteNames.login);
    ref.read(registerDraftProvider.notifier).reset();
  }

  /// Abandons a social sign-up (ticket + provider device state dropped, D6/D8)
  /// and returns to the login screen.
  void _abandonToLogin() {
    unawaited(ref.read(socialFlowProvider.notifier).abandon());
    _goToLogin();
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

    return PopScope(
      // The system back from a social sign-up abandons it (the ticket must not
      // outlive the screen, D6); everywhere else it pops as before.
      canPop: !socialMode,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && socialMode) _abandonToLogin();
      },
      child: _scaffold(context, l10n, maskedEmail, socialMode),
    );
  }

  Widget _scaffold(
    BuildContext context,
    AppLocalizations l10n,
    String maskedEmail,
    bool socialMode,
  ) {
    return AuthScaffold(
      showBack: true,
      onBack: socialMode ? _abandonToLogin : _goToLogin,
      bottomBar: NeumorphicButton(
        key: const ValueKey<String>('role_continue'),
        label: l10n.registerContinue,
        onPressed: _selectedRole != null ? _continue : null,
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
          const SizedBox(height: VelvetSpacing.md),
          // "Вже є акаунт? Увійти" login link.
          Center(
            child: GestureDetector(
              key: const ValueKey<String>('role_login_link'),
              // Security — the draft (the role choice included) and a social
              // sign-up in progress must not survive a "log in instead" detour.
              onTap: socialMode ? _abandonToLogin : _goToLogin,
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
