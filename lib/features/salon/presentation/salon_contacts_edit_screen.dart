// Phase 21.10 — SalonContactsEditScreen («Контакти»).
//
// One of the three lightweight edit-form screens reached from the Phase 21.9
// settings hub (now BUILT — its owner-only «Контакти» row pushes here, and so
// does the «Додати посилання» link on the management profile's empty
// Instagram state). Edits ONLY phone + Instagram.
//
// REUSE-FIRST: no new save path. Calls the EXISTING
// [SalonManagementProfile.save] (Phase 21.2) — the same method the inline
// «Про салон» edit form on [SalonManagementProfileScreen] already uses —
// passing the CURRENT loaded name/description back in unchanged so that
// method's own per-field dirty-diff naturally omits them from the PATCH body.
//
// The salon phone is a PUBLIC contact (shown to clients), unlike a personal
// phone number — no privacy helper note, unlike `ContactsEditScreen`
// (`features/master/presentation/`). Phone mask reuses [UaPhoneInputFormatter]
// verbatim (the design source's locked "+380 __ ___ __ __" mask).
//
// Phase 21.3 — this screen's own phone/Instagram validation (formerly two
// private methods) is now PROMOTED to `shared/validators/salon_phone_validator
// .dart` / `shared/validators/salon_instagram_validator.dart` so
// `RegisterSalonScreen`'s own phone/Instagram fields can reuse the SAME rules
// instead of a third near-duplicate. Behaviour is unchanged — same error
// keys, same regexes, same max lengths — proven by this screen's own
// pre-existing widget tests (`salon_edit_forms_test.dart`) staying green.
//
// Design source: `docs/signup-designs/SalonManagementDesign/lib/screens/
// salon_contacts_edit_screen.dart` — ported onto production's
// `SectionScaffold` + `VelvetField` + `UaPhoneInputFormatter`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/formatters/ua_phone_input_formatter.dart';
import 'package:beautica_mobile/shared/validators/salon_instagram_validator.dart';
import 'package:beautica_mobile/shared/validators/salon_phone_validator.dart';

import '../../master/presentation/widgets/section_scaffold.dart';
import '../application/salon_management_profile_notifier.dart';
import '../domain/salon.dart';

/// Dedicated «Контакти» edit screen for [salonId].
class SalonContactsEditScreen extends ConsumerStatefulWidget {
  const SalonContactsEditScreen({super.key, required this.salonId});

  /// Backend Salon-row UUID this screen edits.
  final String salonId;

  @override
  ConsumerState<SalonContactsEditScreen> createState() =>
      _SalonContactsEditScreenState();
}

class _SalonContactsEditScreenState
    extends ConsumerState<SalonContactsEditScreen> {
  bool _initialized = false;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _instagramCtrl;

  /// M685 U7 — «Зберегти» is enabled only while a value differs from the
  /// loaded one, compared in the form [_save] sends it.
  final ValueNotifier<bool> _dirty = ValueNotifier<bool>(false);
  String _basePhone = '';
  String _baseInstagram = '';

  bool _saving = false;
  String? _errPhone;
  String? _errInstagram;

  void _initControllers(Salon salon) {
    if (_initialized) return;
    _initialized = true;
    // Both fields pre-populate from the loaded salon: the public read path
    // now carries `phone` (Phase 21.2 gap closed — see `Salon.phone`'s doc),
    // and both arrive blank-normalised, so `?? ''` only ever fires for a
    // genuinely absent value.
    _phoneCtrl = TextEditingController(text: salon.phone ?? '');
    _instagramCtrl = TextEditingController(text: salon.instagramUrl ?? '');
    _basePhone = _phoneKey(_phoneCtrl.text);
    _baseInstagram = _instagramCtrl.text.trim();
  }

  /// The mask reformats whatever is typed, so both sides are compared masked:
  /// re-typing the stored number is not a change.
  String _phoneKey(String v) => UaPhoneInputFormatter.display(v.trim());

  void _syncDirty() => _dirty.value =
      _phoneKey(_phoneCtrl.text) != _basePhone ||
      _instagramCtrl.text.trim() != _baseInstagram;

  @override
  void dispose() {
    if (_initialized) {
      _phoneCtrl.dispose();
      _instagramCtrl.dispose();
    }
    _dirty.dispose();
    super.dispose();
  }

  void _onPhoneChanged(String v) {
    _syncDirty();
    final next = validateSalonPhone(v, AppLocalizations.of(context));
    if (next != _errPhone) setState(() => _errPhone = next);
  }

  void _onInstagramChanged(String v) {
    _syncDirty();
    final next = validateSalonInstagram(v, AppLocalizations.of(context));
    if (next != _errInstagram) setState(() => _errInstagram = next);
  }

  Future<void> _save(Salon current) async {
    final l10n = AppLocalizations.of(context);
    final String? phoneErr = validateSalonPhone(_phoneCtrl.text, l10n);
    final String? instagramErr = validateSalonInstagram(
      _instagramCtrl.text,
      l10n,
    );
    if (phoneErr != null || instagramErr != null) {
      setState(() {
        _errPhone = phoneErr;
        _errInstagram = instagramErr;
      });
      showErrorSnack(context, l10n.editValidationSummary);
      return;
    }

    setState(() => _saving = true);
    final Failure? failure = await ref
        .read(salonManagementProfileProvider(widget.salonId).notifier)
        .save(
          // Unchanged — thread the CURRENT values back so save()'s own
          // dirty-diff omits them from the PATCH body (see file header doc).
          name: current.name,
          description: current.description ?? '',
          phone: _phoneCtrl.text,
          instagramUrl: _instagramCtrl.text,
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (failure != null) {
      showErrorSnack(context, failure.userMessage(context));
      return;
    }
    _dirty.value = false;
    showSuccessSnack(context, l10n.savedSnackbar);
    context.popOrGo(_backFallback);
  }

  /// M684 — the lone-page back target (button, system back and save).
  String get _backFallback => RouteNames.salonManageSettings(widget.salonId);

  void _onBack() => context.popOrGo(_backFallback);

  @override
  Widget build(BuildContext context) =>
      PopOrGoScope(fallback: _backFallback, child: _page(context));

  Widget _page(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final AsyncValue<SalonManagementProfileData> async = ref.watch(
      salonManagementProfileProvider(widget.salonId),
    );

    final SalonManagementProfileData? data = async.value;
    if (data == null) {
      return const Scaffold(
        backgroundColor: BrandColors.base,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final (Salon salon, _) = data;
    _initControllers(salon);

    return SectionScaffold(
      title: l10n.contactsTitle,
      backSemanticLabel: l10n.salonProfileBackLabel,
      onBack: _onBack,
      footer: ValueListenableBuilder<bool>(
        valueListenable: _dirty,
        builder: (BuildContext context, bool dirty, _) => NeumorphicButton(
          key: const Key('save_salon_contacts'),
          label: l10n.masterSaveButton,
          icon: Icons.check_rounded,
          loading: _saving,
          onPressed: null,
          onPressedAsync: (_saving || !dirty) ? null : () => _save(salon),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: VelvetSpacing.lg),
            child: Text(
              l10n.salonContactsEditSubheading,
              style: VelvetText.body(),
            ),
          ),
          VelvetField(
            fieldKey: const Key('salon_phone'),
            label: l10n.phoneLabel,
            controller: _phoneCtrl,
            enabled: !_saving,
            keyboardType: TextInputType.phone,
            inputFormatters: const <UaPhoneInputFormatter>[
              UaPhoneInputFormatter(),
            ],
            hint: '+380 __ ___ __ __',
            errorText: _errPhone,
            onChanged: _onPhoneChanged,
          ),
          const SizedBox(height: VelvetSpacing.lg),
          VelvetField(
            fieldKey: const Key('salon_instagram'),
            label: l10n.instagramLabel,
            controller: _instagramCtrl,
            enabled: !_saving,
            optional: true,
            prefixText: '@',
            hint: l10n.masterEditInstagramHint,
            maxLength: kSalonInstagramMaxLength,
            errorText: _errInstagram,
            onChanged: _onInstagramChanged,
          ),
        ],
      ),
    );
  }
}
