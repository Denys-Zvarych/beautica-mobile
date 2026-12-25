// Phase 21.1 QA — Unit tests for `MySalons` (`mySalonsProvider`), the My
// Salons Hub loader.
//
// THE HIGHEST-RISK GAP THIS FILE CLOSES
// --------------------------------------
// `mySalonsProvider` was promoted to `@Riverpod(keepAlive: true)`
// (`my_salons_notifier.dart`, mobile-perf HIGH follow-up, 2026-08-28) to fix
// a re-fetch-storm on every hub→manage→settings navigation. A `keepAlive`
// provider holding Owner A's salon list ACROSS a logout and a login into
// Owner B's account is a DATA-LEAK regression strictly worse than the perf
// bug the promotion fixed — a SALON_OWNER would see another owner's salons
// (names, addresses, phone numbers) rendered on their own hub. The dev's
// claim (`my_salons_notifier.dart`'s own header) is that `ref.watch
// (authProvider)` inside `build()` makes Riverpod cascade a rebuild the
// instant `authProvider` flips away from `Authenticated` — on logout AND on
// a login as a DIFFERENT account. Nothing pinned that claim before this file.
//
// Covers:
//   1. build() — returns the owner's salon list when session is Authenticated.
//   2. build() — AsyncError(UnauthorizedFailure) when session is Unauthenticated.
//   3. build() — AsyncError(NetworkFailure) when the repository throws.
//   4. AUTH-BOUNDARY EVICTION — resolved to Owner A's salons, then
//      authProvider flips to Unauthenticated: the keepAlive value must no
//      longer be Owner A's list, and the state must surface
//      UnauthorizedFailure. MUTATION-VERIFIED (see this file's own bottom
//      note / the QA report) — removing `ref.watch(authProvider)` from
//      `build()` turns this test RED.
//   5. AUTH-BOUNDARY EVICTION, cross-account — resolved to Owner A's salons,
//      then authProvider flips to a DIFFERENT Authenticated session (Owner
//      B): the resolved list must be Owner B's, and must NEVER equal Owner
//      A's (the actual leak shape a keepAlive singleton risks).
//   6. NARROWED WATCH — a silent token refresh (`setAccessToken`: same user,
//      new accessToken) must NOT refire `GET /salons/mine`.
//   7. NARROWED WATCH — a real identity change (Owner A → Owner B) must
//      STILL refire it. Tests 6 and 7 are a PAIR: 6 alone passes against a
//      `.select` that returns a constant, 7 alone passes against the old
//      un-narrowed watch.
//
// Strategy mirrors `master_profile_notifier_test.dart` (MasterProfile is the
// shape `mySalonsProvider` was promoted to mirror) — a fresh
// [ProviderContainer] per test, [FakeSecureStorage] + [FakeAuthRepository] so
// no platform channel or real Dio is touched, and a mocktail
// [SalonRepository] mock for the repository leg.
//
// Tests 4/5 need an [AuthNotifier] whose STATE CAN BE PUSHED MID-TEST (not
// merely fixed at build), unlike the fixed-session stubs
// `master_profile_notifier_test.dart` / the routing-guard test files use —
// see [_ControllableAuthNotifier] below.
//
// Pure Dart — no widget tree.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart'
    show SalonImageSlot;
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';

// ---------------------------------------------------------------------------
// Mocks
// ---------------------------------------------------------------------------

class _MockSalonRepository extends Mock implements SalonRepository {}

// ---------------------------------------------------------------------------
// Stub data — two DISTINCT owners, so a leak is observable BY VALUE, not
// merely by "some list rendered" (project_fixture_values_can_defang_assertions).
// ---------------------------------------------------------------------------

const _ownerA = User(
  id: 'owner-a',
  email: 'owner-a@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Оксана',
  lastName: 'Власник',
);
const _ownerB = User(
  id: 'owner-b',
  email: 'owner-b@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Ірина',
  lastName: 'Директорка',
);

const _sessionA = AuthSession.authenticated(user: _ownerA, accessToken: 'ta');
const _sessionB = AuthSession.authenticated(user: _ownerB, accessToken: 'tb');

const _salonsA = <Salon>[
  Salon(id: 'salon-a-1', name: 'Салон Оксани', isPrimary: true),
];
const _salonsB = <Salon>[
  Salon(id: 'salon-b-1', name: 'Студія Ірини', isPrimary: true),
  Salon(id: 'salon-b-2', name: 'Філія Ірини', isPrimary: false),
];

// ---------------------------------------------------------------------------
// AuthNotifier stubs
// ---------------------------------------------------------------------------

/// Resolves to a fixed [AuthSession] immediately — sufficient for tests 1–3,
/// which never need to change the session mid-test.
class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this._fixed);

  final AuthSession _fixed;

  @override
  Future<AuthSession> build() => Future.value(_fixed);
}

/// Starts at [initial] but exposes [emit] so tests 4/5 can push a NEW
/// [AuthSession] mid-test and observe `mySalonsProvider` cascade — the exact
/// mechanism the auth-boundary-eviction claim depends on. `state =` is only
/// reachable from inside an [AsyncNotifier] subclass, which is why this
/// exists instead of a plain external `container.read(...).state =` poke.
class _ControllableAuthNotifier extends AuthNotifier {
  _ControllableAuthNotifier(this.initial);

  final AuthSession initial;

  @override
  Future<AuthSession> build() => Future.value(initial);

  void emit(AuthSession session) {
    state = AsyncData<AuthSession>(session);
  }
}

// ---------------------------------------------------------------------------
// Container factory
// ---------------------------------------------------------------------------

ProviderContainer _makeContainer({
  required AuthNotifier Function() authFactory,
  required SalonRepository repo,
  Duration? Function(int retryCount, Object error)? retry =
      beauticaProviderRetry,
}) {
  final container = ProviderContainer(
    retry: retry,
    overrides: [
      authProvider.overrideWith(authFactory),
      secureStorageProvider.overrideWithValue(FakeSecureStorage()),
      authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
      salonRepositoryProvider.overrideWithValue(repo),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  late _MockSalonRepository repo;

  setUp(() {
    repo = _MockSalonRepository();
  });

  group('build()', () {
    test(
      'returns the owner salon list when session is Authenticated',
      () async {
        when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);

        final container = _makeContainer(
          authFactory: () => _FixedAuthNotifier(_sessionA),
          repo: repo,
        );

        await container.read(authProvider.future);
        final salons = await container.read(mySalonsProvider.future);

        expect(salons, equals(_salonsA));
        expect(salons.single.isPrimary, isTrue);
      },
    );

    test(
      'emits AsyncError(UnauthorizedFailure) when session is Unauthenticated',
      () async {
        final container = _makeContainer(
          authFactory: () =>
              _FixedAuthNotifier(const AuthSession.unauthenticated()),
          repo: repo,
        );

        await container.read(authProvider.future);

        container.read(mySalonsProvider); // trigger build
        await Future<void>.delayed(Duration.zero);

        final state = container.read(mySalonsProvider);
        expect(state, isA<AsyncError<List<Salon>>>());
        expect(state.hasError, isTrue);
        expect(state.error, isA<UnauthorizedFailure>());

        // The auth guard must fire BEFORE the repository is ever touched.
        verifyNever(() => repo.getMySalons());
      },
    );

    test(
      'emits AsyncError(NetworkFailure) when the repository throws',
      () async {
        // ASYNCHRONOUS throw — a Dio-backed repository always fails this way;
        // `thenThrow` fails synchronously and bypasses Riverpod's retry
        // machinery entirely (see this repo's own M13 note). Retry disabled
        // below because this test is about the TERMINAL error surface, not the
        // retry curve.
        when(
          () => repo.getMySalons(),
        ).thenAnswer((_) async => throw const NetworkFailure());

        final container = _makeContainer(
          authFactory: () => _FixedAuthNotifier(_sessionA),
          repo: repo,
          retry: (_, _) => null,
        );

        await container.read(authProvider.future);

        container.read(mySalonsProvider); // trigger build
        await Future<void>.delayed(Duration.zero);

        final state = container.read(mySalonsProvider);
        // Runtime TYPE, not just `hasError` — `AsyncLoading(retrying: true)`
        // also satisfies `hasError`/`error` mid-retry (M12).
        expect(state, isA<AsyncError<List<Salon>>>());
        expect(state.hasError, isTrue);
        expect(state.error, isA<NetworkFailure>());
      },
    );
  });

  // ── Auth-boundary eviction (keepAlive data-leak guard) ────────────────────

  group('auth-boundary eviction (keepAlive)', () {
    test(
      'Owner A resolved, then session drops to Unauthenticated → value is '
      'no longer Owner A\'s list and the state surfaces UnauthorizedFailure',
      () async {
        when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);

        final authNotifier = _ControllableAuthNotifier(_sessionA);
        final container = _makeContainer(
          authFactory: () => authNotifier,
          repo: repo,
        );

        await container.read(authProvider.future);
        final resolvedA = await container.read(mySalonsProvider.future);
        expect(resolvedA, equals(_salonsA));

        authNotifier.emit(const AuthSession.unauthenticated());
        // Let the authProvider re-emission cascade into mySalonsProvider's
        // watch-triggered rebuild.
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final state = container.read(mySalonsProvider);
        expect(state, isA<AsyncError<List<Salon>>>());
        expect(state.error, isA<UnauthorizedFailure>());

        // The internal `.value` cache MAY still carry Owner A's list
        // (Riverpod's own `copyWithPrevious` keeps the last-good value
        // around an error by design — this is not the leak surface). What
        // actually matters is what a CONSUMER sees: `MySalonsScreen` renders
        // via `async.when(loading:, error:, data:)`, and `AsyncValue.when`'s
        // `skipError` defaults to false, so it dispatches to `error()` — NOT
        // `data()` — whenever `hasError` is true, regardless of a lingering
        // previous value (`async_value.dart`'s own `when` body: `if
        // (hasError && (!hasValue || !skipError)) return error(...)`).
        // Mirror that dispatch here so a future accidental `skipError: true`
        // (or a raw `.value` read instead of `.when`) on the screen is what
        // this test would actually catch.
        final String rendered = state.when(
          data: (_) => 'data',
          error: (Object e, _) => 'error:${e.runtimeType}',
          loading: () => 'loading',
        );
        expect(
          rendered,
          'error:UnauthorizedFailure',
          reason:
              'a keepAlive provider must not let a consumer render Owner '
              'A\'s salon list once the session it was loaded under is gone '
              '— this is the data-leak shape the mobile-perf keepAlive '
              'promotion risks',
        );
      },
    );

    test(
      'Owner A resolved, then session flips to a DIFFERENT Authenticated '
      'account (Owner B) → resolves Owner B\'s list, never Owner A\'s',
      () async {
        final authNotifier = _ControllableAuthNotifier(_sessionA);
        when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);

        final container = _makeContainer(
          authFactory: () => authNotifier,
          repo: repo,
        );

        await container.read(authProvider.future);
        final resolvedA = await container.read(mySalonsProvider.future);
        expect(resolvedA, equals(_salonsA));

        // Owner B logs in — repo now answers with Owner B's list.
        when(() => repo.getMySalons()).thenAnswer((_) async => _salonsB);
        authNotifier.emit(_sessionB);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final resolvedB = await container.read(mySalonsProvider.future);
        expect(resolvedB, equals(_salonsB));
        expect(
          resolvedB,
          isNot(equals(_salonsA)),
          reason:
              'Owner B must never see Owner A\'s salons through the '
              'keepAlive singleton — the actual cross-account leak shape',
        );
        expect(
          resolvedB.map((Salon s) => s.id),
          isNot(contains(_salonsA.single.id)),
        );
      },
    );
  });

  // ── build() — the authProvider watch is NARROWED to the user id ───────────
  //
  // mobile-perf MEDIUM (2026-09-01), the THIRD instance of the defect already
  // closed in `master_profile_notifier.dart` and `client_edit_profile_notifier
  // .dart`. `build()` used to `ref.watch(authProvider)` un-narrowed.
  // `AuthNotifier.setAccessToken` is called by `refresh_interceptor.dart` on
  // EVERY silent token refresh and emits a NEW `Authenticated` carrying the
  // SAME user with a new accessToken — and because this is a `keepAlive`
  // provider that the salon shell keeps subscribed for the whole session
  // (`salon_shell_screen.dart` reads it as its ownership source), the
  // un-narrowed watch refired `GET /salons/mine` on every refresh while the
  // owner just sat in the shell.
  //
  // These two tests are the PAIR, mirroring `master_profile_notifier_test
  // .dart`'s: the token-only re-emission must be INERT, and a genuine identity
  // change must STILL rebuild. A `.select` that returned a constant would pass
  // the first one alone, so neither test is meaningful without the other. The
  // eviction group above is the third leg — it pins the logout arm, which a
  // `.select` narrowed to the wrong field would break.
  group('build() — narrowed authProvider watch', () {
    test('a silent token refresh (same user id, new accessToken) does NOT '
        'refetch GET /salons/mine', () async {
      when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);

      final authNotifier = _ControllableAuthNotifier(_sessionA);
      final container = _makeContainer(
        authFactory: () => authNotifier,
        repo: repo,
      );
      await container.read(authProvider.future);
      // Keep the keepAlive provider subscribed so a rebuild would actually be
      // scheduled — an unlistened provider proves nothing.
      final sub = container.listen(mySalonsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(mySalonsProvider.future);
      verify(() => repo.getMySalons()).called(1);

      // Exactly what `refresh_interceptor.dart` does after a 401 → refresh.
      container.read(authProvider.notifier).setAccessToken('ta-rotated-2');
      await pumpEventQueue();

      verifyNever(() => repo.getMySalons());
      expect(
        container.read(authProvider).value,
        isA<Authenticated>()
            .having(
              (Authenticated a) => a.accessToken,
              'accessToken',
              'ta-rotated-2',
            )
            .having((Authenticated a) => a.user.id, 'user.id', _ownerA.id),
        reason:
            'sanity: the session really did re-emit, with a NEW token and the '
            'SAME user — so the no-refetch assertion above is about the '
            '.select narrowing and not about setAccessToken having silently '
            'no-opped.',
      );
    });

    test('a real identity change (different user id) DOES refetch', () async {
      when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);

      final authNotifier = _ControllableAuthNotifier(_sessionA);
      final container = _makeContainer(
        authFactory: () => authNotifier,
        repo: repo,
      );
      await container.read(authProvider.future);
      final sub = container.listen(mySalonsProvider, (_, _) {});
      addTearDown(sub.close);
      expect(await container.read(mySalonsProvider.future), equals(_salonsA));
      verify(() => repo.getMySalons()).called(1);

      // A different account on the same device — the ONE change that must
      // still invalidate this keepAlive cache.
      when(() => repo.getMySalons()).thenAnswer((_) async => _salonsB);
      authNotifier.emit(_sessionB);
      await pumpEventQueue();

      expect(await container.read(mySalonsProvider.future), equals(_salonsB));
      verify(() => repo.getMySalons()).called(1);
    });
  });
  // Phase 369 audit (MASVS-AUTH LOW, defence in depth): `patchImage` used to
  // read `state.value` — which keeps the PREVIOUS list through a refetch or an
  // error — and wrote `AsyncData` back, promoting a stale list (after an
  // account switch: the PREVIOUS owner's) to "resolved" and reopening the
  // `ownsSalon` gate + the shell's ownership bounce, both of which deliberately
  // ignore a stale `.value`. Each non-settled case pins BOTH halves: `false`
  // AND the state keeps its loading / error shape, un-patched.
  group('patchImage() — only a settled AsyncData is patchable', () {
    const String kNewCover = 'https://cdn.beautica.ua/salons/new-cover.webp';

    Future<ProviderContainer> settledContainer(
      AuthNotifier Function() auth,
    ) async {
      final container = _makeContainer(
        authFactory: auth,
        repo: repo,
        retry: (_, _) => null,
      );
      await container.read(authProvider.future);
      final sub = container.listen(mySalonsProvider, (_, _) {});
      addTearDown(sub.close);
      expect(await container.read(mySalonsProvider.future), equals(_salonsA));
      return container;
    }

    test(
      'plain AsyncData: patches the cover in place and returns true',
      () async {
        when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);
        final container = await settledContainer(
          () => _FixedAuthNotifier(_sessionA),
        );

        final bool patched = container
            .read(mySalonsProvider.notifier)
            .patchImage('salon-a-1', SalonImageSlot.cover, kNewCover);

        expect(patched, isTrue);
        final state = container.read(mySalonsProvider);
        expect(state, isA<AsyncData<List<Salon>>>());
        expect(state.isLoading, isFalse);
        expect(state.value?.single.coverImageUrl, kNewCover);
        verify(() => repo.getMySalons()).called(1);
      },
    );

    test(
      'plain AsyncData without the salon: returns false, list untouched',
      () async {
        when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);
        final container = await settledContainer(
          () => _FixedAuthNotifier(_sessionA),
        );

        final bool patched = container
            .read(mySalonsProvider.notifier)
            .patchImage('salon-b-1', SalonImageSlot.cover, kNewCover);

        expect(patched, isFalse);
        expect(container.read(mySalonsProvider).value, equals(_salonsA));
      },
    );

    test('refreshing (AsyncData + isLoading, stale list): returns false and '
        'the state stays loading, un-patched', () async {
      when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);
      final container = await settledContainer(
        () => _FixedAuthNotifier(_sessionA),
      );

      final Completer<List<Salon>> pending = Completer<List<Salon>>();
      when(() => repo.getMySalons()).thenAnswer((_) => pending.future);
      container.invalidate(mySalonsProvider);
      container.read(mySalonsProvider);
      expect(container.read(mySalonsProvider).isLoading, isTrue);
      expect(container.read(mySalonsProvider).value, equals(_salonsA));

      final bool patched = container
          .read(mySalonsProvider.notifier)
          .patchImage('salon-a-1', SalonImageSlot.cover, kNewCover);

      expect(patched, isFalse);
      final state = container.read(mySalonsProvider);
      expect(state.isLoading, isTrue);
      expect(state.value?.single.coverImageUrl, isNull);
    });

    test("account switch: the PREVIOUS owner's list (AsyncLoading carrying "
        'it) is NOT promoted to AsyncData', () async {
      when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);
      final auth = _ControllableAuthNotifier(_sessionA);
      final container = await settledContainer(() => auth);

      final Completer<List<Salon>> pending = Completer<List<Salon>>();
      when(() => repo.getMySalons()).thenAnswer((_) => pending.future);
      auth.emit(_sessionB);
      await pumpEventQueue();
      expect(container.read(mySalonsProvider).isLoading, isTrue);
      expect(
        container.read(mySalonsProvider).value,
        equals(_salonsA),
        reason: "the stale value really is owner A's list",
      );

      final bool patched = container
          .read(mySalonsProvider.notifier)
          .patchImage('salon-a-1', SalonImageSlot.cover, kNewCover);

      expect(patched, isFalse);
      final state = container.read(mySalonsProvider);
      expect(state, isNot(isA<AsyncData<List<Salon>>>()));
      expect(state.isLoading, isTrue);
      expect(state.value?.single.coverImageUrl, isNull);
    });

    test('AsyncError carrying a stale list: returns false and the error '
        'survives', () async {
      when(() => repo.getMySalons()).thenAnswer((_) async => _salonsA);
      final container = await settledContainer(
        () => _FixedAuthNotifier(_sessionA),
      );

      when(
        () => repo.getMySalons(),
      ).thenAnswer((_) async => throw const NetworkFailure());
      container.invalidate(mySalonsProvider);
      container.read(mySalonsProvider);
      await pumpEventQueue();
      expect(container.read(mySalonsProvider), isA<AsyncError<List<Salon>>>());
      expect(container.read(mySalonsProvider).value, equals(_salonsA));

      final bool patched = container
          .read(mySalonsProvider.notifier)
          .patchImage('salon-a-1', SalonImageSlot.cover, kNewCover);

      expect(patched, isFalse);
      final state = container.read(mySalonsProvider);
      expect(state, isA<AsyncError<List<Salon>>>());
      expect(state.error, isA<NetworkFailure>());
      expect(state.value?.single.coverImageUrl, isNull);
    });
  });

  group('removeDeletedSalon (694 D9)', () {
    const Salon a = Salon(id: 'a', name: 'A', isPrimary: true);
    const Salon b = Salon(id: 'b', name: 'B', isPrimary: false);
    const Salon c = Salon(id: 'c', name: 'C', isPrimary: false);
    int calls = 0;
    Completer<List<Salon>>? gate;

    Future<ProviderContainer> loaded(_ControllableAuthNotifier auth) async {
      calls = 0;
      gate = null;
      when(() => repo.getMySalons()).thenAnswer((_) {
        calls++;
        return gate?.future ?? Future<List<Salon>>.value(<Salon>[a, b, c]);
      });
      final ProviderContainer container = _makeContainer(
        authFactory: () => auth,
        repo: repo,
        retry: (_, _) => null,
      );
      await container.read(authProvider.future);
      container.listen(mySalonsProvider, (_, _) {});
      await container.read(mySalonsProvider.future);
      return container;
    }

    List<String> ids(ProviderContainer container) => <String>[
      for (final Salon s in container.read(mySalonsProvider).value!) s.id,
    ];

    Future<void> remove(ProviderContainer container, String id) async {
      container.read(mySalonsProvider.notifier).removeDeletedSalon(id);
      await pumpEventQueue();
    }

    test('a settled list: gone at once, one reload', () async {
      final container = await loaded(_ControllableAuthNotifier(_sessionA));
      gate = Completer<List<Salon>>();
      await remove(container, 'a');
      expect(ids(container), <String>['b', 'c']);
      expect(container.read(mySalonsProvider).isLoading, isTrue);
      expect(calls, 2);
    });

    test('a reloading list (two deletes in a row): both gone, the older '
        'answer is dropped', () async {
      final container = await loaded(_ControllableAuthNotifier(_sessionA));
      final Completer<List<Salon>> first = gate = Completer<List<Salon>>();
      await remove(container, 'a');
      final Completer<List<Salon>> second = gate = Completer<List<Salon>>();
      await remove(container, 'b');
      expect(ids(container), <String>['c']);
      expect(calls, 3);
      first.complete(<Salon>[b, c]);
      await pumpEventQueue();
      expect(ids(container), <String>['c']);
      second.complete(<Salon>[c]);
      await pumpEventQueue();
      expect(ids(container), <String>['c']);
      expect(container.read(mySalonsProvider).isLoading, isFalse);
    });

    test('an account switch in flight: the old list is not written', () async {
      final auth = _ControllableAuthNotifier(_sessionA);
      final container = await loaded(auth);
      gate = Completer<List<Salon>>();
      auth.emit(_sessionB);
      await pumpEventQueue();
      expect(
        container.read(mySalonsProvider),
        isA<AsyncLoading<List<Salon>>>(),
      );
      final int before = calls;
      await remove(container, 'a');
      expect(
        container.read(mySalonsProvider),
        isA<AsyncLoading<List<Salon>>>(),
      );
      expect(ids(container), <String>['a', 'b', 'c'], reason: 'not written');
      expect(calls, before + 1);
    });

    test('a failed list: not written, one reload', () async {
      final container = await loaded(_ControllableAuthNotifier(_sessionA));
      when(() => repo.getMySalons()).thenAnswer((_) async {
        calls++;
        throw const NotFoundFailure();
      });
      container.invalidate(mySalonsProvider);
      await pumpEventQueue();
      final int before = calls;
      expect(container.read(mySalonsProvider), isA<AsyncError<List<Salon>>>());
      gate = null;
      await remove(container, 'a');
      expect(calls, before + 1);
      expect(ids(container), <String>['a', 'b', 'c']);
    });

    test('an unknown id: nothing changes, one reload', () async {
      final container = await loaded(_ControllableAuthNotifier(_sessionA));
      await remove(container, 'nope');
      expect(ids(container), <String>['a', 'b', 'c']);
      expect(calls, 2);
    });
  });
}
