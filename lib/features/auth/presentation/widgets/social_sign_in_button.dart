// Phase 676 (M675 option C) — the social sign-in controls, ported from
// `docs/signup-designs/SocialSignIn/lib/widgets/social_sign_in_button.dart`.
//
// [SocialSignInButton] — one provider button, VelvetTouch only: a raised
// neumorphic button on `BrandColors.base` (`VelvetShadows.extrudedButton`,
// `VelvetRadii.button`, espresso Nunito label). The multicolour «G»
// (`BeauticaAssetIcons.googleG`) is the only brand colour on screen. Looks:
//   live       — tappable;
//   loading    — the mark swaps for the camel [ActionSpinner], taps absorbed,
//                full opacity (busy, not unavailable);
//   comingSoon — SUNK ([NeumorphicInset]), muted mark + label, «Незабаром» chip
//                on the top edge, no gesture detector; semantics
//                `button, enabled: false` (D6).
// The visible label is the provider name (the half-width row); the spoken label
// is «Продовжити з …» (semantics, D2). Height `VelvetSizes.cta`.
//
// [SocialSignInRow] — the «або» divider + the buttons [socialButtonsProvider]
// resolves (two equal halves; one button is full width; none draws nothing).
// Handlers are passed in; this widget owns no flow.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/icons/app_icon.dart';
import '../../../../core/icons/beautica_asset_icons.dart';
import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../core/widgets/pressable_surface.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/social_provider.dart';
import '../social_buttons_provider.dart';

/// The provider's short, visible name.
String socialProviderName(AppLocalizations l10n, SocialProvider p) =>
    switch (p) {
      SocialProvider.google => l10n.socialProviderGoogle,
      SocialProvider.apple => l10n.socialProviderApple,
    };

/// The spoken label: «Продовжити з Google».
String socialContinueLabel(AppLocalizations l10n, SocialProvider p) =>
    switch (p) {
      SocialProvider.google => l10n.socialContinueWithGoogle,
      SocialProvider.apple => l10n.socialContinueWithApple,
    };

class SocialSignInButton extends StatelessWidget {
  const SocialSignInButton({
    super.key,
    required this.provider,
    required this.onPressed,
    this.loading = false,
    this.comingSoon = false,
    this.label,
    this.surfaceKey,
  });

  final SocialProvider provider;

  /// ADDITIVE: overrides the tappable surface's key (`social_<provider>`), so a
  /// screen can expose its own stable key (`login-google`, `invite-google`).
  final Key? surfaceKey;

  /// `null` = disabled (no role chosen yet, or another action in flight).
  final VoidCallback? onPressed;
  final bool loading;
  final bool comingSoon;

  /// Visible label override; `null` = the provider name.
  final String? label;

  static const BorderRadius _radius = BorderRadius.all(
    Radius.circular(VelvetRadii.button),
  );

  /// Mark box of the live button.
  static const double _markSize = 20;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String visible = label ?? socialProviderName(l10n, provider);
    final String spoken = label ?? socialContinueLabel(l10n, provider);
    if (comingSoon) {
      return _ComingSoon(provider: provider, label: visible, spoken: spoken);
    }
    final bool disabled = onPressed == null && !loading;
    return SizedBox(
      height: VelvetSizes.cta,
      child: PressableSurface(
        key: surfaceKey ?? ValueKey<String>('social_${provider.name}'),
        onTap: loading ? null : onPressed,
        inert: loading || disabled,
        inertOpacity: loading ? 1 : 0.6,
        color: BrandColors.base,
        borderRadius: _radius,
        shadow: VelvetShadows.extrudedButton,
        padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
        semanticsLabel: loading
            ? l10n.socialButtonBusySemantics(spoken)
            : spoken,
        child: ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              SizedBox.square(
                dimension: _markSize,
                child: loading
                    ? const Center(child: ActionSpinner())
                    : SocialProviderMark(provider: provider),
              ),
              const SizedBox(width: VelvetSpacing.sm),
              Flexible(
                child: Text(
                  visible,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VelvetText.bodyStrong().copyWith(
                    color: BrandColors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComingSoon extends StatelessWidget {
  const _ComingSoon({
    required this.provider,
    required this.label,
    required this.spoken,
  });

  final SocialProvider provider;
  final String label;
  final String spoken;

  static const double _chipTop = -9;
  static const double _chipRight = 10;
  static const double _iconSize = 21;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      key: ValueKey<String>('social_${provider.name}_soon'),
      button: true,
      enabled: false,
      label: l10n.socialButtonSoonSemantics(spoken),
      child: ExcludeSemantics(
        child: SizedBox(
          height: VelvetSizes.cta,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned.fill(
                child: NeumorphicInset(
                  radius: VelvetRadii.button,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (provider == SocialProvider.apple)
                        const AppleMark(
                          size: _iconSize,
                          color: BrandColors.faint,
                        )
                      else
                        const Icon(
                          Icons.g_mobiledata_rounded,
                          size: _iconSize,
                          color: BrandColors.faint,
                        ),
                      const SizedBox(width: VelvetSpacing.sm),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VelvetText.bodyStrong().copyWith(
                            color: BrandColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Positioned(
                top: _chipTop,
                right: _chipRight,
                child: ComingSoonChip(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Незабаром» chip — accent tint, pill radius, label style; opaque so it can
/// sit on a button edge.
class ComingSoonChip extends StatelessWidget {
  const ComingSoonChip({super.key});

  static const double _tintAlpha = 0.18;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          BrandColors.accent.withValues(alpha: _tintAlpha),
          BrandColors.base,
        ),
        borderRadius: BorderRadius.circular(VelvetRadii.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: VelvetSpacing.sm,
          vertical: 1,
        ),
        child: Text(
          AppLocalizations.of(context).socialComingSoon,
          style: VelvetText.comingSoonChip,
        ),
      ),
    );
  }
}

/// The provider's brand mark (Google «G» / Apple logo) at the shared sizes —
/// used by the buttons, the link banner and the invite card.
class SocialProviderMark extends StatelessWidget {
  const SocialProviderMark({super.key, required this.provider});

  final SocialProvider provider;

  static const double _googleSize = 19;
  static const double _appleSize = 21;

  @override
  Widget build(BuildContext context) => switch (provider) {
    SocialProvider.google => const GoogleGMark(size: _googleSize),
    SocialProvider.apple => const AppleMark(
      size: _appleSize,
      color: BrandColors.text,
    ),
  };
}

/// The Apple logo (`assets/icons/apple_logo.svg`), tinted, excluded from
/// semantics (the button's own label speaks).
class AppleMark extends StatelessWidget {
  const AppleMark({super.key, this.size = 20, this.color = BrandColors.text});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AppIcon(BeauticaAssetIcons.appleLogo, size: size, color: color),
  );
}

/// The official four-colour «G», excluded from semantics (the button's own
/// label speaks). Reused by the link banner and the invite card.
class GoogleGMark extends StatelessWidget {
  const GoogleGMark({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AppIcon(BeauticaAssetIcons.googleG, size: size, multicolor: true),
  );
}

/// «або» divider — the settings-screen divider token (0.6 hairline, accent at
/// ~22 %). [label] defaults to «або».
class OrDivider extends StatelessWidget {
  const OrDivider({super.key, this.label});

  final String? label;

  static const double _thickness = 0.6;
  static const Color _line = Color(0x38B89A7A);

  @override
  Widget build(BuildContext context) {
    const Widget line = Expanded(
      child: Divider(thickness: _thickness, color: _line),
    );
    return Row(
      children: <Widget>[
        line,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
          child: Text(
            label ?? AppLocalizations.of(context).socialOrDivider,
            style: VelvetText.label(),
          ),
        ),
        line,
      ],
    );
  }
}

/// «або» + the resolved buttons, two equal halves in ONE row.
class SocialSignInRow extends ConsumerWidget {
  const SocialSignInRow({
    super.key,
    required this.onGoogle,
    this.googleLoading = false,
    this.enabled = true,
    this.showDivider = true,
    this.googleKey,
    this.onApple,
    this.appleLoading = false,
    this.appleKey,
  });

  /// M678 — the live Apple button's tap (iPhone, Apple enabled). `null` keeps
  /// a live Apple button disabled (a screen that has no Apple path).
  final VoidCallback? onApple;
  final bool appleLoading;

  /// The Apple button's own key (see [SocialSignInButton.surfaceKey]).
  final Key? appleKey;

  /// The Google button's own key (see [SocialSignInButton.surfaceKey]).
  final Key? googleKey;

  /// `false` drops the leading «або» divider (invite details step, where the
  /// divider sits BELOW the row).
  final bool showDivider;

  final VoidCallback onGoogle;
  final bool googleLoading;

  /// `false` disables Google (role not chosen yet; another sign-in in flight).
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<SocialButtonSpec> specs = ref.watch(socialButtonsProvider);
    if (specs.isEmpty) return const SizedBox.shrink();
    final List<Widget> halves = <Widget>[];
    for (final SocialButtonSpec spec in specs) {
      if (halves.isNotEmpty) {
        halves.add(const SizedBox(width: VelvetSpacing.md));
      }
      halves.add(
        Expanded(
          child: SocialSignInButton(
            provider: spec.provider,
            surfaceKey: spec.provider == SocialProvider.google
                ? googleKey
                : appleKey,
            comingSoon: spec.comingSoon,
            loading: spec.provider == SocialProvider.google
                ? googleLoading
                : appleLoading,
            onPressed: switch (spec.provider) {
              SocialProvider.google =>
                enabled && !googleLoading && !appleLoading ? onGoogle : null,
              SocialProvider.apple =>
                enabled && !googleLoading && !appleLoading ? onApple : null,
            },
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (showDivider) ...<Widget>[
          const OrDivider(),
          const SizedBox(height: VelvetSpacing.md),
        ],
        Row(children: halves),
      ],
    );
  }
}
