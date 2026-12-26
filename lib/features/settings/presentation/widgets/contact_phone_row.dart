// M679 (R-c, AUTH-44, AUTH-D13, AUTH-D19) — the verified-phone row of «Вхід і
// безпека» → «Контакти». A plain [SettingsRow] (label «Телефон», the verified
// number as its value) like its sibling [NotificationEmailSettingsRow]; a tap
// opens a sheet to type the NEW number, which then runs the shared
// [runPhoneChangeFlow] (SMS code to the new number → the code step, which asks
// for the current password, or the Google confirmation for a no-password
// account, AUTH-108). The old number stays in force until the new one is
// confirmed. Replaces the phone field of the retired «Контакти» edit screens.
//
// Only a Ukrainian mobile is accepted (AUTH-D15). The number is never logged.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/state/write_then_refresh.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../core/widgets/velvet_field.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/feedback/show_velvet_snack.dart';
import '../../../../shared/formatters/ua_phone_input_formatter.dart';
import '../../../../shared/validators/identifier_classifier.dart';
import '../../../../shared/widgets/velvet_sheet.dart';
import '../../../auth/domain/user.dart';
import '../../../auth/presentation/auth_selectors.dart';
import '../../../auth/presentation/phone_change_flow.dart';
import '../../../home/application/client_edit_profile_notifier.dart';
import '../../../master/presentation/master_profile_notifier.dart';
import '../../../master/presentation/widgets/settings_row.dart';

/// The «Телефон» row. [phone] comes from the session user, so a confirmed
/// change (the session refreshes) re-renders it.
class ContactPhoneRow extends ConsumerWidget {
  const ContactPhoneRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? phone = ref.watch(
      currentUserProvider.select((User? u) => u?.phoneNumber),
    );
    return SettingsRow(
      key: const Key('row-contact-phone'),
      icon: Icons.call_outlined,
      label: l10n.phoneLabel,
      value: (phone == null || phone.isEmpty)
          ? null
          : UaPhoneInputFormatter.display(phone),
      onTap: () => showVelvetSheet<void>(
        context,
        isScrollControlled: true,
        builder: (BuildContext _) =>
            ContactPhoneChangeSheet(currentPhone: phone ?? ''),
      ),
    );
  }
}

/// The «new number» sheet opened by [ContactPhoneRow].
class ContactPhoneChangeSheet extends ConsumerStatefulWidget {
  const ContactPhoneChangeSheet({super.key, required this.currentPhone});

  final String currentPhone;

  @override
  ConsumerState<ContactPhoneChangeSheet> createState() =>
      _ContactPhoneChangeSheetState();
}

class _ContactPhoneChangeSheetState
    extends ConsumerState<ContactPhoneChangeSheet> {
  final TextEditingController _phone = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String typed = _phone.text.trim();
    if (typed.isEmpty) {
      setState(() => _error = l10n.errPhoneRequired);
      return;
    }
    final String? newPhone = normalizeUaMobile(typed);
    if (newPhone == null) {
      setState(() => _error = l10n.errPhoneNotUaMobile);
      return;
    }
    if (newPhone == normalizeUaMobile(widget.currentPhone)) {
      context.pop();
      return;
    }
    setState(() => _error = null);
    // Taken before the await: the reload must run even if this sheet closed.
    final ProviderContainer container = rootContainerOf(context);
    try {
      final bool changed = await runPhoneChangeFlow(
        context,
        ref,
        normalizedPhone: newPhone,
      );
      // The session user is already refreshing; re-read what derives from it.
      if (changed) {
        invalidateOwnIdentity(container);
        container.invalidate(masterProfileProvider);
      }
      if (!mounted || !changed) return;
      showSuccessSnack(context, l10n.savedSnackbar);
      context.pop();
    } on PhoneIdentityFailure catch (f) {
      if (mounted) setState(() => _error = f.userMessage(context));
    } on Failure catch (f) {
      if (mounted) showErrorSnack(context, f.userMessage(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: VelvetSheetChrome(
        title: l10n.phoneLabel,
        children: <Widget>[
          VelvetField(
            fieldKey: const Key('field-phone'),
            label: l10n.phoneLabel,
            controller: _phone,
            keyboardType: TextInputType.phone,
            inputFormatters: const <TextInputFormatter>[
              UaPhoneInputFormatter(),
            ],
            hint: '+380 __ ___ __ __',
            errorText: _error,
            helperText: widget.currentPhone.isEmpty
                ? l10n.registerPhoneHelper
                : l10n.contactsPhoneChangeHelper(
                    UaPhoneInputFormatter.display(widget.currentPhone),
                  ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          NeumorphicButton(
            key: const Key('btn-phone-change-submit'),
            label: l10n.settingsContactsPhoneChangeAction,
            icon: Icons.sms_outlined,
            onPressed: null,
            onPressedAsync: _submit,
          ),
        ],
      ),
    );
  }
}
