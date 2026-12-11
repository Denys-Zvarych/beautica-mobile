// M623 — the note screens' date line, «7 грудня 2026, 14:00» (Kyiv wall clock,
// like every other date in the app) and the failure → UI bridge.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';

/// «7 грудня 2026, 14:00».
String noteVisitLabel(DateTime startsAt) {
  final DateTime local = toBeauticaTime(startsAt);
  return '${local.day} ${monthGenitive(local.month)} ${local.year}, '
      '${formatSlotTime(startsAt)}';
}

/// The core [Failure] a screen's `ErrorState` shows for [error].
Failure asScreenFailure(Object error) => switch (error) {
  final Failure f => f,
  ClientNoteNetworkFailure() => const NetworkFailure(),
  // M625 (D2): a note the viewer may not edit is refused like a missing one.
  ClientNoteAccessDenied() => const NotFoundFailure(),
  _ => const UnknownFailure(),
};
