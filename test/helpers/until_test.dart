import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'until.dart';

Matcher _failsNaming(String text) => throwsA(
  isA<TestFailure>().having((TestFailure f) => f.message, 'message', text),
);

void main() {
  group('until', () {
    test('returns at once when the condition already holds', () async {
      var polls = 0;
      await until(() => ++polls > 0);
      expect(polls, 1);
    });

    test('waits for work that lands later in real time', () async {
      var done = false;
      unawaited(
        Future<void>.delayed(
          const Duration(milliseconds: 50),
          () => done = true,
        ),
      );
      await until(() => done);
      expect(done, isTrue);
    });

    test('fails after the real-time limit', () async {
      await expectLater(
        until(() => false, timeout: const Duration(milliseconds: 20)),
        _failsNaming('condition not met within 20 ms'),
      );
    });
  });

  group('pumpUntilReal', () {
    testWidgets('returns without pumping when the condition already holds', (
      WidgetTester tester,
    ) async {
      var polls = 0;
      await pumpUntilReal(tester, () => ++polls > 0, name: 'ready');
      expect(polls, 1);
    });

    testWidgets('waits for real file IO and renders the frame it asked for', (
      WidgetTester tester,
    ) async {
      final Directory dir = Directory.systemTemp.createTempSync('until_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final ValueNotifier<String> text = ValueNotifier<String>('waiting');
      addTearDown(text.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<String>(
            valueListenable: text,
            builder: (_, String value, _) => Text(value),
          ),
        ),
      );

      final File file = File('${dir.path}/out');
      // Started in the fake zone, like app code under test: the IO lands in
      // real time and its continuation runs on the next pump.
      unawaited(
        file
            .writeAsString('landed')
            .then((File written) => written.readAsString())
            .then((String content) => text.value = content),
      );
      await pumpUntilReal(
        tester,
        () => find.text('landed').evaluate().isNotEmpty,
        name: 'file text shown',
      );
      expect(find.text('landed'), findsOneWidget);
    });

    testWidgets('fails with the condition name after the real-time limit', (
      WidgetTester tester,
    ) async {
      await expectLater(
        pumpUntilReal(
          tester,
          () => false,
          name: 'never true',
          timeout: const Duration(milliseconds: 20),
        ),
        _failsNaming('«never true» not met within 20 ms'),
      );
    });
  });
}
