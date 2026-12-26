// Phase 645 — nightly iOS Simulator smoke (runtime proof without a Mac).
//
// Compile proof (phase 628) does not prove the app LAUNCHES. This fake-backed flow, run
// only by the `ios-sim-smoke` job in `.github/workflows/ios-build.yml` (schedule +
// workflow_dispatch), proves on a real iOS runtime: the engine boots and the first
// frames render, the `staging` flavor reaches Dart, and the phase-635 notification tray
// MethodChannel is registered natively (a missing Swift registration throws
// MissingPluginException).
//
// Lives in `integration_test/ios/` (like `patrol/` and `perf/`) so it is excluded from
// the Android/host shard lists, the aggregator ledgers and the affected-tests flow glob
// BY CONSTRUCTION (D3). Off iOS the test is skipped, so running it on flutter-tester or
// Android is harmless. Settled end states only — no animation-timing assertions.
//
// Run (macOS): flutter test integration_test/ios/ios_smoke_test.dart -d <simulator-udid>
//   --flavor staging --dart-define-from-file=config/env/staging.json

import 'dart:io' show Platform;

import 'package:beautica_mobile/core/push/notification_tray_provider.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../test/helpers/overflow_guard.dart';
import '../support/app_harness.dart';
import '../support/e2e_boot_policy.dart';

// The production wrapper (notification_tray_provider.dart) swallows every error by design,
// so MissingPluginException can only be observed by invoking its channel directly.

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'iOS Simulator: boots to the first screen, staging flavor, tray channel '
    'registered',
    (tester) async {
      final FakeBackend fb = FakeBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);

      // Settled unauthenticated landing screen (login/welcome entry).
      AppHarness.expectLocation(router, RouteNames.login);
      expect(
        find.byKey(const ValueKey<String>('login_email')),
        findsOneWidget,
        reason: 'cold start on iOS must reach the unauthenticated entry screen',
      );

      expect(
        appFlavor,
        'staging',
        reason: 'the job builds with --flavor staging',
      );

      // Native registration: throws MissingPluginException if the Swift side is absent.
      await kNotificationTrayChannel.invokeMethod<void>('cancelAll');

      // And through the production wrapper (never throws; no-op off Android/iOS).
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(E2eHarnessApp)),
      );
      await container.read(notificationTrayClearerProvider)();
    },
    skip: !Platform.isIOS,
  );
}
