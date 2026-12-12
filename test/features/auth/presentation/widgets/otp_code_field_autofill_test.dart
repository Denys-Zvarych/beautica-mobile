// Phase 640 D3 — the SMS-code field offers `oneTimeCode` on iOS only;
// Android keeps its pre-phase behaviour (no autofill hints).

import 'package:beautica_mobile/features/auth/presentation/widgets/otp_code_field.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _kFieldKey = ValueKey<String>('otp_autofill_input');

Future<void> _pump(WidgetTester tester) async {
  final controller = TextEditingController();
  final focusNode = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focusNode.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: OtpCodeField(
          controller: controller,
          focusNode: focusNode,
          length: 6,
          fieldKey: _kFieldKey,
          semanticsLabel: 'otp',
        ),
      ),
    ),
  );
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('otpAutofillHints: iOS -> [oneTimeCode]', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(otpAutofillHints(), <String>[AutofillHints.oneTimeCode]);
  });

  test(
    'otpAutofillHints: Android -> non-null empty list (autofill stays on)',
    () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final hints = otpAutofillHints();
      expect(hints, isNotNull);
      expect(hints, isEmpty);
    },
  );

  testWidgets('code field autofillHints == [oneTimeCode] on iOS', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _pump(tester);
    final field = tester.widget<TextField>(find.byKey(_kFieldKey));
    debugDefaultTargetPlatformOverride = null;
    expect(field.autofillHints, <String>[AutofillHints.oneTimeCode]);
  });

  testWidgets('code field autofillHints == const [] (non-null) on Android', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _pump(tester);
    final field = tester.widget<TextField>(find.byKey(_kFieldKey));
    debugDefaultTargetPlatformOverride = null;
    expect(field.autofillHints, isNotNull);
    expect(field.autofillHints, const <String>[]);
  });
}
