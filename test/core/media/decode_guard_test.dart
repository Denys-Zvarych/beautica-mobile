// Phase 616 (MED-44) — the decode guard refuses an oversize header BEFORE any
// pixel decode, and forwards the inner target size otherwise.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/decode_guard.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_media_cache.dart';
import '../../helpers/png_fixtures.dart';

/// Records what the guard handed the inner decoder; reports [w]×[h] as the
/// intrinsic header size to `getTargetSize`, like the engine does.
class _FakeDecoder {
  _FakeDecoder(this.w, this.h);

  final int w;
  final int h;
  bool getTargetSizeCalled = false;
  bool codecRequested = false;
  ui.TargetImageSize? target;

  Future<ui.Codec> call(
    ui.ImmutableBuffer buffer, {
    ui.TargetImageSizeCallback? getTargetSize,
  }) async {
    getTargetSizeCalled = true;
    target = getTargetSize!(w, h); // throws for an oversize header
    codecRequested = true; // only reached when the guard let it through
    throw StateError('stop: fake decoder has no codec');
  }
}

Future<void> _drive(
  _FakeDecoder fake, {
  ui.TargetImageSizeCallback? inner,
}) async {
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(
    pngSolid(2),
  );
  try {
    await guardDecode(fake.call)(buffer, getTargetSize: inner);
  } finally {
    buffer.dispose();
  }
}

void main() {
  group('guardDecode', () {
    test('passes a normal size and forwards the inner target size', () async {
      final _FakeDecoder fake = _FakeDecoder(64, 64);
      await expectLater(
        _drive(
          fake,
          inner: (int w, int h) =>
              const ui.TargetImageSize(width: 32, height: 32),
        ),
        throwsStateError,
      );
      expect(fake.codecRequested, isTrue);
      expect(fake.target?.width, 32);
      expect(fake.target?.height, 32);
    });

    test('no inner callback -> intrinsic (null/null) target size', () async {
      final _FakeDecoder fake = _FakeDecoder(64, 64);
      await expectLater(_drive(fake), throwsStateError);
      expect(fake.target?.width, isNull);
      expect(fake.target?.height, isNull);
    });

    test('a pixel-bomb header throws before the decode proceeds', () async {
      final _FakeDecoder fake = _FakeDecoder(30000, 30000);
      await expectLater(_drive(fake), throwsA(isA<ImageTooLargeException>()));
      expect(fake.getTargetSizeCalled, isTrue);
      expect(fake.codecRequested, isFalse);
    });

    test('boundary: 4096x4096 passes, 4096x4097 and 4097x1 throw', () async {
      await expectLater(_drive(_FakeDecoder(4096, 4096)), throwsStateError);
      await expectLater(
        _drive(_FakeDecoder(4096, 4097)),
        throwsA(isA<ImageTooLargeException>()),
      );
      await expectLater(
        _drive(_FakeDecoder(4097, 1)),
        throwsA(isA<ImageTooLargeException>()),
      );
    });

    test('a zero-sized header throws', () async {
      await expectLater(
        _drive(_FakeDecoder(0, 10)),
        throwsA(isA<ImageTooLargeException>()),
      );
    });
  });

  group('GuardedImageProvider on the real engine', () {
    Future<Object?> resolveError(ImageProvider provider) async {
      final Completer<Object?> done = Completer<Object?>();
      final ImageStream stream = provider.resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (ImageInfo info, bool _) {
          info.dispose();
          if (!done.isCompleted) done.complete(null);
        },
        onError: (Object e, StackTrace? _) {
          if (!done.isCompleted) done.complete(e);
        },
      );
      stream.addListener(listener);
      final Object? result = await done.future;
      stream.removeListener(listener);
      return result;
    }

    test('a real 64x64 PNG decodes', () async {
      expect(
        await resolveError(
          GuardedImageProvider<Object>(MemoryImage(pngSolid(64))),
        ),
        isNull,
      );
    });

    test(
      'a 30000x30000 PNG header errors with ImageTooLargeException',
      () async {
        expect(
          await resolveError(
            GuardedImageProvider<Object>(
              MemoryImage(pngHeaderOnly(30000, 30000)),
            ),
          ),
          isA<ImageTooLargeException>(),
        );
      },
    );

    test('GuardedResizeImage keeps the ResizeImage shape and guards', () async {
      final ImageProvider p = GuardedResizeImage(
        MemoryImage(pngHeaderOnly(30000, 30000)),
        width: 100,
        height: 100,
        policy: ResizeImagePolicy.fit,
      );
      expect(p, isA<ResizeImage>());
      expect(await resolveError(p), isA<ImageTooLargeException>());
    });
  });

  // Device pass 2026-12-17 (L3): the width-only decode (height == null) must
  // stay guarded — the null height must never open a path around the cap.
  group('width-only decode stays guarded', () {
    test('beauticaResizedProvider(url, w, null) is a GuardedResizeImage', () {
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      addTearDown(() => debugMediaCacheManager = null);
      final ImageProvider p = beauticaResizedProvider(
        'https://cdn.example.test/cover.jpg',
        640,
        null,
      );
      expect(p, isA<GuardedResizeImage>());
      final ResizeImage r = p as ResizeImage;
      expect(r.width, 640);
      expect(r.height, isNull);
    });

    test('a >4096 px header is refused on the width-only path', () async {
      final Completer<Object?> done = Completer<Object?>();
      final ImageProvider p = GuardedResizeImage(
        MemoryImage(pngHeaderOnly(4097, 10)),
        width: 640,
        policy: ResizeImagePolicy.fit,
      );
      final ImageStream stream = p.resolve(ImageConfiguration.empty);
      stream.addListener(
        ImageStreamListener(
          (ImageInfo info, bool _) {
            info.dispose();
            if (!done.isCompleted) done.complete(null);
          },
          onError: (Object e, StackTrace? _) {
            if (!done.isCompleted) done.complete(e);
          },
        ),
      );
      expect(await done.future, isA<ImageTooLargeException>());
    });
  });
}
