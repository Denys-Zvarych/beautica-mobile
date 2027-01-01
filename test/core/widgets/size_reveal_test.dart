// Phase 780 V1 — while a section opens, its card shadow must not be cut to a
// straight line at the card edges. Real (blurred) shadows, real pixels.
//
// The child is 200x200 at (50, 40) on white, with a black halo. Opening takes
// 220 ms easeOutCubic: at 44 ms about 98 dp show, at 110 ms 175 dp (the last
// 32 dp, where the moving edge opens to let the halo out).

import 'dart:ui' as ui;

import 'package:beautica_mobile/core/widgets/size_reveal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const Key _kShot = Key('size-reveal-shot');
const Key _kBottomHalf = Key('size-reveal-bottom-half');

const double _left = 50;
const double _right = 250;
const double _top = 40;

Widget _card({VoidCallback? onTapBottom}) => SizedBox(
  width: 200,
  height: 200,
  child: DecoratedBox(
    decoration: const BoxDecoration(
      color: Color(0xFF808080),
      boxShadow: <BoxShadow>[BoxShadow(blurRadius: 16)],
    ),
    child: Align(
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        key: _kBottomHalf,
        behavior: HitTestBehavior.opaque,
        onTap: onTapBottom,
        child: const SizedBox(width: 200, height: 10),
      ),
    ),
  ),
);

Widget _host(Widget subject) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: RepaintBoundary(
      key: _kShot,
      child: ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: SizedBox(
          width: 300,
          height: 300,
          child: Stack(
            children: <Widget>[
              Positioned(left: _left, top: _top, width: 200, child: subject),
            ],
          ),
        ),
      ),
    ),
  ),
);

Future<List<int>> _shot(WidgetTester tester) async {
  final RenderRepaintBoundary boundary = tester.renderObject(
    find.byKey(_kShot),
  );
  return (await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage();
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List().toList();
  }))!;
}

/// Red channel at (x, y): 255 = bare background.
int _at(List<int> shot, double x, double y) =>
    shot[(y.toInt() * 300 + x.toInt()) * 4];

Future<void> _withRealShadows(Future<void> Function() body) async {
  debugDisableShadows = false;
  try {
    await body();
  } finally {
    debugDisableShadows = true;
  }
}

typedef _Opener = Future<void> Function(WidgetTester tester, Widget child);

/// Both primitives, each left on the first frame of its opening.
final Map<String, _Opener> _openers = <String, _Opener>{
  'SizeReveal': (WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      _host(SizeReveal(revealOnMount: true, child: child)),
    );
  },
  'SizeRevealBody': (WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      _host(const SizeRevealBody(child: SizedBox(width: 200, height: 0))),
    );
    await tester.pumpWidget(_host(SizeRevealBody(child: child)));
  },
};

void main() {
  for (final MapEntry<String, _Opener> e in _openers.entries) {
    group(e.key, () {
      testWidgets('mid-opening: the halo shows left and right of the card', (
        tester,
      ) async {
        await _withRealShadows(() async {
          await e.value(tester, _card());
          // fixed-wait-ok: samples one frame mid-way through the 220 ms opening.
          await tester.pump(const Duration(milliseconds: 44));
          final List<int> shot = await _shot(tester);
          expect(_at(shot, _left - 4, _top + 50), lessThan(250));
          expect(_at(shot, _right + 4, _top + 50), lessThan(250));
          // Far from the end the moving edge stays closed: nothing is shown
          // past the height already open.
          expect(_at(shot, 150, _top + 150), 255);
          await tester.pumpAndSettle();
        });
      });

      testWidgets('near the end: the halo shows under the moving edge', (
        tester,
      ) async {
        await _withRealShadows(() async {
          await e.value(tester, _card());
          // fixed-wait-ok: samples one frame mid-way through the 220 ms opening.
          await tester.pump(const Duration(milliseconds: 110));
          final List<int> shot = await _shot(tester);
          expect(_at(shot, 150, _top + 176), lessThan(250));
          await tester.pumpAndSettle();
        });
      });

      testWidgets('first and fully open frames are pixel-identical to an empty '
          'and an unwrapped card', (tester) async {
        await _withRealShadows(() async {
          await tester.pumpWidget(_host(const SizedBox.shrink()));
          final List<int> empty = await _shot(tester);
          await tester.pumpWidget(_host(_card()));
          final List<int> bare = await _shot(tester);
          await tester.pumpWidget(const SizedBox.shrink());

          await e.value(tester, _card());
          expect(await _shot(tester), empty);
          await tester.pumpAndSettle();
          expect(await _shot(tester), bare);
        });
      });

      testWidgets('a tap past the height already open reaches nothing', (
        tester,
      ) async {
        int taps = 0;
        await e.value(tester, _card(onTapBottom: () => taps++));
        // fixed-wait-ok: samples one frame mid-way through the 220 ms opening.
        await tester.pump(const Duration(milliseconds: 110));
        await tester.tapAt(const Offset(150, _top + 195));
        expect(taps, 0);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_kBottomHalf));
        expect(taps, 1);
      });
    });
  }
}
