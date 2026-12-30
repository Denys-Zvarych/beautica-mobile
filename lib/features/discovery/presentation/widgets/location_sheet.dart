// Phase 761 D8 — «Локація» sheet of the results header. Ported from
// `docs/signup-designs/SearchResults/lib/widgets/location_sheet.dart`: the
// shared [VelvetSheetChrome] around the settlement field, the district row and
// one button. Nothing is applied until the button: closing drops the draft.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/velvet_sheet.dart';
import '../../../location/domain/city_district.dart';
import '../../../location/domain/settlement.dart';
import '../../../location/presentation/saved_settlement_label.dart';
import '../../../location/presentation/widgets/locality_picker_sheet.dart';
import '../../../location/presentation/widgets/settlement_select_field.dart';
import '../../../location/state/location_providers.dart';
import 'locality_tap_row.dart';

/// The place edited in the sheet (ids for the search, names for the screen).
@immutable
class LocationChoice {
  const LocationChoice({
    this.cityId,
    this.cityName,
    this.citySettlement,
    this.districtId,
    this.districtName,
    this.cityHasDistricts = false,
  });

  final String? cityId;
  final String? cityName;

  /// Set only when the place came from the saved profile (see
  /// `SearchFilterLabels.citySettlement`).
  final Settlement? citySettlement;
  final String? districtId;
  final String? districtName;
  final bool cityHasDistricts;
}

/// Resolves with the applied place, or null when the sheet is just closed.
Future<LocationChoice?> showLocationSheet(
  BuildContext context, {
  required LocationChoice initial,
}) => showVelvetSheet<LocationChoice>(
  context,
  isScrollControlled: true,
  builder: (BuildContext _) => LocationSheet(initial: initial),
);

class LocationSheet extends ConsumerStatefulWidget {
  const LocationSheet({super.key, required this.initial});

  final LocationChoice initial;

  @override
  ConsumerState<LocationSheet> createState() => _LocationSheetState();
}

class _LocationSheetState extends ConsumerState<LocationSheet> {
  late LocationChoice _draft = widget.initial;

  /// The same city without a district.
  LocationChoice _cityOnly(bool hasDistricts) => LocationChoice(
    cityId: _draft.cityId,
    cityName: _draft.cityName,
    citySettlement: _draft.citySettlement,
    cityHasDistricts: hasDistricts,
  );

  Future<void> _pickDistrict(String cityId) async {
    final provider = districtListProvider(cityId);
    final CityDistrict? district = await showLocalityPickerSheet<CityDistrict>(
      context: context,
      provider: provider,
      labelOf: (CityDistrict d) => d.name,
      idOf: (CityDistrict d) => d.id,
      titleLabel: AppLocalizations.of(context).localityDistrictLabel,
      onRetry: () => ref.invalidate(provider),
    );
    if (district == null || !mounted) return;
    setState(
      () => _draft = LocationChoice(
        cityId: _draft.cityId,
        cityName: _draft.cityName,
        citySettlement: _draft.citySettlement,
        districtId: district.id,
        districtName: district.name,
        cityHasDistricts: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? cityId = _draft.cityId;
    final AsyncValue<List<CityDistrict>>? districts = cityId == null
        ? null
        : ref.watch(districtListProvider(cityId));
    final bool hasDistricts = districts?.value?.isNotEmpty ?? false;
    // A failed lookup keeps the row: the picker shows the error and retries.
    final bool showDistrict = hasDistricts || (districts?.hasError ?? false);

    return VelvetSheetChrome(
      title: l10n.locationTitle,
      children: <Widget>[
        SettlementSelectField(
          key: const Key('location_sheet_settlement_field'),
          fieldKey: const Key('search_city_value'),
          initialLabel:
              savedSettlementLabel(l10n, _draft.citySettlement) ??
              _draft.cityName,
          onSelected: (String id, String label) => setState(
            () => _draft = LocationChoice(cityId: id, cityName: label),
          ),
          onCleared: () => setState(() => _draft = const LocationChoice()),
        ),
        if (cityId != null && showDistrict)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const SizedBox(height: VelvetSpacing.sm),
              Padding(
                padding: const EdgeInsets.only(left: VelvetSpacing.xs),
                child: Text(
                  l10n.searchDistrictLabel.toUpperCase(),
                  style: VelvetText.label(),
                ),
              ),
              const SizedBox(height: VelvetSpacing.sm),
              LocalityTapRow(
                fieldKey: const Key('search_district_value'),
                icon: Icons.apartment_outlined,
                value: _draft.districtName,
                placeholder: l10n.searchDistrictPlaceholder,
                enabled: true,
                onTap: () => _pickDistrict(cityId),
                onClear: _draft.districtId == null
                    ? null
                    : () => setState(() => _draft = _cityOnly(hasDistricts)),
              ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.only(top: VelvetSpacing.md),
          child: NeumorphicButton(
            key: const Key('location_sheet_apply'),
            label: l10n.bookingFilterApply,
            icon: Icons.check_rounded,
            onPressed: () => ModalRoute.of(context)?.navigator?.pop(
              LocationChoice(
                cityId: _draft.cityId,
                cityName: _draft.cityName,
                citySettlement: _draft.citySettlement,
                districtId: _draft.districtId,
                districtName: _draft.districtName,
                cityHasDistricts: hasDistricts || _draft.cityHasDistricts,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
