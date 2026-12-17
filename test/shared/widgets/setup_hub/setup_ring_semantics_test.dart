// Phase 668 — the ring's one screen-reader announcement: the done count is the
// number of segments with fill >= 1 (a half segment is NOT done), and
// `bookable` selects the «ready» label.

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const List<SetupRingSegment> _segments = <SetupRingSegment>[
  SetupRingSegment(required: true, fill: 1),
  SetupRingSegment(required: true, fill: 1),
  SetupRingSegment(required: false, fill: 0.5),
  SetupRingSegment(required: false, fill: 0),
];

Future<AppLocalizations> _pump(
  WidgetTester tester, {
  required bool bookable,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('uk'),
      home: Scaffold(
        body: Center(
          child: SetupRing(size: 118, segments: _segments, bookable: bookable),
        ),
      ),
    ),
  );
  return AppLocalizations.of(tester.element(find.byType(SetupRing)));
}

void main() {
  testWidgets(
    'progress label counts only fill>=1 segments (half photo is not done)',
    (WidgetTester tester) async {
      final SemanticsHandle h = tester.ensureSemantics();
      final AppLocalizations l10n = await _pump(tester, bookable: false);
      expect(
        find.bySemanticsLabel(l10n.setupHubRingSemantics(2, 4)),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(l10n.setupHubRingSemantics(3, 4)),
        findsNothing,
      );
      h.dispose();
    },
  );

  testWidgets('bookable ring announces the ready label', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle h = tester.ensureSemantics();
    final AppLocalizations l10n = await _pump(tester, bookable: true);
    expect(
      find.bySemanticsLabel(l10n.setupHubRingSemanticsReady(2, 4)),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(l10n.setupHubRingSemantics(2, 4)),
      findsNothing,
    );
    h.dispose();
  });
}
