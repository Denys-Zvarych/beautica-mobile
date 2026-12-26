// Phase 071 — pick → crop → compress, ending in a JPEG that is ready for
// `MediaUploadRepository.uploadAvatar(File)` (phase 070).
//
// Contract:
//   • `null` whenever the user cancels at ANY step (and intermediates are
//     deleted);
//   • the returned file is a JPEG with EXIF/GPS stripped (the final pass always
//     runs with `keepExif: false`, because uCrop can carry source EXIF through
//     and avatars / service photos are public);
//   • the returned file is ≤ [kRetryAboveBytes] (4.5 MB) or the call throws
//     [UploadTooLargeFailure] — it can never trip the server's 5 MB cap.
//
// The caller owns the returned file: call [MediaPickService.discard] after the
// upload, success or failure.

import 'dart:developer';
import 'dart:io';
import 'dart:math' show Random;

import 'package:beautica_mobile/core/media/decode_guard.dart'
    show ImageTooLargeException;
import 'package:beautica_mobile/core/media/pick/crop_labels.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_kind.dart';
import 'package:beautica_mobile/core/media/pick/media_scratch.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_image_compress/flutter_image_compress.dart'
    show CompressError;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'package:beautica_mobile/core/media/pick/media_scratch.dart'
    show kMediaUploadDirName;

part 'media_pick_service.g.dart';

/// Orphaned files in the scratch dir older than this are swept.
const Duration kScratchMaxAge = Duration(days: 1);

/// Phase 642 D3 — basename prefixes of the temp files the picker
/// (image_picker_ios 0.8.13+9) and cropper (image_cropper 12.2.1) write to
/// `NSTemporaryDirectory`.
const List<String> _iosPluginPrefixes = <String>[
  'image_picker_',
  'image_cropper_',
];

/// A finished, upload-ready photo.
final class PickedImage {
  const PickedImage({required this.file, required this.bytes});

  final File file;
  final int bytes;
}

/// Phase 613 — the outcome of [MediaPickService.pickMany].
final class PickManyResult {
  const PickManyResult({
    this.images = const <PickedImage>[],
    this.skipped = 0,
    this.truncated = false,
  });

  /// Finished photos, in pick order.
  final List<PickedImage> images;

  /// Photos dropped because their compress failed (MED-35).
  final int skipped;

  /// More photos were picked than `limit`; the extras were deleted (MED-34).
  final bool truncated;
}

/// Resolves the scratch root; overridable so tests use a throwaway directory.
typedef TempDirProvider = Future<Directory> Function();

final class MediaPickService {
  MediaPickService(
    this._gateway, {
    TempDirProvider tempDir = getTemporaryDirectory,
    DateTime Function()? now,
    Directory? iosTmpRoot,
  }) : _resolveTempDir = tempDir,
       _iosTmpRootOverride = iosTmpRoot,
       // File-age comparison against lastModified: an absolute instant.
       _now = now ?? (() => DateTime.now()); // instant-ok: file age, no day

  final ImagePickGateway _gateway;
  final TempDirProvider _resolveTempDir;
  final DateTime Function() _now;
  final Directory? _iosTmpRootOverride;

  /// Phase 642 — iOS `image_picker` writes its copies to `NSTemporaryDirectory`
  /// (`Directory.systemTemp`), not to the caches dir `getTemporaryDirectory`
  /// returns. Resolved once, and only ever read on iOS.
  late final Directory _iosTmpRoot =
      _iosTmpRootOverride ?? Directory.systemTemp;
  String? _iosTmpRootResolved;
  final Random _random = Random.secure();
  bool _swept = false;

  /// Resolves the temp root and records it as THE scratch root (see
  /// [registerMediaScratchRoot]) — every write into the scratch dir goes
  /// through here first, so a preview can verify the full path.
  Future<Directory> _tempDir() async {
    final Directory dir = await _resolveTempDir();
    registerMediaScratchRoot(dir.path);
    return dir;
  }

  /// Picks from [source], crops to [kind]'s spec, compresses. `null` = cancelled.
  ///
  /// [labels] are the localised strings for the native crop screen.
  Future<PickedImage?> pick(
    MediaKind kind,
    MediaPickSource source, {
    CropLabels? labels,
  }) async {
    final Directory scratch = await _tempDir();
    await _sweepOnce(scratch);
    final String? picked = await _guard(
      () => _gateway.pickImage(source, maxDimension: kPickerMaxDimension),
    );
    if (picked == null) return null;
    return _cropAndCompress(kind, picked, labels, scratch);
  }

  /// Phase 613 — gallery multi-pick for a no-crop kind (portfolio). Keeps the
  /// first [limit] paths in pick order (deleting the extras' scratch copies),
  /// then compresses each; a per-photo [UploadFailure] is counted as skipped.
  ///
  /// Phase 666 (MED-35 / MED-49) — [onPicked] fires ONCE with the number of
  /// kept photos, right after the picker returns and BEFORE the compress
  /// loop, so a host can show its upload progress on the pick frame instead of
  /// after several seconds of native JPEG re-encoding. Not called when nothing
  /// was picked. Additive: `null` (every other caller) changes nothing.
  Future<PickManyResult> pickMany(
    MediaKind kind, {
    required int limit,
    void Function(int count)? onPicked,
  }) async {
    assert(!kind.spec.crop, 'pickMany is for kinds without a crop step');
    final Directory scratch = await _tempDir();
    await _sweepOnce(scratch);
    final List<String> picked = await _guard(
      () => _gateway.pickMultiImage(
        maxDimension: kPickerMaxDimension,
        limit: limit,
      ),
    );
    if (picked.isEmpty) return const PickManyResult();
    final bool truncated = picked.length > limit;
    final List<String> kept = picked.take(limit).toList();
    for (final String extra in picked.skip(limit)) {
      await _deleteScratch(extra, scratch);
    }
    final List<PickedImage> images = <PickedImage>[];
    var skipped = 0;
    var handled = 0;
    var completed = false;
    try {
      // First statement in the try: a throwing host callback still reaches the
      // finally cleanup of the kept scratch copies (MASVS-STORAGE).
      onPicked?.call(kept.length);
      for (final String path in kept) {
        handled++;
        try {
          final PickedImage? image = await _cropAndCompress(
            kind,
            path,
            null,
            scratch,
          );
          if (image == null) {
            skipped++;
          } else {
            images.add(image);
          }
        } on UploadFailure {
          skipped++;
        }
      }
      completed = true;
      return PickManyResult(
        images: images,
        skipped: skipped,
        truncated: truncated,
      );
    } finally {
      if (!completed) {
        // A non-UploadFailure throw: the current photo cleaned itself up;
        // drop the not-yet-processed picker copies and the finished images.
        for (final String path in kept.skip(handled)) {
          await _deleteScratch(path, scratch);
        }
        for (final PickedImage image in images) {
          await discard(image);
        }
      }
    }
  }

  /// Android activity-killed recovery: continues a pick the OS dropped. `null`
  /// when there is nothing to recover or the user cancels the crop.
  Future<PickedImage?> recoverLost(MediaKind kind, {CropLabels? labels}) async {
    final Directory scratch = await _tempDir();
    await _sweepOnce(scratch);
    final List<String> lost = await _gateway.retrieveLostData();
    if (lost.isEmpty) return null;
    // Single-photo kinds resume the first path; any extra lost copy is not
    // ours to resume, so it is deleted (MED-E08).
    for (final String extra in lost.skip(1)) {
      await _deleteScratch(extra, scratch);
    }
    return _cropAndCompress(kind, lost.first, labels, scratch);
  }

  /// Deletes [image]'s temp file. Safe to call twice.
  Future<void> discard(PickedImage image) async {
    try {
      if (await image.file.exists()) await image.file.delete();
    } on FileSystemException catch (e) {
      _logFs('discard', e);
    }
  }

  /// Consumes Android's lost-pick record and deletes the file it points at
  /// (when that file is in the app's temp tree — a user's own gallery original
  /// is never touched). For a pick that is NOT ours to resume. Never throws.
  Future<void> drainLost() async {
    try {
      final List<String> lost = await _gateway.retrieveLostData();
      if (lost.isEmpty) return;
      final Directory scratch = await _tempDir();
      for (final String path in lost) {
        await _deleteScratch(path, scratch);
      }
    } on Object {
      log('drain lost failed', name: 'media.pick', level: 900);
    }
  }

  /// Deletes the whole `media_upload` dir (logout: a previous account's
  /// not-yet-discarded photos must not outlive the session) and drains the
  /// platform's lost-pick record (it survives logout and would otherwise be
  /// resumable by the next account). Never throws.
  Future<void> wipeAll() async {
    try {
      final Directory dir = Directory(
        p.join((await _tempDir()).path, kMediaUploadDirName),
      );
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException catch (e) {
      _logFs('wipe', e);
    } on Object {
      // e.g. no path_provider channel (tests / unsupported platform).
      log('wipe failed', name: 'media.pick', level: 900);
    }
    await _cleanIosTmpTop(olderThan: null);
    await drainLost();
  }

  /// Lazy, once per process: removes orphans (crash / kill before `discard`)
  /// older than [kScratchMaxAge]. Fresh files — including the one a current
  /// flow is about to hand back — are never touched.
  Future<void> _sweepOnce(Directory scratch) async {
    if (_swept) return;
    _swept = true;
    try {
      final Directory dir = Directory(
        p.join(scratch.path, kMediaUploadDirName),
      );
      if (await dir.exists()) {
        final DateTime cutoff = _now().subtract(kScratchMaxAge);
        await for (final FileSystemEntity e in dir.list()) {
          if (e is! File) continue;
          if ((await e.lastModified()).isBefore(cutoff)) await e.delete();
        }
      }
    } on FileSystemException catch (e) {
      _logFs('sweep', e);
    }
    await _cleanIosTmpTop(olderThan: kScratchMaxAge);
  }

  /// Phase 642 D3 — iOS only: deletes the plugins' own top-level temp files
  /// ([_iosPluginPrefixes]) from the iOS tmp root. Non-recursive, never
  /// follows links, regular files only; [olderThan] `null` = every match.
  Future<void> _cleanIosTmpTop({required Duration? olderThan}) async {
    try {
      final String? root = await _resolvedIosRoot();
      if (root == null) return;
      final DateTime? cutoff = olderThan == null
          ? null
          : _now().subtract(olderThan);
      await for (final FileSystemEntity e in Directory(
        root,
      ).list(followLinks: false)) {
        if (e is! File) continue;
        final String name = p.basename(e.path);
        if (!_iosPluginPrefixes.any(name.startsWith)) continue;
        if (cutoff != null && !(await e.lastModified()).isBefore(cutoff)) {
          continue;
        }
        await _deleteIosOwned(e.path);
      }
    } on FileSystemException catch (e) {
      _logFs('ios tmp sweep', e);
    }
  }

  // Only the stage + OS error code: the exception text carries file paths.
  void _logFs(String stage, FileSystemException e) => log(
    '$stage failed (os error: ${e.osError?.errorCode})',
    name: 'media.pick',
    level: 900,
  );

  Future<PickedImage?> _cropAndCompress(
    MediaKind kind,
    String pickedPath,
    CropLabels? labels,
    Directory scratch,
  ) async {
    String? croppedPath;
    String sourcePath = pickedPath;
    final List<String> outputs = <String>[];
    var succeeded = false;
    String? keepPath;
    try {
      // Phase 613 (MED-33): a kind with `crop: false` is compressed as
      // picked; `croppedPath` stays null so the finally only removes the pick.
      if (kind.spec.crop) {
        croppedPath = await _guard(
          () => _gateway.cropImage(
            pickedPath,
            spec: kind.spec,
            quality: kCropQuality,
            labels: labels,
          ),
        );
        if (croppedPath == null) return null;
        sourcePath = croppedPath;
      }

      final Directory outDir = Directory(
        '${scratch.path}/$kMediaUploadDirName',
      );
      await _guard(() => outDir.create(recursive: true));

      var result = await _compress(
        kind,
        sourcePath,
        outDir,
        kind.spec.finalQuality,
        outputs,
      );
      var bytes = await _guard(result.length);
      // Safety net: a crop already bounded to <=1600x1200 re-encoded at q85
      // is ~0.3-1 MB, so this almost never fires. It only does for a
      // pathologically noisy image; then q70 is tried once before giving up.
      if (bytes > kRetryAboveBytes) {
        result = await _compress(
          kind,
          sourcePath,
          outDir,
          kRetryQuality,
          outputs,
        );
        bytes = await _guard(result.length);
        if (bytes > kRetryAboveBytes) throw const UploadTooLargeFailure();
      }
      succeeded = true;
      keepPath = result.path;
      return PickedImage(file: result, bytes: bytes);
    } finally {
      await _deleteScratch(pickedPath, scratch);
      if (croppedPath != null) await _deleteScratch(croppedPath, scratch);
      // Keep only the file handed to the caller; drop the rejected attempts
      // (all of them on failure).
      final String? keep = succeeded ? keepPath : null;
      for (final String path in outputs) {
        if (path != keep) await _deleteScratch(path, scratch);
      }
    }
  }

  Future<File> _compress(
    MediaKind kind,
    String sourcePath,
    Directory outDir,
    int quality,
    List<String> outputs,
  ) async {
    final String target = '${outDir.path}/${_uniqueName()}.jpg';
    // Registered BEFORE the call so a partial file left by a throwing
    // compress is still cleaned up by the caller's finally.
    outputs.add(target);
    final String? out = await _guard(
      () => _gateway.compress(
        sourcePath,
        target,
        maxWidth: kind.spec.maxWidth,
        maxHeight: kind.spec.maxHeight,
        quality: quality,
        // Mandatory: avatars / service photos are public; strip GPS + EXIF.
        keepExif: false,
      ),
    );
    if (out == null) throw const UploadUnknownFailure();
    if (out != target) outputs.add(out);
    return File(out);
  }

  /// Maps every pick / prepare failure (MED-45: `PlatformException`,
  /// `CompressError`, `FileSystemException`, `ImageTooLargeException`,
  /// `FormatException`) to the typed failure that already shows a snack.
  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PlatformException catch (e) {
      // Code only — plugin message text can carry file paths.
      log(
        'native media call failed: ${e.code}',
        name: 'media.pick',
        level: 900,
      );
      throw const UploadUnknownFailure();
    } on CompressError {
      log('compress failed', name: 'media.pick', level: 900);
      throw const UploadUnknownFailure();
    } on FileSystemException catch (e) {
      _logFs('pick/compress', e);
      throw const UploadUnknownFailure();
    } on ImageTooLargeException {
      log('image too large', name: 'media.pick', level: 900);
      throw const UploadUnknownFailure();
    } on FormatException {
      log('unreadable image', name: 'media.pick', level: 900);
      throw const UploadUnknownFailure();
    }
  }

  /// Deletes [path] only when it lives under [scratch]: a plugin that returns
  /// the user's ORIGINAL gallery file must never have it deleted.
  ///
  /// Phase 642: on iOS only, a file under the iOS tmp root is also ours (the
  /// picker's copies); the RESOLVED path is checked and the resolved path is
  /// the one deleted.
  Future<void> _deleteScratch(String path, Directory scratch) async {
    if (p.isWithin(p.canonicalize(scratch.path), p.canonicalize(path))) {
      try {
        final File f = File(path);
        if (await f.exists()) await f.delete();
      } on FileSystemException catch (e) {
        _logFs('scratch cleanup', e);
      }
      return;
    }
    await _deleteIosOwned(path);
  }

  Future<void> _deleteIosOwned(String path) async {
    try {
      final String? resolved = await _resolveIosOwned(path);
      if (resolved == null) return;
      final File f = File(resolved);
      if (await f.exists()) await f.delete();
    } on FileSystemException catch (e) {
      _logFs('scratch cleanup', e);
    }
  }

  /// The resolved iOS tmp root, cached after the first successful resolve;
  /// `null` off iOS, or when it is `/` or has fewer than 2 path segments
  /// (nothing is ever deleted then). Throws [FileSystemException] when the
  /// root cannot be resolved; both callers catch it and delete nothing.
  /// This is the only iOS platform gate for every iOS-tmp deletion path.
  Future<String?> _resolvedIosRoot() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return null;
    final String? cached = _iosTmpRootResolved;
    if (cached != null) return cached;
    final String root = await _iosTmpRoot.resolveSymbolicLinks();
    final int segments = p
        .split(root)
        .where((String s) => s != p.rootPrefix(root))
        .length;
    if (segments < 2) return null;
    return _iosTmpRootResolved = root;
  }

  /// The symlink-resolved [path] when it lives under the iOS tmp root, else
  /// `null`. Resolving both sides handles iOS's /var -> /private/var link;
  /// `p.isWithin` compares whole segments, so `/tmpfoo` is not in `/tmp`.
  Future<String?> _resolveIosOwned(String path) async {
    final String? root = await _resolvedIosRoot();
    if (root == null) return null;
    try {
      final String resolved = await File(path).resolveSymbolicLinks();
      return p.isWithin(root, resolved) ? resolved : null;
    } on FileSystemException {
      // Missing file: nothing to delete.
      return null;
    }
  }

  String _uniqueName() => List<String>.generate(
    8,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// App-wide [MediaPickService]; tests override [imagePickGatewayProvider] or
/// this provider directly.
@Riverpod(keepAlive: true)
MediaPickService mediaPickService(Ref ref) =>
    MediaPickService(ref.watch(imagePickGatewayProvider));
