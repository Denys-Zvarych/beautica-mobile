// Regression test for the "BEAUTY PASSPORT" bottom-nav label (phase 752).
//
// The label always breaks between its two words, every label of the bar shares
// one scale (the system scale up to 1.3, less when the longest word would not
// fit its tile), and the bar renders without overflow at every supported width.
// Real widths come from `setSurfaceSize` + `Scaffold.bottomNavigationBar`
// (`MediaQuery.size` alone does not constrain layout).

import 'package:beautica_mobile/features/shell/presentation/widgets/client_bottom_nav.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const String _passport = 'BEAUTY\nPASSPORT';

Future<void> _pumpAt(
  WidgetTester tester, {
  required double width,
  required double textScale,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('uk'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (BuildContext context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: const Scaffold(
            bottomNavigationBar: ClientBottomNav(
              activeIndex: 4,
              onTap: _noop,
              homeLabel: 'Головна',
              favoritesLabel: 'Улюблені',
              searchLabel: 'Пошук',
              bookingsLabel: 'Записи',
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final double width in <double>[320, 360, 390]) {
    for (final double scale in <double>[1.0, 1.3, 2.0]) {
      testWidgets('no overflow and the label stays in its tile at $width dp, '
          'text scale $scale', (WidgetTester tester) async {
        await _pumpAt(tester, width: width, textScale: scale);

        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(ClientBottomNav)).width, width);
        final Finder label = find.text(_passport);
        expect(label, findsOneWidget);
        expect(
          tester.renderObject<RenderParagraph>(label).textScaler.scale(1),
          lessThanOrEqualTo(1.3),
        );
        final Rect tile = tester.getRect(
          find.byKey(const Key('client-nav-tile-4')),
        );
        final Rect box = tester.getRect(label);
        expect(box.left, greaterThanOrEqualTo(tile.left));
        expect(box.right, lessThanOrEqualTo(tile.right));
        expect(box.bottom, lessThanOrEqualTo(tile.bottom));
      });
    }
  }
}

// Top-level const no-op so the harness widget tree can stay `const`.
void _noop(int _) {}
