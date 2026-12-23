// M688 (D1) — a hand-driven ticket clock: [advance] moves BOTH time sources,
// [advanceWall] / [advanceMonotonic] move one (device sleep, clock moved back).

import 'package:beautica_mobile/core/time/social_ticket_clock.dart';

class FakeSocialTicketClock extends SocialTicketClock {
  DateTime _now = DateTime.utc(2026, 12, 1, 12);
  Duration _monotonic = Duration.zero;

  void advance(Duration d) {
    advanceWall(d);
    advanceMonotonic(d);
  }

  void advanceWall(Duration d) => _now = _now.add(d);

  void advanceMonotonic(Duration d) => _monotonic += d;

  @override
  DateTime now() => _now;

  @override
  Stopwatch startStopwatch() => _FakeStopwatch(this, _monotonic);
}

class _FakeStopwatch implements Stopwatch {
  _FakeStopwatch(this._clock, this._startedAt);

  final FakeSocialTicketClock _clock;
  final Duration _startedAt;

  @override
  Duration get elapsed => _clock._monotonic - _startedAt;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
