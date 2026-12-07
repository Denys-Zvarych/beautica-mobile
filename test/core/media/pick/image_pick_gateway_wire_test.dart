// Phase 071 QA — ImagePickGatewayImpl.compress on the wire.
//
// The service asserts `keepExif:false` against a fake; this pins the REAL
// gateway: the plugin receives format=JPEG and keepExif=false, so the strip
// invariant holds below the seam too.

import 'dart:io';

import 'package:beautica_mobile/core/media/pick/heif_probe.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_image_compress_platform_interface/flutter_image_compress_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/png_fixtures.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_image_compress_common/flutter_image_compress_common.dart';

/// Records the options `ImagePicker.pickMultiImage` hands the platform.
class _RecordingPickerPlatform extends ImagePickerPlatform
    with MockPlatformInterfaceMixin {
  MultiImagePickerOptions? options;
  List<XFile> result = <XFile>[];
  LostDataResponse lost = LostDataResponse.empty();

  @override
  Future<LostDataResponse> getLostData() async => lost;

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async {
    this.options = options;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late List<MethodCall> calls;
  late FlutterImageCompressPlatform previous;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('wire');
    calls = <MethodCall>[];
    previous = FlutterImageCompressPlatform.instance;
    FlutterImageCompressCommon.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_image_compress'),
          (MethodCall c) async {
            calls.add(c);
            return c.method == 'compressWithFileAndGetFile'
                ? (c.arguments as List<Object?>)[4]
                : null;
          },
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_image_compress'),
          null,
        );
    FlutterImageCompressPlatform.instance = previous;
    tmp.deleteSync(recursive: true);
  });

  test(
    'compress sends JPEG (index 0) + keepExif=false to the plugin',
    () async {
      final File src = File('${tmp.path}/in.png')
        ..writeAsBytesSync(pngSolid(16));
      final String target = '${tmp.path}/out.jpg';

      final String? out = await ImagePickGatewayImpl().compress(
        src.path,
        target,
        maxWidth: 1024,
        maxHeight: 1024,
        quality: 85,
        keepExif: false,
      );

      expect(out, target);
      final MethodCall call = calls.singleWhere(
        (MethodCall c) => c.method == 'compressWithFileAndGetFile',
      );
      final List<Object?> args = call.arguments as List<Object?>;
      expect(args[1], 1024); // minWidth
      expect(args[2], 1024); // minHeight
      expect(args[3], 85); // quality
      expect(args[7], 0); // CompressFormat.jpeg
      expect(args[8], false); // keepExif
      expect(args[9], 1); // inSampleSize: tiny photo is not subsampled
    },
  );

  group('header check + inSampleSize (MED-45)', () {
    Future<String?> run(int w, int h, {int target = 2048}) async {
      final File src = File('${tmp.path}/in_${w}x$h.png')
        ..writeAsBytesSync(pngHeaderOnly(w, h));
      return ImagePickGatewayImpl().compress(
        src.path,
        '${tmp.path}/out.jpg',
        maxWidth: target,
        maxHeight: target,
        quality: 85,
        keepExif: false,
      );
    }

    int sampleSent() =>
        (calls
                    .singleWhere(
                      (MethodCall c) =>
                          c.method == 'compressWithFileAndGetFile',
                    )
                    .arguments
                as List<Object?>)[9]
            as int;

    test('4000x3000 (portfolio target 2048) -> inSampleSize 1', () async {
      expect(await run(4000, 3000), isNotNull);
      expect(sampleSent(), 1);
    });

    test('8160x6120 -> inSampleSize 2', () async {
      expect(await run(8160, 6120), isNotNull);
      expect(sampleSent(), 2);
    });

    test('16320x12240 -> inSampleSize 4', () async {
      expect(await run(16320, 12240), isNotNull);
      expect(sampleSent(), 4);
    });

    test('a 200 MP photo still passes (16320x12240 = 199.7 MP)', () async {
      expect(await run(16320, 12240), isNotNull);
    });

    test('over 300 MP -> null, no compress call', () async {
      expect(await run(20000, 16000), isNull); // 320 MP
      expect(calls, isEmpty);
    });

    test('a side over 30000 px -> null, no compress call', () async {
      expect(await run(30001, 100), isNull);
      expect(calls, isEmpty);
    });

    test(
      'unreadable header (not an image) -> null, no compress call',
      () async {
        final File src = File('${tmp.path}/bad.jpg')
          ..writeAsBytesSync(<int>[1, 2, 3, 4]);
        expect(
          await ImagePickGatewayImpl().compress(
            src.path,
            '${tmp.path}/out.jpg',
            maxWidth: 2048,
            maxHeight: 2048,
            quality: 85,
            keepExif: false,
          ),
          isNull,
        );
        expect(calls, isEmpty);
      },
    );

    test('missing file -> null, no compress call', () async {
      expect(
        await ImagePickGatewayImpl().compress(
          '${tmp.path}/nope.jpg',
          '${tmp.path}/out.jpg',
          maxWidth: 2048,
          maxHeight: 2048,
          quality: 85,
          keepExif: false,
        ),
        isNull,
      );
      expect(calls, isEmpty);
    });

    test('keepExif stays false with inSampleSize added', () async {
      await run(8160, 6120);
      final List<Object?> args =
          calls
                  .singleWhere(
                    (MethodCall c) => c.method == 'compressWithFileAndGetFile',
                  )
                  .arguments
              as List<Object?>;
      expect(args[8], false);
    });
  });

  group('HEIF sniff (Dart ispe parse, no engine descriptor)', () {
    Uint8List box(String type, List<int> body) {
      final int n = 8 + body.length;
      return Uint8List.fromList(<int>[
        (n >> 24) & 255,
        (n >> 16) & 255,
        (n >> 8) & 255,
        n & 255,
        ...type.codeUnits,
        ...body,
      ]);
    }

    List<int> u32(int v) => <int>[
      (v >> 24) & 255,
      (v >> 16) & 255,
      (v >> 8) & 255,
      v & 255,
    ];

    Uint8List heic(String brand, {int? w, int? h}) {
      final Uint8List ftyp = box('ftyp', <int>[
        ...brand.codeUnits,
        ...u32(0),
        ...'mif1'.codeUnits,
      ]);
      final List<int> ipcoBody = <int>[
        if (w != null && h != null)
          ...box('ispe', <int>[...u32(0), ...u32(w), ...u32(h)]),
      ];
      final Uint8List meta = box('meta', <int>[
        ...u32(0),
        ...box('iprp', box('ipco', ipcoBody)),
      ]);
      return Uint8List.fromList(<int>[...ftyp, ...meta]);
    }

    Future<String?> run(Uint8List bytes) {
      final File src = File('${tmp.path}/in.heic')..writeAsBytesSync(bytes);
      return ImagePickGatewayImpl().compress(
        src.path,
        '${tmp.path}/out.jpg',
        maxWidth: 2048,
        maxHeight: 2048,
        quality: 85,
        keepExif: false,
      );
    }

    int sampleSent() =>
        ((calls
                    .singleWhere(
                      (MethodCall c) =>
                          c.method == 'compressWithFileAndGetFile',
                    )
                    .arguments)
                as List<Object?>)[9]
            as int;

    test('parseHeifIspe reports the parsed size', () {
      expect(isHeifPrefix(heic('heic', w: 8160, h: 6120)), isTrue);
      expect(parseHeifIspe(heic('heic', w: 8160, h: 6120)), (
        width: 8160,
        height: 6120,
      ));
    });

    test('HEIC ispe 8160x6120 -> compress with inSampleSize 2 (the engine '
        'cannot read this fixture, so it was never asked)', () async {
      expect(await run(heic('heic', w: 8160, h: 6120)), isNotNull);
      expect(sampleSent(), 2);
    });

    test('HEIC ispe over 300 MP -> null, no compress call', () async {
      expect(await run(heic('avif', w: 20000, h: 16000)), isNull);
      expect(calls, isEmpty);
    });

    test('HEIF without ispe proceeds to compress (sample 1)', () async {
      expect(await run(heic('heic')), isNotNull);
      expect(sampleSent(), 1);
    });
  });

  test('pickInSampleSize: non-positive target -> 1', () {
    expect(pickInSampleSize(width: 100, height: 100, targetLongSide: 0), 1);
    expect(pickInSampleSize(width: 100, height: 100, targetLongSide: -5), 1);
  });

  test('pickInSampleSize: power of 2 with longSide / sample >= target', () {
    int s(int w, int h) =>
        pickInSampleSize(width: w, height: h, targetLongSide: 2048);
    expect(s(4095, 100), 1);
    expect(s(4096, 100), 2);
    expect(s(100, 8191), 2);
    expect(s(8192, 100), 4);
  });

  test('pickMultiImage wires limit + maxWidth/maxHeight, no imageQuality, '
      'keeps pick order', () async {
    final ImagePickerPlatform previousPicker = ImagePickerPlatform.instance;
    final _RecordingPickerPlatform fake = _RecordingPickerPlatform()
      ..result = <XFile>[XFile('/a.jpg'), XFile('/b.jpg'), XFile('/c.jpg')];
    ImagePickerPlatform.instance = fake;
    addTearDown(() => ImagePickerPlatform.instance = previousPicker);

    final List<String> paths = await ImagePickGatewayImpl().pickMultiImage(
      maxDimension: 2048,
      limit: 5,
    );

    expect(paths, <String>['/a.jpg', '/b.jpg', '/c.jpg']);
    final MultiImagePickerOptions o = fake.options!;
    expect(o.limit, 5);
    expect(o.imageOptions.maxWidth, 2048);
    expect(o.imageOptions.maxHeight, 2048);
    expect(o.imageOptions.imageQuality, isNull);
  });

  test('pickMultiImage cancel returns an empty list', () async {
    final ImagePickerPlatform previousPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _RecordingPickerPlatform();
    addTearDown(() => ImagePickerPlatform.instance = previousPicker);

    expect(
      await ImagePickGatewayImpl().pickMultiImage(maxDimension: 2048, limit: 3),
      isEmpty,
    );
  });

  group('retrieveLostData', () {
    late ImagePickerPlatform previousPicker;
    late _RecordingPickerPlatform fake;
    setUp(() {
      previousPicker = ImagePickerPlatform.instance;
      fake = _RecordingPickerPlatform();
      ImagePickerPlatform.instance = fake;
    });
    tearDown(() => ImagePickerPlatform.instance = previousPicker);

    test('returns EVERY lost multi-pick path, once each', () async {
      final List<XFile> files = <XFile>[
        XFile('/a.jpg'),
        XFile('/b.jpg'),
        XFile('/c.jpg'),
      ];
      // The plugin sets `file` to the last item of `files`.
      fake.lost = LostDataResponse(file: files.last, files: files);

      expect(await ImagePickGatewayImpl().retrieveLostData(), <String>[
        '/c.jpg',
        '/a.jpg',
        '/b.jpg',
      ]);
    });

    test('a single lost pick returns its one path', () async {
      fake.lost = LostDataResponse(file: XFile('/one.jpg'));
      expect(await ImagePickGatewayImpl().retrieveLostData(), <String>[
        '/one.jpg',
      ]);
    });

    test('nothing lost returns an empty list', () async {
      expect(await ImagePickGatewayImpl().retrieveLostData(), isEmpty);
    });
  });
}
