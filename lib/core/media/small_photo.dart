// Phase 758 — small copies of public photos, made by Cloudflare on request
// (`/cdn-cgi/image/<options>/<photo path>`). R2 keeps the original only.
//
// [photoUrlForBox] picks the address for a box, [SmallPhotoClient] falls back
// to the original when there is no copy. The option strings and folders must
// match the Cloudflare WAF rule `small photos` exactly.

import 'dart:async';

import 'package:http/http.dart' as http;

import 'beautica_image.dart' show isAllowedMediaUrl;
import 'media_config.dart';

/// D4 — a box gets a small copy only when both sides are at most this many
/// PHYSICAL pixels.
const int kSmallPhotoMaxBoxPx = 480;

/// D3 — long side of a portfolio copy (not square).
const int kPortfolioCopyPx = 720;

/// D3 — long side of an avatar / salon-logo copy (square).
const int kAvatarCopyPx = 480;

/// A refused answer with a declared body up to this size is read to the end,
/// so the connection is reused for the original; larger or unknown is cut off.
const int kMaxDrainedRefusalBytes = 64 * 1024;

/// D5 — the only folders with copies, each with its one size.
const Map<String, int> _copySizeByFolder = <String, int>{
  '/portfolio/': kPortfolioCopyPx,
  '/avatars/': kAvatarCopyPx,
  '/salons/': kAvatarCopyPx,
};

String _copyPrefix(int px) =>
    '/cdn-cgi/image/fit=scale-down,width=$px,height=$px,quality=80,'
    'format=webp,metadata=none,anim=false';

/// `https` with no port, user info, query or fragment.
bool _isPlainHttps(Uri uri) =>
    uri.scheme == 'https' &&
    !uri.hasPort &&
    uri.userInfo.isEmpty &&
    !uri.hasQuery &&
    !uri.hasFragment;

/// The address to load [url] from into a [width]×[height] PHYSICAL-pixel box:
/// the small copy (D3–D5), or [url] itself. A `null` [height] (unknown) and
/// any [cacheKey] (private client-note photos) always give [url].
String photoUrlForBox(String url, int width, int? height, {String? cacheKey}) {
  if (!MediaConfig.smallPhotos) return url;
  if (cacheKey != null) return url;
  if (height == null) return url;
  if (width > kSmallPhotoMaxBoxPx || height > kSmallPhotoMaxBoxPx) return url;
  // Checked on the raw string: `Uri.parse` resolves `..` segments away.
  if (url.contains('%') || url.contains('..')) return url;
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !_isPlainHttps(uri)) return url;
  final String host = uri.host.toLowerCase();
  // Second guard for client notes, on top of the public-only host set.
  if (MediaConfig.effectiveNoteHosts.contains(host)) return url;
  if (!MediaConfig.effectivePublicHosts.contains(host)) return url;
  if (host.endsWith('.r2.dev')) return url;
  for (final MapEntry<String, int> e in _copySizeByFolder.entries) {
    if (uri.path.startsWith(e.key)) {
      // A path `Uri` had to percent-encode is not one of ours.
      if (uri.path.contains('%')) return url;
      return 'https://$host${_copyPrefix(e.value)}${uri.path}';
    }
  }
  return url;
}

/// The original behind a small-copy address, or `null` when [small] is not
/// exactly one of ours (the request is then passed through unchanged).
Uri? originalOf(Uri small) {
  if (!_isPlainHttps(small)) return null;
  final String raw = small.toString();
  if (raw.contains('%') || small.path.contains('..')) return null;
  if (!MediaConfig.effectivePublicHosts.contains(small.host)) return null;
  for (final MapEntry<String, int> e in _copySizeByFolder.entries) {
    final String prefix = _copyPrefix(e.value);
    if (!small.path.startsWith('$prefix${e.key}')) continue;
    final Uri original = small.replace(
      path: small.path.substring(prefix.length),
    );
    return isAllowedMediaUrl(original.toString()) ? original : null;
  }
  return null;
}

/// D6 / D12 — asks for the small copy as WebP and, on ANY HTTP answer that is
/// not "304" or "200 with a picture", asks once for the original and returns
/// the original's answer whatever it is. The result is cached under the small
/// address, so the widgets and the cache manager stay as they are.
///
/// An exception (no network, TLS) is passed on without a second request.
final class SmallPhotoClient extends http.BaseClient {
  SmallPhotoClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final Uri? original = originalOf(request.url);
    if (original == null) return _inner.send(request);

    // The caller's headers WITHOUT the added `Accept`.
    final Map<String, String> callerHeaders = Map<String, String>.of(
      request.headers,
    );
    request.headers['accept'] = 'image/webp';
    final http.StreamedResponse response = await _inner.send(request);
    if (_isUsable(response)) return response;

    await _discard(response);
    final http.Request fallback = http.Request(request.method, original)
      ..headers.addAll(callerHeaders)
      // Set here: the outer MediaHttpClient's redirect stop only reaches the
      // request it was given.
      ..followRedirects = false;
    return _inner.send(fallback);
  }

  static Future<void> _discard(http.StreamedResponse response) async {
    final int? length = response.contentLength;
    if (length == null || length > kMaxDrainedRefusalBytes) {
      unawaited(response.stream.listen(null).cancel());
      return;
    }
    try {
      await response.stream.drain<void>();
    } on Object {
      // The refused body is of no use; the original is still asked for.
    }
  }

  static bool _isUsable(http.StreamedResponse response) {
    if (response.statusCode == 304) return true;
    if (response.statusCode != 200 || response.contentLength == 0) return false;
    final String type = response.headers['content-type'] ?? '';
    return type.toLowerCase().startsWith('image/');
  }

  @override
  void close() => _inner.close();
}
