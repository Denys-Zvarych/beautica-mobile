// Phase 075 (10.1) — pins the pre-runApp boot ORDER of lib/main.dart.
//
// Drives the real `main()` and observes it through the assert-only
// `StartupTrace.debugRecorder` seam (no production change). Slices must each
// be emitted exactly once, in order: timezones (before anything formats time),
// fonts, certPinning (fully finished BEFORE the ProviderContainer slice
// starts), container.
//
// Also pins that `AppConfig.assertSecureUrl` runs exactly once in `main()`
// before runApp, BEFORE the first slice after the phase-410 `crashReporting`
// slice (via the assert-only `AppConfig.debugOnAssertSecureUrl` hook). The Dio
// factory's guard (built on frame 1 by the root socialProvidersProvider
// listener) is the intended second check: post-boot, at most one guard event
// and nothing else. The no-network check covers only `main()`: a recording
// `HttpOverrides` fails loudly if main() ever gains a startup HTTP call (even
// one a `catch` would swallow); the frame-1 /app/config fetch runs outside
// that zone.
import 'dart:io';

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/perf/startup_trace.dart';
import 'package:beautica_mobile/main.dart' as app;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Event recorded by the `AppConfig.debugOnAssertSecureUrl` hook.
const String kAssertSecureUrlEvent = 'guard:assertSecureUrl';

const String _kNoNetworkMessage =
    'boot must not hit the network in this test, add an override';

void main() {
  final List<String> events = <String>[];

  setUp(() {
    events.clear();
    StartupTrace.debugRecorder = (String name, bool started) =>
        events.add('${started ? '+' : '-'}$name');
    AppConfig.debugOnAssertSecureUrl = () =>
        events.add('+$kAssertSecureUrlEvent');
    // No platform channels in the VM: stub splash/secure-storage/orientation.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_native_splash'),
          (_) async => null,
        );
  });
  tearDown(() {
    StartupTrace.debugRecorder = null;
    AppConfig.debugOnAssertSecureUrl = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_native_splash'),
          null,
        );
  });

  testWidgets('main() emits every boot slice exactly once: timezones, fonts, '
      'certPinning (finished) before container', (WidgetTester tester) async {
    final List<String> networkAttempts = <String>[];
    await tester.runAsync(() async {
      await HttpOverrides.runZoned(
        () => app.main(),
        createHttpClient: (SecurityContext? _) {
          networkAttempts.add('HttpClient created');
          throw StateError(_kNoNetworkMessage);
        },
      );
    });
    // Unmount the app so no provider timer outlives the test.
    await tester.pumpWidget(const SizedBox.shrink());

    expect(networkAttempts, isEmpty, reason: _kNoNetworkMessage);
    // Phase 410 (R.3 D3) — crash reporting is the first timed slice (after
    // the await-free EnvGuard), and the secure-URL guard runs right after it,
    // before every other slice.
    // Phase 641 (M3): the reinstall wipe slice precedes it (Android/VM: no-op).
    // The boot slice is everything up to and including `-boot:container`;
    // the frame-1 Dio factory guard (socialProvidersProvider listener) lands
    // after it and is pinned separately below.
    final int end = events.indexOf('-boot:container') + 1;
    expect(end, greaterThan(0));
    final List<String> boot = events.take(end).toList();
    expect(boot.take(5).toList(), <String>[
      '+boot:reinstall_wipe',
      '-boot:reinstall_wipe',
      '+boot:crashReporting',
      '-boot:crashReporting',
      '+$kAssertSecureUrlEvent',
    ]);
    expect(
      boot.where((String e) => e.contains(kAssertSecureUrlEvent)).length,
      1,
    );
    expect(boot.skip(5).toList(), <String>[
      '+boot:timezones',
      '-boot:timezones',
      '+boot:fonts',
      '-boot:fonts',
      '+boot:certPinning',
      '-boot:certPinning',
      '+boot:container',
      '-boot:container',
    ]);
    // Post-boot: only the intended Dio-factory guard may appear, at most once.
    final List<String> post = events.skip(end).toList();
    expect(
      post.where((String e) => !e.contains(kAssertSecureUrlEvent)),
      isEmpty,
    );
    expect(
      post.where((String e) => e.contains(kAssertSecureUrlEvent)).length,
      lessThanOrEqualTo(1),
    );
  });

  // Phase 408 (D3): the flavor/env guard is the FIRST startup statement. main()
  // cannot be driven with a bad flavor in the VM (appFlavor is a platform
  // constant, null here and tolerated in debug), so the order is pinned on the
  // source with comments stripped. The checker is itself proven to fail on
  // mutated sources (production code is not touched).
  group('EnvGuard boot order (source pin)', () {
    String stripped(String src) => src
        .split('\n')
        .map((String l) => l.replaceFirst(RegExp(r'//.*$'), ''))
        .join('\n');

    List<String> orderViolations(String raw) {
      final String src = stripped(raw);
      final int mainStart = src.indexOf('Future<void> main()');
      if (mainStart < 0) return <String>['main() not found'];
      final String body = src.substring(mainStart);
      final int binding = body.indexOf(
        'WidgetsFlutterBinding.ensureInitialized',
      );
      final int guard = body.indexOf('EnvGuard.assertConsistent()');
      final int secure = body.indexOf('AppConfig.assertSecureUrl()');
      final int runApp = body.indexOf('runApp(');
      final int firstAwait = body.indexOf('await ');
      final List<String> v = <String>[];
      if (guard < 0) return <String>['guard call missing'];
      if (binding < 0 || guard < binding) v.add('guard before binding');
      if (secure < 0 || guard > secure) v.add('guard after assertSecureUrl');
      if (runApp < 0 || guard > runApp) v.add('guard after runApp');
      if (firstAwait >= 0 && guard > firstAwait) v.add('await before guard');
      if ('EnvGuard.assertConsistent()'.allMatches(body).length != 1) {
        v.add('not exactly one call site');
      }
      return v;
    }

    final String real = File('lib/main.dart').readAsStringSync();

    test('real main(): guard after binding, before assertSecureUrl / await '
        '/ runApp, single call site', () {
      expect(orderViolations(real), isEmpty);
    });

    test('checker goes red when guard and assertSecureUrl are swapped', () {
      final String mutated = real
          .replaceFirst('EnvGuard.assertConsistent();', '@@G@@')
          .replaceFirst(
            'AppConfig.assertSecureUrl();',
            'AppConfig.assertSecureUrl();\n  EnvGuard.assertConsistent();',
          )
          .replaceFirst('@@G@@', '');
      expect(orderViolations(mutated), contains('guard after assertSecureUrl'));
    });

    test('checker goes red when the guard is removed or follows an await', () {
      expect(
        orderViolations(real.replaceFirst('EnvGuard.assertConsistent();', '')),
        contains('guard call missing'),
      );
      expect(
        orderViolations(
          real.replaceFirst(
            'EnvGuard.assertConsistent();',
            'await Future<void>.value();\n  EnvGuard.assertConsistent();',
          ),
        ),
        contains('await before guard'),
      );
    });
  });

  // Phase 641 (D4): the iOS reinstall guard must run after EnvGuard and before
  // initCrashReporting (which reads diagnostics.install_id / enabled), and
  // before runApp. Source pin, comments stripped; the checker is proven red.
  group('iOS reinstall guard boot order (source pin)', () {
    String stripped(String src) => src
        .split('\n')
        .map((String l) => l.replaceFirst(RegExp(r'//.*$'), ''))
        .join('\n');

    const String guardCall = 'clearStaleKeychainOnFreshInstall(';

    List<String> orderViolations(String raw) {
      final String src = stripped(raw);
      final int mainStart = src.indexOf('Future<void> main()');
      if (mainStart < 0) return <String>['main() not found'];
      final String body = src.substring(mainStart);
      final int env = body.indexOf('EnvGuard.assertConsistent()');
      final int guard = body.indexOf(guardCall);
      final int crash = body.indexOf('initCrashReporting');
      final int runApp = body.indexOf('runApp(');
      if (guard < 0) return <String>['reinstall guard call missing'];
      final List<String> v = <String>[];
      if (env < 0 || guard < env) v.add('guard before EnvGuard');
      if (crash < 0 || guard > crash) v.add('guard after initCrashReporting');
      if (runApp < 0 || guard > runApp) v.add('guard after runApp');
      if (guardCall.allMatches(body).length != 1) {
        v.add('not exactly one call site');
      }
      return v;
    }

    final String real = File('lib/main.dart').readAsStringSync();

    test('real main(): guard after EnvGuard, before initCrashReporting / '
        'runApp, single call site', () {
      expect(orderViolations(real), isEmpty);
    });

    test('checker goes red when the guard follows initCrashReporting', () {
      final int start = real.indexOf(
        'await StartupTrace.async<void>(\n    StartupSlice.reinstallWipe',
      );
      final int end = real.indexOf('\n  );\n', start) + 6;
      final String call = real.substring(start, end);
      final String mutated = real
          .replaceFirst(call, '')
          .replaceFirst(
            'AppConfig.assertSecureUrl();',
            'AppConfig.assertSecureUrl();\n  $call',
          );
      expect(
        orderViolations(mutated),
        contains('guard after initCrashReporting'),
      );
    });

    test('the guard runs inside the reinstall_wipe slice, awaited', () {
      final int slice = real.indexOf('StartupSlice.reinstallWipe');
      final int call = real.indexOf(guardCall);
      expect(slice, greaterThan(0));
      expect(call, greaterThan(slice));
      expect(
        real.substring(real.lastIndexOf('\n', slice - 30), slice),
        contains('await StartupTrace.async'),
      );
    });

    test('checker goes red when the guard is removed', () {
      expect(
        orderViolations(real.replaceFirst(guardCall, 'noop(')),
        contains('reinstall guard call missing'),
      );
    });
  });

  // Phase 758 (D21): the one-time photo-file sweep is wired only in main().
  // The time it compares file times with is taken FIRST (a later one would
  // delete photos this very run wrote), and the sweep follows the first frame.
  group('old photo-file sweep (source pin)', () {
    String stripped(String src) => src
        .split('\n')
        .map((String l) => l.replaceFirst(RegExp(r'//.*$'), ''))
        .join('\n');

    const String take = 'final DateTime processStart = DateTime.now();';
    const String call = 'sweepOldMediaCacheFiles(processStart)';

    List<String> violations(String raw) {
      final String src = stripped(raw);
      final int mainStart = src.indexOf('Future<void> main()');
      if (mainStart < 0) return <String>['main() not found'];
      final String body = src.substring(src.indexOf('{', mainStart) + 1);
      final List<String> v = <String>[];
      if (!body.trimLeft().startsWith(take)) v.add('time not taken first');
      final int sweep = body.indexOf(call);
      if (sweep < 0) return v..add('sweep call missing');
      if (sweep < body.indexOf('runApp(')) v.add('sweep before runApp');
      if (!body.substring(0, sweep).contains('waitUntilFirstFrameRasterized')) {
        v.add('sweep not after the first frame');
      }
      return v;
    }

    final String real = File('lib/main.dart').readAsStringSync();

    test('real main(): time first, sweep after the first frame', () {
      expect(violations(real), isEmpty);
    });

    test('checker goes red without the call or with a late time', () {
      expect(
        violations(real.replaceFirst(call, 'noop()')),
        contains('sweep call missing'),
      );
      expect(
        violations(
          real
              .replaceFirst(take, '')
              .replaceFirst(call, '$call /* */')
              .replaceFirst('runApp(', '$take\n  runApp('),
        ),
        contains('time not taken first'),
      );
    });
  });
}
