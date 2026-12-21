// Phase 676 (ruling P-2) — appConfigFetchProvider: ONE in-flight GET
// /app/config for concurrent callers, no response cache.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/app_version/app_config_fetch.dart';
import 'package:beautica_mobile/core/network/api_client_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Adapter implements HttpClientAdapter {
  int calls = 0;
  Completer<void>? hold;
  bool fail = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    final Completer<void>? gate = hold;
    if (gate != null) await gate.future;
    if (fail) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionTimeout,
      );
    }
    return ResponseBody.fromString(
      jsonEncode(<String, Object?>{
        'success': true,
        'data': <String, Object?>{
          'android': <String, Object?>{
            'minVersionCode': 1,
            'latestVersionCode': 1,
            'storeUrl': 'https://play.google.com/store/apps/details?id=x',
          },
          'socialProviders': <String>['GOOGLE'],
        },
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Adapter adapter;
  late ProviderContainer container;

  setUp(() {
    adapter = _Adapter();
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.beautica.app'))
      ..httpClientAdapter = adapter;
    container = ProviderContainer(
      overrides: [
        appConfigApiProvider.overrideWithValue(
          AppConfigApi(dio, standardSerializers),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  test('two concurrent fetch() calls make ONE getConfig request', () async {
    adapter.hold = Completer<void>();
    final AppConfigFetch fetch = container.read(appConfigFetchProvider);

    final f1 = fetch();
    final f2 = fetch();
    await pumpEventQueue();
    adapter.hold!.complete();
    final results = await Future.wait(<Future<Object?>>[f1, f2]);

    expect(adapter.calls, 1);
    expect(results[0], same(results[1]));
  });

  test('sequential calls each make a request (no response cache)', () async {
    final AppConfigFetch fetch = container.read(appConfigFetchProvider);

    final r1 = await fetch();
    final r2 = await fetch();

    expect(adapter.calls, 2);
    expect(r1, isNot(same(r2)));
    expect(r1.data?.data?.socialProviders?.toList(), <String>['GOOGLE']);
  });

  test('an error reaches every waiter; the next call fetches again', () async {
    adapter
      ..fail = true
      ..hold = Completer<void>();
    final AppConfigFetch fetch = container.read(appConfigFetchProvider);

    final e1 = expectLater(fetch(), throwsA(isA<DioException>()));
    final e2 = expectLater(fetch(), throwsA(isA<DioException>()));
    await pumpEventQueue();
    adapter.hold!.complete();
    await Future.wait(<Future<void>>[e1, e2]);
    expect(adapter.calls, 1);

    adapter
      ..fail = false
      ..hold = null;
    final r = await fetch();

    expect(adapter.calls, 2);
    expect(r.statusCode, 200);
  });
}
