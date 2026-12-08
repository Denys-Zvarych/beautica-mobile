// Phase 608 — FreeHoursController: max days, removable times, restore, seed,
// and the A7 freshness check (`refreshForShare`).

import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_controller.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_day.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_selection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/test_container.dart';
import '../support/free_hours_fakes.dart';

final DateTime _d5 = DateTime(2026, 12, 5);
final DateTime _d6 = DateTime(2026, 12, 6);
final DateTime _d7 = DateTime(2026, 12, 7);
final DateTime _d8 = DateTime(2026, 12, 8);
final DateTime _d9 = DateTime(2026, 12, 9);

void main() {
  late FakeFreeHoursRepository repo;
  late ProviderContainer container;

  FreeHoursController ctl() =>
      container.read(freeHoursControllerProvider().notifier);
  FreeHoursSelection sel() => container.read(freeHoursControllerProvider());

  /// Loads (and keeps) the free times of [day], like the page's watch does.
  Future<void> load(DateTime day) async {
    container.listen(freeHoursDayTimesProvider(day), (_, _) {});
    await container.read(freeHoursDayTimesProvider(day).future);
  }

  setUp(() {
    repo = FakeFreeHoursRepository(
      dayTimes: <DateTime, List<String>>{
        _d5: <String>['09:00', '09:30', '10:00'],
        _d6: <String>['11:00', '11:30'],
        _d7: <String>['12:00'],
        _d8: <String>['13:00'],
        _d9: <String>['14:00'],
      },
    );
    container = makeTestContainer(
      overrides: <Object>[
        freeHoursRepositoryProvider.overrideWithValue(repo),
        freeHoursSourceProvider.overrideWith(
          (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
        ),
      ],
    );
    container.listen(freeHoursControllerProvider(), (_, _) {});
  });

  group('days', () {
    test('at most 3: the 4th is refused with `full`', () {
      for (final DateTime d in <DateTime>[_d5, _d6, _d7]) {
        expect(
          ctl().toggleQuickDay(d, selectable: true),
          FreeHoursToggle.added,
        );
      }
      expect(sel().selected, <DateTime>[_d5, _d6, _d7]);
      expect(ctl().toggleQuickDay(_d8, selectable: true), FreeHoursToggle.full);
      expect(sel().selected.length, kFreeHoursMaxDays);
    });

    test(
      'a quick chip toggles: add then remove; selection stays date-sorted',
      () {
        ctl().toggleQuickDay(_d7, selectable: true);
        ctl().toggleQuickDay(_d5, selectable: true);
        expect(sel().selected, <DateTime>[_d5, _d7]);
        expect(
          ctl().toggleQuickDay(_d5, selectable: true),
          FreeHoursToggle.removed,
        );
        expect(sel().selected, <DateTime>[_d7]);
      },
    );

    test('a day that cannot be picked is `blocked`', () {
      expect(
        ctl().toggleQuickDay(_d5, selectable: false),
        FreeHoursToggle.blocked,
      );
      expect(sel().selected, isEmpty);
    });

    test(
      'setPicked replaces the selection (≤ 3) and drops removals of days that left',
      () async {
        await load(_d5);
        ctl().toggleQuickDay(_d5, selectable: true);
        ctl().removeTime(_d5, '09:00');
        expect(sel().removed[_d5], <String>{'09:00'});

        ctl().setPicked(<DateTime>{_d9, _d7});
        expect(sel().selected, <DateTime>[_d7, _d9]);
        expect(sel().removed, isEmpty);

        ctl().setPicked(<DateTime>{_d5, _d6, _d7, _d8, _d9});
        expect(sel().selected.length, kFreeHoursMaxDays);
      },
    );

    test('removeDay forgets that day\'s removals', () async {
      await load(_d5);
      ctl().setPicked(<DateTime>{_d5, _d6});
      ctl().removeTime(_d5, '09:00');
      ctl().removeDay(_d5);
      expect(sel().selected, <DateTime>[_d6]);
      expect(sel().removed, isEmpty);
    });
  });

  group('times', () {
    test('removeTime hides one time; shownTimes excludes it', () async {
      await load(_d5);
      ctl().toggleQuickDay(_d5, selectable: true);
      ctl().removeTime(_d5, '09:30');
      expect(sel().anyRemoved, isTrue);
      expect(
        sel().shownTimes(_d5, <String>['09:00', '09:30', '10:00']),
        <String>['09:00', '10:00'],
      );
    });

    test(
      'removing the LAST time deselects the day and forgets its removals',
      () async {
        await load(_d6);
        ctl().toggleQuickDay(_d6, selectable: true);
        ctl().removeTime(_d6, '11:00');
        expect(sel().selected, <DateTime>[_d6]);
        ctl().removeTime(_d6, '11:30');
        expect(sel().selected, isEmpty);
        expect(sel().removed, isEmpty);
      },
    );

    test('restoreAll puts every time back but keeps the days', () async {
      await load(_d5);
      ctl().toggleQuickDay(_d5, selectable: true);
      ctl().removeTime(_d5, '09:00');
      ctl().restoreAll();
      expect(sel().anyRemoved, isFalse);
      expect(sel().selected, <DateTime>[_d5]);
    });
  });

  group('seed', () {
    FreeHoursCalendar calendar(DateTime firstOk) => FreeHoursCalendar(
      today: _d5,
      days: <DateTime, FreeHoursDayInfo>{
        _d5: FreeHoursDayInfo(
          block: firstOk == _d5
              ? FreeHoursDayBlock.none
              : FreeHoursDayBlock.full,
        ),
        _d6: FreeHoursDayInfo(
          block: firstOk == _d6
              ? FreeHoursDayBlock.none
              : FreeHoursDayBlock.full,
        ),
      },
    );

    test('picks the first selectable day ONCE', () {
      ctl().seed(calendar(_d6));
      expect(sel().selected, <DateTime>[_d6]);
      ctl().removeDay(_d6);
      ctl().seed(calendar(_d6));
      expect(
        sel().selected,
        isEmpty,
        reason: 'never re-seeded after the first',
      );
    });
  });

  group('refreshForShare (A7)', () {
    Future<void> pickD5() async {
      await load(_d5);
      ctl().toggleQuickDay(_d5, selectable: true);
    }

    test('nothing changed → false, selection untouched', () async {
      await pickD5();
      expect(await ctl().refreshForShare(), isFalse);
      expect(sel().selected, <DateTime>[_d5]);
    });

    test('a shown time vanished → true; the card re-reads the link', () async {
      await pickD5();
      repo.dayTimes[_d5] = <String>['09:00', '10:00']; // 09:30 got booked
      expect(await ctl().refreshForShare(), isTrue);
      expect(sel().selected, <DateTime>[_d5]);
      final List<String> fresh = await container.read(
        freeHoursDayTimesProvider(_d5).future,
      );
      expect(fresh, <String>['09:00', '10:00']);
    });

    test(
      'a removed time that vanished is not a change; its removal is pruned',
      () async {
        await pickD5();
        ctl().removeTime(_d5, '09:30');
        repo.dayTimes[_d5] = <String>['09:00', '10:00'];
        expect(await ctl().refreshForShare(), isFalse);
        expect(sel().removed[_d5] ?? const <String>{}, isEmpty);
      },
    );

    test('a day left with no time is deselected', () async {
      await pickD5();
      repo.dayTimes[_d5] = <String>[];
      expect(await ctl().refreshForShare(), isTrue);
      expect(sel().selected, isEmpty);
    });

    test('new times appearing do not block the share', () async {
      await pickD5();
      repo.dayTimes[_d5] = <String>['09:00', '09:30', '10:00', '10:30'];
      expect(await ctl().refreshForShare(), isFalse);
    });

    test('a read failure is thrown, nothing is changed', () async {
      await pickD5();
      repo.failWith = StateError('offline');
      await expectLater(ctl().refreshForShare(), throwsStateError);
      expect(sel().selected, <DateTime>[_d5]);
    });
  });
}
