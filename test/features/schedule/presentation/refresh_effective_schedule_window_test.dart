// `refreshEffectiveScheduleWindow` (the «Вільні години» day sheet's re-read of
// ONE `(scope, range)` window): a pinned window is invalidated AND eagerly
// re-read; a window nobody built is invalidated without a fetch; other
// windows are untouched.

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository_provider.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockScheduleRepository extends Mock implements ScheduleRepository {}

const ScheduleScope _scope = ScheduleScope.own(masterId: 'refresh-window-m');
final ScheduleRange _a = ScheduleRange(
  from: DateTime(2026, 7, 1),
  to: DateTime(2026, 7, 31),
);
final ScheduleRange _b = ScheduleRange(
  from: DateTime(2026, 8, 1),
  to: DateTime(2026, 8, 31),
);

class _Harness {
  _Harness() {
    when(
      () => repo.listOverrides(any(), any()),
    ).thenAnswer((_) async => const <ScheduleOverride>[]);
    when(() => repo.effectiveSchedule(any(), any())).thenAnswer((inv) async {
      final DateTime from = inv.positionalArguments[0] as DateTime;
      final DateTime to = inv.positionalArguments[1] as DateTime;
      final ScheduleRange r = ScheduleRange(from: from, to: to);
      fetches.add(r);
      return <EffectiveDay>[
        EffectiveDay(
          date: r.from,
          source: EffectiveSource.template,
          intervals: const <WorkInterval>[],
        ),
      ];
    });
  }

  final _MockScheduleRepository repo = _MockScheduleRepository();
  final List<ScheduleRange> fetches = <ScheduleRange>[];

  int count(ScheduleRange r) => fetches.where((f) => f == r).length;
}

void main() {
  setUpAll(() {
    registerFallbackValue(DateTime(2026, 6, 1));
  });

  Future<(ProviderContainer, WidgetRef)> pump(
    WidgetTester tester,
    _Harness h,
  ) async {
    late WidgetRef captured;
    final ProviderContainer container = ProviderContainer(
      retry: beauticaProviderRetry,
      overrides: [
        scheduleRepositoryProvider.overrideWith((ref, scope) => h.repo),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            captured = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    return (container, captured);
  }

  testWidgets('a pinned window is re-fetched at once; another window is not', (
    tester,
  ) async {
    final _Harness h = _Harness();
    final (container, ref) = await pump(tester, h);
    await container.read(effectiveScheduleProvider(_scope, _a).future);
    await container.read(effectiveScheduleProvider(_scope, _b).future);
    expect(h.count(_a), 1);
    expect(h.count(_b), 1);

    refreshEffectiveScheduleWindow(ref, _scope, _a);
    // No read here: the fetch must come from the refresh itself.
    await tester.pump();

    expect(h.count(_a), 2, reason: 'the pinned window was re-read');
    expect(h.count(_b), 1, reason: 'a sibling window is untouched');

    // Drain the 5-minute TTL pins (fake clock) so no Timer outlives the test.
    await tester.pumpWidget(const SizedBox());
    // fixed-wait-ok: crosses the 5-minute keepalive TTL on purpose (fake clock) so the pin timers fire
    await tester.pump(const Duration(minutes: 6));
  });

  testWidgets('a window nobody built is not fetched by the refresh', (
    tester,
  ) async {
    final _Harness h = _Harness();
    final (_, ref) = await pump(tester, h);

    refreshEffectiveScheduleWindow(ref, _scope, _a);
    await tester.pump();

    expect(h.fetches, isEmpty);
  });
}
