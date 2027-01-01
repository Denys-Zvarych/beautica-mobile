// Phase 761 D12 — «Знайдено N результатів».

import 'package:beautica_mobile/features/discovery/presentation/widgets/results_count_row.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/overflow_guard.dart';

Future<String> _text(
  WidgetTester tester,
  int total,
  String locale, {
  double scale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale(locale),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: ResultsCountRow(total: total),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.widget<Text>(find.byKey(const Key('results_count'))).data!;
}

void main() {
  setUp(installOverflowGuard);

  for (final (int n, String expected) in <(int, String)>[
    (1, 'Знайдено 1 результат'),
    (3, 'Знайдено 3 результати'),
    (5, 'Знайдено 5 результатів'),
    (11, 'Знайдено 11 результатів'),
    (14, 'Знайдено 14 результатів'),
    (21, 'Знайдено 21 результат'),
    (22, 'Знайдено 22 результати'),
    (111, 'Знайдено 111 результатів'),
  ]) {
    testWidgets('uk $n', (tester) async {
      expect(await _text(tester, n, 'uk'), expected);
    });
  }

  for (final (int n, String expected) in <(int, String)>[
    (1, '1 result found'),
    (2, '2 results found'),
  ]) {
    testWidgets('en $n', (tester) async {
      expect(await _text(tester, n, 'en'), expected);
    });
  }

  testWidgets('one line at 320 dp and scale 1.3', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _text(tester, 111, 'uk', scale: 1.3);

    final Size size = tester.getSize(find.byKey(const Key('results_count')));
    expect(size.width, lessThanOrEqualTo(320));
    expect(size.height, lessThan(30));
    expect(
      tester
          .renderObject<RenderParagraph>(find.byType(RichText))
          .didExceedMaxLines,
      isFalse,
    );
  });
}
