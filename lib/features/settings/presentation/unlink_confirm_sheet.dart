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

Future<bool> showUnlinkConfirmSheet(
  BuildContext context, {
  required String providerName,
  String? maskedEmail,
}) async {
  final bool? ok = await showVelvetSheet<bool>(
    context,
    builder: (_) => UnlinkConfirmSheet(
      providerName: providerName,
      maskedEmail: maskedEmail,
    ),
  );
  return ok ?? false;
}

class UnlinkConfirmSheet extends StatelessWidget {
  const UnlinkConfirmSheet({
    super.key,
    required this.providerName,
    this.maskedEmail,
  });

  final String providerName;
  final String? maskedEmail;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? email = maskedEmail;
    return VelvetSheetChrome(
      key: const ValueKey<String>('unlink_confirm_sheet'),
      title: l10n.signInUnlinkTitle(providerName),
      subtitle: email == null || email.isEmpty
          ? null
          : l10n.signInUnlinkSubtitle(providerName, email),
      children: <Widget>[
        Text(l10n.signInUnlinkBody(providerName), style: VelvetText.body()),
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
