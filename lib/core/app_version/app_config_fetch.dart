// Phase 676 (D4, ruling P-2) — ONE transport for `GET /api/v1/app/config`.
//
// The forced-update gate (`update_gate_provider.dart`) and the social-provider
// flags (`social_providers_provider.dart`) both read this endpoint at cold
// start and on resume. This provider merges CONCURRENT calls into one in-flight
// request and nothing else: it caches no response, so every call made while
// none is running performs a fresh request (the gate's call pattern is
// unchanged). Each consumer keeps its own parsing, timeouts and error rules; an
// error reaches every waiter and the next call fetches again.

import 'package:beautica_api/beautica_api.dart';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../network/api_client_provider.dart';

part 'app_config_fetch.g.dart';

/// Fetches the app config, sharing one request between concurrent callers.
typedef AppConfigFetch =
    Future<Response<ApiResponseAppConfigResponse>> Function();

@Riverpod(keepAlive: true)
AppConfigFetch appConfigFetch(Ref ref) {
  Future<Response<ApiResponseAppConfigResponse>>? inFlight;
  return () => inFlight ??= ref
      .read(appConfigApiProvider)
      .getConfig()
      .whenComplete(() => inFlight = null);
}
