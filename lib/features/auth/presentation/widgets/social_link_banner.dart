// Phase 676 (M675 option C) — the login screen's link-mode banner: Google «G»,
// «Підключення Google», the MASKED provider email and a «×» that abandons the
// flow. Shell = the SettingsRow / NotificationTile card (PressableSurface with
// `onTap: null`, `base`, `VelvetRadii.field`, `extrudedSmall`).

import 'package:flutter/material.dart';

import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../core/widgets/pressable_surface.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/social_provider.dart';
import 'social_sign_in_button.dart';

class SocialLinkBanner extends StatelessWidget {
  const SocialLinkBanner({
    super.key,
    required this.maskedEmail,
    required this.onCancel,
    this.provider = SocialProvider.google,
  });

  final SocialProvider provider;
  final String maskedEmail;
  final VoidCallback onCancel;

  static const double _wellSize = 42;
  static const double _closeFace = 30;
  static const double _closeIcon = 18;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String name = socialProviderName(l10n, provider);
    return Semantics(
      container: true,
      liveRegion: true,
      child: PressableSurface(
        key: const ValueKey<String>('login-link-banner'),
        onTap: null,
        color: BrandColors.base,
        borderRadius: const BorderRadius.all(
          Radius.circular(VelvetRadii.field),
        ),
        shadow: VelvetShadows.extrudedSmall,
        padding: const EdgeInsets.fromLTRB(
          VelvetSpacing.md,
          VelvetSpacing.sm,
          VelvetSpacing.xs,
          VelvetSpacing.sm,
        ),
        child: Row(
          children: <Widget>[
            NeumorphicGlyphWell(
              size: _wellSize,
              child: SocialProviderMark(provider: provider),
            ),
            const SizedBox(width: VelvetSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.socialLinkBannerTitle(name),
                    style: VelvetText.bodyStrong(),
                  ),
                  if (maskedEmail.isNotEmpty) ...<Widget>[
                    const SizedBox(height: VelvetSpacing.xs / 2),
                    Text(
                      maskedEmail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VelvetText.feedbackMutedSm,
                    ),
                  ],
                ],
              ),
            ),
            NeumorphicIconButton(
              key: const ValueKey<String>('login-link-cancel'),
              faceSize: _closeFace,
              iconWidget: const Icon(
                Icons.close_rounded,
                size: _closeIcon,
                color: BrandColors.accentDeep,
              ),
              semanticLabel: l10n.socialLinkCancelSemantics(name),
              onTap: onCancel,
            ),
          ],
        ),
      ),
    );
  }
}
