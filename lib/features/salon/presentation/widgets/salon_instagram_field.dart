// The salon's Instagram field, PROMOTED (REUSE-FIRST, phase 686 D3) from the
// setup-hub «Про салон» page so settings «Про салон»
// (`SalonProfileEditScreen`) renders and validates it identically.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/validators/salon_instagram_validator.dart';

/// `Key('salon_instagram')` field with the «@» prefix and the salon length cap.
class SalonInstagramField extends StatelessWidget {
  const SalonInstagramField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.errorText,
    required this.onChanged,
    this.revealKey,
  });

  final TextEditingController controller;
  final bool enabled;
  final String? errorText;
  final ValueChanged<String> onChanged;

  /// Wraps the field and its error line so [reveal] can scroll both into view.
  final GlobalKey? revealKey;

  /// The salon validator decides; the message is the page's own (it names the
  /// `https://` the validator requires).
  static String? errorFor(String value, AppLocalizations l10n) =>
      validateSalonInstagram(value, l10n) == null
      ? null
      : l10n.salonSetupAboutInstagramError;

  /// R8 — after the error line is laid out, scroll the field (error included)
  /// to the visible end of the viewport so it clears the pinned footer.
  static void reveal(GlobalKey revealKey) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // `currentContext` is null once the field is unmounted.
      final BuildContext? target = revealKey.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        duration: Duration.zero,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Widget field = VelvetField(
      fieldKey: const Key('salon_instagram'),
      label: l10n.instagramLabel,
      controller: controller,
      enabled: enabled,
      optional: true,
      prefixText: '@',
      hint: l10n.masterEditInstagramHint,
      maxLength: kSalonInstagramMaxLength,
      errorText: errorText,
      onChanged: onChanged,
    );
    final GlobalKey? key = revealKey;
    return key == null ? field : KeyedSubtree(key: key, child: field);
  }
}
