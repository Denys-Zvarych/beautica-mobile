// Phase 608 (A4) — the off-screen widget → PNG export.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautica_mobile/core/share/widget_png_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('360×450 at 3.0 decodes to exactly 1080×1350 and paints', (
    tester,
  ) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );

    final Uint8List? png = await tester.runAsync(
      () => renderWidgetToPng(
        const ColoredBox(color: Color(0xFFB89A7A), child: SizedBox.expand()),
        logicalSize: const Size(360, 450),
        pixelRatio: 3,
        context: ctx,
      ),
    );
    expect(png, isNotNull);
    // PNG signature.
    expect(png!.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);

    final ui.Image? image = await tester.runAsync(() async {
      final ui.Codec codec = await ui.instantiateImageCodec(png);
      return (await codec.getNextFrame()).image;
    });
    expect(image!.width, 1080);
    expect(image.height, 1350);

    final ByteData? px = await tester.runAsync<ByteData?>(
      () => image.toByteData(),
    );
    expect(px!.getUint8(0), 0xB8);
    expect(px.getUint8(1), 0x9A);
    expect(px.getUint8(2), 0x7A);
  });
}
