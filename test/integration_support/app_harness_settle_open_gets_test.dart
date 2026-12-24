// 692 R21: `AppHarness.settle` waits for the open GETs of the current
// `FakeBackend`. A static loading text schedules no frame, exactly like
// `BookingsSkeleton` with animations off, so `pumpAndSettle` alone returns
// while the GET is still open (rows 1 and 2 go red without the wait loop).

import 'dart:async';

import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/app_harness.dart';
import '../../integration_test/support/e2e_boot_policy.dart';

const Duration _delay = Duration(milliseconds: 300);

class _Loader extends StatefulWidget {
  const _Loader(this.load);
  final Future<void> Function() load;

  @override
  State<_Loader> createState() => _LoaderState();
}

class _LoaderState extends State<_Loader> {
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    await widget.load();
    if (mounted) setState(() => _loaded = true);
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Text(_loaded ? 'loaded' : 'loading'),
  );
}

void main() {
  setUpAll(initBeauticaTimeZones);

  late FakeBackend fb;
  setUp(() {
    fb = FakeBackend();
    e2eBackend = fb;
  });
  tearDown(() => e2eBackend = null);

  /// Answers every request after [delay]; `/never` and POSTs wait on [gate].
  void answerLate({Duration delay = _delay, Future<void>? gate}) {
    fb.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (RequestOptions o, RequestInterceptorHandler h) async {
          if (o.method == 'POST' || o.path == '/never') {
            await gate;
          } else {
            await Future<void>.delayed(delay);
          }
          if (o.path == '/fail') {
            h.reject(DioException(requestOptions: o));
          } else {
            h.resolve(Response<void>(requestOptions: o, statusCode: 200));
          }
        },
      ),
    );
  }

  testWidgets('a GET open for 300 ms is loaded after settle', (tester) async {
    answerLate();
    await tester.pumpWidget(_Loader(() => fb.dio.get<void>('/one')));

    await AppHarness.settle(tester);

    expect(find.text('loaded'), findsOneWidget);
    expect(fb.openGets, 0);
  });

  testWidgets('a GET started by the first answer is waited for too', (
    tester,
  ) async {
    answerLate();
    await tester.pumpWidget(
      _Loader(() async {
        await fb.dio.get<void>('/one');
        await fb.dio.get<void>('/two');
      }),
    );

    await AppHarness.settle(tester);

    expect(find.text('loaded'), findsOneWidget);
    expect(fb.openGets, 0);
  });

  testWidgets('a held POST is not waited for', (tester) async {
    final Completer<void> gate = Completer<void>();
    answerLate(gate: gate.future);
    await tester.pumpWidget(_Loader(() => fb.dio.post<void>('/one')));

    await AppHarness.settle(tester);

    expect(find.text('loading'), findsOneWidget);
    expect(fb.openGets, 0);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('loaded'), findsOneWidget);
  });

  testWidgets('a GET that never ends: settle returns after the bound', (
    tester,
  ) async {
    answerLate(gate: Completer<void>().future);
    await tester.pumpWidget(_Loader(() => fb.dio.get<void>('/never')));

    await AppHarness.settle(tester, openGetsBound: const Duration(seconds: 1));

    expect(find.text('loading'), findsOneWidget);
    expect(fb.openGets, 1);
  });

  testWidgets('a failed and a cancelled GET count down', (tester) async {
    answerLate();
    final CancelToken token = CancelToken();
    final List<DioExceptionType> errors = <DioExceptionType>[];
    Future<void> swallow(String path, [CancelToken? cancel]) async {
      try {
        await fb.dio.get<void>(path, cancelToken: cancel);
      } on DioException catch (e) {
        errors.add(e.type);
      }
    }

    await tester.pumpWidget(
      _Loader(
        () => Future.wait<void>(<Future<void>>[
          swallow('/fail'),
          swallow('/cancelled', token),
        ]),
      ),
    );
    expect(fb.openGets, 2);
    token.cancel();

    await AppHarness.settle(tester);

    expect(errors, hasLength(2));
    expect(errors, contains(DioExceptionType.cancel));
    expect(fb.openGets, 0);
  });
}
