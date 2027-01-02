// Shared, disk-cached, TLS-controlled loader for Beautica's PUBLIC remote
// media (client/master avatars, salon portfolio photos served from Cloudflare
// R2). One home for what used to be four hand-rolled `Image.network` sites,
// each duplicating the same https guard and decode-bounding.
//
// ===========================================================================
// ADR — WHY THE MEDIA PATH USES THE SYSTEM TRUST STORE, NOT THE PINNED CONTEXT
// (mobile-security MEDIUM "trust-anchor asymmetry", decided 2026-07-24)
// ===========================================================================
// The authenticated API path (see `core/network/dio_provider.dart`,
// `initCertPinning`) validates TLS against a PINNED [SecurityContext] that
// trusts only four hard-coded ISRG roots. A reviewer looking at this file will
// notice the media path does the OPPOSITE — it trusts the OS store — and may
// be tempted to "fix the asymmetry" by pinning here too. Do NOT. That would
// brick every avatar on a silent CA rotation:
//
//   • Media is served from a Cloudflare R2 PUBLIC bucket URL. Cloudflare picks
//     the issuing CA PER-ISSUANCE and rotates it without notice or contract
//     (Let's Encrypt / ISRG, Google Trust Services, SSL.com have all been
//     observed). A pin at ANY level — leaf, intermediate, or root — fails
//     closed the moment Cloudflare hands out a cert from a different chain,
//     and there is no remote-config / forced-update channel to push a new pin
//     before the shipped build goes dark. (This is the SAME rotation-process
//     gap documented in dio_provider.dart, made WORSE here because we do not
//     even control which of several CAs Cloudflare uses.)
//   • The API host is a single Railway platform wildcard we can reason about;
//     the R2 media origin is not. Pinning a party whose CA choice is opaque to
//     us converts a theoretical MITM risk into a certain outage.
//
// The correct, operable controls for the media path — each implemented here:
//   1. SYSTEM trust store, EXPLICITLY. [buildMediaHttpClient] passes
//      `SecurityContext.defaultContext` (the OS anchors) rather than the
//      pinned context — a DELIBERATE divergence, recorded so it is never
//      mistaken for an oversight.
//   2. OUR OWN [HttpClient], not `NetworkImage._sharedHttpClient`. We inject a
//      `dart:io` client with a connection timeout, an idle timeout, and a
//      bounded `maxConnectionsPerHost`. This closes the
//      unbounded-concurrency / no-timeout finding at the SOCKET level, beneath
//      cached_network_image's own request queue — a stalled or slow R2 origin
//      can no longer pin an unbounded number of sockets open forever.
//   3. https-only + EXACT host allowlist. [isAllowedMediaUrl] (backed by
//      `media_config.dart`) rejects anything that is not https on a configured
//      R2 host. This is the real closable trust boundary — pure Dart, enforced
//      identically on Android and iOS — against a malformed or
//      attacker-influenced API response pointing an avatar at an unintended
//      host. It runs BEFORE any socket is opened.
//
// See dio_provider.dart's pinning header for the reciprocal pointer back here.
// ===========================================================================

import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'decode_guard.dart';
import 'media_cache_files.dart';
import 'media_config.dart';
import 'small_photo.dart';

// ---------------------------------------------------------------------------
// The injected socket-level HTTP client — control #2 of the ADR.
// ---------------------------------------------------------------------------

/// Socket connect timeout for media fetches — a dead R2 origin fails fast
/// instead of holding the connection attempt open indefinitely.
@visibleForTesting
const Duration kMediaConnectionTimeout = Duration(seconds: 10);

/// How long an idle keep-alive socket lingers before the client closes it —
/// bounds the number of half-open sockets a burst of thumbnails can leave
/// behind after a fast scroll.
@visibleForTesting
const Duration kMediaIdleTimeout = Duration(seconds: 15);

/// Ceiling on concurrent sockets to a single host. cached_network_image queues
/// its own requests above this; this is the hard floor the queue cannot exceed,
/// so an avatar-heavy timeline cannot open an unbounded connection fan-out to
/// the R2 origin.
@visibleForTesting
const int kMediaMaxConnectionsPerHost = 6;

/// The trust context for the media path: the SYSTEM trust store, explicitly.
///
/// A getter (not a stored field) so it always resolves the live
/// `SecurityContext.defaultContext` singleton — which lets a regression test
/// assert `identical(mediaTrustContext, SecurityContext.defaultContext)` and,
/// by extension, that this is NOT the pinned dio context. See the ADR.
@visibleForTesting
SecurityContext get mediaTrustContext => SecurityContext.defaultContext;

/// Builds the `dart:io` [HttpClient] that backs [beauticaImageCacheManager]'s
/// file service. Every knob here is part of the ADR's control #2.
///
/// Exposed so a security test can assert the timeouts and the per-host cap
/// without reaching through three layers of cache-manager internals.
HttpClient buildMediaHttpClient() => HttpClient(context: mediaTrustContext)
  ..connectionTimeout = kMediaConnectionTimeout
  ..idleTimeout = kMediaIdleTimeout
  ..maxConnectionsPerHost = kMediaMaxConnectionsPerHost;

/// The `package:http` client every media [HttpFileService] downloads through:
/// [buildMediaHttpClient]'s socket controls, wrapped in [MediaHttpClient] so
/// redirects are NEVER followed (M542 sec) and, when [maxResponseBytes] is
/// set, an oversized body is aborted mid-stream.
http.Client buildMediaClient({int? maxResponseBytes}) => MediaHttpClient(
  IOClient(buildMediaHttpClient()),
  maxResponseBytes: maxResponseBytes,
);

/// The client of the PUBLIC photo cache (phase 758): [buildMediaClient]'s
/// controls with the small-copy fallback inside, so the byte cap covers both
/// answers. [inner] replaces the socket client in tests.
@visibleForTesting
http.Client buildPublicImageClient({http.Client? inner}) => MediaHttpClient(
  SmallPhotoClient(inner ?? IOClient(buildMediaHttpClient())),
  maxResponseBytes: kMaxImageDownloadBytes,
  failIfPurged: true,
);

/// The client of the private client-note cache: no small copies, ever.
/// [inner] replaces the socket client in tests.
@visibleForTesting
http.Client buildNoteImageClient({http.Client? inner}) => MediaHttpClient(
  inner ?? IOClient(buildMediaHttpClient()),
  failIfPurged: true,
  maxResponseBytes: kMaxImageDownloadBytes,
);

/// Thrown when a capped media response exceeds its byte ceiling.
final class MediaResponseTooLargeException implements Exception {
  const MediaResponseTooLargeException(this.maxBytes);

  /// The ceiling that was exceeded.
  final int maxBytes;

  @override
  String toString() => 'MediaResponseTooLargeException(> $maxBytes B)';
}

/// Largest photo body the app downloads (phase 616, MED-44): the 5 MB upload
/// max (MED-13) plus headroom.
const int kMaxImageDownloadBytes = 6 * 1024 * 1024;

/// What an over-[kMaxImageDownloadBytes] photo download throws — the same
/// exception the capped [MediaHttpClient] always threw, under the phase-616
/// name. The cache manager writes nothing to disk and the widget's
/// `errorBuilder` shows the placeholder.
typedef ImageDownloadTooLargeException = MediaResponseTooLargeException;

/// Media transport guard (M542 sec).
///
/// 1. Redirects are disabled on every request: [isAllowedMediaUrl] vets only
///    the FIRST URL, so a followed 3xx could land on another host or on
///    cleartext http. R2 serves media directly (no redirects), so a 3xx now
///    reaches the cache manager as a non-200 and fails closed to the
///    widget's local fallback.
/// 2. Optional [maxResponseBytes]: a declared `Content-Length` above it is
///    refused before the body is read, and an undeclared/lying body is cut
///    off as soon as it crosses the ceiling. A capped body (<= the ceiling) is
///    buffered fully BEFORE the response is returned, so an over-cap download
///    throws before the cache manager writes a single byte to disk.
@visibleForTesting
final class MediaHttpClient extends http.BaseClient {
  MediaHttpClient(
    this._inner, {
    this.maxResponseBytes,
    this.failIfPurged = false,
  });

  /// Phase 758 - set on the two disk-cache clients: a download that a
  /// [purgeBeauticaMediaCache] overtook fails instead of being stored.
  final bool failIfPurged;

  final http.Client _inner;

  /// Byte ceiling for one response body; `null` = uncapped. Photos pass
  /// [kMaxImageDownloadBytes].
  final int? maxResponseBytes;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.followRedirects = false;
    final int generation = _mediaCacheGeneration;
    final http.StreamedResponse response = await _inner.send(request);
    final int? cap = maxResponseBytes;
    if (cap == null) return response;
    final int? declared = response.contentLength;
    if (declared != null && declared > cap) {
      unawaited(response.stream.listen(null).cancel());
      throw MediaResponseTooLargeException(cap);
    }
    // Buffer the capped body (<= cap) BEFORE returning, so an over-cap or
    // lying stream aborts here, before flutter_cache_manager opens its cache
    // file sink: no partial file is ever left on disk.
    final ({List<List<int>> chunks, int length}) body = await _readCapped(
      response.stream,
      cap,
    );
    if (failIfPurged) _throwIfPurged(generation);
    return http.StreamedResponse(
      failIfPurged
          ? _unlessPurged(body.chunks, generation)
          : Stream<List<int>>.fromIterable(body.chunks),
      response.statusCode,
      contentLength: body.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  static void _throwIfPurged(int generation) {
    if (generation != _mediaCacheGeneration) {
      throw const MediaCachePurgedException();
    }
  }

  /// The buffered body, checked again while the cache writes it.
  static Stream<List<int>> _unlessPurged(
    List<List<int>> chunks,
    int generation,
  ) async* {
    for (final List<int> chunk in chunks) {
      _throwIfPurged(generation);
      yield chunk;
    }
  }

  /// Collects the chunks WITHOUT concatenating them (no ~2x peak copy); the
  /// caller replays them with `Stream.fromIterable`.
  static Future<({List<List<int>> chunks, int length})> _readCapped(
    Stream<List<int>> source,
    int cap,
  ) async {
    final List<List<int>> chunks = <List<int>>[];
    int length = 0;
    await for (final List<int> chunk in source) {
      if (length + chunk.length > cap) {
        throw MediaResponseTooLargeException(cap);
      }
      length += chunk.length;
      chunks.add(chunk);
    }
    return (chunks: chunks, length: length);
  }

  @override
  void close() => _inner.close();
}

/// Raised by every [purgeBeauticaMediaCache]; downloads started before it fail.
int _mediaCacheGeneration = 0;

/// The download finished after the media cache was purged.
final class MediaCachePurgedException implements Exception {
  const MediaCachePurgedException();

  @override
  String toString() => 'MediaCachePurgedException';
}

/// Phase 758 - the client-note manager: a photo deleted while its download was
/// running is removed again when that download ends.
class NoteCacheManager extends CacheManager {
  NoteCacheManager(super.config);

  final Set<String> _deleted = <String>{};

  void markDeleted(String key) => _deleted.add(key);

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    final StreamController<FileResponse> out = StreamController<FileResponse>();
    Future<void> removal = Future<void>.value();
    // Our own subscription, never cancelled: the end of the download is seen
    // even when the widget that asked for it is gone.
    super
        .getFileStream(
          url,
          key: key,
          headers: headers,
          withProgress: withProgress,
        )
        .listen(
          (FileResponse response) {
            if (response is FileInfo && _deleted.contains(key ?? url)) {
              removal = _removeAgain(key ?? url, response);
            }
            out.add(response);
          },
          onError: out.addError,
          onDone: () => removal.whenComplete(out.close),
        );
    return out.stream;
  }

  Future<void> _removeAgain(String key, FileInfo info) async {
    try {
      await removeFile(key);
      if (await info.file.exists()) await info.file.delete();
    } on Object {
      // best-effort
    }
  }
}

// ---------------------------------------------------------------------------
// The shared cache manager — disk cache + the injected client.
// ---------------------------------------------------------------------------

/// The one cache manager for all Beautica media.
///
/// Disk-caches media for 7 days (control against re-fetching the same avatar
/// every scroll). The 400-object ceiling is soft: flutter_cache_manager only
/// trims entries not used for a day, so files used in the last 24 h are kept
/// on top of it. 400, not 200, because an opened photo takes two entries (the
/// small copy and the original). Downloads go through
/// [buildPublicImageClient] so the socket-level controls apply (and redirects
/// are never followed). Constructed
/// lazily on first real use (device only — tests inject a fake via
/// [debugMediaCacheManager], so this is never built under `flutter test`,
/// where its path_provider / sqflite backing store is unavailable anyway).
final CacheManager beauticaImageCacheManager = CacheManager(
  Config(
    kPublicPhotoCacheFolder,
    stalePeriod: const Duration(days: 7),
    maxNrOfCacheObjects: 400,
    fileService: HttpFileService(httpClient: buildPublicImageClient()),
  ),
);

/// M623 (D6) — the cache key prefix of a private client-note photo. Such a
/// photo is client PII behind a presigned URL: it gets its OWN short-lived disk
/// cache instead of the shared 7-day one.
const String kClientNoteCacheKeyPrefix = 'client-note-photo:';

/// The client-note photo disk cache: ≤ 1 day stale, small, same hardened
/// client. Emptied on sign-out with the shared one ([purgeBeauticaMediaCache]).
final CacheManager beauticaNoteImageCacheManager = NoteCacheManager(
  Config(
    kNotePhotoCacheFolder,
    stalePeriod: const Duration(days: 1),
    maxNrOfCacheObjects: 50,
    fileService: HttpFileService(httpClient: buildNoteImageClient()),
  ),
);

/// Test-only cache-manager override.
///
/// The real [beauticaImageCacheManager] needs path_provider + sqflite, which
/// are absent under `flutter test`; a widget test injects a fake
/// [BaseCacheManager] here to drive loading / loaded / error deterministically.
/// Set in `setUp`, clear (`= null`) in `tearDown`.
BaseCacheManager? _debugMediaCacheManager;

/// The test override; ignored in a release build.
BaseCacheManager? get _testCacheManager =>
    kReleaseMode ? null : _debugMediaCacheManager;

/// Whether an image belongs in the short-lived client-note cache: it has a
/// `client-note-photo:` cache key, OR its URL is on a configured note host —
/// whatever the key — so a future caller that forgets the key can never write
/// client PII into the shared 7-day cache.
bool usesNoteImageCache({String? url, String? cacheKey}) {
  if (cacheKey != null && cacheKey.startsWith(kClientNoteCacheKeyPrefix)) {
    return true;
  }
  final String host = (url == null ? null : Uri.tryParse(url)?.host) ?? '';
  return host.isNotEmpty &&
      MediaConfig.effectiveNoteHosts.contains(host.toLowerCase());
}

/// The manager for an image: client-note photos use the short note cache; the
/// test fake (when set) replaces both.
BaseCacheManager _managerFor({String? url, String? cacheKey}) =>
    _testCacheManager ??
    (usesNoteImageCache(url: url, cacheKey: cacheKey)
        ? beauticaNoteImageCacheManager
        : beauticaImageCacheManager);

/// Test-only: install (or clear, with `null`) a fake cache manager.
@visibleForTesting
set debugMediaCacheManager(BaseCacheManager? manager) =>
    _debugMediaCacheManager = manager;

/// Empties the shared media disk cache — the metadata store AND the cached
/// image bytes it points at.
///
/// Routed through [_activeMediaCacheManager] (not the raw
/// [beauticaImageCacheManager]) ON PURPOSE: it respects the
/// [debugMediaCacheManager] override, so a `flutter test` observes the purge
/// through the injected fake and never touches path_provider / sqflite (which
/// are unavailable under the test binding and would throw
/// `MissingPluginException`).
///
/// Called on sign-out (see `AuthNotifier.logout`): the avatars/photos an
/// account viewed are cached on disk for 7 days and are PII (client faces), so
/// they must not survive the auth boundary onto a shared/reassigned device.
/// The caller is expected to treat this as best-effort and tolerate any error.
Future<void> purgeBeauticaMediaCache({
  @visibleForTesting List<BaseCacheManager>? managers,
}) async {
  _mediaCacheGeneration++;
  final BaseCacheManager? fake = _testCacheManager;
  if (managers == null && fake != null) {
    return fake.emptyCache().timeout(kMediaCachePurgeTimeout);
  }
  // Both disks, each emptied even if the other throws or hangs.
  Object? error;
  for (final BaseCacheManager manager
      in managers ??
          <BaseCacheManager>[
            beauticaImageCacheManager,
            beauticaNoteImageCacheManager,
          ]) {
    try {
      await manager.emptyCache().timeout(kMediaCachePurgeTimeout);
    } on Object catch (e) {
      error ??= e;
    }
  }
  // D21 — also files no list knows (a download cut off by a crash), and also
  // when one emptyCache failed.
  await deleteAllMediaCacheFiles();
  if (error != null) throw error;
}

/// How long [purgeBeauticaMediaCache] waits for one cache manager.
const Duration kMediaCachePurgeTimeout = Duration(seconds: 3);

/// M623 (D6) — drops ONE client-note photo ([cacheKey], `client-note-photo:id`)
/// from disk and the decoded in-memory cache after it is deleted server-side.
/// The in-memory entries are keyed by resize wrappers we cannot rebuild here,
/// so the decoded cache is cleared (cheap; repaints re-decode). Best-effort.
Future<void> evictClientNotePhoto(String cacheKey) async {
  try {
    final BaseCacheManager manager = _managerFor(cacheKey: cacheKey);
    if (manager is NoteCacheManager) manager.markDeleted(cacheKey);
    await manager.removeFile(cacheKey);
  } on Object {
    // best-effort
  }
  purgeBeauticaDecodedImages();
}

/// Drops every DECODED image from Flutter's in-memory [ImageCache] — the
/// pending, completed AND live-tracked entries.
///
/// The memory twin of [purgeBeauticaMediaCache] (phase 407 audit S1): the
/// disk purge alone leaves the previous account's decoded avatars / photos
/// (client faces — PII) resident in the process, where the next session's
/// screens would paint them straight from memory. Called on sign-out next to
/// the disk purge (see `AuthNotifier.logout`); synchronous, and like the disk
/// purge the caller treats it as best-effort.
void purgeBeauticaDecodedImages() {
  // Phase 758 — the remembered small copies go with the decoded bitmaps.
  _clearPaintedCopies();
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
}

// ---------------------------------------------------------------------------
// The guard — control #3 of the ADR. One home for the check that was
// duplicated (and, at the salon portfolio site, incompletely) across four
// widgets.
// ---------------------------------------------------------------------------

/// Whether [url] is safe to fetch as Beautica media.
///
/// Returns `false` — so the caller renders its local fallback WITHOUT opening a
/// socket — for anything that is null, empty, unparseable, not `https`, on an
/// explicit non-443 port, or whose host is not in the configured allowlist ([MediaConfig]). This is the
/// single choke point every media site funnels through.
bool isAllowedMediaUrl(String? url) {
  if (url == null || url.isEmpty) return false;
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (uri.scheme != 'https') return false;
  if (uri.hasPort && uri.port != 443) return false;
  final String host = uri.host.toLowerCase();
  if (host.isEmpty) return false;
  return MediaConfig.effectiveAllowedHosts.contains(host);
}

// ---------------------------------------------------------------------------
// The providers — the ImageProvider layer the sites plug into. Sites keep
// their own plain `Image(image: …)` (with their own frameBuilder/errorBuilder
// and layout), so intrinsic sizing is unchanged; only the byte SOURCE moves
// onto the shared, cached, TLS-controlled path.
// ---------------------------------------------------------------------------

/// The disk-cached provider for [url]. Callers MUST gate on
/// [isAllowedMediaUrl] first — this does not re-check.
///
/// `CachedNetworkImageProvider` keys its `ImageCache` entry and its `==` on
/// the URL (verified against cached_network_image 3.4.1:
/// `(cacheKey ?? url, scale, maxHeight, maxWidth)`), so two cards for the same
/// avatar resolve to ONE cache entry and ONE fetch — the same dedup the old
/// `NetworkImage` gave, now with a disk tier underneath.
ImageProvider beauticaMediaProvider(String url, {String? cacheKey}) =>
    CachedNetworkImageProvider(
      url,
      cacheKey: cacheKey,
      cacheManager: _managerFor(url: url, cacheKey: cacheKey),
    );

/// [beauticaMediaProvider] with the decode bounded to a [width]×[height] box.
///
/// `ResizeImagePolicy.fit` (not `exact`) so a non-square source keeps its
/// aspect ratio at decode time and the widget's `BoxFit.cover` upsizes from a
/// correctly-shaped bitmap — a full-res R2 object is never decoded into a
/// tiny disc. When `height` is null the decode is width-only and bounded by
/// `GuardedResizeImage`'s 4096 px / 16.7 M px cap (decode_guard.dart), not by
/// `w*h*4`.
ImageProvider beauticaResizedProvider(
  String url,
  int width,
  int? height, {
  String? cacheKey,
}) => GuardedResizeImage(
  beauticaMediaProvider(
    photoUrlForBox(url, width, height, cacheKey: cacheKey),
    cacheKey: cacheKey,
  ),
  width: width,
  height: height,
  policy: ResizeImagePolicy.fit,
);

/// Longest side of a [beauticaCoverResizedProvider] decode, as a multiple of
/// the box's longer side. Bounds the bitmap for extreme aspect ratios (a
/// panorama) — beyond it the short side may drop under the box, an
/// acceptable softness for a pathological source.
@visibleForTesting
const int kCoverDecodeMaxLongSideFactor = 4;

/// The decode size that makes an [intrinsicWidth]×[intrinsicHeight] source
/// COVER a [width]×[height] box with no upscaling: scaled so its short side
/// (relative to the box) matches the box, aspect ratio preserved. A source
/// whose short side is already under the box decodes at its intrinsic size.
/// Either way the long side is clamped to [kCoverDecodeMaxLongSideFactor] ×
/// the box's longer side, so a panorama never decodes at full resolution.
///
/// Exposed for a pure unit test of the arithmetic.
@visibleForTesting
ui.TargetImageSize coverDecodeSize(
  int intrinsicWidth,
  int intrinsicHeight,
  int width,
  int height,
) {
  if (intrinsicWidth <= 0 || intrinsicHeight <= 0) {
    return ui.TargetImageSize(width: width, height: height);
  }
  final double scale = math.max(
    width / intrinsicWidth,
    height / intrinsicHeight,
  );
  // Never upscale at decode time: a source already no larger than the box
  // keeps its intrinsic size (the widget's BoxFit does the rest).
  int targetWidth = scale >= 1
      ? intrinsicWidth
      : (intrinsicWidth * scale).ceil();
  int targetHeight = scale >= 1
      ? intrinsicHeight
      : (intrinsicHeight * scale).ceil();
  final int maxLong = math.max(width, height) * kCoverDecodeMaxLongSideFactor;
  if (targetWidth > maxLong || targetHeight > maxLong) {
    final double clamp = maxLong / math.max(targetWidth, targetHeight);
    targetWidth = math.max(1, (targetWidth * clamp).floor());
    targetHeight = math.max(1, (targetHeight * clamp).floor());
  }
  return ui.TargetImageSize(width: targetWidth, height: targetHeight);
}

/// [beauticaMediaProvider] decoded to COVER a [width]×[height] box (see
/// [coverDecodeSize]) rather than fit inside it.
///
/// [beauticaResizedProvider]'s `ResizeImagePolicy.fit` bounds BOTH axes, so a
/// non-square source decodes with its short side UNDER the box and the
/// widget's `BoxFit.cover` then upscales it — visibly soft on a small square
/// thumbnail. Flutter has no cover policy and the source aspect is unknown
/// until decode, so this wraps the inner provider's decoder with a
/// `getTargetSize` callback, exactly as `ResizeImage` does internally.
///
/// Callers MUST gate on [isAllowedMediaUrl] first — this builds a fetching
/// provider for whatever [url] it is given (as [beauticaMediaProvider] does).
/// [RemoteImage] does so before choosing it.
///
/// Value-equal over `(url, width, height)` and keyed synchronously when the
/// inner provider is (mirroring `ResizeImage`), so a rebuild that constructs a
/// fresh provider with the same arguments does NOT make `Image` re-resolve —
/// which, with `gaplessPlayback: false`, would blank the tile for a frame.
ImageProvider beauticaCoverResizedProvider(
  String url,
  int width,
  int height, {
  String? cacheKey,
}) => _CoverResizeImage(
  beauticaMediaProvider(
    photoUrlForBox(url, width, height, cacheKey: cacheKey),
    cacheKey: cacheKey,
  ),
  width: width,
  height: height,
);

/// Test seam: the cover-decode wrapper over an arbitrary [inner] provider, so
/// `obtainKey`'s synchronous and asynchronous paths can be pinned with an
/// in-memory / deferred inner key. Production code uses
/// [beauticaCoverResizedProvider].
@visibleForTesting
ImageProvider debugCoverResizedProviderOver(
  ImageProvider<Object> inner, {
  required int width,
  required int height,
}) => _CoverResizeImage(inner, width: width, height: height);

/// Test seam: the inner provider of a [beauticaCoverResizedProvider] wrapper,
/// or `null` when [provider] is not one. Lets test helpers unwrap the
/// cover decode down to the fetching provider (as they do `ResizeImage`).
/// Production code never unwraps — test/ only.
@visibleForTesting
ImageProvider? debugUnwrapCoverResized(ImageProvider provider) =>
    provider is _CoverResizeImage ? provider.imageProvider : null;

/// Cache key for [_CoverResizeImage]: a record, so equality is structural
/// (no hand-written `==`). The leading tag keeps it distinct from any other
/// provider's key in the shared `ImageCache`.
typedef _CoverResizeKey = ({String tag, Object inner, int width, int height});

class _CoverResizeImage extends ImageProvider<_CoverResizeKey> {
  const _CoverResizeImage(
    this.imageProvider, {
    required this.width,
    required this.height,
  });

  final ImageProvider<Object> imageProvider;
  final int width;
  final int height;

  _CoverResizeKey _keyFor(Object inner) =>
      (tag: 'beautica-cover', inner: inner, width: width, height: height);

  /// Mirrors `ResizeImage.obtainKey`: when the inner provider resolves its key
  /// synchronously (a `SynchronousFuture`, as `CachedNetworkImageProvider`
  /// does), so does this — `Image` then resolves within the same frame
  /// instead of waiting a microtask. Otherwise falls back to an async future.
  @override
  Future<_CoverResizeKey> obtainKey(ImageConfiguration configuration) {
    Completer<_CoverResizeKey>? completer;
    SynchronousFuture<_CoverResizeKey>? result;
    imageProvider
        .obtainKey(configuration)
        .then(
          (Object inner) {
            final Completer<_CoverResizeKey>? pending = completer;
            if (pending == null) {
              // The inner key was available synchronously.
              result = SynchronousFuture<_CoverResizeKey>(_keyFor(inner));
            } else {
              pending.complete(_keyFor(inner));
            }
          },
          onError: (Object error, StackTrace stack) {
            final Completer<_CoverResizeKey> pending = completer ??=
                Completer<_CoverResizeKey>();
            pending.completeError(error, stack);
          },
        );
    final SynchronousFuture<_CoverResizeKey>? sync = result;
    if (sync != null) return sync;
    return (completer ??= Completer<_CoverResizeKey>()).future;
  }

  @override
  ImageStreamCompleter loadImage(
    _CoverResizeKey key,
    ImageDecoderCallback decode,
  ) {
    // Guard the ENGINE decode, not `decodeCover`: the guard always forwards a
    // non-null `getTargetSize`, which `decodeCover` must never receive (it
    // asserts null and would discard it, skipping the MED-44 header check).
    final ImageDecoderCallback guardedDecode = guardDecode(decode);

    Future<ui.Codec> decodeCover(
      ui.ImmutableBuffer buffer, {
      ui.TargetImageSizeCallback? getTargetSize,
    }) {
      assert(
        getTargetSize == null,
        '_CoverResizeImage cannot be composed with another resizing provider.',
      );
      return guardedDecode(
        buffer,
        getTargetSize: (int w, int h) => coverDecodeSize(w, h, width, height),
      );
    }

    final ImageStreamCompleter completer = imageProvider.loadImage(
      key.inner,
      decodeCover,
    );
    // Phase 619 (MED-55): like Flutter's `ResizeImage`, evict THIS key on a
    // failed load — otherwise the failure stays in the `ImageCache` and every
    // rebuild of the same URL keeps getting the error.
    completer.addEphemeralErrorListener((Object _, StackTrace? _) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
    });
    return completer;
  }

  // Hand-written (not freezed): an `ImageProvider` subclass, like Flutter's
  // own `ResizeImage`. Every field that affects the decode participates.
  @override
  bool operator ==(Object other) =>
      other is _CoverResizeImage &&
      other.imageProvider == imageProvider &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(imageProvider, width, height);

  @override
  String toString() =>
      '${objectRuntimeType(this, '_CoverResizeImage')}'
      '($imageProvider, $width×$height, cover)';
}

/// Warms the image cache with the SAME provider (and decode bound) that a
/// [RemoteImage] of [width]×[height] will request, so the swap from a local
/// preview to the remote photo does not flash. A non-allowed [url] is a no-op
/// and any failure is swallowed — a precache is only ever an optimisation.
Future<void> precacheRemoteImage(
  BuildContext context,
  String? url,
  double width,
  double height, {
  String? cacheKey,
  bool decodeByWidthOnly = false,
}) async {
  if (!isAllowedMediaUrl(url)) return;
  final double dpr = MediaQuery.devicePixelRatioOf(context);
  try {
    await precacheImage(
      beauticaResizedProvider(
        url!,
        (width * dpr).round(),
        decodeByWidthOnly ? null : (height * dpr).round(),
        cacheKey: cacheKey,
      ),
      context,
      onError: (Object _, StackTrace? _) {},
    );
  } on Object {
    // Optimisation only.
  }
}

// ---------------------------------------------------------------------------
// RemoteImage — the widget the three non-critical sites adopt. Folds in the
// guard, the decode bound, animated-WebP suppression, semantics exclusion, a
// per-site shape, and the fallback. The critical timeline avatar
// (_ClientAvatarMark) deliberately does NOT use this — it keeps its exact
// hand-built tree and swaps only the provider.
// ---------------------------------------------------------------------------

/// The clip shape [RemoteImage] applies to the loaded photo.
enum RemoteImageShape {
  /// A circle (avatar). Uses `ClipOval`.
  circle,

  /// A rounded rectangle. Uses `ClipRRect` with [RemoteImage.borderRadius].
  roundedRect,
}

/// A guarded, disk-cached, decode-bounded remote image with a per-site
/// [fallback].
///
/// Behaviour, in order:
///   • [isAllowedMediaUrl] fails → renders [fallback] sized to the box, WITHOUT
///     resolving any provider or opening a socket.
///   • otherwise renders a plain [Image] fed by [beauticaResizedProvider],
///     clipped to [shape], with:
///       – `TickerMode(enabled: false)` around it, so an animated WebP (the
///         backend serves webp un-transcoded) is pinned to frame 0 and cannot
///         drive a repaint loop;
///       – [fallback] on decode error (`errorBuilder`);
///       – [excludeFromSemantics] passed through — set it for decorative
///         avatar/thumbnail variants whose identity is announced by adjacent
///         text or an enclosing `Semantics`.
///
/// By default NO loading placeholder / cross-fade: the sites this replaces
/// showed a blank box (inside their own decorated container) until the first
/// frame, and adding cached_network_image's placeholder/fade layout would
/// change intrinsic sizing. The box is always [width]×[height]. A site may opt
/// in to a plain [loadingPlaceholder] (no fade, same box) — the favourites
/// marks show their own fallback there.
class RemoteImage extends StatefulWidget {
  const RemoteImage({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    required this.fallback,
    this.shape = RemoteImageShape.roundedRect,
    this.borderRadius,
    this.fit = BoxFit.cover,
    this.excludeFromSemantics = false,
    this.decodeToCover = false,
    this.loadingPlaceholder,
    this.autoRetry = false,
    this.cacheKey,
    this.decodeByWidthOnly = false,
    this.paintedCopyFirst = false,
  }) : assert(
         shape != RemoteImageShape.roundedRect || borderRadius != null,
         'roundedRect requires a borderRadius',
       );

  /// The media URL, or null / non-allowed → [fallback] with no fetch.
  final String? url;

  /// Logical box the image (or the fallback) occupies.
  final double width;
  final double height;

  /// Shown when the URL is not allowed or the fetch/decode fails. Sized to the
  /// box by the caller-agnostic wrapper, so the site can pass a bare disc.
  final Widget fallback;

  /// Clip shape for the loaded photo.
  final RemoteImageShape shape;

  /// Corner radius for [RemoteImageShape.roundedRect]. Ignored for circles.
  final BorderRadius? borderRadius;

  /// How the decoded bitmap fills the box. Defaults to cover.
  final BoxFit fit;

  /// Whether to keep the [Image] out of the semantics tree. Set for decorative
  /// variants (the surrounding widget already provides the a11y label).
  final bool excludeFromSemantics;

  /// Decode via [beauticaCoverResizedProvider] (short side covers the box)
  /// instead of [beauticaResizedProvider] (fits inside it). Opt-in, `false`
  /// by default so every existing site decodes exactly as before; set it for
  /// a `BoxFit.cover` thumbnail of a possibly NON-square photo (the portfolio
  /// tile), where a fit decode would be upscaled and look soft.
  final bool decodeToCover;

  /// ADDITIVE: shown (inside the same clip) until the first frame decodes, so
  /// the photo does not pop in over an empty box. `null` (the default) keeps
  /// the long-standing no-placeholder behaviour described on the class.
  final Widget? loadingPlaceholder;

  /// Phase 619 (MED-55), ADDITIVE: on the first load error, wait
  /// [kRemoteImageRetryDelay], drop the failed entry and load once more with
  /// a fresh `Image` key; a second error shows [fallback]. `false` (the
  /// default) keeps the long-standing "one failure → fallback" behaviour.
  final bool autoRetry;

  /// M623 (D6), ADDITIVE: the image-cache key to use instead of the URL — for
  /// a URL that changes on every fetch (a signed client-note photo URL). `null`
  /// (the default) keys on the URL, as before.
  final String? cacheKey;

  /// Device pass 2026-12-17 (L3), ADDITIVE: bound the decode by WIDTH only
  /// (`ResizeImagePolicy.fit` with no height). A wide, short banner (the 84 dp
  /// setup-hub cover) otherwise gets a height-bound decode — a bitmap far
  /// narrower than the box, upscaled soft. `false` (the default) decodes
  /// exactly as before.
  final bool decodeByWidthOnly;

  /// Phase 758 (D8), ADDITIVE: until [url] paints, and if it fails, show the
  /// small copy of it that another [RemoteImage] already painted, with the
  /// same [fit] and no new request. A 404 / 410 (photo removed) shows
  /// [fallback] and forgets the copy. `false` (the default) is unchanged.
  final bool paintedCopyFirst;

  @override
  State<RemoteImage> createState() => _RemoteImageState();
}

/// Delay before a [RemoteImage.autoRetry] reload.
const Duration kRemoteImageRetryDelay = Duration(seconds: 2);

/// Most URLs remembered as "already auto-retried".
const int kRemoteImageRetriedCap = 200;

/// URLs whose [RemoteImage.autoRetry] reload already fired this app session
/// (insertion-ordered LRU, capped at [kRemoteImageRetriedCap]). A tile that
/// scrolls off and back remounts with a fresh state, so the per-mount attempt
/// counter alone would retry again on every remount. An entry is removed when
/// the URL later paints.
final LinkedHashSet<String> _retriedUrls = LinkedHashSet<String>();

void _markRetried(String url) {
  _retriedUrls
    ..remove(url)
    ..add(url);
  while (_retriedUrls.length > kRemoteImageRetriedCap) {
    _retriedUrls.remove(_retriedUrls.first);
  }
}

/// Test seam: forgets every auto-retried URL.
@visibleForTesting
void debugResetRemoteImageRetried() => _retriedUrls.clear();

/// Test seam: whether [url] is recorded as auto-retried.
@visibleForTesting
bool debugRemoteImageWasRetried(String url) => _retriedUrls.contains(url);

/// Most small copies remembered as painted.
const int kPaintedSmallCopiesCap = 200;

/// Phase 758 (D8) — per ORIGINAL url, the provider of a small copy that a
/// [RemoteImage] has painted (insertion-ordered, newest
/// [kPaintedSmallCopiesCap]). Cleared by [purgeBeauticaDecodedImages], so also
/// on logout.
final LinkedHashMap<String, ImageProvider> _paintedCopies =
    LinkedHashMap<String, ImageProvider>();

/// Photos whose original answered 404 / 410: their copy is never remembered
/// again (a tile still showing it repaints, e.g. after the Hero flight back).
/// Same cap and lifetime as [_paintedCopies].
final LinkedHashSet<String> _gonePhotos = LinkedHashSet<String>();

void _forgetGonePhoto(String url) {
  _paintedCopies.remove(url);
  _gonePhotos
    ..remove(url)
    ..add(url);
  while (_gonePhotos.length > kPaintedSmallCopiesCap) {
    _gonePhotos.remove(_gonePhotos.first);
  }
}

void _rememberPaintedCopy(String url, ImageProvider provider) {
  if (_gonePhotos.contains(url)) return;
  _paintedCopies.remove(url);
  _paintedCopies[url] = provider;
  while (_paintedCopies.length > kPaintedSmallCopiesCap) {
    _paintedCopies.remove(_paintedCopies.keys.first);
  }
}

void _clearPaintedCopies() {
  _paintedCopies.clear();
  _gonePhotos.clear();
}

/// Test seam: forgets every painted small copy.
@visibleForTesting
void debugResetPaintedSmallCopies() => _clearPaintedCopies();

/// Test seam: whether [url] is remembered as removed.
@visibleForTesting
bool debugIsGonePhoto(String url) => _gonePhotos.contains(url);

/// Test seam: the remembered painted copy of [url], if any.
@visibleForTesting
ImageProvider? debugPaintedSmallCopy(String url) => _paintedCopies[url];

/// The photo no longer exists on the server.
bool _isGone(Object error) =>
    error is HttpExceptionWithStatus &&
    (error.statusCode == HttpStatus.notFound ||
        error.statusCode == HttpStatus.gone);

class _RemoteImageState extends State<RemoteImage> {
  int _attempt = 0;
  Timer? _retryTimer;
  ImageProvider? _failed;

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(RemoteImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.cacheKey != widget.cacheKey) {
      _retryTimer?.cancel();
      _retryTimer = null;
      _attempt = 0;
      _failed = null;
    }
  }

  /// Called from the error builder (during build): arms the single reload.
  void _armRetry(ImageProvider provider, String url) {
    if (!widget.autoRetry ||
        _attempt > 0 ||
        _retryTimer != null ||
        _retriedUrls.contains(url)) {
      return;
    }
    _failed = provider;
    _retryTimer = Timer(kRemoteImageRetryDelay, () {
      _retryTimer = null;
      if (!mounted) return;
      _markRetried(url);
      _failed?.evict();
      _failed = null;
      setState(() => _attempt = 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final String? url = widget.url;
    final double width = widget.width;
    final double height = widget.height;
    final Widget fallback = widget.fallback;
    if (!isAllowedMediaUrl(url)) {
      return SizedBox(width: width, height: height, child: fallback);
    }
    // url is non-null and allowed here.
    final String allowed = url!;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final int w = (width * dpr).round();
    final int h = (height * dpr).round();
    final ImageProvider provider = widget.decodeToCover
        ? beauticaCoverResizedProvider(allowed, w, h, cacheKey: widget.cacheKey)
        : beauticaResizedProvider(
            allowed,
            w,
            widget.decodeByWidthOnly ? null : h,
            cacheKey: widget.cacheKey,
          );

    // Phase 758 — does this box load a small copy (same function as the
    // providers), and is there one to stand in for a large box?
    final int? decodeH = !widget.decodeToCover && widget.decodeByWidthOnly
        ? null
        : h;
    final bool isSmallCopy =
        photoUrlForBox(allowed, w, decodeH, cacheKey: widget.cacheKey) !=
        allowed;
    final ImageProvider? copy = widget.paintedCopyFirst && !isSmallCopy
        ? _paintedCopies[allowed]
        : null;
    Widget copyImage(ImageProvider painted, Widget onError) => Image(
      image: painted,
      fit: widget.fit,
      excludeFromSemantics: widget.excludeFromSemantics,
      errorBuilder: (_, _, _) => onError,
    );
    final Widget? placeholder = widget.loadingPlaceholder;
    final bool watchesFrames =
        placeholder != null || widget.autoRetry || isSmallCopy || copy != null;

    Widget image = Image(
      key: widget.autoRetry ? ValueKey<int>(_attempt) : null,
      image: provider,
      fit: widget.fit,
      excludeFromSemantics: widget.excludeFromSemantics,
      errorBuilder: (_, Object error, _) {
        _armRetry(provider, allowed);
        if (widget.paintedCopyFirst && _isGone(error)) {
          // Only public photos are remembered: never a note photo.
          if (widget.cacheKey == null &&
              MediaConfig.effectivePublicHosts.contains(
                Uri.parse(allowed).host,
              )) {
            _forgetGonePhoto(allowed);
          }
          return fallback;
        }
        return copy == null ? fallback : copyImage(copy, fallback);
      },
      frameBuilder: !watchesFrames
          ? null
          : (BuildContext _, Widget child, int? frame, bool wasSyncLoaded) {
              final bool painted = wasSyncLoaded || frame != null;
              if (painted) {
                // A painted frame ends the URL's retry record.
                _retriedUrls.remove(allowed);
                if (isSmallCopy) _rememberPaintedCopy(allowed, provider);
                return child;
              }
              if (copy != null) {
                return copyImage(copy, placeholder ?? const SizedBox.shrink());
              }
              return placeholder ?? child;
            },
    );
    // Pin animated WebP to frame 0 — see the class doc and _ClientAvatarMark's
    // ANIMATED SOURCES header.
    image = TickerMode(enabled: false, child: image);

    // A square-cornered box needs no clip layer: `BoxFit` already confines
    // the paint to the [width]×[height] box (`paintImage` crops the SOURCE
    // rect for `cover`), so a `ClipRRect(BorderRadius.zero)` only cost a
    // full-size clip on full-bleed sites (the salon cover).
    final BorderRadius? radius = widget.borderRadius;
    final Widget clipped = switch (widget.shape) {
      RemoteImageShape.circle => ClipOval(child: image),
      RemoteImageShape.roundedRect when radius == BorderRadius.zero => image,
      RemoteImageShape.roundedRect => ClipRRect(
        borderRadius: radius!,
        child: image,
      ),
    };
    return SizedBox(width: width, height: height, child: clipped);
  }
}
