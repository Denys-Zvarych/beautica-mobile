// M688 (D1) — the client TTL of an in-memory social ticket (AUTH-101, AUTH-123).
//
// A ticket is older than it looks in two ways: a [Stopwatch] does not run while
// the device sleeps, and the wall clock can be moved back. Age is therefore the
// MAX of the two, so 15 minutes are never under-counted. The server cap stays
// the real limit; this only saves a doomed round trip.

import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'social_ticket_clock.g.dart';

/// How long the app keeps a social ticket.
const Duration kSocialTicketTtl = Duration(minutes: 15);

/// The two time sources of a ticket's age. Tests override
/// [socialTicketClockProvider] with a fake that drives both.
class SocialTicketClock {
  const SocialTicketClock();

  // instant-ok: an absolute instant used only as a difference (ticket age).
  DateTime now() => DateTime.now();

  Stopwatch startStopwatch() => Stopwatch()..start();
}

/// The age of one ticket, started when the app received it.
final class SocialTicketAge {
  SocialTicketAge.start(this._clock)
    : _receivedAt = _clock.now(),
      _stopwatch = _clock.startStopwatch();

  final SocialTicketClock _clock;
  final DateTime _receivedAt;
  final Stopwatch _stopwatch;

  Duration get elapsed {
    // instant-ok: compares two absolute instants (the ticket TTL).
    final Duration wall = _clock.now().difference(_receivedAt);
    final Duration monotonic = _stopwatch.elapsed;
    return wall > monotonic ? wall : monotonic;
  }

  bool get isExpired => elapsed >= kSocialTicketTtl;
}

@Riverpod(keepAlive: true)
SocialTicketClock socialTicketClock(Ref ref) => const SocialTicketClock();
