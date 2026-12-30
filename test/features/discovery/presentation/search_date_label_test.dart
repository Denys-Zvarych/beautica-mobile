// Phase 762 (D8) — the «Коли?» texts, and whether they fit in the field.

import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_date_label.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/results_search_header.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _today = DateTime(2026, 12, 30);

String _label(DateTime from, [DateTime? to]) =>
    searchDateLabel(from, to, _today);

Future<RenderParagraph> _pumpHeader(
  WidgetTester tester, {
  required String label,
  required double width,
  required double scale,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 700);
  addTearDown(tester.view.reset);
  final TextEditingController query = TextEditingController();
  addTearDown(query.dispose);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('uk'),
      supportedLocales: const <Locale>[Locale('uk'), Locale('en')],
      localizationsDelegates: const <LocalizationsDelegate<Object?>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: ResultsSearchHeader(
          queryController: query,
          onQueryChanged: (_) {},
          onQuerySubmitted: (_) {},
          onQueryCleared: () {},
          onQueryFocusChange: (_) {},
          placeLabel: null,
          onPickPlace: () {},
          onClearPlace: () {},
          dateLabel: label,
          onPickDate: () {},
          onClearDate: () {},
          activeSort: SearchSort.ratingDesc,
          onSort: (_) {},
          filterChips: const <ResultsFilterChip>[],
          activeFilterCount: 0,
          onBack: () {},
          onFilter: () {},
        ),
      ),
    ),
  );
  return tester.renderObject<RenderParagraph>(
    find.byKey(const Key('results_date')),
  );
}

void main() {
  test('one day', () {
    expect(_label(DateTime(2026, 12, 30)), '30 груд');
    expect(_label(DateTime(2027, 1, 5), DateTime(2027, 1, 5)), '5 січ 2027');
  });

  test('a period inside one month and across two', () {
    expect(
      searchDateLabel(
        DateTime(2027, 1, 10),
        DateTime(2027, 1, 20),
        DateTime(2027, 1, 2),
      ),
      '10 – 20 січ',
    );
    expect(
      searchDateLabel(DateTime(2026, 10, 28), DateTime(2026, 11, 3), _today),
      '28 жовт – 3 лис'.replaceFirst('лис', 'листоп'),
    );
  });

  test('turn of the year: no year while the period touches this year', () {
    expect(
      _label(DateTime(2026, 12, 30), DateTime(2027, 1, 3)),
      '30 груд – 3 січ',
    );
  });

  test('a period wholly in another year carries it', () {
    expect(
      _label(DateTime(2027, 1, 10), DateTime(2027, 1, 20)),
      '10 – 20 січ 2027',
    );
    expect(
      searchDateLabel(DateTime(2027, 12, 28), DateTime(2028, 1, 3), _today),
      '28 груд 2027 – 3 січ 2028',
    );
  });

  test('29 February, alone and at the end of a period', () {
    final DateTime today = DateTime(2028, 1, 10);
    expect(searchDateLabel(DateTime(2028, 2, 29), null, today), '29 лют');
    expect(
      searchDateLabel(DateTime(2028, 2, 27), DateTime(2028, 2, 29), today),
      '27 – 29 лют',
    );
  });

  testWidgets('«28 груд – 30 січ» is not cut at 360 and scale 1.0', (
    tester,
  ) async {
    final RenderParagraph text = await _pumpHeader(
      tester,
      label: '28 груд – 30 січ',
      width: 360,
      scale: 1,
    );
    expect(text.didExceedMaxLines, isFalse);
  });

  for (final double width in <double>[320, 360]) {
    testWidgets('scale 1.3 at $width: no overflow, the full period is spoken', (
      tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      await _pumpHeader(
        tester,
        label: '28 груд – 30 січ',
        width: width,
        scale: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('28 груд – 30 січ'), findsOneWidget);
      semantics.dispose();
    });
  }
}
