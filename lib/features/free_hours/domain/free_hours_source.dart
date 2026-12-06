// Phase 608 — what the «Вільні години» card reads its times from: the
// master's active public link and the service whose duration decides the
// 30-minute grid (the master's shortest one, A3). Pure Dart.

import 'package:freezed_annotation/freezed_annotation.dart';

part 'free_hours_source.freezed.dart';

/// Whose link the card reads: the master's own page, or a salon page narrowed
/// to one of its masters (phase 610).
enum FreeHoursSourceKind { master, salon }

/// One master of a salon's public page that the «Вільні години» card can read
/// (phase 610): the name exactly as the salon page shows it and the id of the
/// master's shortest service on that page.
@freezed
abstract class FreeHoursSalonMaster with _$FreeHoursSalonMaster {
  const factory FreeHoursSalonMaster({
    required String masterId,
    required String name,

    /// The `masterServiceId` of the master's shortest service (B609
    /// `durationMinutes`; a tie goes to the first in coverage order).
    required String serviceId,
  }) = _FreeHoursSalonMaster;
}

@freezed
abstract class FreeHoursSource with _$FreeHoursSource {
  const factory FreeHoursSource({
    /// The link's slug (`/book/{slug}`).
    required String slug,

    /// The canonical link url, exactly as the backend built it (no `?s=`).
    required String url,

    /// The master's shortest active service on the link.
    required String serviceId,

    /// Phase 610 — [FreeHoursSourceKind.salon] reads the salon link for
    /// [masterId]; every pre-610 source is a master link.
    @Default(FreeHoursSourceKind.master) FreeHoursSourceKind kind,

    /// The salon master's id (salon sources only).
    String? masterId,

    /// The salon master's name for the card (salon sources only).
    String? masterName,
  }) = _FreeHoursSource;
}
