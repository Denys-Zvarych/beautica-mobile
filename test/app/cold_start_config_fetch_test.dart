// Phase 676 (rulings P-2a, P-2e) — a logged-out cold start of `BeauticaApp`
// makes exactly ONE `GET /app/config`: the eager `ref.listen(socialProvidersProvider)`
// (placed BEFORE `ref.watch(appRouterProvider)` in `lib/main.dart`) and the
// update gate's fetch merge in `appConfigFetchProvider`.
//
// Falsified: listen moved below the router watch -> the order test goes red
// (the count test is insensitive to the reorder under FakeAsync, see below).
import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/diagnostics/crash_reporting_enabled_provider.dart';
import 'package:beautica_mobile/core/network/api_client_provider.dart';
import 'package:beautica_mobile/shared/widgets/app_version_label.dart';
import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/main.dart';
import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_package_info.dart';
import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/fakes/fake_social_providers.dart';
import '../helpers/route_pump.dart';

final class _MemStore implements DiagnosticsStore {
  final Map<String, String> data = <String, String>{};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// Counting fake behind `appConfigApiProvider`; the real
/// `appConfigFetchProvider` merge runs on top of it. The reply
/// resolves at once after a short latency (like a real network round trip).
final class _CountingApi extends AppConfigApi {
  _CountingApi() : super(Dio(), standardSerializers);

  int getConfigCalls = 0;

  @override
  Future<Response<ApiResponseAppConfigResponse>> getConfig({
    CancelToken? cancelToken,
    Map<String, dynamic>? headers,
    Map<String, dynamic>? extra,
    ValidateStatus? validateStatus,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) {
    getConfigCalls++;
    return Future<Response<ApiResponseAppConfigResponse>>.delayed(
      const Duration(milliseconds: 100),
      _config,
    );
  }
}

Response<ApiResponseAppConfigResponse> _config() =>
    Response<ApiResponseAppConfigResponse>(
      requestOptions: RequestOptions(path: '/app/config'),
      statusCode: 200,
      data: ApiResponseAppConfigResponse(
        (b) => b
          ..success = true
          ..data = AppConfigResponse(
            (c) => c
              ..android = AndroidAppConfig(
                (a) => a
                  ..minVersionCode = 1
                  ..latestVersionCode = 1
                  ..storeUrl = 'https://play.google.com/x',
              ).toBuilder()
              ..socialProviders = ListBuilder<String>(<String>['GOOGLE']),
          ).toBuilder(),
      ),
    );

void main() {
  testWidgets('a logged-out cold start makes exactly one getConfig and the '
      'social flags come from that response', (WidgetTester tester) async {
    final _CountingApi api = _CountingApi();

    await tester.pumpWidget(
      ProviderScope(
        retry: beauticaProviderRetry,
        overrides: [
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
          authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
          diagnosticsStoreProvider.overrideWithValue(_MemStore()),
          appPackageInfoProvider.overrideWith((_) async => fakePackageInfo),
          // The REAL `appConfigFetchProvider` merge runs on top of this.
          appConfigApiProvider.overrideWithValue(api),
        ],
        child: const BeauticaApp(),
      ),
    );
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    // Cold start: pump until the response has landed and the social flags
    // resolved, then one more frame so any (forbidden) second call would show.
    await pumpUntil(
      tester,
      () => container.read(socialProvidersProvider).value?.isNotEmpty ?? false,
    );
    await tester.pump();

    expect(api.getConfigCalls, 1);
    expect(
      container.read(socialProvidersProvider).requireValue,
      <SocialProvider>{SocialProvider.google},
    );
  });

  // Ruling P-2e: the order is load-bearing. In a FakeAsync harness the merged
  // call count is insensitive to a microtask-level reorder (the gate's fetch
  // always lands inside the one in-flight window), so the order itself is
  // pinned: `socialProvidersProvider` is built BEFORE `appRouterProvider`.
  testWidgets('BeauticaApp builds socialProvidersProvider before '
      'appRouterProvider (P-2e)', (WidgetTester tester) async {
    final List<String> order = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        retry: beauticaProviderRetry,
        overrides: [
          socialProvidersProvider.overrideWith(
            () => _OrderSpySocialProviders(order),
          ),
          appRouterProvider.overrideWith((Ref ref) {
            order.add('router');
            return GoRouter(
              routes: <RouteBase>[
                GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
              ],
            );
          }),
        ],
        child: const BeauticaApp(),
      ),
    );
    await tester.pump();

    expect(order, <String>['social', 'router']);
  });
}

final class _OrderSpySocialProviders extends FakeSocialProviders {
  _OrderSpySocialProviders(this._order);

  final List<String> _order;

  @override
  Future<Set<SocialProvider>> build() {
    _order.add('social');
    return super.build();
  }
}
