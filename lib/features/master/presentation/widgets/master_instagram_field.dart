// Phase 667 — the master Instagram field (label, «@» prefix, hint, optional
// tag). PROMOTED out of `ContactsEditScreen` so the setup-hub «Про себе» page
// renders the identical field. Callers pass `key: Key('field-instagram')`.

import 'package:flutter/widgets.dart';

import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

class MasterInstagramField extends StatelessWidget {
  const MasterInstagramField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.errorText,
    required this.validator,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool enabled;
  final String? errorText;
  final String? Function(String?) validator;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return FormField<String>(
      initialValue: controller.text,
      validator: validator,
      builder: (FormFieldState<String> field) {
        return VelvetField(
          label: l10n.instagramLabel,
          controller: controller,
          enabled: enabled,
          optional: true,
          prefixText: '@',
          hint: l10n.masterEditInstagramHint,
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
