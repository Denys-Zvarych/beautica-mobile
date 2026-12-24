// Phase 21.10 — SalonAddressEditScreen («Локація»).
//
// Phase 346 — the «Область» + «Місто» cascade is GONE, replaced by the single
// shared [SettlementLocalityField]. What changed here: the three-object
// `Oblast`/`City`/`CityDistrict` selection state collapsed to a `String?`
// settlement id plus the district, the by-id `resolvedLocalityProvider`
// pre-population became the denormalised [Salon.city] name handed to the field
// as its initial label (the settlement search endpoint is query-shaped and the
// retiring cascade's `/oblasts/{id}/cities` returns `settlement_type = 'CITY'`
// only, so a village id has no id -> name route), and the district-presence
// test moved from [City.hasDistricts] — a flag the settlement response does not
// carry — to [districtsOf].
//
// One of the three lightweight edit-form screens reached from the Phase 21.9
// settings hub (unbuilt — this screen has no in-app entry point yet, per this
// phase's own scope note). Edits the locality cascade (Область → Місто →
// Район) plus Вулиця / Будинок / Примітки до адреси.
//
// REUSE-FIRST: the shared locality block (Phase 346: [SettlementLocalityField],
// which replaced the Phase 2.18 cascade) is reused VERBATIM — no second picker
// implementation. Save goes through the ADDITIVE
// [SalonManagementProfile.saveAddress] method (this phase), a sibling of the
// existing [SalonManagementProfile.save] (Phase 21.2, name/description/
// phone/Instagram only) rather than a brand-new fetch-and-diff notifier —
// both share the SAME [salonManagementProfileProvider] family instance.
//
// Oblast pre-population: [Salon.oblastId] (backend addition alongside this
// screen's own work — see that field's doc) lets [_prePopulateLocality]
// resolve the cascade with a single targeted `oblastId -> cities ->
// districts` lookup chain, the same shape `LocationEditScreen` uses for
// `master.oblastId`. As of backend `dbe27a5`, [Salon.oblastId] is populated
// on the PUBLIC `GET /salons/{salonId}` read path this screen's own data
// loads through too (see that field's doc) — a salon with no city set is the
// only case where the cascade opens unresolved; street/building/note still
// pre-populate immediately regardless.
//
// Design source: `docs/signup-designs/SalonManagementDesign/lib/screens/
// salon_address_edit_screen.dart` — ported onto production's
// `SectionScaffold` + `VelvetField` + the shared locality field (the preview's own
// static-value `LocalityPickerRow`s were a placeholder — "tapping a row is a
// placeholder here", per that file's own doc). The preview's optional
// «Примітки до адреси» field is real production `Salon.locationNote` /
// `UpdateSalonRequest.locationNote`, so it is ported too even though the
// phase doc's own Step 4 prose omits it — preview wins per this phase's
// locked 2026-08-28 decision.

import 'package:beautica_mobile/core/state/unconfirmed_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/state/settled_value.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/features/location/domain/city_district.dart';
import 'package:beautica_mobile/features/location/presentation/saved_settlement_label.dart';
import 'package:beautica_mobile/features/location/presentation/widgets/settlement_locality_field.dart';
import 'package:beautica_mobile/features/location/state/location_providers.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/validators/building_validator.dart';
import 'package:beautica_mobile/shared/validators/street_validator.dart';

import '../../master/presentation/widgets/section_load_scaffold.dart';
import '../../master/presentation/widgets/section_scaffold.dart';
import '../application/salon_management_profile_notifier.dart';
import '../domain/salon.dart';

// Backend UpdateSalonRequest.locationNote cap (tool/openapi/api-spec.json),
// matching `LocationEditScreen`'s identical constant.
const int _kLocationNoteMaxLength = 1000;

/// Dedicated «Локація» edit screen for [salonId].
class SalonAddressEditScreen extends ConsumerStatefulWidget {
  const SalonAddressEditScreen({super.key, required this.salonId});

  /// Backend Salon-row UUID this screen edits.
  final String salonId;

  @override
  ConsumerState<SalonAddressEditScreen> createState() =>
      _SalonAddressEditScreenState();
}

class _SalonAddressEditScreenState
    extends ConsumerState<SalonAddressEditScreen> {
  bool _initialized = false;
  late final TextEditingController _streetCtrl;
  late final TextEditingController _buildingCtrl;
  late final TextEditingController _noteCtrl;

  /// The chosen settlement UUID — submitted as `cityId` (phase-326 D6).
  String? _settlementId;

  /// The settlement NAME to show before the user picks anything: the
  /// denormalised [Salon.city] the salon read already carries. Purely a seed
  /// for the field's closed state; it is never submitted.
  String? _settlementLabel;

  CityDistrict? _selectedDistrict;

  /// M685 U7 — «Зберегти» is enabled only while a value differs from the
  /// loaded one, compared in the form [_save] sends it.
  final ValueNotifier<bool> _dirty = ValueNotifier<bool>(false);

  /// Fields of a save with an unknown outcome — see [UnconfirmedFields].
  final UnconfirmedFields _unconfirmed = UnconfirmedFields();
  String? _baseSettlementId;
  String? _baseDistrictId;
  String _baseStreet = '';
  String _baseBuildingNo = '';
  String _baseNote = '';

  bool _saving = false;
  String? _errStreet;
  String? _errBuildingNo;
  String? _errCity;
  String? _errDistrict;

  void _initControllers(Salon salon) {
    if (_initialized) return;
    _initialized = true;
    _streetCtrl = TextEditingController(text: salon.street ?? '');
    _buildingCtrl = TextEditingController(text: salon.buildingNo ?? '');
    _noteCtrl = TextEditingController(text: salon.locationNote ?? '');
    _settlementId = salon.cityId.isEmpty ? null : salon.cityId;
    // Seeded with the SAME label the picker composes («м. Львів, Львівська
    // обл.»), never the bare name — see [savedSettlementLabel].
    _settlementLabel = savedSettlementLabel(
      AppLocalizations.of(context),
      salon.savedSettlement,
    );
    _selectedDistrict = null;
    _baseSettlementId = _settlementId;
    // The saved district is captured when [_prePopulateDistrict] resolves it.
    _baseDistrictId = null;
    _baseStreet = _streetCtrl.text.trim();
    _baseBuildingNo = _buildingCtrl.text.trim();
    _baseNote = _noteCtrl.text.trim();
    if (_settlementId != null && salon.districtId != null) {
      Future.microtask(() => _prePopulateDistrict(salon));
    }
  }

  /// Re-resolves the saved [Salon.districtId] to its display object.
  ///
  /// The settlement itself no longer needs resolving — its name arrives
  /// denormalised on the salon read and goes straight onto the field — but the
  /// district row still renders a `CityDistrict.name`, and `districtId` has no
  /// denormalised counterpart. This is the SAME
  /// `GET /locations/cities/{id}/districts` read the field itself issues to
  /// decide whether to render the row at all, so the provider is already warm
  /// and this is a cache scan, not a second round trip.
  Future<void> _prePopulateDistrict(Salon salon) async {
    final String? settlementId = _settlementId;
    final String? districtId = salon.districtId;
    if (settlementId == null || districtId == null) return;

    List<CityDistrict> districts;
    try {
      districts = await ref.read(districtListProvider(settlementId).future);
    } on Object {
      // A failed lookup leaves the row unlabelled rather than blocking the
      // form — the same degradation `districtsOf` documents.
      return;
    }
    // The user may have picked another settlement, or a district, while the
    // lookup ran: neither may be overwritten by the saved district.
    if (!mounted || _settlementId != settlementId) return;
    if (_selectedDistrict != null) return;
    for (final CityDistrict d in districts) {
      if (d.id == districtId) {
        setState(() => _selectedDistrict = d);
        _baseDistrictId = d.id;
        _syncDirty();
        return;
      }
    }
  }

  @override
  void dispose() {
    if (_initialized) {
      _streetCtrl.dispose();
      _buildingCtrl.dispose();
      _noteCtrl.dispose();
    }
    _dirty.dispose();
    super.dispose();
  }

  String? get _changedNote =>
      _unconfirmed.changed('locationNote', _noteCtrl.text.trim(), _baseNote);

  void _syncDirty() => _dirty.value =
      _unconfirmed.isNotEmpty ||
      _settlementId != _baseSettlementId ||
      _selectedDistrict?.id != _baseDistrictId ||
      _streetCtrl.text.trim() != _baseStreet ||
      _buildingCtrl.text.trim() != _baseBuildingNo ||
      _changedNote != null;

  /// A new settlement always clears the district: a `CityDistrict` belongs to
  /// exactly one settlement, so carrying one across would submit a district
  /// that is not a child of the submitted city.
  void _onSettlement(String id, String label) {
    setState(() {
      _settlementId = id;
      _settlementLabel = label;
      _selectedDistrict = null;
      _errCity = null;
      _errDistrict = null;
    });
    _syncDirty();
  }

  void _onDistrict(CityDistrict? d) {
    setState(() {
      _selectedDistrict = d;
      if (d != null) _errDistrict = null;
    });
    _syncDirty();
  }

  /// Mirrors `LocationEditScreen._validateLocation`'s locality rules: the
  /// city is UNCONDITIONALLY required (Finding, 2026-08-29 — this screen had
  /// no client-side city-required guard at all, so Save was never blocked on
  /// a missing city; the missing guard is what let the notifier's since-fixed
  /// city/district dirty-diff surface as a bare backend 400 instead of an
  /// inline field error), and a city that subdivides into districts
  /// ([City.hasDistricts]) MUST also have a district picked before Save —
  /// Finding 1 (2026-08-28), otherwise `saveAddress` can PATCH a cityId that
  /// requires a district while districtId is still unset, an invalid
  /// locality pair the backend's `LocalityWriteValidator` rejects.
  /// [SettlementLocalityField] exposes `settlementError`/`districtError` for
  /// exactly this; wired here.
  ///
  /// Phase 346 — `cityHasDistricts` no longer comes off [City.hasDistricts]
  /// (the settlement search response carries no such flag); it is the same
  /// [districtsOf] read the field itself uses to decide whether to render the
  /// row, so the form and the row can never disagree about whether a district
  /// is owed.
  bool _validateLocality() {
    final l10n = AppLocalizations.of(context);
    final bool citySelected = _settlementId != null;
    // `listen: false` — a callback, not `build`; [_save] awaits
    // [pendingDistrictLookup] before calling this.
    final bool cityHasDistricts = districtsOf(
      ref,
      _settlementId,
      listen: false,
    ).isNotEmpty;
    final String? errCity = !citySelected ? l10n.errSettlementRequired : null;
    final String? errDistrict = (cityHasDistricts && _selectedDistrict == null)
        ? l10n.errRequired
        : null;
    setState(() {
      _errCity = errCity;
      _errDistrict = errDistrict;
    });
    return errCity == null && errDistrict == null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final Future<void>? districtLookup = pendingDistrictLookup(
      ref,
      _settlementId,
    );
    if (districtLookup != null) {
      // Busy BEFORE the await (perf N1): the CTA disables and a second tap
      // hits the `_saving` guard instead of starting a second submit. Reset
      // straight after — everything from here to the submit's own
      // `_saving = true` is synchronous, so no tap can slip in between, and
      // every early return below leaves the flag clear.
      setState(() => _saving = true);
      await districtLookup;
      if (!mounted) return;
      setState(() => _saving = false);
    }
    final l10n = AppLocalizations.of(context);
    final String? streetErr = validateStreet(_streetCtrl.text, l10n);
    final String? buildingErr = validateBuilding(_buildingCtrl.text, l10n);
    final bool localityOk = _validateLocality();
    if (streetErr != null || buildingErr != null || !localityOk) {
      setState(() {
        _errStreet = streetErr;
        _errBuildingNo = buildingErr;
      });
      showErrorSnack(context, l10n.editValidationSummary);
      return;
    }

    final String? settlementId = _settlementId;
    if (settlementId == null) {
      // Defensive: unreachable once _validateLocality() returns true, since
      // the city is now unconditionally required (it sets _errCity and
      // returns false when no city is chosen). Mirrors
      // `LocationEditScreen._save()`'s identical guard — never fall through
      // to `saveAddress` with a null city.
      return;
    }

    setState(() => _saving = true);
    final String? note = _changedNote;
    final Failure? failure = await ref
        .read(salonManagementProfileProvider(widget.salonId).notifier)
        .saveAddress(
          cityId: settlementId,
          districtId: _selectedDistrict?.id,
          street: _streetCtrl.text,
          buildingNo: _buildingCtrl.text,
          locationNote: note,
        );
    _unconfirmed.settle(failure, <String>[
      'address',
      if (note != null) 'locationNote',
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
        title: l10n.locationTitle,
        backSemanticLabel: l10n.salonProfileBackLabel,
        onBack: _onBack,
        state: async,
        onRetry: () =>
            ref.invalidate(salonManagementProfileProvider(widget.salonId)),
      );
    }

    return SectionScaffold(
      title: l10n.locationTitle,
      backSemanticLabel: l10n.salonProfileBackLabel,
      onBack: _onBack,
      footer: ValueListenableBuilder<bool>(
        valueListenable: _dirty,
        builder: (BuildContext context, bool dirty, _) => NeumorphicButton(
          key: const Key('save_salon_address'),
          label: l10n.masterSaveButton,
          icon: Icons.check_rounded,
          loading: _saving,
          onPressed: (_saving || !dirty) ? null : _save,
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: VelvetSpacing.lg),
            child: Text(
              l10n.salonAddressEditSubheading,
              style: VelvetText.body(),
            ),
          ),
          SettlementLocalityField(
            settlementId: _settlementId,
            initialSettlementLabel: _settlementLabel,
            selectedDistrict: _selectedDistrict,
            settlementError: _errCity,
            districtError: _errDistrict,
            enabled: !_saving,
            onSettlement: _onSettlement,
            onDistrict: _onDistrict,
          ),
          const SizedBox(height: VelvetSpacing.lg),
          VelvetField(
            fieldKey: const Key('salon_street'),
            label: l10n.streetLabel,
            controller: _streetCtrl,
            enabled: !_saving,
            hint: l10n.step3FieldStreetPlaceholder,
            maxLength: kStreetMaxLength,
            errorText: _errStreet,
            onChanged: (String v) {
              _syncDirty();
              final next = validateStreet(v, l10n);
              if (next != _errStreet) setState(() => _errStreet = next);
            },
          ),
          const SizedBox(height: VelvetSpacing.lg),
          VelvetField(
            fieldKey: const Key('salon_building'),
            label: l10n.buildingNoLabel,
            controller: _buildingCtrl,
            enabled: !_saving,
            hint: l10n.step3FieldBuildingPlaceholder,
            maxLength: kBuildingMaxLength,
            errorText: _errBuildingNo,
            onChanged: (String v) {
              _syncDirty();
              final next = validateBuilding(v, l10n);
              if (next != _errBuildingNo) {
                setState(() => _errBuildingNo = next);
              }
            },
          ),
          const SizedBox(height: VelvetSpacing.lg),
          VelvetField(
            fieldKey: const Key('salon_location_note'),
            label: l10n.locationNoteLabel,
            controller: _noteCtrl,
            enabled: !_saving,
            hint: l10n.step3FieldNotePlaceholder,
            optional: true,
            maxLines: 3,
            maxLength: _kLocationNoteMaxLength,
            showCounter: true,
            onChanged: (_) => _syncDirty(),
          ),
        ],
      ),
    );
  }
}
