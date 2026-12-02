// M584 / SCH-56 — a template save/apply refreshes EVERY provider schedule view
// at once. The OWNER's salon-wide roster schedule
// (`salonEffectiveScheduleProvider`, the salon «Записи» board's hours source)
// is one of those views.
//
// FINDING (mobile-security, confirmed by this test): the notifier's header
// (`salon_effective_schedule_notifier.dart`) DELIBERATELY watches neither
// `overridesProvider` nor `overridesRevisionProvider`, so the revision bump
// `WeeklyScheduleNotifier.save` now performs (and the bare
// `effectiveScheduleProvider` sweep) never reaches it: an owner who saves a
// master's template keeps an already-open board on the OLD hours for up to the
// 5-minute keepAlive TTL — and B581 silently deleted the overrides those old
// hours may come from.
//
// FIXED: `WeeklyScheduleNotifier` invalidates this salon's pinned roster windows
// on a template save/delete. The control test proves the harness is not the
// reason the refetch happens.

import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:beautica_mobile/features/schedule/data/schedule_repository.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository_provider.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/salon_effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_schedule_notifier.dart';

class _MockRoster extends Mock implements SalonRosterScheduleRepository {}

class _MockScheduleRepo extends Mock implements ScheduleRepository {}

const String _salonId = 'salon-velvet';
const ScheduleScope _scope = ScheduleScope.salonMaster(
  salonId: _salonId,
  masterId: 'master-1',
);

EffectiveDay _day(int startHour, int endHour) => EffectiveDay(
  date: DateTime(2026, 6, 15),
  source: EffectiveSource.template,
  intervals: <WorkInterval>[
    WorkInterval(
      start: TimeOfDay(hour: startHour, minute: 0),
      end: TimeOfDay(hour: endHour, minute: 0),
    ),
  ],
);

WeeklySchedule _template() => WeeklySchedule(
  id: 'schedule-1',
  validFrom: DateTime(2026, 6, 15),
  validTo: DateTime(2026, 6, 30),
  days: <TemplateDay>[
    for (int d = 1; d <= 7; d++)
      TemplateDay(dayOfWeek: d, label: 'd$d', intervals: <WorkInterval>[]),
  ],
);

({ProviderContainer container, int Function() fetches}) _harness() {
  final _MockRoster roster = _MockRoster();
  final _MockScheduleRepo repo = _MockScheduleRepo();
  int fetches = 0;
  when(
    () => roster.salonRosterEffectiveSchedule(any(), any(), any()),
  ).thenAnswer((_) async {
    fetches++;
    // First read: the OLD hours (an override's 09-20); after the template
    // apply the server answers the NEW template hours — so staleness is
    // visible in the DATA, not only in the call count.
    return <String, List<EffectiveDay>>{
      'm1': <EffectiveDay>[fetches == 1 ? _day(9, 20) : _day(14, 21)],
    };
  });
  when(
    () =>
        repo.upsertWeeklySchedule(any(), scheduleId: any(named: 'scheduleId')),
  ).thenAnswer((_) async => _template());
  when(
    () => repo.listWeeklySchedules(),
  ).thenAnswer((_) async => <WeeklySchedule>[_template()]);
  final ProviderContainer container = ProviderContainer(
    overrides: [
      salonRosterScheduleRepositoryProvider.overrideWithValue(roster),
      scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, fetches: () => fetches);
}

void main() {
  setUpAll(() {
    registerFallbackValue(DateTime.utc(2026));
    registerFallbackValue(_template());
  });

  final ScheduleRange month = ScheduleRange.month(DateTime(2026, 6, 15));

  test('CONTROL: the salon roster window is pinned — a second read without any '
      'template save does NOT refetch (so a refetch after save is attributable '
      'to the save alone)', () async {
    final h = _harness();
    final ProviderSubscription<AsyncValue<Map<String, List<EffectiveDay>>>>
    sub = h.container.listen(
      salonEffectiveScheduleProvider(_salonId, month),
      (_, _) {},
    );
    addTearDown(sub.close);
    await h.container.read(
      salonEffectiveScheduleProvider(_salonId, month).future,
    );
    await h.container.read(
      salonEffectiveScheduleProvider(_salonId, month).future,
    );
    expect(h.fetches(), 1);
  });

  test('a template save refreshes an ALREADY-OPEN owner salon roster view with '
      'the new hours, no manual reload (SCH-56)', () async {
    final h = _harness();
    final ProviderSubscription<AsyncValue<Map<String, List<EffectiveDay>>>>
    sub = h.container.listen(
      salonEffectiveScheduleProvider(_salonId, month),
      (_, _) {},
    );
    addTearDown(sub.close);
    final Map<String, List<EffectiveDay>> before = await h.container.read(
      salonEffectiveScheduleProvider(_salonId, month).future,
    );
    expect(before['m1']!.single.intervals.single.start.hour, 9);

    await h.container
        .read(weeklyScheduleProvider(_scope).notifier)
        .save(_template(), scheduleId: 'schedule-1');
    // Let any refetch the save triggered resolve.
    await Future<void>.delayed(Duration.zero);
    final Map<String, List<EffectiveDay>> after = await h.container.read(
      salonEffectiveScheduleProvider(_salonId, month).future,
    );

    expect(
      h.fetches(),
      2,
      reason: 'the open salon view must refetch after a template save',
    );
    expect(after['m1']!.single.intervals.single.start.hour, 14);
  });
}
