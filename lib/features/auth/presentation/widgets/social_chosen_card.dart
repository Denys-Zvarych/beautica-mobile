// Phase 676 (M675 D7) — the invite details step once Google is chosen: a card
// that replaces the password field. Google «G», «Вхід через Google», the MASKED
// provider email and a «Скасувати» link back to the password path. Same chrome
// as [SocialLinkBanner] (a static PressableSurface, no gesture of its own).

import 'package:flutter/material.dart';

import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/pressable_surface.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/social_provider.dart';
import 'social_sign_in_button.dart';

class SocialChosenCard extends StatelessWidget {
  const SocialChosenCard({
    super.key,
    required this.maskedEmail,
    required this.onCancel,
    this.provider = SocialProvider.google,
  });

  final SocialProvider provider;
  final String maskedEmail;
  final VoidCallback onCancel;

  static const double _wellSize = 42;
  static const double _linkMinHeight = 48;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      container: true,
      child: PressableSurface(
        key: const ValueKey<String>('invite-google-chosen'),
        onTap: null,
        color: BrandColors.base,
        borderRadius: const BorderRadius.all(
          Radius.circular(VelvetRadii.field),
        ),
        shadow: VelvetShadows.extrudedSmall,
        padding: const EdgeInsets.fromLTRB(
          VelvetSpacing.md,
          VelvetSpacing.sm,
          VelvetSpacing.sm,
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
                    l10n.socialInviteGoogleTitle(
                      socialProviderName(l10n, provider),
                    ),
                    style: VelvetText.bodyStrong(),
                  ),
                  if (maskedEmail.isNotEmpty)
                    Text(
                      maskedEmail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VelvetText.feedbackMutedSm,
                    ),
                ],
              ),
            ),
            InkWell(
              key: const ValueKey<String>('invite-google-cancel'),
              borderRadius: BorderRadius.circular(VelvetRadii.field),
              onTap: onCancel,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _linkMinHeight),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: VelvetSpacing.sm,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      l10n.socialInviteGoogleCancel,
                      style: VelvetText.link().copyWith(
                        color: BrandColors.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
