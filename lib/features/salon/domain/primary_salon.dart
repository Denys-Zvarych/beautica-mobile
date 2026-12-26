// Phase 669 — the owner's primary salon, ONE definition for every reader (the
// setup hub, the registration «Готово» subtitle, the hub route guard).
//
// Pure Dart.

import 'salon.dart';

/// The owner's primary salon: the only one, else the one flagged primary;
/// `null` when there is none (several salons and none flagged, or no salon).
Salon? primarySalonOf(List<Salon> salons) {
  if (salons.length == 1) return salons.single;
  for (final Salon s in salons) {
    if (s.isPrimary ?? false) return s;
  }
  return null;
}
