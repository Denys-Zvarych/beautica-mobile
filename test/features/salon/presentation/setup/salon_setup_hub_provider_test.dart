// Phase 669 (D4) — the derived `salonSetupHubProvider`.
//
// REAL salonSetupHubProvider + REAL readiness hints (owner path, D3) over fake
// data sources (see `salon_setup_hub_test_world.dart`). Pins: the required
// combinations, each optional rule, 663 R1 (a required source still loading →
// provider loading, never bookable), required-source failures (AsyncError),
// optional-source failures/timeouts (data, task not done), account isolation,
// the no-primary-salon signal and the hints invalidation (663 R5).

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/salon/domain/salon_setup_hub.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_setup_hub_provider.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/services/data/master_service_catalog_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/fakes/fake_notification_repository.dart'
    show FixedRoleAuth;
import 'salon_setup_hub_test_world.dart';

class _CountingHints extends BookingLinkSetupHintsNotifier {
  _CountingHints(this.builds);
  final List<int> builds;

  @override
  BookingLinkSetupHints build(
    BookingLinkKind kind,
    String salonId,
    String userId,
  ) {
    builds.add(builds.length);
    return super.build(kind, salonId, userId);
  }
}

void main() {
  late Map<String, SalonHubWorld> worlds;

  setUp(
    () => worlds = <String, SalonHubWorld>{
      'u1': SalonHubWorld(),
      'u2': SalonHubWorld(),
    },
  );

  Future<ProviderContainer> boot({
    List<Object> extra = const <Object>[],
  }) async {
    final ProviderContainer c = ProviderContainer(
      retry: (_, _) => null,
      overrides: <Object>[
        authProvider.overrideWith(
          () => FixedRoleAuth(UserRole.salonOwner, salonId: salonHubSalonId),
        ),
        ...salonHubWorldOverrides((String id) => worlds[id] ?? SalonHubWorld()),
        ...extra,
      ].cast<Override>(),
    );
    addTearDown(c.dispose);
    await c.read(authProvider.future);
    return c;
  }

  // autoDispose: hold a listener, as the hub screen does.
  Future<SalonSetupHubState?> hub(ProviderContainer c, [String user = 'u1']) {
    c.listen(salonSetupHubProvider(user), (_, _) {});
    return c.read(salonSetupHubProvider(user).future);
  }

  Future<SalonSetupHubState> hubOf(
    ProviderContainer c, [
    String user = 'u1',
  ]) async {
    final SalonSetupHubState? s = await hub(c, user);
    return s!;
  }

  group('required tasks (the owner\'s own MAS-02 verdict)', () {
    for (final bool s in <bool>[false, true]) {
      for (final bool v in <bool>[false, true]) {
        test('schedule=$s services=$v → bookable=${s && v}', () async {
          worlds['u1'] = SalonHubWorld(hasSchedule: s, hasServices: v);
          final SalonSetupHubState st = await hubOf(await boot());
          expect(st.isDone(SalonHubTask.schedule), s);
          expect(st.isDone(SalonHubTask.services), v);
          expect(st.bookable, s && v);
        });
      }
    }

    test(
      'a cold hub never reads as bookable before the sources settle',
      () async {
        final ProviderContainer c = await boot();
        final List<AsyncValue<SalonSetupHubState?>> seen =
            <AsyncValue<SalonSetupHubState?>>[];
        c.listen(
          salonSetupHubProvider('u1'),
          (_, next) => seen.add(next),
          fireImmediately: true,
        );
        await hub(c);
        expect(
          seen
              .where((a) => a.hasValue)
              .every((a) => a.requireValue?.bookable != true),
          isTrue,
        );
      },
    );
  });

  group('loading sources (663 R1)', () {
    test('a required source still loading → provider loading, never '
        'bookable', () async {
      worlds['u1'] = SalonHubWorld(
        hasSchedule: true,
        hasServices: true,
        hangCatalog: true,
      );
      final ProviderContainer c = await boot();
      final List<AsyncValue<SalonSetupHubState?>> seen =
          <AsyncValue<SalonSetupHubState?>>[];
      c.listen(
        salonSetupHubProvider('u1'),
        (_, next) => seen.add(next),
        fireImmediately: true,
      );
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(c.read(salonSetupHubProvider('u1')).isLoading, isTrue);
      expect(c.read(salonSetupHubProvider('u1')).hasValue, isFalse);
      expect(seen.any((a) => a.hasValue), isFalse);
    });
  });

  group('optional tasks', () {
    test('photos = logo AND cover, from the salon', () async {
      worlds['u1'] = SalonHubWorld(logoUrl: 'https://x.test/l.jpg');
      SalonSetupHubState st = await hubOf(await boot());
      expect(st.isDone(SalonHubTask.photos), isFalse);
      expect((st.hasLogo, st.hasCover), (true, false));
      worlds['u1'] = SalonHubWorld(coverUrl: 'https://x.test/c.jpg');
      st = await hubOf(await boot());
      expect((st.hasLogo, st.hasCover), (false, true));
      worlds['u1'] = SalonHubWorld(
        logoUrl: 'https://x.test/l.jpg',
        coverUrl: 'https://x.test/c.jpg',
        ownerAvatarUrl: 'https://x.test/o.jpg',
      );
      st = await hubOf(await boot());
      expect(st.isDone(SalonHubTask.photos), isTrue);
      expect(st.ownerHasAvatar, isTrue);
    });

    test('about = non-blank description', () async {
      worlds['u1'] = SalonHubWorld(description: '   ');
      expect((await hubOf(await boot())).isDone(SalonHubTask.about), isFalse);
      worlds['u1'] = SalonHubWorld(description: 'Затишний салон');
      final SalonSetupHubState st = await hubOf(await boot());
      expect(st.isDone(SalonHubTask.about), isTrue);
      expect(st.description, 'Затишний салон');
    });

    test(
      'team = a live invite OR a staff member other than the owner',
      () async {
        expect((await hubOf(await boot())).isDone(SalonHubTask.team), isFalse);
        worlds['u1'] = SalonHubWorld(pendingInvites: 2);
        SalonSetupHubState st = await hubOf(await boot());
        expect(st.isDone(SalonHubTask.team), isTrue);
        expect((st.staffCount, st.pendingInvites), (0, 2));
        worlds['u1'] = SalonHubWorld(staff: 1);
        st = await hubOf(await boot());
        expect(st.isDone(SalonHubTask.team), isTrue);
        expect((st.staffCount, st.pendingInvites), (1, 0));
      },
    );

    test('summaries are built from live data', () async {
      worlds['u1'] = SalonHubWorld(
        hasSchedule: true,
        hasServices: true,
        servicePrice: 350,
      );
      final SalonSetupHubState st = await hubOf(await boot());
      expect(st.schedule?.isRange, isTrue);
      expect(st.schedule?.days, <int>[0, 1, 2, 3, 4]);
      expect(st.services?.count, 1);
      expect(st.services?.minPrice, 350);
    });
  });

  group('failures', () {
    test('an optional-source error → not done, still data', () async {
      worlds['u1'] = SalonHubWorld(
        hasSchedule: true,
        hasServices: true,
        description: 'Опис',
        pendingInvites: 1,
        failProfile: true,
        failInvites: true,
        failWeekly: true,
      );
      final SalonSetupHubState st = await hubOf(await boot());
      expect(st.isDone(SalonHubTask.about), isFalse);
      expect(st.isDone(SalonHubTask.team), isFalse);
      expect(st.schedule, isNull);
      expect(st.bookable, isTrue);
    });

    test('an optional source that never completes → timeout, not done, '
        'still data', () async {
      final Duration saved = salonSetupHubOptionalTimeout;
      salonSetupHubOptionalTimeout = const Duration(milliseconds: 50);
      addTearDown(() => salonSetupHubOptionalTimeout = saved);
      worlds['u1'] = SalonHubWorld(
        hasSchedule: true,
        hasServices: true,
        description: 'Опис',
        hangProfile: true,
      );
      final SalonSetupHubState st = await hubOf(await boot());
      expect(st.isDone(SalonHubTask.about), isFalse);
      expect(st.bookable, isTrue);
    });

    test('a required source that never completes → retryable NetworkFailure '
        'after the ceiling, never a spinner forever', () async {
      final Duration saved = salonSetupHubRequiredTimeout;
      salonSetupHubRequiredTimeout = const Duration(milliseconds: 50);
      addTearDown(() => salonSetupHubRequiredTimeout = saved);
      worlds['u1'] = SalonHubWorld(hangCatalog: true);
      final ProviderContainer c = await boot();
      await expectLater(hub(c), throwsA(isA<NetworkFailure>()));
      expect(c.read(salonSetupHubProvider('u1')).hasError, isTrue);
    });

    test('slow required sources share ONE budget: a 250 ms salons read then a '
        'hung catalogue fails at 400 ms of VIRTUAL time, not 250 + 400', () {
      final Duration savedBudget = salonSetupHubRequiredTimeout;
      final Duration Function() Function() savedSource =
          salonSetupHubElapsedSource;
      addTearDown(() {
        salonSetupHubRequiredTimeout = savedBudget;
        salonSetupHubElapsedSource = savedSource;
      });
      salonSetupHubRequiredTimeout = const Duration(milliseconds: 400);
      worlds['u1'] = SalonHubWorld(
        hangCatalog: true,
        salonsDelay: const Duration(milliseconds: 250),
      );
      fakeAsync((FakeAsync fake) {
        // The budget reads the VIRTUAL clock — no wall-clock time involved.
        salonSetupHubElapsedSource = () {
          final Duration start = fake.elapsed;
          return () => fake.elapsed - start;
        };
        ProviderContainer? c;
        boot().then((ProviderContainer v) => c = v);
        fake.flushMicrotasks();
        Object? error;
        Duration? failedAt;
        final Duration t0 = fake.elapsed;
        hub(c!).then<void>(
          (_) {},
          onError: (Object e) {
            error = e;
            failedAt = fake.elapsed - t0;
          },
        );
        fake.elapse(const Duration(milliseconds: 399));
        expect(error, isNull, reason: 'still inside the single 400 ms budget');
        fake.elapse(const Duration(milliseconds: 1));
        fake.flushMicrotasks();
        expect(error, isA<NetworkFailure>());
        expect(failedAt, const Duration(milliseconds: 400));
      });
    });

    test('a required-source error (service catalogue) → AsyncError', () async {
      worlds['u1'] = SalonHubWorld(failCatalog: true);
      final ProviderContainer c = await boot();
      await expectLater(hub(c), throwsA(anything));
      expect(c.read(salonSetupHubProvider('u1')).hasError, isTrue);
    });
  });

  group('no primary salon (D2)', () {
    test('emits null so the screen redirects to the salon home', () async {
      worlds['u1'] = SalonHubWorld(hasSalon: false);
      expect(await hub(await boot()), isNull);
    });
  });

  group('account isolation', () {
    test('user B never sees user A\'s state', () async {
      worlds['u1'] = SalonHubWorld(
        hasSchedule: true,
        hasServices: true,
        logoUrl: 'l',
        coverUrl: 'c',
        description: 'd',
        pendingInvites: 1,
      );
      worlds['u2'] = SalonHubWorld();
      final ProviderContainer c = await boot();
      final SalonSetupHubState a = await hubOf(c, 'u1');
      expect(a.doneCount, 5);

      (c.read(authProvider.notifier) as FixedRoleAuth).switchUser('u2');
      final SalonSetupHubState b = await hubOf(c, 'u2');
      expect(b.doneCount, 0);
      expect(b.bookable, isFalse);
    });
  });

  group('refresh after a task save (663 R5)', () {
    test('invalidating the hints entry re-derives the verdict, proved by a '
        'build-counting fake', () async {
      final List<int> builds = <int>[];
      final ProviderContainer c = await boot(
        extra: <Object>[
          bookingLinkSetupHintsProvider.overrideWith2(
            (_) => _CountingHints(builds),
          ),
        ],
      );
      expect((await hubOf(c)).bookable, isFalse);
      final int before = builds.length;
      expect(before, greaterThan(0));

      worlds['u1'] = SalonHubWorld(hasSchedule: true, hasServices: true);
      c.invalidate(
        bookingLinkSetupHintsProvider(BookingLinkKind.master, '', 'u1'),
      );
      c.invalidate(masterServiceCatalogProvider);
      c.invalidate(effectiveScheduleProvider);
      await Future<void>.delayed(Duration.zero);
      expect((await hubOf(c)).bookable, isTrue);
      expect(builds.length, greaterThan(before));
    });
  });
}
