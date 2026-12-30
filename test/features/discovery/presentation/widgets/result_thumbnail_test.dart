// Phase 759 — `ResultThumbnail.size`: the square and its placeholder glyph.

import 'package:beautica_mobile/features/discovery/presentation/widgets/result_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, ResultThumbnail thumb) =>
      tester.pumpApp(Scaffold(body: Center(child: thumb)));

  testWidgets('default: 72 dp with a 32 dp glyph', (tester) async {
    await pump(tester, const ResultThumbnail(avatarUrl: null, isSalon: false));
    expect(tester.getSize(find.byType(ResultThumbnail)), const Size(72, 72));
    expect(
      tester.getSize(find.byIcon(Icons.person_rounded)),
      const Size(72, 72),
    );
    // The glyph as laid out inside the icon's box.
    expect(
      tester.getSize(
        find.descendant(
          of: find.byIcon(Icons.person_rounded),
          matching: find.byType(RichText),
        ),
      ),
      const Size(32, 32),
    );
  });

  testWidgets('size 56: the glyph scales with it', (tester) async {
    await pump(
      tester,
      const ResultThumbnail(avatarUrl: null, isSalon: true, size: 56),
    );
    expect(tester.getSize(find.byType(ResultThumbnail)), const Size(56, 56));
    expect(
      tester.widget<Icon>(find.byIcon(Icons.storefront_rounded)).size,
      closeTo(56 * 32 / 72, 1e-9),
    );
  });
}
