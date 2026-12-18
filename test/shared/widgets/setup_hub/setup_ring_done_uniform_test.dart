// Bug 2026-12-18 — an all-done ring drew optional segments lighter and thinner
// than required ones. Every DONE part must use the same stroke and the same
// mocha shader; only the undone slot may differ by `required`.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const Key _boundary = Key('ring-boundary');

class _ArcCall {
  _ArcCall(this.strokeWidth, this.hasShader);
  final double strokeWidth;
  final bool hasShader;
}

/// Records only `drawArc`; every other canvas call is ignored.
class _RecordingCanvas implements Canvas {
  final List<_ArcCall> arcs = <_ArcCall>[];

  @override
  void drawArc(
    Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    Paint paint,
  ) => arcs.add(_ArcCall(paint.strokeWidth, paint.shader != null));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _pump(WidgetTester tester, List<SetupRingSegment> segments) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('uk'),
      home: Scaffold(
        body: Center(
          child: RepaintBoundary(
            key: _boundary,
            child: SetupRing(size: 118, segments: segments),
          ),
        ),
      ),
    ),
  );
  // Let every segment's fill tween finish (620 + i x 110 ms).
  await tester.pumpAndSettle();
}

/// Arc calls of each segment painter, in segment order.
List<List<_ArcCall>> _segmentArcs(WidgetTester tester) {
  final Finder paints = find.descendant(
    of: find.byType(SetupRing),
    matching: find.byType(CustomPaint),
  );
  return <List<_ArcCall>>[
    for (final CustomPaint p in tester.widgetList<CustomPaint>(paints))
      if (p.painter?.runtimeType.toString() == '_SegmentPainter')
        (() {
          final _RecordingCanvas canvas = _RecordingCanvas();
          p.painter!.paint(canvas, p.size);
          return canvas.arcs;
        })(),
  ];
}

Future<Uint8List> _pixels(WidgetTester tester) async {
  final RenderRepaintBoundary b = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundary),
  );
  final Uint8List? bytes = await tester.runAsync(() async {
    final ui.Image img = await b.toImage();
    final ByteData? data = await img.toByteData();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

void main() {
  testWidgets('a done optional part is drawn with the same stroke width as a '
      'done required one', (tester) async {
    await _pump(tester, const <SetupRingSegment>[
      SetupRingSegment(required: true, fill: 1),
      SetupRingSegment(required: false, fill: 1),
      SetupRingSegment(required: true, fill: 1),
      SetupRingSegment(required: false, fill: 1),
    ]);

    final List<List<_ArcCall>> arcs = _segmentArcs(tester);
    expect(arcs, hasLength(4));
    // [slot, fill] per segment; the fill is the shader-painted arc.
    final List<_ArcCall> fills = <_ArcCall>[
      for (final List<_ArcCall> a in arcs) a.singleWhere((c) => c.hasShader),
    ];
    expect(fills.map((c) => c.strokeWidth).toSet(), hasLength(1));
    // The done stroke is thicker than every slot, so the slot never peeks out.
    for (int i = 0; i < arcs.length; i++) {
      final _ArcCall slot = arcs[i].singleWhere((c) => !c.hasShader);
      expect(fills[i].strokeWidth, greaterThan(slot.strokeWidth));
    }
  });

  testWidgets('an undone optional slot stays thinner than an undone required '
      'slot', (tester) async {
    await _pump(tester, const <SetupRingSegment>[
      SetupRingSegment(required: true, fill: 0),
      SetupRingSegment(required: false, fill: 0),
    ]);

    final List<List<_ArcCall>> arcs = _segmentArcs(tester);
    expect(arcs, hasLength(2));
    expect(arcs[0].single.hasShader, isFalse);
    expect(arcs[1].single.strokeWidth, lessThan(arcs[0].single.strokeWidth));
  });

  testWidgets('an all-done ring of optional parts is pixel-identical to an '
      'all-done ring of required parts (same stroke AND same shader)', (
    tester,
  ) async {
    await _pump(tester, const <SetupRingSegment>[
      SetupRingSegment(required: true, fill: 1),
      SetupRingSegment(required: true, fill: 1),
      SetupRingSegment(required: true, fill: 1),
      SetupRingSegment(required: true, fill: 1),
    ]);
    final Uint8List allRequired = await _pixels(tester);

    await _pump(tester, const <SetupRingSegment>[
      SetupRingSegment(required: false, fill: 1),
      SetupRingSegment(required: false, fill: 1),
      SetupRingSegment(required: false, fill: 1),
      SetupRingSegment(required: false, fill: 1),
    ]);
    final Uint8List allOptional = await _pixels(tester);

    expect(allOptional, hasLength(allRequired.length));
    expect(allOptional, orderedEquals(allRequired));
  });
}
