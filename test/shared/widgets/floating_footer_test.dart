// Phase 784 — [FloatingFooter]: the content runs behind the footer, ends above
// it, and only what the footer draws takes taps.

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/shared/widgets/bottom_inset_spacer.dart';
import 'package:beautica_mobile/shared/widgets/floating_footer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const Size _surface = Size(400, 800);
const Key _button = Key('footer-button');
const Key _extra = Key('footer-extra');

void main() {
  late List<int> taps;
  late int pressed;
  late ScrollController scroll;

  setUp(() {
    taps = <int>[];
    pressed = 0;
    scroll = ScrollController();
    addTearDown(scroll.dispose);
  });

  Future<void> pump(
    WidgetTester tester, {
    double inset = 0,
    double keyboard = 0,
    bool enabled = true,
    ValueNotifier<bool>? extra,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _surface;
    tester.view.padding = FakeViewPadding(bottom: keyboard > 0 ? 0 : inset);
    tester.view.viewPadding = FakeViewPadding(bottom: inset);
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    final ValueNotifier<bool> shown = extra ?? ValueNotifier<bool>(false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FloatingFooter(
            footer: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ValueListenableBuilder<bool>(
                    valueListenable: shown,
                    builder: (_, bool value, _) => value
                        ? const SizedBox(key: _extra, height: 48)
                        : const SizedBox.shrink(),
                  ),
                  NeumorphicButton(
                    key: _button,
                    label: 'go',
                    onPressed: enabled ? () => pressed++ : null,
                  ),
                ],
              ),
            ),
            child: ListView(
              controller: scroll,
              padding: EdgeInsets.zero,
              children: <Widget>[
                for (int i = 0; i < 30; i++)
                  GestureDetector(
                    key: Key('row-$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps.add(i),
                    child: const SizedBox(height: 48, width: double.infinity),
                  ),
                const BottomInsetSpacer(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> toEnd(WidgetTester tester) async {
    // Twice: the extent of a lazy list is an estimate until its end is built.
    for (int i = 0; i < 2; i++) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
    }
  }

  for (final double inset in <double>[0, 24, 48]) {
    testWidgets('$inset dp inset: the content reaches the bottom and the last '
        'row ends above the footer', (tester) async {
      await pump(tester, inset: inset);

      expect(tester.getRect(find.byType(ListView)).bottom, _surface.height);
      final Rect button = tester.getRect(find.byKey(_button));
      expect(button.bottom, _surface.height - inset - 16);

      await toEnd(tester);
      expect(
        tester.getRect(find.byKey(const Key('row-29'))).bottom,
        button.top - 8,
      );
    });
  }

  testWidgets('a taller footer moves the end of the content', (tester) async {
    final ValueNotifier<bool> extra = ValueNotifier<bool>(false);
    addTearDown(extra.dispose);
    await pump(tester, inset: 24, extra: extra);
    await toEnd(tester);
    final Finder last = find.byKey(const Key('row-29'));
    final double before = tester.getRect(last).bottom;

    extra.value = true;
    await tester.pumpAndSettle();
    await toEnd(tester);

    expect(tester.getRect(last).bottom, before - 48);
    expect(
      tester.getRect(last).bottom,
      tester.getRect(find.byKey(_extra)).top - 8,
    );
  });

  for (final bool enabled in <bool>[true, false]) {
    testWidgets('taps beside and below the footer reach the content, on '
        '${enabled ? 'an enabled' : 'a disabled'} button they do not', (
      tester,
    ) async {
      await pump(tester, inset: 24, enabled: enabled);
      final Rect button = tester.getRect(find.byKey(_button));

      for (final Offset point in <Offset>[
        Offset(8, button.center.dy),
        Offset(_surface.width - 8, button.center.dy),
        Offset(_surface.width / 2, button.bottom + 8),
        Offset(_surface.width / 2, button.top - 4),
      ]) {
        final int before = taps.length;
        await tester.tapAt(point);
        await tester.pump();
        expect(taps.length, before + 1, reason: 'no row under $point');
      }

      final int before = taps.length;
      await tester.tapAt(button.center);
      await tester.pumpAndSettle();
      expect(taps.length, before);
      expect(pressed, enabled ? 1 : 0);
    });
  }

  testWidgets('with a keyboard the footer stands above it', (tester) async {
    await pump(tester, inset: 24, keyboard: 300);

    expect(
      tester.getRect(find.byKey(_button)).bottom,
      _surface.height - 300 - 16,
    );
    expect(tester.getRect(find.byType(ListView)).bottom, _surface.height - 300);
  });
}
