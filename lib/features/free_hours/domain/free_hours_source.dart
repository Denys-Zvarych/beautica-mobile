// Phase 608 — what the «Вільні години» card reads its times from: the
// master's active public link and the service whose duration decides the
// 30-minute grid (the master's shortest one, A3). Pure Dart.

import 'package:freezed_annotation/freezed_annotation.dart';

part 'free_hours_source.freezed.dart';

@freezed
abstract class FreeHoursSource with _$FreeHoursSource {
  const factory FreeHoursSource({
    /// The link's slug (`/book/{slug}`).
    required String slug,

    /// The canonical link url, exactly as the backend built it (no `?s=`).
    required String url,

    /// The master's shortest active service on the link.
    required String serviceId,
  }) = _FreeHoursSource;
}
