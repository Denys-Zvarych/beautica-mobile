// Phase 21.10 — SalonProfileEditScreen («Про салон», settings).
//
// Reached from the salon «Налаштування» row «Про салон». Edits the salon's
// name, description and Instagram (phase 686 D2), Instagram below the
// description as on the setup hub «Про салон» (SAL-60).
//
// REUSE-FIRST: no new save path. Calls the EXISTING
// [SalonManagementProfile.save] (Phase 21.2), passing only the changed fields
// (694 D7) — no salon page edits a phone. The Instagram field is the shared
// [SalonInstagramField] with the hub's behaviour: a stored «@name» reopens as
// «name», an unchanged handle is not sent, an emptied one sends `''` = clear.
//
// Design source: `docs/signup-designs/SalonManagementDesign/lib/screens/
// salon_profile_edit_screen.dart` — ported onto production's `SectionScaffold`
// + `VelvetField` (the preview's own `_FormScaffold`/`NeumorphicTextField`/
// `MultilineField` are preview-only stand-ins, not ported). Name/description
// maxLengths use the BACKEND `UpdateSalonRequest` caps (255 / 2000 — see
// `tool/openapi/api-spec.json`) and the already-shipped
// `_AboutEditForm` constants in `salon_management_profile_screen.dart`, not
// the preview's own placeholder caps (120 / no live counter) or the phase
// doc's stale "100 / 500" figures.

import 'package:beautica_mobile/core/state/unconfirmed_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/state/settled_value.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/validators/master_instagram_validator.dart'
    show normalizeMasterInstagram;
import 'package:beautica_mobile/shared/validators/salon_name_validator.dart';

import '../../master/presentation/widgets/section_load_scaffold.dart';
import '../../master/presentation/widgets/section_scaffold.dart';
import '../application/salon_management_profile_notifier.dart';
import '../domain/salon.dart';
import 'widgets/salon_instagram_field.dart';

// Backend UpdateSalonRequest caps (tool/openapi/api-spec.json), matching the
// constants already shipped in `salon_management_profile_screen.dart`.
const int _kNameMaxLength = 255;
const int _kDescriptionMaxLength = 2000;

/// Dedicated «Про салон» edit screen for [salonId].
class SalonProfileEditScreen extends ConsumerStatefulWidget {
  const SalonProfileEditScreen({super.key, required this.salonId});

  /// Backend Salon-row UUID this screen edits.
  final String salonId;

  @override
  ConsumerState<SalonProfileEditScreen> createState() =>
      _SalonProfileEditScreenState();
}

class _SalonProfileEditScreenState
    extends ConsumerState<SalonProfileEditScreen> {
  bool _initialized = false;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _instagramCtrl;

  /// M685 U7 — «Зберегти» is enabled only while a value differs from the
  /// loaded one, compared in the form [_save] sends it.
  final ValueNotifier<bool> _dirty = ValueNotifier<bool>(false);

  /// Fields of a save with an unknown outcome — see [UnconfirmedFields].
  final UnconfirmedFields _unconfirmed = UnconfirmedFields();
  String _baseName = '';
  String _baseDescription = '';
  String _baseInstagram = '';

  bool _saving = false;
  String? _errName;
  String? _errInstagram;

  /// The Instagram field + its error line, so the error can be scrolled clear
  /// of the pinned footer / keyboard.
  final GlobalKey _instagramKey = GlobalKey(
    debugLabel: 'salon-profile-instagram',
  );

  void _initControllers(Salon salon) {
    if (_initialized) return;
    _initialized = true;
    _nameCtrl = TextEditingController(text: salon.name);
    _descCtrl = TextEditingController(text: salon.description ?? '');
    _baseInstagram = normalizeMasterInstagram(salon.instagramUrl);
    _instagramCtrl = TextEditingController(text: _baseInstagram);
    _baseName = _nameCtrl.text.trim();
    _baseDescription = _descCtrl.text.trim();
  }

  String? get _changedName =>
      _unconfirmed.changed('name', _nameCtrl.text.trim(), _baseName);

  String? get _changedDescription => _unconfirmed.changed(
    'description',
    _descCtrl.text.trim(),
    _baseDescription,
  );

  String? get _changedInstagram => _unconfirmed.changed(
    'instagram',
    normalizeMasterInstagram(_instagramCtrl.text),
    _baseInstagram,
  );

  void _syncDirty() => _dirty.value =
      _changedName != null ||
      _changedDescription != null ||
      _changedInstagram != null;

  @override
  void dispose() {
    if (_initialized) {
      _nameCtrl.dispose();
      _descCtrl.dispose();
      _instagramCtrl.dispose();
    }
    _dirty.dispose();
    super.dispose();
  }

  void _onNameChanged(String v) {
    _syncDirty();
    final l10n = AppLocalizations.of(context);
    final next = validateSalonName(v, l10n);
    if (next != _errName) setState(() => _errName = next);
  }

  void _onInstagramChanged(String v) {
    _syncDirty();
    final String? next = SalonInstagramField.errorFor(
      v,
      AppLocalizations.of(context),
    );
    if (next != _errInstagram) {
      setState(() => _errInstagram = next);
      if (next != null) SalonInstagramField.reveal(_instagramKey);
    }
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final String? nameErr = validateSalonName(_nameCtrl.text, l10n);
    final String? instagramErr = SalonInstagramField.errorFor(
      _instagramCtrl.text,
      l10n,
    );
    if (nameErr != null || instagramErr != null) {
      setState(() {
        _errName = nameErr;
        _errInstagram = instagramErr;
      });
      if (instagramErr != null) SalonInstagramField.reveal(_instagramKey);
      showErrorSnack(context, l10n.editValidationSummary);
      return;
    }

    // Phase 694 (D7): only the fields that differ from what the form was filled
    // with are sent. The handle is compared NORMALISED.
    final String? name = _changedName;
    final String? description = _changedDescription;
    final String? instagram = _changedInstagram;

    setState(() => _saving = true);
    final Failure? failure = await ref
        .read(salonManagementProfileProvider(widget.salonId).notifier)
        .save(name: name, description: description, instagramUrl: instagram);
    _unconfirmed.settle(failure, <String>[
      if (name != null) 'name',
      if (description != null) 'description',
      if (instagram != null) 'instagram',
    ]);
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

    // Phase 694 (D1) — the form fills from a settled value only.
    final SalonManagementProfileData? data = settledValueOrNull(async);
    if (data != null) _initControllers(data.$1);
    if (!_initialized) {
      return SectionLoadScaffold(
        title: l10n.salonProfileEditTitle,
        backSemanticLabel: l10n.salonProfileBackLabel,
        onBack: _onBack,
        state: async,
        onRetry: () =>
            ref.invalidate(salonManagementProfileProvider(widget.salonId)),
      );
    }

    return SectionScaffold(
      title: l10n.salonProfileEditTitle,
      backSemanticLabel: l10n.salonProfileBackLabel,
      onBack: _onBack,
      footer: ValueListenableBuilder<bool>(
        valueListenable: _dirty,
        builder: (BuildContext context, bool dirty, _) => NeumorphicButton(
          key: const Key('save_salon_profile'),
          label: l10n.masterSaveButton,
          icon: Icons.check_rounded,
          loading: _saving,
          onPressed: null,
          onPressedAsync: (_saving || !dirty) ? null : _save,
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: VelvetSpacing.lg),
            child: Text(
              l10n.salonProfileEditSubheading,
              style: VelvetText.body(),
            ),
          ),
          VelvetField(
            fieldKey: const Key('salon_name'),
            label: l10n.salonManageNameLabel,
            controller: _nameCtrl,
            enabled: !_saving,
            maxLength: _kNameMaxLength,
            errorText: _errName,
            onChanged: _onNameChanged,
          ),
          const SizedBox(height: VelvetSpacing.lg),
          VelvetField(
            fieldKey: const Key('salon_description'),
            label: l10n.salonManageDescriptionLabel,
            controller: _descCtrl,
            enabled: !_saving,
            maxLines: 4,
            maxLength: _kDescriptionMaxLength,
            showCounter: true,
            optional: true,
            onChanged: (_) => _syncDirty(),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          SalonInstagramField(
            revealKey: _instagramKey,
            controller: _instagramCtrl,
            enabled: !_saving,
            errorText: _errInstagram,
            onChanged: _onInstagramChanged,
          ),
        ],
      ),
    );
  }
}
