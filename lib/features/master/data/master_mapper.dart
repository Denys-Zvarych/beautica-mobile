// Phase 4.1 — MasterMapper: data-layer translation from generated DTO to domain.
//
// [MasterMapper.fromDto] is the single translation boundary between
// [MasterDetailResponse] (generated API type, lives in `package:beautica_api`)
// and the domain [Master] entity. Generated DTO types must not cross this
// boundary into the domain or presentation layers.
//
// Error contract (backlog pattern — use ServerFailure for missing required
// backend fields):
//   - [MasterDetailResponse.masterId] is required; a null value indicates a
//     broken backend contract and surfaces as [ServerFailure].
//   - All other nullable fields are either passed through as `null` or
//     substituted with safe defaults (empty string, 0).

import 'dart:developer';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/api_enum_names.dart';
import 'package:beautica_mobile/shared/util/sanitize_display_text.dart';

// A data/ mapper may import another feature's pure static mapper (nested DTO), never its repository or providers.
import '../../salon/data/salon_mapper.dart';
import '../domain/master.dart';

/// Converts generated API types from the `beautica_api` package into the
/// domain [Master] entity.
///
/// This is a pure translation class — no network calls, no state. Inject /
/// call it only from [HttpMasterRepository].
abstract final class MasterMapper {
  /// [fromDto] for another person's (public) profile: the name is
  /// display-only there, so it is sanitised. Never use it for the own profile,
  /// whose name prefills the edit form and is compared before a write.
  static Master fromPublicDto(MasterDetailResponse dto) {
    final Master master = fromDto(dto);
    return master.copyWith(
      firstName: sanitizeDisplayText(master.firstName),
      lastName: sanitizeDisplayText(master.lastName),
    );
  }

  /// Maps a [MasterDetailResponse] DTO to the domain [Master] model.
  ///
  /// Throws [ServerFailure] (statusCode `null`) when [dto.masterId] is
  /// absent, signalling a broken backend contract rather than a network or
  /// auth failure.
  static Master fromDto(MasterDetailResponse dto) {
    final masterId = dto.masterId;
    if (masterId == null || masterId.isEmpty) {
      log(
        'MasterDetailResponse.masterId is null — broken backend contract',
        name: 'feature.master.mapper',
        level: 1000,
      );
      throw const ServerFailure(statusCode: null);
    }

    return Master(
      id: masterId,
      firstName: dto.firstName ?? '',
      lastName: dto.lastName ?? '',
      city: dto.city,
      // Phase-330 label parts. The enum's `name` IS the wire value.
      region: dto.region,
      // The unknown-value fallback maps to null (no prefix), never its name.
      citySettlementType: knownEnumName(dto.citySettlementType),
      cityHromadaName: dto.cityHromadaNameUk,
      cityId: dto.cityId,
      oblastId: dto.oblastId,
      districtId: dto.districtId,
      street: dto.street,
      buildingNo: dto.buildingNo,
      locationNote: dto.locationNote,
      bio: dto.bio,
      avatarUrl: dto.avatarUrl,
      // NOT coalesced to 0 (Phase 240): a null average is the backend saying
      // "no reviews yet", not a rating of zero. See `Master.avgRating`'s doc.
      avgRating: dto.avgRating?.toDouble(),
      reviewCount: dto.reviewCount ?? 0,
      type: dto.masterType != null
          ? _masterTypeFromDto(dto.masterType!)
          : MasterType.salonMaster,
      salonId: dto.salon?.id,
      // Guarded on the id: [SalonMapper.fromDto] throws without one, and a
      // broken nested salon must not take down the whole master profile.
      salon: (dto.salon?.id?.isNotEmpty ?? false)
          ? SalonMapper.fromDto(dto.salon!)
          : null,
      phoneNumber: dto.phoneNumber,
      instagram: dto.instagram,
      // Normalise empty string to null — the UI only tests for null/non-null.
      professionalTitle: dto.professionalTitle?.isEmpty == true
          ? null
          : dto.professionalTitle,
      // Working hours are NOT populated from the (deprecated) bundled profile
      // field anymore — the calendar feature now reads them over the network
      // via the weekly-schedule API (getWeeklySchedules). The domain field is
      // kept on [Master] for compatibility but left empty here so no deprecated
      // working-hours DTO crosses this boundary.
      workingHours: const [],
      // Passed through UNCOALESCED (Qase defect #25): null is "this endpoint
      // does not supply it", which only `GET /masters/me` does. See
      // `Master.bookingsThisMonth`.
      bookingsThisMonth: dto.bookingsThisMonth,
      // The MASTER's own flag — never `dto.salon?.isFavorite` (always false).
      isFavorite: dto.isFavorite ?? false,
    );
  }

  /// Translates [MasterDetailResponseMasterTypeEnum] (built_value EnumClass)
  /// to the domain [MasterType] enum.
  static MasterType _masterTypeFromDto(MasterDetailResponseMasterTypeEnum e) {
    if (e == MasterDetailResponseMasterTypeEnum.INDEPENDENT_MASTER) {
      return MasterType.independentMaster;
    }
    if (e == MasterDetailResponseMasterTypeEnum.SALON_OWNER) {
      return MasterType.salonOwner;
    }
    // Covers SALON_MASTER, the generated unknown-value fallback
    // (`unknownDefaultOpenApi`) and any future value — fail-safe to
    // salonMaster.
    return MasterType.salonMaster;
  }
}
