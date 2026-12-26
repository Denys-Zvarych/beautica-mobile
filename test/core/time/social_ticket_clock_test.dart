// M688 (D1) — a ticket's age is the MAX of the monotonic and the wall clock.

import 'package:beautica_mobile/core/time/social_ticket_clock.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes/fake_social_ticket_clock.dart';

void main() {
  late FakeSocialTicketClock clock;
  late SocialTicketAge age;

  setUp(() {
    clock = FakeSocialTicketClock();
    age = SocialTicketAge.start(clock);
  });

  test('device slept: stopwatch 1 min, wall 16 min → expired', () {
    clock
      ..advanceMonotonic(const Duration(minutes: 1))
      ..advanceWall(const Duration(minutes: 16));

    expect(age.isExpired, isTrue);
  });

  test('clock moved back: stopwatch 16 min, wall −1 h → expired', () {
    clock
      ..advanceMonotonic(const Duration(minutes: 16))
      ..advanceWall(const Duration(hours: -1));

    expect(age.isExpired, isTrue);
  });

  test('14:59 on both is live; 15:00 is expired', () {
    clock.advance(const Duration(minutes: 14, seconds: 59));
    expect(age.isExpired, isFalse);

    clock.advance(const Duration(seconds: 1));
    expect(age.isExpired, isTrue);
  });
}
