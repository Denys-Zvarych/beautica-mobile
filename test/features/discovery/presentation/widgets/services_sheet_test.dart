// Phase 785 D6 — the services sheet of the search filter page: a tap counts at
// once, closing in any way keeps the choice, and the list scrolls above a fixed
// button.

import 'dart:async';

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/discovery/domain/category_service_option.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/services_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

const List<CategoryServiceOption> _two = <CategoryServiceOption>[
  CategoryServiceOption(key: 'a', displayName: 'Манікюр'),
  CategoryServiceOption(key: 'b', displayName: 'Педикюр'),
];

const Key _chipA = Key('search_service_chip_a');
const Key _done = Key('services_sheet_done');

Future<ProviderContainer> _open(
  WidgetTester tester, {
  List<CategoryServiceOption> services = _two,
}) async {
  late BuildContext page;
  await tester.pumpApp(
    Scaffold(
      body: Builder(
        builder: (BuildContext context) {
          page = context;
          return const SizedBox.expand();
        },
      ),
    ),
  );
  final ProviderContainer container = ProviderScope.containerOf(page);
  // The selection is auto-disposed; the filter page keeps it watched.
  final ProviderSubscription<Set<String>> keep = container.listen(
    searchServiceSelectionControllerProvider,
    (_, _) {},
  );
  addTearDown(keep.close);
  unawaited(
    showServicesSheet(page, title: 'Послуги · Нігті', services: services),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  Set<String> chosen(ProviderContainer c) =>
      c.read(searchServiceSelectionControllerProvider);

  testWidgets('a tap counts before «Готово», which only closes', (
    tester,
  ) async {
    final ProviderContainer c = await _open(tester);

    await tester.tap(find.byKey(_chipA));
    await tester.pumpAndSettle();
    expect(chosen(c), <String>{'a'});

    await tester.tap(find.byKey(_done));
    await tester.pumpAndSettle();
    expect(find.byType(ServicesSheet), findsNothing);
    expect(chosen(c), <String>{'a'});
  });

  testWidgets('two taps on «Готово» in one frame close only the sheet', (
    tester,
  ) async {
    await _open(tester);

    // The callback itself: the navigator swallows a second pointer, but not a
    // second activation (screen reader, keyboard).
    final VoidCallback done = tester
        .widget<NeumorphicButton>(find.byKey(_done))
        .onPressed!;
    done();
    done();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(ServicesSheet), findsNothing);
    expect(find.byType(Scaffold), findsOneWidget);
  });

  testWidgets('the choice is kept after back and after a tap outside', (
    tester,
  ) async {
    final ProviderContainer c = await _open(tester);
    await tester.tap(find.byKey(_chipA));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ServicesSheet), findsNothing);
    expect(chosen(c), <String>{'a'});

    unawaited(
      showServicesSheet(
        tester.element(find.byType(Scaffold)),
        title: 'Послуги · Нігті',
        services: _two,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(ServicesSheet), findsNothing);
    expect(chosen(c), <String>{'a'});
  });

  testWidgets('the chips follow the controller', (tester) async {
    final ProviderContainer c = await _open(tester);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget); // the button's

    c.read(searchServiceSelectionControllerProvider.notifier).toggle('b');
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('search_service_chip_b')),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('30 services at 320 x 568, text 1.3: the chips scroll, the '
      'button stays above the system inset, a long name does not overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _open(
      tester,
      services: <CategoryServiceOption>[
        const CategoryServiceOption(
          key: 'long',
          displayName: 'Реставрація укріплення та покриття гель-лаком',
        ),
        for (int i = 0; i < 30; i++)
          CategoryServiceOption(key: 's$i', displayName: 'Послуга $i'),
      ],
    );

    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byKey(_done)).bottom,
      lessThanOrEqualTo(568 - 34),
    );
    expect(
      tester.getSize(find.byType(ServicesSheet)).height,
      lessThanOrEqualTo(568 * ServicesSheet.maxHeightFactor),
    );
    final ScrollableState list = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('services_sheet_list')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(list.position.maxScrollExtent, greaterThan(0));
    await tester.scrollUntilVisible(
      find.byKey(const Key('search_service_chip_s29')),
      100,
      scrollable: find.byWidget(list.widget),
    );
    expect(tester.takeException(), isNull);
  });
}
