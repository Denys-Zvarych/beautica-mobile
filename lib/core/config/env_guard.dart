// Phase 408 (R.1, D3) — build-flavor / baked-URL consistency guard.
//
// One codebase builds two installable apps (`staging`, `prod`). The flavor
// (Android `productFlavors`, surfaced to Dart as `appFlavor`) and the values
// baked from `config/env/<env>.json` (`BEAUTICA_ENV`, `BEAUTICA_BASE_URL`) can
// be passed independently on the command line, so a build can disagree with
// itself — e.g. the `prod` APK talking to staging. This guard fails such a build
// at startup, before `runApp`.
//
//  - release / profile: any mismatch THROWS ([StateError]).
//  - debug: a mismatch is LOGGED, never thrown, so `flutter run` keeps working.
//    A missing `appFlavor` (plain `flutter run`, no `--flavor`) is tolerated in
//    debug only.
//  - the `prod` flavor additionally refuses, in EVERY mode (debug included), a
//    loopback / RFC 1918 / `*staging*` host, any host off the allow-list, a
//    non-https or explicit-port URL, and a media host off its media allow-list.
//
// The check itself ([checkEnvConsistency]) is pure — flavor, env, URL and build
// mode are parameters — so it is unit-testable; [EnvGuard.assertConsistent] wires
// the real values. URL host classification is reused from [AppConfig]; there is
// no parallel normaliser.

import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appFlavor;

import '../media/media_config.dart';
import 'app_check_config.dart';
import 'app_config.dart';
import 'app_store_config.dart';
import 'google_sign_in_config.dart';

/// Build mode as seen by the guard (mirrors `kDebugMode` / `kProfileMode` /
/// `kReleaseMode`, injectable for tests).
enum EnvBuildMode { debug, profile, release }

/// Allow-list: the single API host each environment may talk to.
const Map<String, String> kEnvApiHosts = <String, String>{
  'staging': 'beautica-backend-staging.up.railway.app',
  'prod': 'api.beautica.app',
};

/// Allow-list: the media (R2 public bucket) hosts each flavor may load images
/// from. Mirrors [kEnvApiHosts]; checked against the parsed
/// `BEAUTICA_MEDIA_ORIGIN` set ([MediaConfig.allowedHosts]) in release/profile
/// builds, and for the `prod` flavor in every mode (fatal) — staging debug
/// keeps local media overrides working.
const Map<String, Set<String>> kEnvMediaHosts = <String, Set<String>>{
  'staging': <String>{'media-staging.beautica.app'},
  'prod': <String>{'media.beautica.app'},
};

/// M623 (D6) — the EXACT client-note bucket host per env (the Cloudflare R2 S3
/// endpoint of the account; staging and prod share the account but not the
/// jurisdiction: the staging bucket is non-EU, prod is EU). A non-empty
/// `BEAUTICA_NOTE_MEDIA_ORIGIN` must equal it in release / profile builds and
/// for the prod flavor in every mode; empty stays fail-closed and passes.
const Map<String, Set<String>> kEnvNoteMediaHosts = <String, Set<String>>{
  'staging': <String>{
    '70cea10b7e343c304306e7265c2dad96.r2.cloudflarestorage.com',
  },
  'prod': <String>{
    '70cea10b7e343c304306e7265c2dad96.eu.r2.cloudflarestorage.com',
  },
};

/// M623 (D6) — the only host family a client-note bucket may be on (the R2 S3
/// endpoint the backend presigns on).
const String kNoteMediaHostSuffix = '.r2.cloudflarestorage.com';

/// Phase 676 (D2) — the Google **Web** client id each flavor must carry
/// (`GOOGLE_SERVER_CLIENT_ID` in `config/env/<env>.json`). Public values. A
/// release / profile build whose id differs, is empty, or is not a
/// `*.apps.googleusercontent.com` id is refused.
const Map<String, String> kEnvGoogleServerClientIds = <String, String>{
  'staging':
      '153081588001-1ioqv0oapthkng24al9v5ufss8c2ihv4.apps.googleusercontent.com',
  'prod':
      '153081588001-ief0kej243q0ujk2emkj8f52kjiivsma.apps.googleusercontent.com',
};

/// A Google OAuth client id host suffix (every Web client id ends with it).
const String kGoogleClientIdSuffix = '.apps.googleusercontent.com';

/// Outcome of [checkEnvConsistency].
@immutable
final class EnvCheckResult {
  const EnvCheckResult({required this.errors, required this.fatalInEveryMode});

  /// Human-readable violations (empty = consistent).
  final List<String> errors;

  /// True when a violation must throw even in debug (the `prod` flavor
  /// pointing at a loopback / private / staging / off-list API or media host).
  final bool fatalInEveryMode;

  bool get ok => errors.isEmpty;
}

/// Pure consistency check — no logging, no throwing, no globals.
EnvCheckResult checkEnvConsistency({
  required String? flavor,
  required String env,
  required String baseUrl,
  required EnvBuildMode mode,
  Set<String> mediaHosts = const <String>{},
  Set<String> noteMediaHosts = const <String>{},
  String appCheckDebugToken = '',
  String appStoreId = '',
  String? googleServerClientId,
}) {
  final List<String> errors = <String>[];
  var fatal = false;
  final bool strict = mode != EnvBuildMode.debug;

  // M515 (AUTH-D14) — an App Check debug token bypasses Play Integrity
  // attestation; it is for debug builds only, never profile / release.
  if (strict && appCheckDebugToken.isNotEmpty) {
    errors.add(
      'APP_CHECK_DEBUG_TOKEN is set in a ${mode.name} build — debug builds only',
    );
  }
  // Phase 639 (D3) — `BEAUTICA_APP_STORE_ID` is empty or digits only; anything
  // else would silently never match an App Store link, so release / profile
  // refuse it.
  if (strict &&
      appStoreId.isNotEmpty &&
      !kAppStoreIdPattern.hasMatch(appStoreId)) {
    errors.add('BEAUTICA_APP_STORE_ID must be empty or digits only');
  }
  // Phase 676 (D2) — the Google Web client id must be the one pinned for the
  // flavor. `null` = the caller did not supply it (pure-check callers that do
  // not exercise Google sign-in); the real entry point always passes it.
  if (strict && googleServerClientId != null) {
    if (googleServerClientId.isEmpty) {
      errors.add('GOOGLE_SERVER_CLIENT_ID is empty in a ${mode.name} build');
    } else if (!googleServerClientId.endsWith(kGoogleClientIdSuffix)) {
      errors.add(
        'GOOGLE_SERVER_CLIENT_ID is not a *$kGoogleClientIdSuffix Web client id',
      );
    } else if (flavor != null &&
        kEnvGoogleServerClientIds.containsKey(flavor) &&
        kEnvGoogleServerClientIds[flavor] != googleServerClientId) {
      errors.add(
        'GOOGLE_SERVER_CLIENT_ID does not match the pinned id for flavor '
        '$flavor',
      );
    }
  }
  // M623 (D6) — the private client-note bucket host(s): the R2 S3 endpoint
  // only. Release / profile (and the prod flavor in every mode) refuse any
  // other host; an empty set is fail-closed (no note photo is fetched).
  if (strict || flavor == 'prod') {
    final Set<String>? pinned = kEnvNoteMediaHosts[flavor];
    final List<String> offNote =
        noteMediaHosts
            .where(
              (String h) =>
                  !h.endsWith(kNoteMediaHostSuffix) ||
                  (pinned != null && !pinned.contains(h)),
            )
            .toList()
          ..sort();
    if (offNote.isNotEmpty) {
      errors.add(
        'BEAUTICA_NOTE_MEDIA_ORIGIN host(s) ${offNote.join(', ')} are not the pinned '
        '*$kNoteMediaHostSuffix host for this env',
      );
      if (flavor == 'prod') fatal = true;
    }
  }
  final String host = Uri.tryParse(baseUrl)?.host.toLowerCase() ?? '';

  // The prod flavor may never talk to a dev/staging host, any non-allow-listed
  // host, or use a non-https / explicit-port URL — in any build mode.
  if (flavor == 'prod') {
    final Uri? uri = Uri.tryParse(baseUrl);
    final String prodHost = kEnvApiHosts['prod']!;
    if (AppConfig.isPrivateOrLoopbackUrl(baseUrl) ||
        host.contains('staging') ||
        host.isEmpty) {
      errors.add(
        'flavor prod refuses base URL "$baseUrl" '
        '(loopback / private / staging / empty host)',
      );
      fatal = true;
    } else if (host != prodHost) {
      errors.add(
        'flavor prod refuses base URL host "$host" (not the allow-listed '
        '"$prodHost")',
      );
      fatal = true;
    } else if (uri == null ||
        uri.scheme != 'https' ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty) {
      errors.add(
        'flavor prod requires an https base URL with no explicit port or userinfo '
        '(got "$baseUrl")',
      );
      fatal = true;
    }
  }

  if (flavor == null) {
    // Missing appFlavor: plain `flutter run` is fine in debug only.
    if (strict) {
      errors.add(
        'appFlavor is missing in a ${mode.name} build — build with --flavor',
      );
    }
    return EnvCheckResult(errors: errors, fatalInEveryMode: fatal);
  }

  final String? allowedHost = kEnvApiHosts[flavor];
  if (allowedHost == null) {
    errors.add(
      'unknown flavor "$flavor" (expected ${kEnvApiHosts.keys.join('|')})',
    );
  } else {
    if (env != flavor) {
      errors.add('BEAUTICA_ENV "$env" does not match flavor "$flavor"');
    }
    final bool hostMismatch = host != allowedHost;
    // Documented dev workflow: staging flavor, debug, local backend override.
    final bool localDev =
        flavor == 'staging' &&
        mode == EnvBuildMode.debug &&
        AppConfig.isPrivateOrLoopbackUrl(baseUrl);
    if (hostMismatch && !localDev && !(fatal && flavor == 'prod')) {
      errors.add(
        'base URL host "$host" is not the $flavor API host "$allowedHost"',
      );
    }
    // Media hosts (already normalised URL→host by MediaConfig's parser): every
    // one must be on the flavor's media allow-list — in release/profile for
    // every flavor, and for the prod flavor in EVERY mode (fatal, mirroring the
    // prod API-host rule above). Staging debug stays exempt so local media
    // overrides keep working. An empty set is fail-safe (no remote media
    // fetched) and passes.
    final Set<String>? allowedMedia = kEnvMediaHosts[flavor];
    final bool prodFlavor = flavor == 'prod';
    if ((strict || prodFlavor) && allowedMedia != null) {
      final List<String> offList =
          mediaHosts.where((String h) => !allowedMedia.contains(h)).toList()
            ..sort();
      if (offList.isNotEmpty) {
        errors.add(
          'BEAUTICA_MEDIA_ORIGIN host(s) ${offList.join(', ')} not allowed for '
          'flavor $flavor (expected ${allowedMedia.join('|')})',
        );
        if (prodFlavor) fatal = true;
      }
    }
  }
  return EnvCheckResult(errors: errors, fatalInEveryMode: fatal);
}

abstract final class EnvGuard {
  /// Runs [checkEnvConsistency] against the real build values. Call first in
  /// `main`, before `runApp`.
  ///
  /// Throws [StateError] on a violation in release/profile, or on a
  /// prod-flavor violation in any mode; logs in debug otherwise.
  static void assertConsistent() {
    const EnvBuildMode mode = kReleaseMode
        ? EnvBuildMode.release
        : kProfileMode
        ? EnvBuildMode.profile
        : EnvBuildMode.debug;
    apply(
      checkEnvConsistency(
        flavor: appFlavor,
        env: AppConfig.env,
        baseUrl: AppConfig.baseUrl,
        mode: mode,
        mediaHosts: MediaConfig.allowedHosts,
        noteMediaHosts: MediaConfig.noteMediaHosts,
        appCheckDebugToken: kAppCheckDebugToken,
        appStoreId: kAppStoreIdDefine,
        googleServerClientId: googleServerClientId,
      ),
      mode,
    );
  }

  /// Throws or logs per [result] and [mode]. Exposed for tests.
  @visibleForTesting
  static void apply(EnvCheckResult result, EnvBuildMode mode) {
    if (result.ok) return;
    final String message = 'Environment guard: ${result.errors.join('; ')}';
    if (mode != EnvBuildMode.debug || result.fatalInEveryMode) {
      throw StateError(message);
    }
    log(message, name: 'core.config', level: 900);
  }
}
