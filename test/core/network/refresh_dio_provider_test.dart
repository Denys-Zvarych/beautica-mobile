// M688 (D8) — `refreshDioProvider` carries the refresh token: it must be pinned
// like `dioProvider`, bound its send, check the base URL, and stay
// interceptor-free.
import 'dart:io';

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/network/dio_provider.dart';
import 'package:beautica_mobile/core/network/refresh_dio_provider.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _build() {
  final ProviderContainer c = ProviderContainer();
  addTearDown(c.dispose);
  return c.read(refreshDioProvider);
}

void main() {
  tearDown(() {
    debugSetCachedSecurityContext(null);
    AppConfig.debugOnAssertSecureUrl = null;
  });

  test('a cached SecurityContext pins the adapter', () {
    final SecurityContext context = SecurityContext(withTrustedRoots: false);
    debugSetCachedSecurityContext(context);

    final Dio dio = _build();

    final HttpClientAdapter adapter = dio.httpClientAdapter;
    expect(adapter, isA<IOHttpClientAdapter>());
    expect(
      (adapter as IOHttpClientAdapter).createHttpClient,
      isNotNull,
      reason: 'the pinned HttpClient factory, not the system-trust default',
    );
  });

  test('no cached context → the default adapter (debug fallback)', () {
    final Dio dio = _build();

    final HttpClientAdapter adapter = dio.httpClientAdapter;
    expect(
      adapter is IOHttpClientAdapter ? adapter.createHttpClient : null,
      isNull,
    );
  });

  test('send/connect are 15 s, receive 30 s, no interceptor of ours', () {
    final Dio dio = _build();

    expect(dio.options.sendTimeout, const Duration(seconds: 15));
    expect(dio.options.connectTimeout, const Duration(seconds: 15));
    expect(dio.options.receiveTimeout, const Duration(seconds: 30));
    // Dio itself always installs ImplyContentTypeInterceptor.
    expect(
      dio.interceptors.where(
        (Interceptor i) =>
            i.runtimeType.toString() != 'ImplyContentTypeInterceptor',
      ),
      isEmpty,
    );
  });

  test('the base URL is checked before the client is built', () {
    var checks = 0;
    AppConfig.debugOnAssertSecureUrl = () => checks++;

    _build();

    expect(checks, 1);
  });
}
