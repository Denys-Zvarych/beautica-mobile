// Phase 13.2 — Search DTO → domain mappers.
//
// Translation boundary for the discovery search feature. Converts the generated
// `MasterSearchResult` / `SalonSearchResult` DTOs into the domain
// [MasterSearchItem] / [SalonSearchItem] value objects. NO generated DTO type is
// allowed to escape past this layer — the repository returns only domain types.
//
// Null contract:
//   - A null/empty `masterId` / `salonId` is a broken backend contract: the
//     mapper throws [ServerFailure] rather than emitting a model with an empty
//     required id (mobile-backlog J-1/J-2/J-3 mapper pattern).
//   - `firstName` / `lastName` / `name` fall back to '' (keeps name rendering
//     branch-free).
//   - `avgRating` falls back to 0.0 when the DTO omits/nulls it (per phase doc).
//   - Price fields are delivered as `num?`; converted to `double?` via
//     `.toDouble()`. No divide-by-100 (the backend sends currency units, not
//     kopecks).
//   - A salon's `avgRating` / `reviewCount` stay null when the DTO omits them.
//   - `photos` / `photoCount` fall back to none / 0 (phase 759).
//
// Pure translation classes — no network calls, no state. Call only from
// [HttpSearchRepository].

import 'dart:developer';

import 'package:beautica_api/beautica_api.dart';
import 'package:flutter/foundation.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo_mapper.dart';
import 'package:beautica_mobile/shared/formatters/address_lines.dart';
import 'package:beautica_mobile/shared/util/sanitize_display_text.dart';

import '../domain/master_search_item.dart';
import '../domain/salon_search_item.dart';

/// Pre-joins the (auth-gated) street, building number, and optional free-text
/// location note into one street detail line, or returns `null` when the street
/// is absent/blank. Pure-Dart so the data layer can compute it at map time
/// without importing `presentation/`. Only the street/building/note portion is
/// precomputed here — the city/district locality (which needs l10n formatting)
/// stays in the card's `build()`. Composition rules (parts skipped when
/// blank, no stray separators):
///   - street + buildingNo → «street, buildingNo» (street alone → just street;
///     a building number with no street → `null`, since the street anchors the
///     line);
///   - locationNote appended as a quiet « · note» suffix (never bracketed, and
///     dropped entirely when blank → no dangling separator).
///
/// SANITIZATION (Phase 253 audit fix — mobile-security MEDIUM)
/// ----------------------------------------------------------
/// All three inputs are provider-authored free text validated server-side by
/// `@Size` only — no character class — and the composed line renders through a
/// bare `Text` in `ResultAddressBlock` (`result_address_block.dart:144`) on
/// every search result card. A lone U+202E in a street name would reorder the
/// rendered address on a list every client scrolls, so each part goes through
/// `sanitizeDisplayText` before it is composed.
///
/// The street + buildingNo half is delegated to [buildStreetLine]
/// (`shared/formatters/address_lines.dart:92`), which already owns exactly this
/// composition AND sanitizes-then-tests internally — reused rather than
/// re-implemented, so the search cards and the master/salon profile screens can
/// never disagree about what «street, buildingNo» is. What this function
/// composes is unchanged; only its inputs are now clean.
///
/// The note is sanitized here because no composer downstream does — the same
/// reason `favorite_mapper.dart` owns its note (see that file's header).
String? _formatAddressLine(String? street, String? buildingNo, String? note) {
  final String? streetLine = buildStreetLine(street, buildingNo);
  if (streetLine == null) return null;
  // Sanitize BEFORE the emptiness test: a note made entirely of characters
  // `sanitizeDisplayText` strips is `isNotEmpty` before sanitization and empty
  // after it, so testing first would append a dangling ' · ' separator.
  final String n = note == null ? '' : sanitizeDisplayText(note).trim();
  return n.isEmpty ? streetLine : '$streetLine$kServiceNamesSeparator$n';
}

/// A provider-authored label without bidi / zero-width characters.
String? _label(String? value) =>
    value == null ? null : sanitizeDisplayText(value);

/// Provider-authored service names without bidi / zero-width characters; a
/// name with nothing left is dropped.
List<String> _names(Iterable<String>? names) =>
    List<String>.unmodifiable(<String>[
      for (final String name in names ?? const <String>[])
        if (sanitizeDisplayText(name) case final String clean
            when clean.trim().isNotEmpty)
          clean,
    ]);

/// Phase 759 — the card's work photos; a server without the field gives none.
/// Phase 760 — one photo per id (the id names its key and Hero tag).
List<PortfolioPhoto> _cardPhotos(Iterable<SearchCardPhoto>? dtos) {
  if (dtos == null) return const <PortfolioPhoto>[];
  final Set<String> ids = <String>{};
  return List<PortfolioPhoto>.unmodifiable(
    PortfolioPhotoMapper.fromSearchCards(
      dtos,
    ).where((PortfolioPhoto p) => ids.add(p.id)),
  );
}

/// The total portfolio size, never below the number of photos at hand.
int _photoCount(int? total, List<PortfolioPhoto> photos) =>
    total == null || total < photos.length ? photos.length : total;

/// Translates [MasterSearchResult] DTOs into the domain [MasterSearchItem].
abstract final class MasterSearchMapper {
  static const _tag = 'feature.discovery.mapper';

  /// Maps a single [MasterSearchResult] DTO to [MasterSearchItem].
  ///
  /// Throws [ServerFailure] (statusCode `null`) when [dto.masterId] is absent —
  /// a result with no id is unusable downstream (routing to the public profile
  /// keys on it), so it is rejected rather than emitted with an empty id.
  static MasterSearchItem fromDto(MasterSearchResult dto) {
    final id = dto.masterId;
    if (id == null || id.isEmpty) {
      if (kDebugMode) {
        log(
          'MasterSearchResult.masterId is null/empty — broken backend contract',
          name: _tag,
          level: 1000,
        );
      }
      throw const ServerFailure(statusCode: null);
    }

    // Backend contract: serviceNames is always present ([] when none, ≤3
    // entries, custom-preferred). The generated builtSet is defensively
    // null-coalesced to const [] so a stale/omitting payload still yields a
    // card with no service line rather than a crash.
    final List<String> serviceNames = _names(dto.serviceNames);

    // Matched service names (≤3) are populated by the backend ONLY when the
    // search carried a `serviceTypeSlugs` filter; otherwise the list is empty
    // and the pre-joined line stays null (the card falls back to serviceNames).
    final List<String> matchedServiceNames = _names(dto.matchedServiceNames);

    final List<PortfolioPhoto> photos = _cardPhotos(dto.photos);

    return MasterSearchItem(
      photos: photos,
      photoCount: _photoCount(dto.photoCount, photos),
      isFavorite: dto.isFavorite ?? false,
      masterId: id,
      firstName: sanitizeDisplayText(dto.firstName ?? ''),
      lastName: sanitizeDisplayText(dto.lastName ?? ''),
      avatarUrl: dto.avatarUrl,
      // Per phase doc: default a missing/null rating to 0.0 (not null).
      avgRating: dto.avgRating ?? 0.0,
      reviewCount: dto.reviewCount,
      cityLabel: _label(dto.cityLabel),
      districtLabel: _label(dto.districtLabel),
      minEffectivePrice: dto.minEffectivePrice?.toDouble(),
      priceMax: dto.priceMax?.toDouble(),
      street: dto.street,
      buildingNo: dto.buildingNo,
      locationNote: dto.locationNote,
      // Pre-join the street detail line ONCE here (mirrors servicesLine) so the
      // scrolling result list never re-runs the join per card build(). Street +
      // building + note only — the locality stays in the card.
      addressLine: _formatAddressLine(
        dto.street,
        dto.buildingNo,
        dto.locationNote,
      ),
      serviceNames: serviceNames,
      // Pre-join the preview line ONCE here so the scrolling result list never
      // re-runs join() per card build() (LOW perf fix). Null when empty → the
      // card omits the line (no placeholder).
      servicesLine: serviceNames.isEmpty
          ? null
          : serviceNames.join(kServiceNamesSeparator),
      // Matched-service line: same ' · ' join + null-when-empty contract as
      // servicesLine. Pre-joined ONCE here so the card never join()s per build.
      matchedServicesLine: matchedServiceNames.isEmpty
          ? null
          : matchedServiceNames.join(kServiceNamesSeparator),
    );
  }
}

/// Translates [SalonSearchResult] DTOs into the domain [SalonSearchItem].
abstract final class SalonSearchMapper {
  static const _tag = 'feature.discovery.mapper';

  /// Maps a single [SalonSearchResult] DTO to [SalonSearchItem].
  ///
  /// Throws [ServerFailure] (statusCode `null`) when [dto.salonId] is absent.
  static SalonSearchItem fromDto(SalonSearchResult dto) {
    final id = dto.salonId;
    if (id == null || id.isEmpty) {
      if (kDebugMode) {
        log(
          'SalonSearchResult.salonId is null/empty — broken backend contract',
          name: _tag,
          level: 1000,
        );
      }
      throw const ServerFailure(statusCode: null);
    }

    // Backend contract: serviceNames is always present ([] when none, ≤3
    // entries). Defensively null-coalesced so a stale/omitting payload still
    // yields a card with no service line rather than a crash.
    final List<String> serviceNames = _names(dto.serviceNames);

    // Matched service names (≤3) are populated by the backend ONLY when the
    // search carried a `serviceTypeSlugs` filter; otherwise the list is empty
    // and the pre-joined line stays null (the card falls back to serviceNames).
    final List<String> matchedServiceNames = _names(dto.matchedServiceNames);

    final List<PortfolioPhoto> photos = _cardPhotos(dto.photos);

    return SalonSearchItem(
      photos: photos,
      photoCount: _photoCount(dto.photoCount, photos),
      reviewCount: dto.reviewCount,
      isFavorite: dto.isFavorite ?? false,
      salonId: id,
      name: sanitizeDisplayText(dto.name ?? ''),
      avatarUrl: dto.avatarUrl,
      // Null (not 0.0) when the server sends none; never invent one.
      avgRating: dto.avgRating?.toDouble(),
      cityLabel: _label(dto.cityLabel),
      districtLabel: _label(dto.districtLabel),
      priceMin: dto.priceMin?.toDouble(),
      priceMax: dto.priceMax?.toDouble(),
      street: dto.street,
      buildingNo: dto.buildingNo,
      locationNote: dto.locationNote,
      // Pre-join the street detail line ONCE here (mirrors the master mapper) so
      // the scrolling result list never re-runs the join per card build().
      // Street + building + note only — the locality stays in the card.
      addressLine: _formatAddressLine(
        dto.street,
        dto.buildingNo,
        dto.locationNote,
      ),
      serviceNames: serviceNames,
      // Pre-join the preview line ONCE here (mirrors the master mapper) so the
      // scrolling result list never re-runs join() per card build(). Null when
      // empty → the card omits the line (no placeholder).
      servicesLine: serviceNames.isEmpty
          ? null
          : serviceNames.join(kServiceNamesSeparator),
      // Matched-service line: same ' · ' join + null-when-empty contract as
      // servicesLine. Pre-joined ONCE here so the card never join()s per build.
      matchedServicesLine: matchedServiceNames.isEmpty
          ? null
          : matchedServiceNames.join(kServiceNamesSeparator),
    );
  }
}
