// Phase 608 — the master schedule's «Вільні години» share icon watches
// `freeHoursEntryVisibleProvider`, which reads the REAL booking-links API; the
// Dio request leaves a pending timer past the tree. Every shared test
// bootstrap pins it hidden unless the caller owns the visibility itself
// (overrides it, or overrides `bookingLinksProvider` to drive it).

import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_links_provider.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';

List<Object> withDefaultNoFreeHoursEntry(List<Object> overrides) {
  final bool callerOwnsIt = overrides.any(
    (Object o) =>
        o is Override &&
        (o.origin == freeHoursEntryVisibleProvider ||
            o.origin == bookingLinksProvider),
  );
  return callerOwnsIt
      ? overrides
      : <Object>[
          freeHoursEntryVisibleProvider.overrideWith(
            (Ref ref, ScheduleScope? _) => false,
          ),
          ...overrides,
        ];
}
