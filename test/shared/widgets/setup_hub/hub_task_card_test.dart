// Phase 668 — `HubTaskCard` renders a role-neutral [HubTaskView].

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/hub_task_card.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

HubTaskView _view({
  String id = 'alpha',
  bool required = true,
  double fill = 0,
}) => HubTaskView(
  id: id,
  required: required,
  title: 'Title-$id',
  summary: 'Summary-$id',
  icon: const Icon(Icons.star, key: Key('card-icon')),
  fill: fill,
);

Future<void> _pump(WidgetTester tester, HubTaskView v, VoidCallback? onTap) =>
    tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
        home: Scaffold(
          body: Center(
            child: HubTaskCard(task: v, onTap: onTap),
          ),
        ),
      ),
    );

void main() {
  testWidgets('key is hub-task-<id>', (WidgetTester tester) async {
    await _pump(tester, _view(id: 'beta'), () {});
    expect(find.byKey(const Key('hub-task-beta')), findsOneWidget);
  });

  testWidgets('open card shows the title, the summary and the icon', (
    WidgetTester tester,
  ) async {
    await _pump(tester, _view(), () {});
    expect(find.text('Title-alpha'), findsOneWidget);
    expect(find.text('Summary-alpha'), findsOneWidget);
    expect(find.byKey(const Key('card-icon')), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
  });

  testWidgets('half fill is still an open card', (WidgetTester tester) async {
    await _pump(tester, _view(fill: 0.5), () {});
    expect(find.byKey(const Key('card-icon')), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
  });

  testWidgets('done card swaps the icon for a check and an edit glyph', (
    WidgetTester tester,
  ) async {
    await _pump(tester, _view(fill: 1), () {});
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.byKey(const Key('card-icon')), findsNothing);
  });

  testWidgets('tap calls onTap; onTap null is inert', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await _pump(tester, _view(), () => taps++);
    await tester.tap(find.byKey(const Key('hub-task-alpha')));
    expect(taps, 1);

    await _pump(tester, _view(), null);
    await tester.tap(find.byKey(const Key('hub-task-alpha')));
    await tester.pump();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('required and optional views render the same card chrome', (
    WidgetTester tester,
  ) async {
    // `required` is data for the group split and the ring; the card itself
    // draws no extra marker, so a regression here would shift every hub.
    await _pump(tester, _view(required: true), () {});
    final Size a = tester.getSize(find.byKey(const Key('hub-task-alpha')));
    await _pump(tester, _view(required: false), () {});
    final Size b = tester.getSize(find.byKey(const Key('hub-task-alpha')));
    expect(a, b);
  });
}
