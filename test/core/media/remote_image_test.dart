// Phase 616 (MED-44) — RemoteImage shows the placeholder (never an uncaught
// exception, never a full decode) for every body that is not a normal image.

import 'dart:convert';
import 'dart:typed_data';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_media_cache.dart';
import '../../helpers/png_fixtures.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/until.dart';

const String _kHost = 'media.test';
const Key _kFallback = Key('remote_fallback');

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  setUp(() {
    MediaConfig.debugAllowedHosts = <String>{_kHost};
    PaintingBinding.instance.imageCache.clear();
  });
  tearDown(() {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
  });

  Future<void> pumpWith(WidgetTester tester, Uint8List body) async {
    debugMediaCacheManager = FakeMediaCacheManager(
      (String url) => mediaLoadedWith(url, body),
    );
    await tester.pumpApp(
      const Center(
        child: RemoteImage(
          url: 'https://$_kHost/p/1.jpg',
          width: 80,
          height: 80,
          shape: RemoteImageShape.circle,
          fallback: SizedBox(key: _kFallback, width: 80, height: 80),
        ),
      ),
    );
    // Real async for the codec; fixed pumps (pumpAndSettle misses timers).
    for (int i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      // fixed-wait-ok: no frame-count signal exists for a failed codec decode; real async + fixed pumps (pumpAndSettle misses timers)
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  final Map<String, Uint8List> bad = <String, Uint8List>{
    'HTML': _bytes('<html><body>Not an image</body></html>'),
    'SVG': _bytes('<svg xmlns="http://www.w3.org/2000/svg"></svg>'),
    'truncated JPEG': Uint8List.fromList(<int>[
      0xFF,
      0xD8,
      0xFF,
      0xE0,
      ...List<int>.filled(196, 7),
    ]),
    '0 bytes': Uint8List(0),
    'pixel-bomb PNG (30000x30000)': pngHeaderOnly(30000, 30000),
    'side 4097 PNG': pngHeaderOnly(4097, 8),
  };

  for (final MapEntry<String, Uint8List> e in bad.entries) {
    testWidgets('${e.key} body shows the placeholder, no exception', (
      WidgetTester tester,
    ) async {
      await pumpWith(tester, e.value);
      expect(find.byKey(_kFallback), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a normal image still renders (no placeholder)', (
    WidgetTester tester,
  ) async {
    await pumpWith(tester, pngSolid(16));
    expect(find.byKey(_kFallback), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('phase 758 — small copies', () {
    const String url = 'https://$_kHost/avatars/u/1.png';
    const String small =
        'https://$_kHost/cdn-cgi/image/fit=scale-down,width=480,height=480,'
        'quality=80,format=webp,metadata=none,anim=false/avatars/u/1.png';
    late List<String> requests;
    late FakeMediaCacheManager cache;

    setUp(() {
      MediaConfig.debugSmallPhotos = true;
      MediaConfig.debugPublicHosts = <String>{_kHost};
      requests = <String>[];
      cache = FakeMediaCacheManager((String u) {
        requests.add(u);
        return mediaLoadedWith(u, pngSolid(16));
      });
      debugMediaCacheManager = cache;
    });
    tearDown(() {
      MediaConfig.debugSmallPhotos = null;
      MediaConfig.debugPublicHosts = null;
    });

    /// Waits until a picture is painted (a condition, never a turn count).
    Future<void> painted(WidgetTester tester) => pumpUntilReal(
      tester,
      () => tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any((RawImage r) => r.image != null),
      name: 'picture painted',
    );

    Future<void> pumpBox(WidgetTester tester, double side) async {
      await tester.pumpApp(
        Center(
          child: RemoteImage(
            url: url,
            width: side,
            height: side,
            shape: RemoteImageShape.circle,
            fallback: const SizedBox(key: _kFallback),
          ),
        ),
      );
      await painted(tester);
    }

    testWidgets('a small box asks for the small address', (tester) async {
      await pumpBox(tester, 80);
      expect(requests, <String>[small]);
    });

    testWidgets('a large box asks for the original', (tester) async {
      await pumpBox(tester, 400);
      expect(requests, <String>[url]);
    });

    testWidgets('one key: upload preload, widget and eviction agree', (
      tester,
    ) async {
      final int px = (80 * tester.view.devicePixelRatio).round();
      await tester.pumpApp(const SizedBox(key: Key('host')));
      await tester.runAsync(
        () => precacheRemoteImage(
          tester.element(find.byKey(const Key('host'))),
          url,
          80,
          80,
        ),
      );
      expect(requests, <String>[small]);

      await pumpBox(tester, 80);
      expect(requests, <String>[small], reason: 'the preload was reused');

      final ImageProvider provider = beauticaResizedProvider(url, px, px);
      final Object key = await provider.obtainKey(ImageConfiguration.empty);
      final ImageCache images = PaintingBinding.instance.imageCache;
      expect(images.containsKey(key), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await provider.evict();
      expect(images.containsKey(key), isFalse);
      await pumpBox(tester, 80);
      expect(requests, hasLength(2), reason: 'eviction dropped that decode');
    });
  });
}
