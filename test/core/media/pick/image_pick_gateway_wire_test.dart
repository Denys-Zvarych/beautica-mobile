// Phase 071 QA — ImagePickGatewayImpl.compress on the wire.
//
// The service asserts `keepExif:false` against a fake; this pins the REAL
// gateway: the plugin receives format=JPEG and keepExif=false, so the strip
// invariant holds below the seam too.

import 'dart:io';

import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_image_compress_platform_interface/flutter_image_compress_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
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
      final File src = File('${tmp.path}/in.jpg')
        ..writeAsBytesSync(<int>[1, 2]);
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
    },
  );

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
