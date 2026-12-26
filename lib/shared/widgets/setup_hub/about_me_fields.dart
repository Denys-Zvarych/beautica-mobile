// Phase 674 (R2) — the «Про себе» title + bio fields, PROMOTED verbatim from
// the master personal-info screen so the salon «Про салон» page's owner section
// renders the very same fields (REUSE-FIRST). Each is a [FormField] wrapping a
// [VelvetField]; the caller owns the controller, the validator and the error
// text (the master screen validates inside its `Form`; the salon page without
// one). New params default to the master screen's behaviour.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Max length of the professional title (backend `@Size(max = 100)`).
const int kAboutMeTitleMax = 100;

/// Max length of the bio (backend `@Size(max = 2000)`).
const int kAboutMeBioMax = 2000;

/// «Професійна назва» field. Pass the form-field key as [key].
class AboutMeTitleField extends StatelessWidget {
  const AboutMeTitleField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.errorText,
    required this.validator,
    required this.onChanged,
    this.optional = false,
  });

  final TextEditingController controller;
  final bool enabled;
  final String? errorText;

  /// Validates the current text (the form-field validator).
  final String? Function(String? value) validator;

  /// Called on every edit, after the form field is told about it.
  final ValueChanged<String> onChanged;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return FormField<String>(
      initialValue: controller.text,
      validator: (_) => validator(controller.text),
      builder: (FormFieldState<String> field) {
        return VelvetField(
          label: l10n.professionalTitleLabel,
          controller: controller,
          enabled: enabled,
          hint: l10n.professionalTitleHint,
          maxLength: kAboutMeTitleMax,
          showCounter: true,
          optional: optional,
          errorText: errorText,
          onChanged: (String v) {
            field.didChange(v);
            onChanged(v);
          },
        );
      },
    );
  }
}

/// «Про себе» bio field. Pass the form-field key as [key].
class AboutMeBioField extends StatelessWidget {
  const AboutMeBioField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.errorText,
    required this.validator,
    required this.onChanged,
    this.optional = false,
  });

  final TextEditingController controller;
  final bool enabled;
  final String? errorText;
  final String? Function(String? value) validator;
  final ValueChanged<String> onChanged;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return FormField<String>(
      initialValue: controller.text,
      validator: (_) => validator(controller.text),
      builder: (FormFieldState<String> field) {
        return VelvetField(
          label: l10n.bioLabel,
          controller: controller,
          enabled: enabled,
          hint: l10n.masterEditBioHint,
          maxLines: 5,
          maxLength: kAboutMeBioMax,
          showCounter: true,
          optional: optional,
          errorText: errorText,
          onChanged: (String v) {
            field.didChange(v);
            onChanged(v);
          },
        );
      },
    );
  }
}
