// M585 rev. 3 (SCH-65) — unit tests for [StagedScheduleWindow]: value equality
// and the open-ended («Постійно») flag.

import 'package:beautica_mobile/features/schedule/domain/staged_schedule_window.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime start = DateTime(2026, 6, 9);
  final DateTime end = DateTime(2026, 6, 30);

  test('a window without an end is open-ended', () {
    expect(StagedScheduleWindow(start: start).isOpenEnded, isTrue);
    expect(StagedScheduleWindow(start: start).end, isNull);
  });

  test('a window with an end is bounded', () {
    expect(StagedScheduleWindow(start: start, end: end).isOpenEnded, isFalse);
  });

  test('equality is by value over start and end', () {
    expect(
      StagedScheduleWindow(start: start, end: end),
      StagedScheduleWindow(
        start: DateTime(2026, 6, 9),
        end: DateTime(2026, 6, 30),
      ),
    );
    expect(
      StagedScheduleWindow(start: start),
      StagedScheduleWindow(start: DateTime(2026, 6, 9)),
    );
    expect(
      StagedScheduleWindow(start: start),
      isNot(StagedScheduleWindow(start: start, end: end)),
    );
    expect(
      StagedScheduleWindow(start: start, end: end),
      isNot(StagedScheduleWindow(start: DateTime(2026, 6, 10), end: end)),
    );
  });
}
