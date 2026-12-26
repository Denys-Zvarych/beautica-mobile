import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io' show Platform;

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../config/app_check_config.dart';

/// Hang guard for `Firebase.initializeApp()`, NOT a startup budget: init runs
/// after `runApp` (off the critical path) and `.timeout` does not cancel the
/// native call, so a short bound would resolve the keep-alive provider to
/// `false` for the whole session even when init succeeds moments later. Generous
/// on purpose; only a true hang reaches it.
const Duration kFirebaseInitTimeout = Duration(seconds: 30);

/// Phase 633 (D4): gates only the Dart side on iOS (`Firebase.initializeApp()`,
/// App Check, token registration); it runs only with
/// `--dart-define=BEAUTICA_IOS_FIREBASE=true`, default false. It does NOT stop
/// native init: a bundled `GoogleService-Info.plist` makes firebase_core
/// configure natively at launch regardless. With
/// `FirebaseMessagingAutoInitEnabled=false` (Info.plist, D9) that native
/// configure makes no messaging/token network calls.
const bool kIosFirebaseEnabled = bool.fromEnvironment('BEAUTICA_IOS_FIREBASE');

/// Phase 066 — initialises Firebase WITHOUT options (Android reads its config
/// from the git-ignored `android/app/google-services.json` through the Google
/// Services Gradle plugin; no `firebase_options.dart`).
///
/// Returns `true` only when Firebase initialised. Any failure (the file was
/// absent at build time, non-Android platform, plugin error) yields `false`
/// and the app runs push-less. Never throws; logs one line without details.
///
/// Bounded by [timeout] (a hung native init must not pin the provider forever);
/// a timeout yields `false`. A slow-but-successful init within the bound yields `true`. Started AFTER `runApp` (off the cold-start path).
///
/// App Check activation ([appCheckActivator], default
/// [activateAppCheckSafely]) starts only AFTER init succeeds, unawaited and
/// outside the [timeout] budget: a slow or failing activation never turns
/// push off.
///
/// Phase 633: on iOS the same flow runs only when [iosFirebaseEnabled] (default
/// [kIosFirebaseEnabled]) is true. Phase 636 (D3): on that same path iOS starts
/// App Check too (App Attest; debug provider in debug builds).
///
/// [initializer], [appCheckActivator], [isAndroid], [isIOS],
/// [iosFirebaseEnabled] and [timeout] are test seams.
Future<bool> initFirebaseSafely({
  Future<void> Function()? initializer,
  Future<void> Function()? appCheckActivator,
  bool? isAndroid,
  bool? isIOS,
  bool? iosFirebaseEnabled,
  Duration timeout = kFirebaseInitTimeout,
}) async {
  final bool android = isAndroid ?? (!kIsWeb && Platform.isAndroid);
  final bool ios = !android && (isIOS ?? (!kIsWeb && Platform.isIOS));
  if (!android && !(ios && (iosFirebaseEnabled ?? kIosFirebaseEnabled))) {
    return false;
  }
  try {
    await (initializer ?? Firebase.initializeApp)().timeout(timeout);
  } on Object {
    developer.log(
      'Firebase not configured; push unavailable',
      name: 'core.push',
      level: 500,
    );
    return false;
  }
  _startAppCheck(appCheckActivator ?? activateAppCheckSafely);
  return true;
}

bool _appCheckActive = false;

/// Phase 633 (D7): app-wide "App Check activation has been started" flag, the
/// single source of truth for whether a token may be fetched. Set the moment
/// activation STARTS (not on success: activation is unawaited, and waiting for
/// it would strip the header from early requests). Stays false on iOS when iOS
/// Firebase is disabled (phase 636 D3).
bool get appCheckActive => _appCheckActive;

/// Test seam: resets [appCheckActive] between tests.
@visibleForTesting
void resetAppCheckActiveForTest() => _appCheckActive = false;

/// Fire-and-forget App Check activation with its own guard: a synchronous or
/// asynchronous failure is logged and swallowed, never surfaced.
void _startAppCheck(Future<void> Function() activate) {
  _appCheckActive = true;
  unawaited(
    Future<void>.sync(activate).catchError((Object e) {
      developer.log(
        'App Check start failed (${e.runtimeType})',
        name: 'core.appcheck',
        level: 900,
      );
    }),
  );
}

/// M515 (AUTH-D14 / AUTH-54) — activates Firebase App Check right after
/// `Firebase.initializeApp()`: the debug provider in debug builds (with the
/// optional `--dart-define=APP_CHECK_DEBUG_TOKEN`), Play Integrity in profile /
/// release. A failure here never turns push off — App Check is best-effort on
/// the client; the backend decides what a missing token means.
///
/// After activation, background token auto-refresh is turned OFF: tokens are
/// only needed on the SMS-sending paths, where `getToken()` fetches one on
/// demand — proactive refresh would only burn Play Integrity quota.
/// Phase 636 (D1): on iOS, debug builds use [AppleDebugProvider] (same define
/// token) and profile / release use App Attest with DeviceCheck fallback.
/// [activator], [appleActivator], [setAutoRefresh] and [isIOS] are injectable
/// for tests.
@visibleForTesting
Future<void> activateAppCheckSafely({
  Future<void> Function(AndroidAppCheckProvider provider)? activator,
  Future<void> Function(bool enabled)? setAutoRefresh,
  bool debug = kDebugMode,
  String debugToken = kAppCheckDebugToken,
  Future<void> Function(AppleAppCheckProvider provider)? appleActivator,
  bool? isIOS,
}) async {
  final bool ios = isIOS ?? (!kIsWeb && Platform.isIOS);
  try {
    if (ios) {
      final AppleAppCheckProvider provider = debug
          ? AppleDebugProvider(
              debugToken: debugToken.isEmpty ? null : debugToken,
            )
          : const AppleAppAttestWithDeviceCheckFallbackProvider();
      await (appleActivator ?? _activateAppleAppCheck)(provider);
    } else {
      final AndroidAppCheckProvider provider = debug
          ? AndroidDebugProvider(
              debugToken: debugToken.isEmpty ? null : debugToken,
            )
          : const AndroidPlayIntegrityProvider();
      await (activator ?? _activateAppCheck)(provider);
    }
  } on Object catch (e) {
    developer.log(
      'App Check activation failed (${e.runtimeType}); SMS calls go without '
      'a token',
      name: 'core.appcheck',
      level: 900,
    );
    return;
  }
  try {
    await (setAutoRefresh ?? _setAppCheckAutoRefresh)(false);
  } on Object catch (e) {
    developer.log(
      'App Check auto-refresh disable failed (${e.runtimeType}); App Check '
      'stays active',
      name: 'core.appcheck',
      level: 900,
    );
  }
}

Future<void> _activateAppCheck(AndroidAppCheckProvider provider) =>
    FirebaseAppCheck.instance.activate(providerAndroid: provider);

Future<void> _activateAppleAppCheck(AppleAppCheckProvider provider) =>
    FirebaseAppCheck.instance.activate(providerApple: provider);

Future<void> _setAppCheckAutoRefresh(bool enabled) =>
    FirebaseAppCheck.instance.setTokenAutoRefreshEnabled(enabled);
