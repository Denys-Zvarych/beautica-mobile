// Phase 676 (D4; rulings P-1, P-2, P-3, X4, Q1) — socialProvidersProvider.
//
// The fetch is the injected `appConfigFetchProvider` (counted, optionally held
// on a Completer); the last-known-good copy is an in-memory DiagnosticsStore
// (writes counted); the clock is injected; resume goes through the real
// binding's lifecycle dispatch.
import 'dart:async';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/app_version/app_config_fetch.dart';
import 'package:beautica_mobile/core/diagnostics/crash_reporting_enabled_provider.dart';
import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/core/storage/storage_keys.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _MemStore implements DiagnosticsStore {
  final Map<String, String> data = <String, String>{};
  int writes = 0;
  Object? readError;

  /// When set, `read` waits on it (a slow secure-storage read).
  Completer<void>? readGate;

  @override
  Future<String?> read(String key) async {
    final Object? e = readError;
    if (e != null) throw e;
    final Completer<void>? gate = readGate;
    if (gate != null) await gate.future;
    return data[key];
  }

  @override
  Future<void> write(String key, String value) async {
    writes++;
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async => data.remove(key);
}

Response<ApiResponseAppConfigResponse> _resp(
  List<String>? providers, {
  int status = 200,
  bool nullData = false,
}) {
  final AppConfigResponse cfg = AppConfigResponse(
    (b) => b
      ..android = AndroidAppConfig(
        (a) => a
          ..minVersionCode = 1
          ..latestVersionCode = 1
          ..storeUrl = 'https://play.google.com/x',
      ).toBuilder()
      ..socialProviders = providers == null
          ? null
          : ListBuilder<String>(providers),
  );
  return Response<ApiResponseAppConfigResponse>(
    requestOptions: RequestOptions(path: '/app/config'),
    statusCode: status,
    data: ApiResponseAppConfigResponse(
      (b) => b
        ..success = true
        ..data = nullData ? null : cfg.toBuilder(),
    ),
  );
}

final class _Harness {
  _Harness({List<String>? initial = const <String>['GOOGLE']}) {
    reply = () async => _resp(initial);
    container = ProviderContainer(
      overrides: [
        diagnosticsStoreProvider.overrideWithValue(store),
        appConfigFetchProvider.overrideWithValue(() {
          calls++;
          return reply();
        }),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
  }

  final _MemStore store = _MemStore();
  late final ProviderContainer container;
  late Future<Response<ApiResponseAppConfigResponse>> Function() reply;
  int calls = 0;
  DateTime now = DateTime.utc(2026, 12, 20, 12);

  /// Mounts the provider and lets build + the microtask fetch settle.
  Future<Set<SocialProvider>> boot() async {
    container.listen(socialProvidersProvider, (_, _) {});
    await pumpEventQueue();
    return container.read(socialProvidersProvider).requireValue;
  }

  Set<SocialProvider> get value =>
      container.read(socialProvidersProvider).requireValue;
}

void _resume() {
  final TestWidgetsFlutterBinding b = TestWidgetsFlutterBinding.instance;
  for (final AppLifecycleState s in <AppLifecycleState>[
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    b.handleAppLifecycleStateChanged(s);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });

  group('parsing', () {
    test('GOOGLE is parsed', () async {
      final h = _Harness();
      expect(await h.boot(), <SocialProvider>{SocialProvider.google});
    });

    test(
      'lower-case and unknown values: lower is accepted, unknown dropped',
      () async {
        final h = _Harness(
          initial: <String>['google', 'FACEBOOK', ' Apple ', ''],
        );
        expect(await h.boot(), <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        });
      },
    );

    test('null socialProviders (X4) -> empty, never an error', () async {
      final h = _Harness(initial: null);
      expect(await h.boot(), isEmpty);
    });

    test('an empty list -> empty', () async {
      final h = _Harness(initial: <String>[]);
      expect(await h.boot(), isEmpty);
    });

    test('a missing envelope data -> keeps the current value', () async {
      final h = _Harness();
      h.reply = () async => _resp(<String>['GOOGLE'], nullData: true);
      expect(await h.boot(), isEmpty);
      expect(h.store.writes, 0);
    });
  });

  group('errors and last-known-good (LKG)', () {
    test('a network error with an LKG copy -> the copy', () async {
      final h = _Harness();
      h.store.data[StorageKeys.socialProvidersLkg] = 'GOOGLE';
      h.reply = () async => throw DioException(
        requestOptions: RequestOptions(path: '/app/config'),
        type: DioExceptionType.connectionTimeout,
      );

      expect(await h.boot(), <SocialProvider>{SocialProvider.google});
      expect(h.container.read(socialProvidersProvider).hasError, isFalse);
    });

    test('a network error with no copy -> empty (no buttons)', () async {
      final h = _Harness();
      h.reply = () async => throw StateError('offline');

      expect(await h.boot(), isEmpty);
    });

    test('an unreadable store -> empty, no throw', () async {
      final h = _Harness(initial: null);
      h.store.readError = StateError('keystore');

      expect(await h.boot(), isEmpty);
    });
  });

  group('ruling P-3 — seed from the LKG, then revalidate', () {
    test('the LKG is the state until the held fetch completes', () async {
      final h = _Harness();
      h.store.data[StorageKeys.socialProvidersLkg] = 'GOOGLE';
      final Completer<Response<ApiResponseAppConfigResponse>> gate =
          Completer<Response<ApiResponseAppConfigResponse>>();
      h.reply = () => gate.future;

      final Set<SocialProvider> seeded = await h.boot();
      expect(seeded, <SocialProvider>{SocialProvider.google});
      expect(h.calls, 1);
      // Never an AsyncLoading while revalidating: the seed is shown.
      expect(h.container.read(socialProvidersProvider).isLoading, isFalse);

      gate.complete(_resp(<String>[]));
      await pumpEventQueue();

      expect(h.value, isEmpty);
    });
  });

  group('ruling P-2a — the fetch starts before the LKG read resolves', () {
    test('getConfig is already called once while the LKG read is pending, and '
        'the first revalidation reuses that same request', () async {
      final h = _Harness();
      h.store.data[StorageKeys.socialProvidersLkg] = 'GOOGLE';
      h.store.readGate = Completer<void>();
      h.container.listen(socialProvidersProvider, (_, _) {});

      await pumpEventQueue();
      expect(h.calls, 1, reason: 'fetch must not wait for the stored copy');
      expect(h.container.read(socialProvidersProvider).isLoading, isTrue);

      h.store.readGate!.complete();
      await pumpEventQueue();

      expect(h.calls, 1, reason: 'the revalidation reuses the early future');
      expect(h.value, <SocialProvider>{SocialProvider.google});
    });

    test(
      'a refresh() issued while the LKG read is pending adds no call',
      () async {
        final h = _Harness();
        h.store.readGate = Completer<void>();
        h.container.listen(socialProvidersProvider, (_, _) {});
        await pumpEventQueue();
        expect(h.calls, 1);

        unawaited(h.container.read(socialProvidersProvider.notifier).refresh());
        await pumpEventQueue();
        h.store.readGate!.complete();
        await pumpEventQueue();

        expect(h.calls, 1);
      },
    );

    test(
      'a refresh() after the read but before the reply joins the request',
      () async {
        final h = _Harness();
        final Completer<Response<ApiResponseAppConfigResponse>> reply =
            Completer<Response<ApiResponseAppConfigResponse>>();
        h.reply = () => reply.future;
        await h.boot();
        expect(h.calls, 1);

        unawaited(h.container.read(socialProvidersProvider.notifier).refresh());
        await pumpEventQueue();
        expect(h.calls, 1);

        reply.complete(_resp(<String>['GOOGLE']));
        await pumpEventQueue();
        expect(h.value, <SocialProvider>{SocialProvider.google});
      },
    );

    test('an early fetch error with the read pending raises no unhandled '
        'error and keeps the LKG seed', () async {
      final h = _Harness();
      h.store.data[StorageKeys.socialProvidersLkg] = 'GOOGLE';
      h.store.readGate = Completer<void>();
      h.reply = () async => throw DioException(
        requestOptions: RequestOptions(path: '/app/config'),
        type: DioExceptionType.connectionTimeout,
      );
      final List<Object> unhandled = <Object>[];
      await runZonedGuarded(() async {
        h.container.listen(socialProvidersProvider, (_, _) {});
        await pumpEventQueue();
        h.store.readGate!.complete();
        await pumpEventQueue();
      }, (Object e, StackTrace _) => unhandled.add(e));

      expect(unhandled, isEmpty);
      expect(h.value, <SocialProvider>{SocialProvider.google});
    });
  });

  group('ruling P-1 — resume interval, single flight, LKG writes', () {
    test('a resume within 59 min of a success makes no call', () async {
      final h = _Harness();
      await h.boot();
      expect(h.calls, 1);

      h.now = h.now.add(const Duration(minutes: 59));
      _resume();
      await pumpEventQueue();

      expect(h.calls, 1);
    });

    test('a resume at 61 min makes one call', () async {
      final h = _Harness();
      await h.boot();

      h.now = h.now.add(const Duration(minutes: 61));
      _resume();
      await pumpEventQueue();

      expect(h.calls, 2);
    });

    test('never succeeded -> a resume calls', () async {
      final h = _Harness();
      h.reply = () async => throw StateError('offline');
      await h.boot();
      expect(h.calls, 1);

      _resume();
      await pumpEventQueue();

      expect(h.calls, 2);
    });

    test('a negative elapsed (clock went back) -> a call', () async {
      final h = _Harness();
      await h.boot();

      h.now = h.now.subtract(const Duration(minutes: 5));
      _resume();
      await pumpEventQueue();

      expect(h.calls, 2);
    });

    test('two resumes while a fetch is in flight -> one call', () async {
      final h = _Harness();
      await h.boot();
      h.now = h.now.add(const Duration(hours: 2));
      final Completer<Response<ApiResponseAppConfigResponse>> gate =
          Completer<Response<ApiResponseAppConfigResponse>>();
      h.reply = () => gate.future;

      _resume();
      _resume();
      await pumpEventQueue();
      expect(h.calls, 2);

      gate.complete(_resp(<String>['GOOGLE']));
      await pumpEventQueue();
      expect(h.calls, 2);
    });

    test('refresh() inside the interval is NOT throttled', () async {
      final h = _Harness();
      await h.boot();
      expect(h.calls, 1);

      await h.container.read(socialProvidersProvider.notifier).refresh();

      expect(h.calls, 2);
    });

    test('an unchanged set writes the LKG once (first success only)', () async {
      final h = _Harness();
      await h.boot();
      expect(h.store.writes, 1);
      expect(h.store.data[StorageKeys.socialProvidersLkg], 'GOOGLE');

      await h.container.read(socialProvidersProvider.notifier).refresh();
      await h.container.read(socialProvidersProvider.notifier).refresh();

      expect(h.store.writes, 1);
    });

    test('a changed set rewrites the LKG and the state', () async {
      final h = _Harness();
      await h.boot();

      h.reply = () async => _resp(<String>[]);
      await h.container.read(socialProvidersProvider.notifier).refresh();

      expect(h.value, isEmpty);
      expect(h.store.writes, 2);
      expect(h.store.data[StorageKeys.socialProvidersLkg], '');
    });

    test('a failed refresh never touches the LKG or the state', () async {
      final h = _Harness();
      await h.boot();
      h.reply = () async => throw StateError('offline');

      await h.container.read(socialProvidersProvider.notifier).refresh();

      expect(h.value, <SocialProvider>{SocialProvider.google});
      expect(h.store.writes, 1);
    });
  });

  group('storage keys (ruling Q1)', () {
    test(
      'the LKG key is device-scoped (survives logout, wiped on reinstall)',
      () {
        expect(
          StorageKeys.deviceScoped,
          contains(StorageKeys.socialProvidersLkg),
        );
      },
    );
  });
}
