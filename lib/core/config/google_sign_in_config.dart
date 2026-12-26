// Phase 676 (D2) — Google sign-in build-time configuration.
//
// `GOOGLE_SERVER_CLIENT_ID` is the flavor's Google **Web** client id (the
// backend verifies the ID token's `aud` against it). Client ids are public, so
// the values live in the committed `config/env/<env>.json` files and are
// pinned per flavor by `kEnvGoogleServerClientIds` (`env_guard.dart`), which
// kills a release / profile build whose id disagrees.

import 'package:flutter/foundation.dart';

/// Baked `GOOGLE_SERVER_CLIENT_ID` define; empty when the define is absent.
const String kGoogleServerClientIdDefine = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
);

/// The staging Web client id — the value debug builds fall back to when no
/// define is passed (`flutter run --flavor staging`).
const String kStagingGoogleServerClientId =
    '153081588001-1ioqv0oapthkng24al9v5ufss8c2ihv4.apps.googleusercontent.com';

/// The Web client id handed to `GoogleSignIn.initialize(serverClientId: …)`.
///
/// Debug builds use the staging value when the define is empty (D2); release
/// and profile builds use the define only — an empty value is rejected at
/// startup by `EnvGuard`.
String get googleServerClientId => kGoogleServerClientIdDefine.isNotEmpty
    ? kGoogleServerClientIdDefine
    : (kDebugMode ? kStagingGoogleServerClientId : '');

/// Baked `GOOGLE_IOS_CLIENT_ID` define — the flavor's Google **iOS** OAuth
/// client id (M678, ruling S-Q2). Public; empty until the iOS client exists
/// (it is created with the Mac setup, `ios-track-roadmap.md`). Android never
/// reads it.
const String kGoogleIosClientIdDefine = String.fromEnvironment(
  'GOOGLE_IOS_CLIENT_ID',
);

/// The iOS client id handed to `GoogleSignIn.initialize(clientId: …)`; `null`
/// when no id is baked in.
String? get googleIosClientId =>
    kGoogleIosClientIdDefine.isEmpty ? null : kGoogleIosClientIdDefine;
