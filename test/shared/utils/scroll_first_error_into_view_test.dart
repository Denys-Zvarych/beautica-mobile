import 'package:beautica_mobile/shared/utils/scroll_first_error_into_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const Key _kSave = Key('save');
const Key _kLast = Key('last-field');

/// A tall form: the only invalid field is the LAST one, far below the fold.
class _Harness extends StatefulWidget {
  const _Harness({required this.callHelper});
  final bool callHelper;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  void _save() {
    final bool ok = _formKey.currentState!.validate();
    if (!ok && widget.callHelper) {
      scrollFirstFormErrorIntoView(_formKey.currentContext);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            children: <Widget>[
              for (int i = 0; i < 12; i++)
                const SizedBox(height: 120, child: Placeholder()),
              TextFormField(key: _kLast, validator: (_) => 'bad'),
              const SizedBox(height: 600),
              ElevatedButton(
                key: _kSave,
                onPressed: _save,
                child: const Text('s'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _pump(
  WidgetTester tester, {
  required bool callHelper,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: _Harness(callHelper: callHelper),
    ),
  );
}

void main() {
  testWidgets('scrolls the first invalid field into the visible viewport '
      'after a failed validate()', (tester) async {
    await _pump(tester, callHelper: true);
    final ScrollableState scrollable = tester.state(
      find.byType(Scrollable).first,
    );
    // Invalid field starts off-screen.
    expect(tester.getTopLeft(find.byKey(_kLast)).dy, greaterThan(600));

    // Scroll the Save button into view and tap it.
    await tester.dragUntilVisible(
      find.byKey(_kSave),
      find.byType(SingleChildScrollView),
      const Offset(0, -200),
    );
    await tester.tap(find.byKey(_kSave));
    await tester.pumpAndSettle();

    final double top = tester.getTopLeft(find.byKey(_kLast)).dy;
    expect(top, inInclusiveRange(0, 600 * 0.5), reason: 'near the top');
    expect(scrollable.position.pixels, greaterThan(0));
    expect(find.text('bad'), findsOneWidget);
  });

  testWidgets('jumps to the invalid field when animations are off', (
    tester,
  ) async {
    await _pump(tester, callHelper: true, disableAnimations: true);
    await tester.dragUntilVisible(
      find.byKey(_kSave),
      find.byType(SingleChildScrollView),
      const Offset(0, -200),
    );
    await tester.tap(find.byKey(_kSave));
    await tester.pump();
    await tester.pump();

    expect(
      tester.getTopLeft(find.byKey(_kLast)).dy,
      inInclusiveRange(0, 600 * 0.5),
    );
  });

  testWidgets('scrollIntoViewAfterFrame jumps when animations are off', (
    tester,
  ) async {
    final GlobalKey key = GlobalKey();
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: SingleChildScrollView(
          child: Column(
            children: <Widget>[
              const SizedBox(height: 900),
              SizedBox(key: key, height: 100),
            ],
          ),
        ),
      ),
    );
    scrollIntoViewAfterFrame(key);
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pump();

    expect(tester.getRect(find.byKey(key)).bottom, lessThanOrEqualTo(600));
  });

  Future<ScrollController> page(
    WidgetTester tester,
    GlobalKey key, {
    required double above,
  }) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          controller: controller,
          child: Column(
            children: <Widget>[
              SizedBox(height: above),
              SizedBox(key: key, height: 100),
              const SizedBox(height: 600),
            ],
          ),
        ),
      ),
    );
    return controller;
  }

  Future<void> run(
    WidgetTester tester,
    GlobalKey key, {
    double margin = 0,
  }) async {
    scrollIntoViewAfterFrame(key, margin: margin);
    tester.binding.scheduleFrame();
    await tester.pumpAndSettle();
  }

  testWidgets('keeps the margin below the box', (tester) async {
    final GlobalKey key = GlobalKey();
    await page(tester, key, above: 900);
    await run(tester, key, margin: 12);

    expect(tester.getRect(find.byKey(key)).bottom, 600 - 12);
  });

  testWidgets('moves nothing when the box is already visible', (tester) async {
    final GlobalKey key = GlobalKey();
    final ScrollController controller = await page(tester, key, above: 300);
    controller.jumpTo(50);
    await tester.pump();
    await run(tester, key, margin: 12);

    expect(controller.offset, 50);
  });

  testWidgets('does nothing for an unmounted key', (tester) async {
    final GlobalKey key = GlobalKey();
    await page(tester, key, above: 900);
    await tester.pumpWidget(const SizedBox());
    await run(tester, key, margin: 12);

    expect(tester.takeException(), isNull);
  });

  testWidgets('does nothing for a null context', (tester) async {
    scrollFirstFormErrorIntoView(null);
    await tester.pumpWidget(const SizedBox());
  });
}
