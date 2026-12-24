// Phase 677 (D7) — the unlink confirmation. Ported from
// `docs/signup-designs/SocialSignIn/lib/screens/sign_in_sheets.dart`
// (`UnlinkConfirmSheet`) on the shipped [VelvetSheetChrome]. The masked
// provider email shows ONLY here. Resolves `true` on «Відключити {provider}».

import 'package:flutter/material.dart';

import '../../../core/theme/brand_colors.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../core/widgets/neumorphic.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/velvet_sheet.dart';
import '../../auth/domain/social_provider.dart';

Future<bool> showUnlinkConfirmSheet(
  BuildContext context, {
  required String providerName,
  String? maskedEmail,
  SocialProvider? provider,
  bool canRelink = true,
}) async {
  final bool? ok = await showVelvetSheet<bool>(
    context,
    builder: (_) => UnlinkConfirmSheet(
      providerName: providerName,
      maskedEmail: maskedEmail,
      provider: provider,
      canRelink: canRelink,
    ),
  );
  return ok ?? false;
}

class UnlinkConfirmSheet extends StatelessWidget {
  const UnlinkConfirmSheet({
    super.key,
    required this.providerName,
    this.maskedEmail,
    this.provider,
    this.canRelink = true,
  });

  final String providerName;

  /// Display only. For Apple it is the (masked) private-relay address.
  final String? maskedEmail;

  /// M678 (AUTH-118): which provider is unlinked — Apple gets its own sheet key
  /// (`unlink_confirm_sheet_apple`); `null` / Google keep the M677 key.
  final SocialProvider? provider;

  /// M690 (D14) — `false` when this device cannot connect the provider again:
  /// the body then makes no promise.
  final bool canRelink;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? email = maskedEmail;
    return VelvetSheetChrome(
      key: ValueKey<String>(
        provider == SocialProvider.apple
            ? 'unlink_confirm_sheet_apple'
            : 'unlink_confirm_sheet',
      ),
      title: l10n.signInUnlinkTitle(providerName),
      subtitle: email == null || email.isEmpty
          ? null
          : l10n.signInUnlinkSubtitle(providerName, email),
      children: <Widget>[
        Text(
          canRelink
              ? l10n.signInUnlinkBody(providerName)
              : l10n.signInUnlinkBodyNoRelink(providerName),
          style: VelvetText.body(),
        ),
        const SizedBox(height: VelvetSpacing.sm),
        NeumorphicButton(
          key: const Key('unlink-confirm'),
          label: l10n.signInUnlinkConfirm(providerName),
          onPressed: () => ModalRoute.of(context)?.navigator?.pop(true),
        ),
        Center(
          child: TextButton(
            key: const ValueKey<String>('unlink_cancel'),
            onPressed: () => ModalRoute.of(context)?.navigator?.pop(false),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: Text(
              l10n.cancel,
              style: VelvetText.link().copyWith(color: BrandColors.muted),
            ),
          ),
        ),
      ],
    );
  }
}
