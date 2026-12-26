// Phase 438 D5 — opening the Google Play listing from the forced-update gate.
//
// 1. `market://details?id=<id>` (the Play app, if installed), where `<id>` is
//    the listing id of the SANITIZED store URL — never the installed package
//    name (a staging build is `com.beautica.app.staging`, which has no Play
//    listing: Play would open a "not found" page and report success);
// 2. otherwise the backend's `storeUrl` — but ONLY if it is exactly
//    `https://play.google.com/store/apps/details?id=<allow-listed id>`;
//    anything else is replaced by [kPlayStoreFallbackUrl], so a tampered or
//    misconfigured response can never open an arbitrary URL or listing.
// Both go through `url_launcher` with `LaunchMode.externalApplication`.
//
// Phase 639 (D2) — iPhone: `itms-apps://apps.apple.com/app/id<ID>` first, then
// `https://apps.apple.com/app/id<ID>`. `<ID>` comes from the backend `ios`
// `storeUrl` only when it matches [_appStoreUrlPattern] AND the id is in
// [kAllowedAppStoreIds] (the `BEAUTICA_APP_STORE_ID` define). Otherwise (R1)
// the single allow-listed id is used when the allow-list holds exactly one id;
// with none or several nothing opens. The Android path above is untouched.

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_store_config.dart';

/// The hard-coded prod listing — the last-resort web target.
const String kPlayStoreFallbackUrl =
    'https://play.google.com/store/apps/details?id=com.beautica.app';

/// Launcher seam (`url_launcher`'s [launchUrl] in production).
typedef StoreUrlLauncher = Future<bool> Function(Uri uri, {LaunchMode mode});

/// The Play app deep link for the listing [id].
Uri marketUriFor(String id) => Uri(
  scheme: 'market',
  host: 'details',
  queryParameters: <String, String>{'id': id},
);

/// The only Play listings the gate may open.
const Set<String> kAllowedStoreListingIds = <String>{'com.beautica.app'};

const String _storeListingPath = '/store/apps/details';

/// [storeUrl] when it is an absolute
/// `https://play.google.com/store/apps/details` URL with exactly one `id` from
/// [kAllowedStoreListingIds], no user-info, explicit port or fragment;
/// otherwise [kPlayStoreFallbackUrl].
Uri sanitizedStoreUri(String? storeUrl) {
  final Uri fallback = Uri.parse(kPlayStoreFallbackUrl);
  if (storeUrl == null) return fallback;
  final Uri? uri = Uri.tryParse(storeUrl.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'play.google.com' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasFragment ||
      uri.path != _storeListingPath) {
    return fallback;
  }
  final List<String>? ids = uri.queryParametersAll['id'];
  if (ids == null ||
      ids.length != 1 ||
      !kAllowedStoreListingIds.contains(ids.single)) {
    return fallback;
  }
  return uri;
}

/// Phase 639 (D3) — the only App Store listing ids the gate may open: the
/// non-empty `BEAUTICA_APP_STORE_ID` define (empty set = nothing opens).
final Set<String> kAllowedAppStoreIds = kAppStoreIdDefine.isEmpty
    ? const <String>{}
    : <String>{kAppStoreIdDefine};

/// An App Store listing URL: https, `apps.apple.com`, optional storefront
/// (`ua/`) and slug, then `id<digits>`. Anchored at the start; the id must end
/// at the string end or a `/`, `?` or `#`. The host cannot be followed by
/// user-info or a port: the character after `.com` must be `/`.
final RegExp _appStoreUrlPattern = RegExp(
  r'^https://apps\.apple\.com/([a-z]{2}/)?app/([^/]+/)?id(\d+)(?=$|[/?#])',
);

/// `true` on iPhone — the store is the App Store, not Google Play. One switch
/// shared by the gate, its screen copy and the App Check failure copy.
bool get isAppStorePlatform => defaultTargetPlatform == TargetPlatform.iOS;

/// The App Store listing id in [storeUrl] when it matches
/// [_appStoreUrlPattern] and is in [allowedIds]; otherwise `null`.
String? allowedAppStoreId(
  String? storeUrl, {
  Set<String> allowedIds = const <String>{},
}) {
  if (storeUrl == null) return null;
  final RegExpMatch? match = _appStoreUrlPattern.firstMatch(storeUrl.trim());
  final String? id = match?.group(3);
  if (id == null || !allowedIds.contains(id)) return null;
  return id;
}

/// Phase 639 R1 — [allowedAppStoreId], else the only id in [allowedIds] when
/// it holds exactly one (the build-time value, as safe as Android's hard-coded
/// fallback); `null` for an empty or multi-id set.
String? resolveAppStoreId(
  String? storeUrl, {
  required Set<String> allowedIds,
}) =>
    allowedAppStoreId(storeUrl, allowedIds: allowedIds) ??
    (allowedIds.length == 1 ? allowedIds.single : null);

/// `itms-apps://apps.apple.com/app/id<id>` (opens the App Store app).
Uri appStoreAppUriFor(String id) =>
    Uri.parse('itms-apps://apps.apple.com/app/id$id');

/// `https://apps.apple.com/app/id<id>` (web fallback).
Uri appStoreWebUriFor(String id) =>
    Uri.parse('https://apps.apple.com/app/id$id');

/// Tries [marketUriFor] (for the sanitized listing's `id`) first, then
/// [sanitizedStoreUri]. `true` when one of them launched; a throwing launch
/// counts as a failure, never an error.
///
/// Phase 639: on iPhone ([isAppStorePlatform]) it tries [appStoreAppUriFor]
/// then [appStoreWebUriFor] for the id from [resolveAppStoreId]; with no such
/// id nothing opens and the result is `false`. [allowedAppStoreIds] defaults to
/// [kAllowedAppStoreIds].
Future<bool> openStoreListing({
  required String? storeUrl,
  StoreUrlLauncher launcher = launchUrl,
  Set<String>? allowedAppStoreIds,
}) async {
  final List<Uri> candidates;
  if (isAppStorePlatform) {
    final String? appStoreId = resolveAppStoreId(
      storeUrl,
      allowedIds: allowedAppStoreIds ?? kAllowedAppStoreIds,
    );
    candidates = <Uri>[
      if (appStoreId != null) ...<Uri>[
        appStoreAppUriFor(appStoreId),
        appStoreWebUriFor(appStoreId),
      ],
    ];
  } else {
    final Uri web = sanitizedStoreUri(storeUrl);
    final String? id = web.queryParameters['id'];
    candidates = <Uri>[if (id != null && id.isNotEmpty) marketUriFor(id), web];
  }
  for (final Uri uri in candidates) {
    try {
      if (await launcher(uri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } on Object {
      // Fall through to the next candidate.
    }
  }
  return false;
}
