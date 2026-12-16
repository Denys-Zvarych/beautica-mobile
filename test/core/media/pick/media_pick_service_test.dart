// Phase 071 — MediaPickService against a fake ImagePickGateway (no plugins).

import 'dart:io';

import 'package:beautica_mobile/core/media/decode_guard.dart';
import 'package:beautica_mobile/core/media/pick/crop_labels.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_kind.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_image_compress/flutter_image_compress.dart'
    show CompressError;
import 'package:flutter_test/flutter_test.dart';

class _CompressCall {
  _CompressCall(this.maxWidth, this.maxHeight, this.quality, this.keepExif);
  final int maxWidth;
  final int maxHeight;
  final int quality;
  final bool keepExif;
}

class _FakeGateway implements ImagePickGateway {
  _FakeGateway(this.dir);
  final Directory dir;

  bool cancelPick = false;
  bool cancelCrop = false;
  bool throwOnPick = false;
  String? lost;

  /// Extra lost multi-pick copies (in the scratch dir) returned with [lost].
  int lostExtra = 0;
  final List<String> lostPaths = <String>[];

  /// Throws this (not an UploadFailure) from compress call [throwAt].
  int? throwAt;

  /// Bytes written by compress, by call index (last one repeats).
  List<int> compressSizes = <int>[1000];

  int pickCalls = 0;
  int cropCalls = 0;

  /// Phase 613 — `pickMultiImage` returns this many scratch files.
  int multiCount = 0;
  int? multiLimit;
  int? multiMaxDimension;
  final List<String> multiPaths = <String>[];

  /// Compress call indexes that throw a PlatformException.
  final Set<int> failCompressAt = <int>{};

  /// Phase 616 — compress call indexes that throw this (any Object).
  final Map<int, Object> throwCompressAt = <int, Object>{};

  /// Compress call indexes that report success but leave NO output file, so
  /// the service's `result.length()` throws a FileSystemException.
  final Set<int> missingOutputAt = <int>{};
  MediaSpec? cropSpec;
  CropLabels? cropLabels;
  final List<_CompressCall> compressCalls = <_CompressCall>[];
  String? pickedPath;
  String? croppedPath;

  File _make(String name, int bytes) {
    final File f = File('${dir.path}/$name')
      ..writeAsBytesSync(List<int>.filled(bytes, 1));
    return f;
  }

  @override
  Future<String?> pickImage(
    MediaPickSource source, {
    required int maxDimension,
  }) async {
    pickCalls++;
    if (throwOnPick) throw PlatformException(code: 'camera_access_denied');
    if (cancelPick) return null;
    expect(maxDimension, 2048);
    return pickedPath = _make('picked.jpg', 10).path;
  }

  @override
  Future<List<String>> pickMultiImage({
    required int maxDimension,
    required int limit,
  }) async {
    multiLimit = limit;
    multiMaxDimension = maxDimension;
    multiPaths
      ..clear()
      ..addAll(<String>[
        for (var i = 0; i < multiCount; i++) _make('multi_$i.jpg', 10).path,
      ]);
    return List<String>.of(multiPaths);
  }

  @override
  Future<String?> cropImage(
    String sourcePath, {
    required MediaSpec spec,
    required int quality,
    CropLabels? labels,
  }) async {
    cropCalls++;
    cropSpec = spec;
    cropLabels = labels;
    expect(quality, kCropQuality);
    if (cancelCrop) return null;
    return croppedPath = _make('cropped.jpg', 10).path;
  }

  @override
  Future<String?> compress(
    String sourcePath,
    String targetPath, {
    required int maxWidth,
    required int maxHeight,
    required int quality,
    required bool keepExif,
  }) async {
    final int i = compressCalls.length;
    compressCalls.add(_CompressCall(maxWidth, maxHeight, quality, keepExif));
    if (throwAt == i) throw StateError('boom');
    final Object? custom = throwCompressAt[i];
    if (custom != null) throw custom;
    if (failCompressAt.contains(i)) {
      throw PlatformException(code: 'compress_failed');
    }
    if (missingOutputAt.contains(i)) return targetPath;
    final int size = compressSizes[i < compressSizes.length ? i : 0];
    File(targetPath)
      ..createSync(recursive: true)
      ..writeAsBytesSync(List<int>.filled(size, 1));
    return targetPath;
  }

  @override
  Future<List<String>> retrieveLostData() async {
    if (lost == null) return const <String>[];
    lostPaths
      ..clear()
      ..addAll(<String>[
        for (var i = 0; i <= lostExtra; i++) _make('lost_$i.jpg', 10).path,
      ]);
    return List<String>.of(lostPaths);
  }
}

void main() {
  late Directory tmp;
  late _FakeGateway gw;
  late MediaPickService service;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('pick_test');
    gw = _FakeGateway(tmp);
    service = MediaPickService(gw, tempDir: () async => tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  List<String> outputs() => Directory(
    '${tmp.path}/$kMediaUploadDirName',
  ).listSync().map((FileSystemEntity e) => e.path).toList();

  test('portfolio pick never crops and compresses the picked path', () async {
    final PickedImage? r = await service.pick(
      MediaKind.portfolio,
      MediaPickSource.camera,
    );
    expect(r, isNotNull);
    expect(gw.cropCalls, 0);
    expect(gw.compressCalls.single.maxWidth, 1600);
    expect(gw.compressCalls.single.maxHeight, 1600);
    expect(gw.compressCalls.single.keepExif, isFalse);
    expect(gw.compressCalls.single.quality, kFinalQuality);
    expect(File(gw.pickedPath!).existsSync(), isFalse, reason: 'pick removed');
  });

  test('portfolio recoverLost also skips the crop', () async {
    gw.lost = 'x';
    final PickedImage? r = await service.recoverLost(MediaKind.portfolio);
    expect(r, isNotNull);
    expect(gw.cropCalls, 0);
  });

  test('drainLost deletes EVERY lost multi-pick copy', () async {
    gw
      ..lost = 'x'
      ..lostExtra = 2;
    await service.drainLost();
    expect(gw.lostPaths, hasLength(3));
    for (final String path in gw.lostPaths) {
      expect(File(path).existsSync(), isFalse, reason: 'lost copy removed');
    }
  });

  test('avatar, salonLogo and salonCover still call cropImage', () async {
    for (final MediaKind k in <MediaKind>[
      MediaKind.avatar,
      MediaKind.salonLogo,
      MediaKind.salonCover,
    ]) {
      expect(k.spec.crop, isTrue, reason: '$k');
      final int before = gw.cropCalls;
      await service.pick(k, MediaPickSource.gallery);
      expect(gw.cropCalls, before + 1, reason: '$k');
    }
    expect(MediaKind.portfolio.spec.crop, isFalse);
  });

  group('pickMany', () {
    test('passes limit + 2048, returns every photo, no crop', () async {
      gw.multiCount = 3;
      final PickManyResult r = await service.pickMany(
        MediaKind.portfolio,
        limit: 5,
      );
      expect(gw.multiLimit, 5);
      expect(gw.multiMaxDimension, 2048);
      expect(r.images, hasLength(3));
      expect(r.skipped, 0);
      expect(r.truncated, isFalse);
      expect(gw.cropCalls, 0);
      expect(gw.compressCalls, hasLength(3));
    });

    test('truncates to limit and deletes the extras scratch copies', () async {
      gw.multiCount = 4;
      final PickManyResult r = await service.pickMany(
        MediaKind.portfolio,
        limit: 2,
      );
      expect(r.images, hasLength(2));
      expect(r.truncated, isTrue);
      expect(gw.compressCalls, hasLength(2));
      for (final String path in gw.multiPaths) {
        expect(File(path).existsSync(), isFalse, reason: 'scratch removed');
      }
    });

    test('a per-photo compress failure is skipped and counted', () async {
      gw.multiCount = 3;
      gw.failCompressAt.add(1);
      final PickManyResult r = await service.pickMany(
        MediaKind.portfolio,
        limit: 5,
      );
      expect(r.images, hasLength(2));
      expect(r.skipped, 1);
      expect(gw.compressCalls, hasLength(3));
    });

    test('every compress runs with keepExif false', () async {
      gw.multiCount = 3;
      await service.pickMany(MediaKind.portfolio, limit: 3);
      expect(gw.compressCalls.every((_CompressCall c) => !c.keepExif), isTrue);
    });

    test('cancel returns an empty result', () async {
      final PickManyResult r = await service.pickMany(
        MediaKind.portfolio,
        limit: 3,
      );
      expect(r.images, isEmpty);
      expect(r.skipped, 0);
      expect(r.truncated, isFalse);
      expect(gw.compressCalls, isEmpty);
    });

    test('a non-UploadFailure throw deletes unprocessed picker copies and '
        'discards finished images', () async {
      gw.multiCount = 4;
      gw.throwAt = 2;
      await expectLater(
        service.pickMany(MediaKind.portfolio, limit: 5),
        throwsA(isA<StateError>()),
      );
      for (final String path in gw.multiPaths) {
        expect(File(path).existsSync(), isFalse, reason: 'picker copy removed');
      }
      final Directory out = Directory('${tmp.path}/$kMediaUploadDirName');
      expect(out.listSync(), isEmpty, reason: 'compressed outputs discarded');
    });

    test('phase 666 (D9): onPicked fires ONCE with kept.length BEFORE the '
        'first compress', () async {
      gw.multiCount = 4;
      final List<int> counts = <int>[];
      final List<int> compressesSeen = <int>[];
      await service.pickMany(
        MediaKind.portfolio,
        limit: 3,
        onPicked: (int n) {
          counts.add(n);
          compressesSeen.add(gw.compressCalls.length);
        },
      );
      // 4 picked, limit 3 → kept 3 (not 4); nothing compressed yet.
      expect(counts, <int>[3]);
      expect(compressesSeen, <int>[0]);
      expect(gw.compressCalls, hasLength(3));
    });

    test('phase 666: a throwing onPicked deletes every kept scratch copy and '
        'rethrows', () async {
      gw.multiCount = 3;
      await expectLater(
        service.pickMany(
          MediaKind.portfolio,
          limit: 3,
          onPicked: (_) => throw StateError('host callback failed'),
        ),
        throwsA(isA<StateError>()),
      );
      for (final String path in gw.multiPaths) {
        expect(File(path).existsSync(), isFalse, reason: 'picker copy removed');
      }
      expect(gw.compressCalls, isEmpty);
    });

    test('phase 666 (D9): onPicked is NOT called on an empty / cancelled '
        'pick', () async {
      gw.multiCount = 0;
      int calls = 0;
      final PickManyResult r = await service.pickMany(
        MediaKind.portfolio,
        limit: 3,
        onPicked: (_) => calls++,
      );
      expect(r.images, isEmpty);
      expect(calls, 0);
    });

    test('phase 666 (D9): a compress failure after onPicked still returns '
        'normally (counted as skipped)', () async {
      gw.multiCount = 2;
      gw.failCompressAt.add(0);
      int calls = 0;
      final PickManyResult r = await service.pickMany(
        MediaKind.portfolio,
        limit: 3,
        onPicked: (_) => calls++,
      );
      expect(calls, 1);
      expect(r.skipped, 1);
    });

    test('asserts on a crop kind', () {
      expect(
        () => service.pickMany(MediaKind.avatar, limit: 3),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  test('cancel at pick -> null and crop is never called', () async {
    gw.cancelPick = true;
    expect(await service.pick(MediaKind.avatar, MediaPickSource.gallery), null);
    expect(gw.cropCalls, 0);
    expect(gw.compressCalls, isEmpty);
  });

  test('cancel at crop -> null, picked temp file deleted', () async {
    gw.cancelCrop = true;
    expect(await service.pick(MediaKind.avatar, MediaPickSource.camera), null);
    expect(gw.compressCalls, isEmpty);
    expect(File(gw.pickedPath!).existsSync(), isFalse);
  });

  test('avatar passes 1:1 + circle + 1024, labels forwarded', () async {
    const CropLabels labels = CropLabels(
      title: 't',
      doneButton: 'd',
      cancelButton: 'c',
    );
    await service.pick(
      MediaKind.avatar,
      MediaPickSource.gallery,
      labels: labels,
    );
    expect(gw.cropSpec!.aspectX, 1);
    expect(gw.cropSpec!.aspectY, 1);
    expect(gw.cropSpec!.circle, isTrue);
    expect(gw.cropSpec!.maxWidth, 1024);
    expect(gw.cropSpec!.maxHeight, 1024);
    expect(gw.cropLabels, same(labels));
    expect(gw.compressCalls.single.maxWidth, 1024);
    expect(gw.compressCalls.single.maxHeight, 1024);
  });

  test('service photo passes 4:3 rectangle + 1600x1200', () async {
    await service.pick(MediaKind.servicePhoto, MediaPickSource.gallery);
    expect(gw.cropSpec!.aspectX, 4);
    expect(gw.cropSpec!.aspectY, 3);
    expect(gw.cropSpec!.circle, isFalse);
    expect(gw.compressCalls.single.maxWidth, 1600);
    expect(gw.compressCalls.single.maxHeight, 1200);
  });

  test('compress is always keepExif:false at q85 first', () async {
    gw.compressSizes = <int>[kRetryAboveBytes + 1, 500];
    final PickedImage? r = await service.pick(
      MediaKind.avatar,
      MediaPickSource.gallery,
    );
    expect(r, isNotNull);
    expect(gw.compressCalls.every((_CompressCall c) => !c.keepExif), isTrue);
    expect(gw.compressCalls.first.quality, kFinalQuality);
  });

  test('success returns the file + bytes and removes intermediates', () async {
    gw.compressSizes = <int>[1234];
    final PickedImage r = (await service.pick(
      MediaKind.avatar,
      MediaPickSource.gallery,
    ))!;
    expect(r.bytes, 1234);
    expect(r.file.existsSync(), isTrue);
    expect(r.file.path.endsWith('.jpg'), isTrue);
    expect(File(gw.pickedPath!).existsSync(), isFalse);
    expect(File(gw.croppedPath!).existsSync(), isFalse);
    expect(outputs(), <String>[r.file.path]);
  });

  test(
    'over 4.5 MB -> retry at q70; the rejected attempt is deleted',
    () async {
      gw.compressSizes = <int>[kRetryAboveBytes + 1, 2000];
      final PickedImage r = (await service.pick(
        MediaKind.servicePhoto,
        MediaPickSource.gallery,
      ))!;
      expect(gw.compressCalls.map((_CompressCall c) => c.quality), <int>[
        kFinalQuality,
        kRetryQuality,
      ]);
      expect(r.bytes, 2000);
      expect(outputs(), <String>[r.file.path]);
    },
  );

  test(
    'still too big after retry -> UploadTooLargeFailure, no leftovers',
    () async {
      gw.compressSizes = <int>[kRetryAboveBytes + 1];
      await expectLater(
        service.pick(MediaKind.avatar, MediaPickSource.gallery),
        throwsA(isA<UploadTooLargeFailure>()),
      );
      expect(gw.compressCalls, hasLength(2));
      expect(outputs(), isEmpty);
    },
  );

  test('exactly 4.5 MB is accepted without a retry', () async {
    gw.compressSizes = <int>[kRetryAboveBytes];
    final PickedImage r = (await service.pick(
      MediaKind.avatar,
      MediaPickSource.gallery,
    ))!;
    expect(r.bytes, kRetryAboveBytes);
    expect(gw.compressCalls, hasLength(1));
  });

  // Phase 616 (MED-45): every prepare error maps to the snack failure.
  group('prepare errors map to UploadUnknownFailure', () {
    final Map<String, Object Function()> errors = <String, Object Function()>{
      'CompressError': () => CompressError('boom'),
      'FileSystemException': () => const FileSystemException('disk full'),
      'ImageTooLargeException': () =>
          const ImageTooLargeException(30000, 30000),
      'FormatException': () => const FormatException('bad'),
      'PlatformException': () => PlatformException(code: 'compress_failed'),
    };
    for (final MapEntry<String, Object Function()> e in errors.entries) {
      test('${e.key}: single pick throws the snack failure', () async {
        gw.throwCompressAt[0] = e.value();
        await expectLater(
          service.pick(MediaKind.avatar, MediaPickSource.gallery),
          throwsA(isA<UploadUnknownFailure>()),
        );
        expect(
          gw.compressCalls,
          hasLength(1),
          reason: 'compress was reached once',
        );
      });

      test('${e.key}: pickMany skips and counts the failed photo', () async {
        gw.multiCount = 3;
        gw.throwCompressAt[1] = e.value();
        final PickManyResult r = await service.pickMany(
          MediaKind.portfolio,
          limit: 5,
        );
        expect(r.images, hasLength(2));
        expect(r.skipped, 1);
      });
    }
  });

  test('the upload scratch dir cannot be created (storage full / no access) '
      '-> snack failure, compress never reached', () async {
    // A regular FILE where the scratch parent should be: `create(recursive)`
    // throws a real FileSystemException.
    final File blocker = File('${tmp.path}/blocker')..writeAsStringSync('x');
    final MediaPickService broken = MediaPickService(
      gw,
      tempDir: () async => Directory('${blocker.path}/scratch'),
    );

    await expectLater(
      broken.pick(MediaKind.portfolio, MediaPickSource.gallery),
      throwsA(isA<UploadUnknownFailure>()),
    );
    expect(gw.compressCalls, isEmpty);
  });

  test('a missing compress output (result.length throws) -> snack failure, '
      'not a raw FileSystemException', () async {
    gw.missingOutputAt.add(0);
    await expectLater(
      service.pick(MediaKind.avatar, MediaPickSource.gallery),
      throwsA(isA<UploadUnknownFailure>()),
    );
  });

  test('pickMany: a photo whose output length cannot be read is skipped and '
      'counted, the rest continue', () async {
    gw.multiCount = 3;
    gw.missingOutputAt.add(1);
    final PickManyResult r = await service.pickMany(
      MediaKind.portfolio,
      limit: 5,
    );
    expect(r.images, hasLength(2));
    expect(r.skipped, 1);
  });

  test('PlatformException from the picker -> UploadUnknownFailure', () async {
    gw.throwOnPick = true;
    await expectLater(
      service.pick(MediaKind.avatar, MediaPickSource.camera),
      throwsA(isA<UploadUnknownFailure>()),
    );
  });

  test('never deletes a picked file outside the scratch dir', () async {
    final Directory other = Directory.systemTemp.createTempSync('original');
    addTearDown(() => other.deleteSync(recursive: true));
    final File original = File('${other.path}/gallery.jpg')
      ..writeAsBytesSync(<int>[1]);
    final _OutsideGateway outside = _OutsideGateway(tmp, original.path);
    final MediaPickService s = MediaPickService(
      outside,
      tempDir: () async => tmp,
    );
    await s.pick(MediaKind.avatar, MediaPickSource.gallery);
    expect(original.existsSync(), isTrue);
  });

  group('phase 642 iOS picker tmp cleanup', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<void> pickFrom(Directory tmpRoot, String picked) => MediaPickService(
      _OutsideGateway(tmp, picked),
      tempDir: () async => tmp,
      iosTmpRoot: tmpRoot,
    ).pick(MediaKind.avatar, MediaPickSource.gallery);

    late Directory fakeTmp;
    late File inTmp;
    setUp(() {
      fakeTmp = Directory.systemTemp.createTempSync('ios_tmp');
      addTearDown(() => fakeTmp.deleteSync(recursive: true));
      inTmp = File('${fakeTmp.path}/picked.jpg')..writeAsBytesSync(<int>[1]);
    });

    test('iOS: picker copy under the iOS tmp root is deleted', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pickFrom(fakeTmp, inTmp.path);
      expect(inTmp.existsSync(), isFalse);
    });

    test('iOS: file outside both roots is kept', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final Directory other = Directory.systemTemp.createTempSync('orig');
      addTearDown(() => other.deleteSync(recursive: true));
      final File original = File('${other.path}/g.jpg')
        ..writeAsBytesSync(<int>[1]);
      await pickFrom(fakeTmp, original.path);
      expect(original.existsSync(), isTrue);
    });

    test('iOS: sibling dir sharing the root name prefix is kept', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final Directory sibling = Directory('${fakeTmp.path}_foo')..createSync();
      addTearDown(() => sibling.deleteSync(recursive: true));
      final File f = File('${sibling.path}/g.jpg')..writeAsBytesSync(<int>[1]);
      await pickFrom(fakeTmp, f.path);
      expect(f.existsSync(), isTrue);
    });

    test('Android: file under the fake tmp root is kept', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await pickFrom(fakeTmp, inTmp.path);
      expect(inTmp.existsSync(), isTrue);
    });

    // --- audit-fix cycle 1: D2 symlinks + root guard, D3 sweep / wipe ---
    Future<MediaPickService> svc({DateTime? now, Directory? root}) async =>
        MediaPickService(
          _FakeGateway(tmp),
          tempDir: () async => tmp,
          iosTmpRoot: root ?? fakeTmp,
          now: now == null ? null : () => now,
        );

    test('iOS: symlink inside tmp pointing outside keeps the target', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final Directory other = Directory.systemTemp.createTempSync('orig');
      addTearDown(() => other.deleteSync(recursive: true));
      final File target = File('${other.path}/g.jpg')
        ..writeAsBytesSync(<int>[1]);
      final Link link = Link('${fakeTmp.path}/l.jpg')..createSync(target.path);
      await pickFrom(fakeTmp, link.path);
      expect(target.existsSync(), isTrue);
    });

    test('iOS: symlink outside pointing into tmp deletes the resolved '
        'in-tmp target only', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final Directory other = Directory.systemTemp.createTempSync('orig');
      addTearDown(() => other.deleteSync(recursive: true));
      final Link link = Link('${other.path}/l.jpg')..createSync(inTmp.path);
      await pickFrom(fakeTmp, link.path);
      expect(inTmp.existsSync(), isFalse);
      expect(
        FileSystemEntity.typeSync(link.path, followLinks: false),
        FileSystemEntityType.link,
      );
    });

    test('iOS: a root of 1 path segment deletes nothing', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final String name = 'image_picker_guard_${pid}_${tmp.hashCode}.jpg';
      final File f = File('/tmp/$name')..writeAsBytesSync(<int>[1]);
      addTearDown(() {
        if (f.existsSync()) f.deleteSync();
      });
      final MediaPickService s = await svc(root: Directory('/tmp'));
      await s.wipeAll();
      expect(f.existsSync(), isTrue);
      await pickFrom(Directory('/tmp'), f.path);
      expect(f.existsSync(), isTrue);
    });

    test('iOS: root "/" deletes nothing', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final MediaPickService s = await svc(root: Directory('/'));
      await s.wipeAll(); // would list "/" if the guard were absent
      expect(Directory('/').existsSync(), isTrue);
    });

    test('iOS: wipeAll with a missing tmp root never throws', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final MediaPickService s = await svc(
        root: Directory('${fakeTmp.path}/does/not/exist'),
      );
      await s.wipeAll();
      expect(inTmp.existsSync(), isTrue);
    });

    group('lost-pick copies in the iOS tmp root', () {
      Future<_FakeGateway> lostGateway({required int extra}) async =>
          _FakeGateway(fakeTmp)
            ..lost = 'x'
            ..lostExtra = extra;

      MediaPickService build(_FakeGateway g) =>
          MediaPickService(g, tempDir: () async => tmp, iosTmpRoot: fakeTmp);

      test('iOS drainLost deletes the lost copies', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final _FakeGateway g = await lostGateway(extra: 1);
        await build(g).drainLost();
        expect(g.lostPaths, hasLength(2));
        for (final String path in g.lostPaths) {
          expect(File(path).existsSync(), isFalse);
        }
      });

      test('iOS recoverLost deletes the extra lost copy', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final _FakeGateway g = await lostGateway(extra: 1);
        await build(g).recoverLost(MediaKind.avatar);
        expect(File(g.lostPaths[1]).existsSync(), isFalse);
      });

      test(
        'Android recoverLost / drainLost keep copies outside scratch',
        () async {
          debugDefaultTargetPlatformOverride = TargetPlatform.android;
          final _FakeGateway g = await lostGateway(extra: 1);
          await build(g).recoverLost(MediaKind.avatar);
          await build(g).drainLost();
          expect(File(g.lostPaths[1]).existsSync(), isTrue);
        },
      );
    });

    group('top-level plugin temp files', () {
      late File pickerFile;
      late File cropperFile;
      late File other;
      late File inSub;
      late Directory sub;
      late File outside;
      late Link link;
      final DateTime now = DateTime.now(); // instant-ok: test file ages

      setUp(() {
        pickerFile = File('${fakeTmp.path}/image_picker_X.jpg')
          ..writeAsBytesSync(<int>[1]);
        cropperFile = File('${fakeTmp.path}/image_cropper_Y.png')
          ..writeAsBytesSync(<int>[1]);
        other = File('${fakeTmp.path}/other.jpg')..writeAsBytesSync(<int>[1]);
        sub = Directory('${fakeTmp.path}/image_picker_dir')..createSync();
        inSub = File('${sub.path}/image_picker_inner.jpg')
          ..writeAsBytesSync(<int>[1]);
        final Directory o = Directory.systemTemp.createTempSync('orig');
        addTearDown(() => o.deleteSync(recursive: true));
        outside = File('${o.path}/image_picker_target.jpg')
          ..writeAsBytesSync(<int>[1]);
        link = Link('${fakeTmp.path}/image_picker_link')
          ..createSync(outside.path);
      });

      void age(File f, Duration d) => f.setLastModifiedSync(now.subtract(d));

      void expectBystandersKept() {
        expect(other.existsSync(), isTrue);
        expect(inSub.existsSync(), isTrue);
        expect(outside.existsSync(), isTrue);
        expect(
          FileSystemEntity.typeSync(link.path, followLinks: false),
          FileSystemEntityType.link,
        );
      }

      test('iOS sweep deletes old plugin files only', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final Duration old = kScratchMaxAge + const Duration(hours: 1);
        for (final File f in <File>[pickerFile, cropperFile, other, inSub]) {
          age(f, old);
        }
        await pickFrom(fakeTmp, inTmp.path); // first pick triggers the sweep
        // inTmp was age-fresh but is the picked file (deleted by the pick).
        expect(pickerFile.existsSync(), isFalse);
        expect(cropperFile.existsSync(), isFalse);
        expectBystandersKept();
      });

      test('iOS sweep keeps fresh plugin files', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        await pickFrom(fakeTmp, inTmp.path);
        expect(pickerFile.existsSync(), isTrue);
        expect(cropperFile.existsSync(), isTrue);
        expectBystandersKept();
      });

      test('iOS wipeAll deletes every plugin file, any age', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        await (await svc()).wipeAll();
        expect(pickerFile.existsSync(), isFalse);
        expect(cropperFile.existsSync(), isFalse);
        expectBystandersKept();
      });

      test('Android never touches the iOS tmp root', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final Duration old = kScratchMaxAge + const Duration(hours: 1);
        age(pickerFile, old);
        age(cropperFile, old);
        await pickFrom(fakeTmp, other.path);
        await (await svc()).wipeAll();
        expect(pickerFile.existsSync(), isTrue);
        expect(cropperFile.existsSync(), isTrue);
        expectBystandersKept();
      });

      test('Android wipeAll and the sweep leave the fixture intact', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final Duration old = kScratchMaxAge + const Duration(hours: 1);
        for (final File f in <File>[pickerFile, cropperFile, other, inSub]) {
          age(f, old);
        }
        final MediaPickService s = await svc();
        await s.wipeAll();
        await s.pick(MediaKind.avatar, MediaPickSource.gallery); // sweeps
        expect(pickerFile.existsSync(), isTrue);
        expect(cropperFile.existsSync(), isTrue);
        expectBystandersKept();
      });
    });

    test(
      'iOS: missing tmp root, pick outside scratch does not throw',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final Directory other = Directory.systemTemp.createTempSync('orig');
        addTearDown(() => other.deleteSync(recursive: true));
        final File original = File('${other.path}/g.jpg')
          ..writeAsBytesSync(<int>[1]);
        await pickFrom(
          Directory('${fakeTmp.path}/does/not/exist'),
          original.path,
        );
        expect(original.existsSync(), isTrue);
      },
    );
  });

  test('discard deletes the file and is idempotent', () async {
    final PickedImage r = (await service.pick(
      MediaKind.avatar,
      MediaPickSource.gallery,
    ))!;
    await service.discard(r);
    expect(r.file.existsSync(), isFalse);
    await service.discard(r);
  });

  test(
    'recoverLost: nothing -> null; present -> processed like a pick',
    () async {
      expect(await service.recoverLost(MediaKind.avatar), isNull);
      expect(gw.cropCalls, 0);
      gw.lost = 'x';
      final PickedImage? r = await service.recoverLost(MediaKind.avatar);
      expect(r, isNotNull);
      expect(gw.cropCalls, 1);
      expect(gw.compressCalls.single.keepExif, isFalse);
    },
  );
}

/// Picker that returns a path outside the scratch dir.
class _OutsideGateway extends _FakeGateway {
  _OutsideGateway(super.dir, this.path);
  final String path;

  @override
  Future<String?> pickImage(
    MediaPickSource source, {
    required int maxDimension,
  }) async => path;
}
