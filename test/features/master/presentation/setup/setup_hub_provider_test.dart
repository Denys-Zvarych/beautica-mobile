// Phase 663 (D2) — the derived `setupHubProvider`.
//
// REAL setupHubProvider + REAL readiness hints over fake data sources (see
// `setup_hub_test_world.dart`). Pins: every required combination, each
// optional rule, doneCount / next, optional-source failures (never block),
// required-source failures (AsyncError), account isolation and the refresh
// after the hints are invalidated (the hub's `true`-pop path, D4).

import 'dart:async';

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/setup/setup_hub_provider.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/services/data/master_service_catalog_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/fakes/fake_notification_repository.dart'
    show FixedRoleAuth;
import 'setup_hub_test_world.dart';

class _ThrowingHints extends BookingLinkSetupHintsNotifier {
  @override
  BookingLinkSetupHints build(
    BookingLinkKind kind,
    String salonId,
    String userId,
  ) => throw StateError('hints boom');
}

void main() {
  late Map<String, HubWorld> worlds;

  setUp(() => worlds = <String, HubWorld>{'u1': HubWorld(), 'u2': HubWorld()});

  Future<ProviderContainer> boot({
    List<Object> extra = const <Object>[],
  }) async {
    final ProviderContainer c = ProviderContainer(
      retry: (_, _) => null,
      overrides: <Object>[
        authProvider.overrideWith(
          () => FixedRoleAuth(UserRole.independentMaster),
        ),
        ...hubWorldOverrides((String id) => worlds[id] ?? HubWorld()),
        ...extra,
      ].cast<Override>(),
    );
    addTearDown(c.dispose);
    await c.read(authProvider.future);
    return c;
  }

  // The provider is autoDispose: hold a listener, as the hub screen does.
  Future<SetupHubState> hub(ProviderContainer c, [String user = 'u1']) {
    c.listen(setupHubProvider(user), (_, _) {});
    return c.read(setupHubProvider(user).future);
  }

  group('required tasks (MAS-02 verdict reused)', () {
    for (final bool s in <bool>[false, true]) {
      for (final bool v in <bool>[false, true]) {
        test('schedule=$s services=$v → bookable=${s && v}', () async {
          worlds['u1'] = HubWorld(hasSchedule: s, hasServices: v);
          final SetupHubState st = await hub(await boot());
          expect(st.isDone(HubTask.schedule), s);
          expect(st.isDone(HubTask.services), v);
          expect(st.bookable, s && v);
          expect(st.requiredDone, (s ? 1 : 0) + (v ? 1 : 0));
        });
      }
    }

    test('a cold hub never reads as bookable before the sources settle', () async {
      // Nothing set up: the FIRST emitted value must already be «not bookable»
      // (the hints notifier alone reads a loading source as «nothing missing»).
      final ProviderContainer c = await boot();
      final List<AsyncValue<SetupHubState>> seen =
          <AsyncValue<SetupHubState>>[];
      c.listen(
        setupHubProvider('u1'),
        (_, next) => seen.add(next),
        fireImmediately: true,
      );
      await hub(c);
      expect(
        seen.where((a) => a.hasValue).every((a) => !a.requireValue.bookable),
        isTrue,
      );
    });
  });

  group('loading sources (R1)', () {
    test('a required source still loading → hub stays loading, never '
        'bookable', () async {
      worlds['u1'] = HubWorld(
        hasSchedule: true,
        hasServices: true,
        hangCatalog: true,
      );
      final ProviderContainer c = await boot();
      final List<AsyncValue<SetupHubState>> seen =
          <AsyncValue<SetupHubState>>[];
      c.listen(
        setupHubProvider('u1'),
        (_, next) => seen.add(next),
        fireImmediately: true,
      );
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(c.read(setupHubProvider('u1')).isLoading, isTrue);
      expect(c.read(setupHubProvider('u1')).hasValue, isFalse);
      expect(seen.any((a) => a.hasValue), isFalse);
    });
  });

  group('optional tasks', () {
    test('photos = avatar AND a portfolio photo; one part is half', () async {
      worlds['u1'] = HubWorld(avatarUrl: 'https://x.test/a.jpg');
      SetupHubState st = await hub(await boot());
      expect(st.isDone(HubTask.photos), isFalse);
      expect(st.fill(HubTask.photos), 0.5);
      worlds['u1'] = HubWorld(portfolio: 1);
      st = await hub(await boot());
      expect(st.isDone(HubTask.photos), isFalse);
      expect(st.fill(HubTask.photos), 0.5);
      worlds['u1'] = HubWorld(avatarUrl: 'https://x.test/a.jpg', portfolio: 1);
      st = await hub(await boot());
      expect(st.isDone(HubTask.photos), isTrue);
      expect(st.fill(HubTask.photos), 1);
      worlds['u1'] = HubWorld();
      st = await hub(await boot());
      expect(st.isDone(HubTask.photos), isFalse);
      expect(st.fill(HubTask.photos), 0);
    });

    test('about = non-blank bio; a title alone does not count', () async {
      worlds['u1'] = HubWorld(title: 'Майстер манікюру');
      expect((await hub(await boot())).isDone(HubTask.about), isFalse);
      worlds['u1'] = HubWorld(bio: '  ');
      expect((await hub(await boot())).isDone(HubTask.about), isFalse);
      worlds['u1'] = HubWorld(bio: 'Досвід 5 років', title: 'Стиліст');
      final SetupHubState st = await hub(await boot());
      expect(st.isDone(HubTask.about), isTrue);
      expect(st.aboutSummary, 'Стиліст');
    });

    test('portfolio = non-empty list, with its count', () async {
      worlds['u1'] = HubWorld(portfolio: 3);
      final SetupHubState st = await hub(await boot());
      expect(st.portfolioCount, 3);
    });

    test('summaries are built from live data', () async {
      worlds['u1'] = HubWorld(
        hasSchedule: true,
        hasServices: true,
        servicePrice: 350,
      );
      final SetupHubState st = await hub(await boot());
      expect(st.scheduleSummary?.isRange, isTrue);
      expect(st.scheduleSummary?.days, <int>[0, 1, 2, 3, 4]);
      expect(st.servicesSummary?.count, 1);
      expect(st.servicesSummary?.minPrice, 350);
    });
  });

  group('doneCount', () {
    test('0 of 4', () async {
      final SetupHubState st = await hub(await boot());
      expect(st.doneCount, 0);
    });

    test('schedule only → 1 done', () async {
      worlds['u1'] = HubWorld(hasSchedule: true);
      final SetupHubState st = await hub(await boot());
      expect(st.doneCount, 1);
    });

    test('4 of 4 → complete', () async {
      worlds['u1'] = HubWorld(
        hasSchedule: true,
        hasServices: true,
        avatarUrl: 'a',
        bio: 'b',
        portfolio: 1,
      );
      final SetupHubState st = await hub(await boot());
      expect(st.doneCount, 4);
      expect(st.complete, isTrue);
    });
  });

  group('failures', () {
    test('an optional-source error → not done, still data', () async {
      worlds['u1'] = HubWorld(
        hasSchedule: true,
        hasServices: true,
        portfolio: 2,
        failPortfolio: true,
        failWeekly: true,
      );
      final SetupHubState st = await hub(await boot());
      expect(st.portfolioCount, 0);
      expect(st.scheduleSummary, isNull);
      // The required verdicts are untouched.
      expect(st.bookable, isTrue);
    });

    test('an optional source that never completes → timeout, not done, still '
        'data', () async {
      final Duration saved = setupHubOptionalTimeout;
      setupHubOptionalTimeout = const Duration(milliseconds: 50);
      addTearDown(() => setupHubOptionalTimeout = saved);
      worlds['u1'] = HubWorld(
        hasSchedule: true,
        hasServices: true,
        hangPortfolio: true,
      );
      final SetupHubState st = await hub(await boot());
      expect(st.portfolioCount, 0);
      expect(st.bookable, isTrue);
      expect(st.scheduleSummary, isNotNull);
    });

    test('portfolio timeout + avatar → half «Фото», not done', () async {
      final Duration saved = setupHubOptionalTimeout;
      setupHubOptionalTimeout = const Duration(milliseconds: 50);
      addTearDown(() => setupHubOptionalTimeout = saved);
      worlds['u1'] = HubWorld(
        hasSchedule: true,
        hasServices: true,
        avatarUrl: 'https://x.test/a.jpg',
        hangPortfolio: true,
      );
      final SetupHubState st = await hub(await boot());
      expect(st.portfolioCount, 0);
      expect(st.isDone(HubTask.photos), isFalse);
      expect(st.fill(HubTask.photos), 0.5);
      expect(st.doneCount, 2);
    });

    test('a required-source error (service catalogue) → AsyncError', () async {
      worlds['u1'] = HubWorld(failCatalog: true);
      final ProviderContainer c = await boot();
      await expectLater(hub(c), throwsA(anything));
      expect(c.read(setupHubProvider('u1')).hasError, isTrue);
    });

    test('a required-source error (own master row) → AsyncError', () async {
      worlds['u1'] = HubWorld(failProfile: true);
      final ProviderContainer c = await boot();
      await expectLater(hub(c), throwsA(anything));
    });

    test(
      'catalogue fails while readiness is still pending, then readiness '
      'fails late → AsyncError, a late failure raises no uncaught async error',
      () async {
        final Completer<void> gate = Completer<void>();
        worlds['u1'] = HubWorld(failCatalog: true, readinessGate: gate);
        final List<Object> uncaught = <Object>[];
        await runZonedGuarded(() async {
          final ProviderContainer c = await boot();
          await expectLater(hub(c), throwsA(anything));
          expect(c.read(setupHubProvider('u1')).hasError, isTrue);
          // The abandoned readiness read now fails with nobody awaiting it.
          gate.complete();
          for (int i = 0; i < 20; i++) {
            await Future<void>.delayed(Duration.zero);
          }
        }, (Object e, StackTrace _) => uncaught.add(e));
        expect(uncaught, isEmpty);
      },
    );

    test(
      'catalogue fails while the master row is pending, then the master '
      'row fails late → AsyncError, a late failure raises no uncaught async error',
      () async {
        final Completer<void> gate = Completer<void>();
        worlds['u1'] = HubWorld(failCatalog: true, profileGate: gate);
        final List<Object> uncaught = <Object>[];
        await runZonedGuarded(() async {
          final ProviderContainer c = await boot();
          c.listen(setupHubProvider('u1'), (_, _) {});
          // Let the catalogue fail first, with nobody awaiting it yet.
          for (int i = 0; i < 20; i++) {
            await Future<void>.delayed(Duration.zero);
          }
          gate.complete();
          await expectLater(
            c.read(setupHubProvider('u1').future),
            throwsA(anything),
          );
          for (int i = 0; i < 20; i++) {
            await Future<void>.delayed(Duration.zero);
          }
        }, (Object e, StackTrace _) => uncaught.add(e));
        expect(uncaught, isEmpty);
      },
    );

    test('a hints error → AsyncError', () async {
      final ProviderContainer c = await boot(
        extra: <Object>[
          bookingLinkSetupHintsProvider.overrideWith2((_) => _ThrowingHints()),
        ],
      );
      await expectLater(hub(c), throwsA(anything));
      expect(c.read(setupHubProvider('u1')).hasError, isTrue);
    });
  });

  group('account isolation', () {
    test('user B never sees user A\'s state', () async {
      worlds['u1'] = HubWorld(
        hasSchedule: true,
        hasServices: true,
        avatarUrl: 'a',
        bio: 'b',
        portfolio: 2,
      );
      worlds['u2'] = HubWorld();
      final ProviderContainer c = await boot();
      final SetupHubState a = await hub(c, 'u1');
      expect(a.doneCount, 4);

      (c.read(authProvider.notifier) as FixedRoleAuth).switchUser('u2');
      final SetupHubState b = await hub(c, 'u2');
      expect(b.doneCount, 0);
      expect(b.bookable, isFalse);
    });
  });

  group('refresh after a task save (D4)', () {
    test('invalidating the hints entry re-derives the verdict', () async {
      final ProviderContainer c = await boot();
      expect((await hub(c)).bookable, isFalse);
      c.listen(setupHubProvider('u1'), (_, _) {});

      worlds['u1'] = HubWorld(hasSchedule: true, hasServices: true);
      // What the hub does on a `true` pop; the source providers are refreshed
      // by the saves themselves.
      c.invalidate(
        bookingLinkSetupHintsProvider(BookingLinkKind.master, '', 'u1'),
      );
      c.invalidate(masterServiceCatalogProvider);
      c.invalidate(effectiveScheduleProvider);
      await Future<void>.delayed(Duration.zero);
      expect((await hub(c)).bookable, isTrue);
    });
  });

  // Phase 665 R14 (D4) — the hub reads the master row through
  // `selectAsync((m) => m)`: it rebuilds exactly when the row VALUE changes, and
  // not at all when the row is re-fetched equal.
  group('master row refresh (D4)', () {
    // One hub rebuild = one `isLoading` notification (the refresh re-enters
    // loading before settling), counted after the cold build.
    Future<int> rebuildsAfterInvalidate(ProviderContainer c) async {
      await hub(c);
      int rebuilds = 0;
      c.listen(setupHubProvider('u1'), (_, AsyncValue<SetupHubState> next) {
        if (next.isLoading) rebuilds++;
      });
      c.invalidate(masterProfileProvider);
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await c.read(setupHubProvider('u1').future);
      return rebuilds;
    }

    test('a changed bio rebuilds the hub once and the about task becomes '
        'done', () async {
      final ProviderContainer c = await boot();
      expect((await hub(c)).isDone(HubTask.about), isFalse);

      worlds['u1']!.bio = 'Новий опис';
      final int rebuilds = await rebuildsAfterInvalidate(c);

      expect(rebuilds, 1);
      expect(
        c.read(setupHubProvider('u1')).requireValue.isDone(HubTask.about),
        isTrue,
      );
    });

    test('an equal master row does not rebuild the hub', () async {
      final ProviderContainer c = await boot();

      final int rebuilds = await rebuildsAfterInvalidate(c);

      expect(rebuilds, 0);
      expect(
        c.read(setupHubProvider('u1')).requireValue.isDone(HubTask.about),
        isFalse,
      );
    });
  });
}
