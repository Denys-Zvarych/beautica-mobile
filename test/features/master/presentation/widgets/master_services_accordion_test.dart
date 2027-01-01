// Phase 697 — `MasterServicesAccordion`, the public master profile's
// «Послуги» body.

import 'dart:async';

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/service_catalogue_accordion.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_services_accordion.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/duration_minutes.dart';
import 'package:beautica_mobile/shared/formatters/service_price_display.dart';
import 'package:beautica_mobile/core/widgets/size_reveal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const MasterService _nailsFixed = MasterService(
  id: 'a',
  serviceDefId: 'def-a',
  name: 'Манікюр',
  durationMinutes: 90,
  priceMin: 500,
  priceDisplay: '500 ₴',
  category: 'NAILS',
);

const MasterService _nailsRange = MasterService(
  id: 'b',
  serviceDefId: 'def-b',
  name: 'Манікюр',
  durationMinutes: 120,
  priceType: ServicePriceType.range,
  priceMin: 600,
  priceMax: 900,
  priceDisplay: '600 – 900 ₴',
  category: 'NAILS',
);

const MasterService _brows = MasterService(
  id: 'c',
  serviceDefId: 'def-c',
  name: 'Корекція брів',
  durationMinutes: 30,
  priceMin: 250,
  priceDisplay: '250 ₴',
  category: 'BROWS',
);

const MasterService _hair = MasterService(
  id: 'd',
  serviceDefId: 'def-d',
  name: 'Стрижка',
  durationMinutes: 45,
  priceMin: 300,
  priceDisplay: '300 ₴',
  category: 'HAIR',
);

const List<MasterService> _all = <MasterService>[
  _nailsFixed,
  _nailsRange,
  _brows,
  _hair,
];

Finder _header(String slug) => find.byKey(Key('cat-$slug'));
Finder _row(String id) => find.byKey(Key('master-service-row-$id'));
Finder _book(String id) => find.byKey(Key('master-service-book-$id'));

Future<void> _pump(
  WidgetTester tester, {
  ValueNotifier<List<MasterService>>? services,
  ValueChanged<String>? onBook,
  bool noButtons = false,
  Future<List<ServiceCategoryOption>>? categories,
  double? width,
  double? textScale,
}) async {
  final ValueNotifier<List<MasterService>> list =
      services ?? ValueNotifier<List<MasterService>>(_all);
  await tester.pumpApp(
    Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ValueListenableBuilder<List<MasterService>>(
          valueListenable: list,
          builder: (BuildContext context, List<MasterService> value, _) =>
              MasterServicesAccordion(
                services: value,
                categoryKeyPrefix: 'cat',
                onBook: noButtons ? null : (onBook ?? (_) {}),
              ),
        ),
      ),
    ),
    overrides: <Object>[
      approvedCategoriesProvider.overrideWith(
        (ref) => categories ?? Future.value(const <ServiceCategoryOption>[]),
      ),
    ],
    width: width,
    textScaleFactor: textScale,
  );
  await tester.pumpAndSettle();
}

Future<void> _toggle(WidgetTester tester, String slug) async {
  await tester.tap(_header(slug));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('first category open, the rest closed and build no rows', (
    tester,
  ) async {
    await _pump(tester);
    expect(_row('a'), findsOneWidget);
    expect(_row('b'), findsOneWidget);
    expect(_row('c'), findsNothing);
    expect(_row('d'), findsNothing);
    expect(find.byType(CatalogueServiceMetaLine), findsNWidgets(2));
  });

  testWidgets('each category opens through the shared SizeRevealBody', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(SizeRevealBody), findsWidgets);
    expect(
      find.ancestor(of: _row('a'), matching: find.byType(SizeRevealBody)),
      findsOneWidget,
    );
  });

  testWidgets('toggling one category leaves the others', (tester) async {
    await _pump(tester);
    await _toggle(tester, 'BROWS');
    expect(_row('a'), findsOneWidget);
    expect(_row('c'), findsOneWidget);
    expect(_row('d'), findsNothing);

    await _toggle(tester, 'NAILS');
    expect(_row('a'), findsNothing);
    expect(_row('c'), findsOneWidget);
  });

  testWidgets('open state is kept when the list reloads', (tester) async {
    final ValueNotifier<List<MasterService>> services = ValueNotifier(_all);
    await _pump(tester, services: services);
    await _toggle(tester, 'BROWS');
    await _toggle(tester, 'NAILS');

    services.value = List<MasterService>.of(_all);
    await tester.pumpAndSettle();

    expect(_row('a'), findsNothing);
    expect(_row('c'), findsOneWidget);
  });

  testWidgets('open state is kept when the names arrive late', (tester) async {
    final Completer<List<ServiceCategoryOption>> names = Completer();
    await _pump(tester, categories: names.future);
    await _toggle(tester, 'BROWS');

    const String loaded = 'Брови та вії';
    names.complete(const <ServiceCategoryOption>[
      ServiceCategoryOption(name: 'BROWS', displayName: loaded),
    ]);
    await tester.pumpAndSettle();

    expect(find.text(loaded), findsOneWidget);
    expect(_row('c'), findsOneWidget);
    expect(_row('a'), findsOneWidget);
  });

  testWidgets('removing the first category keeps the others as they were', (
    tester,
  ) async {
    final ValueNotifier<List<MasterService>> services = ValueNotifier(_all);
    await _pump(tester, services: services);
    await _toggle(tester, 'HAIR');

    services.value = const <MasterService>[_brows, _hair];
    await tester.pumpAndSettle();

    expect(_header('NAILS'), findsNothing);
    expect(_row('c'), findsNothing, reason: 'BROWS stays closed');
    expect(_row('d'), findsOneWidget, reason: 'HAIR stays open');
  });

  testWidgets('fixed and range price, duration and the copy hint', (
    tester,
  ) async {
    await _pump(tester);
    for (final MasterService s in <MasterService>[_nailsFixed, _nailsRange]) {
      expect(
        find.descendant(
          of: _row(s.id),
          matching: find.text(ServicePriceDisplay.format(s)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _row(s.id),
          matching: find.text(DurationMinutes.format(s.durationMinutes)),
        ),
        findsOneWidget,
      );
      // Two copies of «Манікюр» → each carries its duration as the hint.
      expect(
        find.descendant(
          of: _row(s.id),
          matching: find.textContaining('Манікюр', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _row(s.id),
          matching: find.textContaining(' · ', findRichText: true),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('onBook: null renders no buttons', (tester) async {
    await _pump(tester, noButtons: true);
    expect(_row('a'), findsOneWidget);
    expect(
      find.descendant(
        of: _row('a'),
        matching: find.byType(NeumorphicIconButton),
      ),
      findsNothing,
    );
  });

  testWidgets('only the button books; a row tap does nothing', (tester) async {
    final List<String> booked = <String>[];
    await _pump(tester, onBook: booked.add);

    await tester.tap(find.byKey(const Key('master-service-row-b')));
    await tester.tapAt(tester.getTopLeft(_row('b')) + const Offset(20, 12));
    await tester.pumpAndSettle();
    expect(booked, isEmpty);

    await tester.tap(_book('b'));
    expect(booked, <String>['b']);
  });

  testWidgets('button: 48x48 target, its own node, announced once', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _pump(tester);

    expect(tester.getSize(_book('a')), const Size(48, 48));
    final String expected = _l10n.masterServiceBookSemantics(
      'Манікюр${_l10n.serviceNameHintSuffix(DurationMinutes.format(90))}',
    );
    expect(tester.getSemantics(_book('a')).label, expected);
    expect(
      tester.getSemantics(_book('a')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('header label carries the expand state', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _pump(tester);
    String sentence(String name, int count, String state) =>
        '${_l10n.servicesCategorySectionSemantics(name, count)}, $state';
    expect(
      tester.getSemantics(_header('NAILS')).label,
      sentence('Nails', 2, _l10n.bookingCategoryExpandedState),
    );
    expect(
      tester.getSemantics(_header('BROWS')).label,
      sentence('Brows', 1, _l10n.bookingCategoryCollapsedState),
    );
    expect(
      tester.getSemantics(_header('NAILS')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(tester.getSize(_header('NAILS')).height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('an open category sits in one layer, not repainted while it '
      'opens', (tester) async {
    await _pump(tester);
    await tester.tap(_header('BROWS'));
    await tester.pump();

    final Finder boundary = find
        .ancestor(of: _row('c'), matching: find.byType(RepaintBoundary))
        .first;
    expect(
      find.descendant(of: boundary, matching: find.byType(AnimatedSize)),
      findsNothing,
      reason: 'the boundary is inside the AnimatedSize',
    );
    final RenderRepaintBoundary layer = tester.renderObject(boundary);
    for (int i = 0; i < 4; i++) {
      // fixed-wait-ok: samples frames mid-way through the 220 ms opening.
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(layer.debugSymmetricPaintCount, 1);
    expect(layer.debugAsymmetricPaintCount, greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('no overflow at 320 dp / 1.3 with long names', (tester) async {
    const MasterService long = MasterService(
      id: 'long',
      serviceDefId: 'def-long',
      name:
          'Комплексний апаратний манікюр з укріпленням гелем та дизайном '
          'нігтів преміум класу',
      durationMinutes: 195,
      priceType: ServicePriceType.range,
      priceMin: 12000,
      priceMax: 18500,
      priceDisplay: '12 000 – 18 500 ₴',
      category: 'VERY_LONG_CATEGORY_NAME_THAT_HAS_TO_WRAP_ON_TWO_LINES',
    );
    await _pump(
      tester,
      services: ValueNotifier(const <MasterService>[long]),
      width: 320,
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    expect(_book('long'), findsOneWidget);
    expect(tester.getRect(_book('long')).right, lessThanOrEqualTo(320));
  });
}
