// Phase 13.6 regression — SalonServicesAccordion price text styling.
//
// Bug: `_SalonServiceRow`'s price `Text` used `VelvetText.bodyStrong()`
// (Nunito 15 sp) instead of the compact metadata scale (12.5 sp) used by the
// reference screen — the salon's own service-management list
// (`services_list_screen.dart`'s `_MetaItem._valueStyle`,
// `VelvetText.pill().copyWith(fontSize: 12.5)`). The 15 sp price rendered
// visibly larger/bolder than the 12 sp duration label right next to it.
//
// This test pins the resolved price style's `fontSize`, `fontWeight`, and
// `color` to the compact metadata scale so none of the three can silently
// drift back to `bodyStrong()` (15 sp / w700 / `BrandColors.text` espresso)
// again — only checking `fontSize` would miss a regression that reverted the
// base style (e.g. back to `bodyStrong()`) while some other change happened
// to keep the size at/under 13 sp. It FAILS against the pre-fix style and
// PASSES against the fix (<= 13 sp / w800 / `BrandColors.accentDeep`,
// matching the 12.5 sp reference).

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/catalogue_book_row.dart';
import 'package:beautica_mobile/features/salon/domain/salon_service_catalog.dart';
import 'package:beautica_mobile/features/salon/presentation/widgets/salon_services_accordion.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/duration_minutes.dart';
import 'package:beautica_mobile/shared/widgets/name_with_hint.dart';
import 'package:beautica_mobile/core/widgets/size_reveal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

const _kCategories = <SalonServiceCategoryEntry>[
  SalonServiceCategoryEntry(
    category: 'Манікюр',
    displayName: 'Манікюр',
    count: 1,
    services: <SalonCatalogService>[
      SalonCatalogService(
        id: 'svc-1',
        name: 'Класичний манікюр',
        durationLabel: '1 год',
        priceDisplay: '500 ₴',
      ),
    ],
  ),
];

// Phase 13.6 fix regression — raw category slug vs. resolved displayName.
//
// `category` and `displayName` are DELIBERATELY DISTINCT here (unlike every
// other fixture in this file, and in `public_salon_profile_screen_test.dart`
// / `salon_tab_providers_keepalive_test.dart`, where they were patched to the
// SAME value just to satisfy the new required constructor arg). Only a
// fixture with distinct values can prove the header renders `displayName`
// and not `category` — the original bug rendered the raw platform-category
// slug ("HARDWARE_COSMETOLOGY") instead of the Ukrainian label ("Апаратна
// косметологія").
const _kDistinctLabelCategories = <SalonServiceCategoryEntry>[
  SalonServiceCategoryEntry(
    category: 'HARDWARE_COSMETOLOGY',
    displayName: 'Апаратна косметологія',
    count: 1,
    services: <SalonCatalogService>[
      SalonCatalogService(
        id: 'svc-hc-1',
        name: 'Чистка обличчя',
        durationLabel: '1 год',
        priceDisplay: '800 ₴',
      ),
    ],
  ),
];

// Phase 699 — the `onBook` arm.
const _kBookCategories = <SalonServiceCategoryEntry>[
  SalonServiceCategoryEntry(
    category: 'MASSAGE',
    displayName: 'Масаж',
    count: 2,
    services: <SalonCatalogService>[
      SalonCatalogService(
        id: 'm-60',
        name: 'Класичний масаж',
        durationLabel: '1 год',
        durationMinutes: 60,
        priceDisplay: '500 ₴',
      ),
      SalonCatalogService(
        id: 'm-90',
        name: 'Класичний масаж',
        durationLabel: '1 год 30 хв',
        durationMinutes: 90,
        priceDisplay: '700 ₴',
      ),
    ],
  ),
  SalonServiceCategoryEntry(
    category: 'NAILS',
    displayName: 'Манікюр',
    count: 1,
    services: <SalonCatalogService>[
      SalonCatalogService(
        id: 'n-1',
        name: 'Манікюр',
        durationLabel: '1 год',
        durationMinutes: 60,
        priceDisplay: '400 ₴',
      ),
    ],
  ),
];

Finder _row(String id) => find.byKey(Key('salon-service-row-$id'));
Finder _book(String id) => find.byKey(Key('salon-service-book-$id'));
Finder _header(String label) =>
    find.byKey(Key('salon-service-category-$label'));

Finder _anyBook() => find.byWidgetPredicate(
  (Widget w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('salon-service-book-'),
);

typedef _Build =
    Widget Function(
      List<SalonServiceCategoryEntry> categories,
      ValueChanged<String>? onBook,
    );

final Map<String, _Build> _forms = <String, _Build>{
  'box': (c, onBook) => SingleChildScrollView(
    child: SalonServicesAccordion(categories: c, onBook: onBook),
  ),
  'sliver': (c, onBook) => CustomScrollView(
    slivers: <Widget>[
      SalonServicesAccordion.sliver(categories: c, onBook: onBook),
    ],
  ),
};

void main() {
  group('book button (phase 699)', () {
    for (final MapEntry<String, _Build> form in _forms.entries) {
      testWidgets('${form.key}: onBook null → no button, the inert row', (
        tester,
      ) async {
        await tester.pumpApp(form.value(_kBookCategories, null));

        expect(_row('m-60'), findsOneWidget);
        expect(_anyBook(), findsNothing);
        expect(find.byType(CatalogueBookRow), findsNothing);
      });

      testWidgets('${form.key}: onBook set → name, hint, price, duration and '
          'a 48 dp button that books that service', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        try {
          final List<String> booked = <String>[];
          await tester.pumpApp(form.value(_kBookCategories, booked.add));
          final AppLocalizations l10n = AppLocalizations.of(
            tester.element(find.byType(CatalogueBookRow).first),
          );
          final String hint = l10n.serviceNameHintSuffix(
            NameWithHint.isolate(DurationMinutes.format(90)),
          );
          Finder inRow(Finder f) =>
              find.descendant(of: _row('m-90'), matching: f);

          expect(
            inRow(find.textContaining('Класичний масаж', findRichText: true)),
            findsOneWidget,
          );
          expect(
            inRow(find.textContaining(hint, findRichText: true)),
            findsOneWidget,
          );
          // i18n-finder-ok: fixture price string, not UI copy.
          expect(inRow(find.text('700 ₴')), findsOneWidget);
          // i18n-finder-ok: fixture duration string, not UI copy.
          expect(inRow(find.text('1 год 30 хв')), findsOneWidget);
          expect(tester.getSize(_book('m-90')), const Size(48, 48));
          expect(
            tester.getSemantics(_book('m-90')),
            isSemantics(
              isButton: true,
              hasTapAction: true,
              label: l10n.masterServiceBookSemantics(
                'Класичний масаж'
                '${l10n.serviceNameHintSuffix(DurationMinutes.format(90))}',
              ),
            ),
          );

          await tester.tap(_book('m-90'));
          await tester.pump();
          expect(booked, <String>['m-90']);

          // The row itself is inert.
          await tester.tapAt(
            tester.getTopLeft(_row('m-60')) + const Offset(20, 12),
          );
          await tester.pump();
          expect(booked, <String>['m-90']);
        } finally {
          handle.dispose();
        }
      });
    }

    for (final bool booking in <bool>[true, false]) {
      testWidgets('an open category sits in one layer, not repainted while it '
          'opens (onBook ${booking ? 'set' : 'null'})', (tester) async {
        await tester.pumpApp(
          _forms['box']!(_kBookCategories, booking ? (_) {} : null),
        );
        await tester.pumpAndSettle();
        await tester.tap(_header('Манікюр'));
        await tester.pump();

        final Finder boundary = find
            .ancestor(of: _row('n-1'), matching: find.byType(RepaintBoundary))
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
    }

    testWidgets('each category opens through the shared SizeRevealBody', (
      tester,
    ) async {
      await tester.pumpApp(_forms['box']!(_kBookCategories, null));
      await tester.pumpAndSettle();
      await tester.tap(_header('Манікюр'));
      await tester.pumpAndSettle();
      expect(
        find.ancestor(of: _row('n-1'), matching: find.byType(SizeRevealBody)),
        findsOneWidget,
      );
    });

    testWidgets('no overflow and nothing cut at 320 dp / 1.3 with a long name '
        'and a range price', (tester) async {
      const String longName =
          'Комплексний апаратний манікюр з укріпленням гелем та дизайном '
          'нігтів преміум класу';
      const String range = '12 000 – 18 500 ₴';
      await tester.pumpApp(
        _forms['box']!(const <SalonServiceCategoryEntry>[
          SalonServiceCategoryEntry(
            category: 'NAILS',
            displayName: 'Манікюр',
            count: 1,
            services: <SalonCatalogService>[
              SalonCatalogService(
                id: 'long',
                name: longName,
                durationLabel: '3 год 15 хв',
                priceDisplay: range,
              ),
            ],
          ),
        ], (_) {}),
        width: 320,
        textScaleFactor: 1.3,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final Text name = tester.widget<Text>(find.text(longName));
      expect(name.maxLines, isNull);
      expect(name.overflow, isNull);
      final Rect row = tester.getRect(_row('long'));
      for (final Finder f in <Finder>[
        find.text(longName),
        // i18n-finder-ok: fixture price string, not UI copy.
        find.text(range),
        // i18n-finder-ok: fixture duration string, not UI copy.
        find.text('3 год 15 хв'),
        _book('long'),
      ]) {
        final Rect r = tester.getRect(f);
        expect(r.left, greaterThanOrEqualTo(row.left));
        expect(r.right, lessThanOrEqualTo(row.right));
        expect(r.bottom, lessThanOrEqualTo(row.bottom));
      }
      for (final RenderParagraph p in tester.renderObjectList<RenderParagraph>(
        find.descendant(of: _row('long'), matching: find.byType(RichText)),
      )) {
        expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
      }
    });
  });

  // Phase 470 — copy hints over the salon's WHOLE catalogue (D1).
  group('copy hint (phase 470)', () {
    SalonCatalogService svc(String id, String name, int minutes) =>
        SalonCatalogService(
          id: id,
          name: name,
          durationLabel: DurationMinutes.format(minutes),
          durationMinutes: minutes,
          priceDisplay: '500 ₴',
        );

    final List<SalonServiceCategoryEntry> copies = <SalonServiceCategoryEntry>[
      SalonServiceCategoryEntry(
        category: 'MASSAGE',
        displayName: 'Масаж',
        count: 2,
        services: <SalonCatalogService>[
          svc('m-60', 'Класичний масаж', 60),
          svc('m-90', 'Класичний масаж', 90),
        ],
      ),
      SalonServiceCategoryEntry(
        category: 'NAILS',
        displayName: 'Манікюр',
        count: 1,
        services: <SalonCatalogService>[svc('n-1', 'Манікюр', 60)],
      ),
    ];

    String? rowHint(WidgetTester tester, String id) {
      final Finder f = find.descendant(
        of: find.byKey(Key('salon-service-row-$id')),
        matching: find.byKey(const Key('service-name-hint')),
      );
      return f.evaluate().isEmpty ? null : tester.widget<Text>(f).data;
    }

    testWidgets('both copies show a bidi-isolated duration hint', (
      tester,
    ) async {
      await tester.pumpApp(
        SingleChildScrollView(
          child: SalonServicesAccordion(categories: copies),
        ),
      );
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(SalonServicesAccordion)),
      );
      String suffix(int m) => l10n.serviceNameHintSuffix(
        NameWithHint.isolate(DurationMinutes.format(m)),
      );
      expect(rowHint(tester, 'm-60'), suffix(60));
      expect(rowHint(tester, 'm-90'), suffix(90));
      expect(find.byKey(const Key('service-name-hint')), findsNWidgets(2));
    });

    testWidgets('the row is announced exactly once — its label already '
        'carries name, duration (= the hint) and price', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      try {
        await tester.pumpApp(
          SingleChildScrollView(
            child: SalonServicesAccordion(categories: copies),
          ),
        );
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(SalonServicesAccordion)),
        );
        final String hintText = l10n.serviceNameHintSuffix(
          NameWithHint.isolate(DurationMinutes.format(60)),
        );
        final String label = tester
            .getSemantics(find.byKey(const Key('salon-service-row-m-60')))
            .label;
        expect(label, contains(DurationMinutes.format(60)));
        expect(label, isNot(contains(hintText)));
        expect(label, isNot(contains('\u2068')), reason: 'no isolated hint');
        // Announced exactly ONCE: the node's label is the row label alone — no
        // name/duration/price child Text labels merged in after it.
        final String rowLabel =
            'Класичний масаж, ${DurationMinutes.format(60)}, 500 ₴';
        expect(label, rowLabel);
        expect(find.bySemanticsLabel(rowLabel), findsOneWidget);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('a catalogue without copies renders no hint', (tester) async {
      await tester.pumpApp(
        const SalonServicesAccordion(categories: _kCategories),
      );
      expect(find.byKey(const Key('service-name-hint')), findsNothing);
    });

    test('salonCatalogNameHints: a row with unknown duration gets no hint '
        '(never a false «0 хв»), its copy still does', () {
      final Map<String, String> hints = salonCatalogNameHints(
        <SalonServiceCategoryEntry>[
          SalonServiceCategoryEntry(
            category: 'A',
            displayName: 'A',
            count: 2,
            services: <SalonCatalogService>[
              svc('known', 'Стрижка', 45),
              const SalonCatalogService(
                id: 'legacy',
                name: 'Стрижка',
                durationLabel: '',
                priceDisplay: '500 ₴',
              ),
            ],
          ),
        ],
      );
      expect(hints, <String, String>{'known': DurationMinutes.format(45)});
      expect(hints.values, isNot(contains(DurationMinutes.format(0))));
    });

    test('salonCatalogNameHints groups across categories', () {
      final Map<String, String> hints = salonCatalogNameHints(
        <SalonServiceCategoryEntry>[
          SalonServiceCategoryEntry(
            category: 'A',
            displayName: 'A',
            count: 1,
            services: <SalonCatalogService>[svc('a', 'Стрижка', 45)],
          ),
          SalonServiceCategoryEntry(
            category: 'B',
            displayName: 'B',
            count: 1,
            services: <SalonCatalogService>[svc('b', ' стрижка ', 60)],
          ),
        ],
      );
      expect(hints, <String, String>{
        'a': DurationMinutes.format(45),
        'b': DurationMinutes.format(60),
      });
    });
  });

  testWidgets(
    'price text renders at the compact metadata scale, not bodyStrong()',
    (tester) async {
      await tester.pumpApp(
        const SalonServicesAccordion(categories: _kCategories),
      );
      await tester.pumpAndSettle();

      // i18n-finder-ok: fixture price string, not UI copy
      final priceFinder = find.text('500 ₴');
      expect(priceFinder, findsOneWidget);

      final Text priceText = tester.widget<Text>(priceFinder);
      final double? resolvedFontSize = priceText.style?.fontSize;

      expect(
        resolvedFontSize,
        isNotNull,
        reason: 'price Text must have an explicit style with a fontSize',
      );
      expect(
        resolvedFontSize! <= 13,
        isTrue,
        reason:
            'price text must use the compact metadata scale (12.5 sp, '
            'matching services_list_screen._MetaItem._valueStyle) — '
            'not VelvetText.bodyStrong() (15 sp), which visibly overpowers '
            'the 12 sp duration label beside it. Resolved size was '
            '$resolvedFontSize.',
      );

      // Guard the other two axes of the same regression: `bodyStrong()` is
      // not just larger, it is also a lighter weight (w700) in the plain
      // espresso text color (`BrandColors.text`) rather than the camel
      // "price emphasis" color (`BrandColors.accentDeep`) w/ w800 used by
      // the compact metadata/pill scale everywhere else in this codebase.
      // A test that only pinned `fontSize` would miss a regression that
      // reverted the base style while incidentally keeping the size <= 13.
      expect(
        priceText.style?.fontWeight,
        FontWeight.w800,
        reason:
            'price text must keep the pill/metadata emphasis weight (w800), '
            'not bodyStrong()\'s w700.',
      );
      expect(
        priceText.style?.color,
        BrandColors.accentDeep,
        reason:
            'price text must use the camel price-emphasis color '
            '(BrandColors.accentDeep), not bodyStrong()\'s plain espresso '
            'text color (BrandColors.text).',
      );
    },
  );

  testWidgets(
    'name text renders at the reference cardTitle scale (1.15 line-height), '
    'not bodyStrong() (1.5 line-height)',
    (tester) async {
      await tester.pumpApp(
        const SalonServicesAccordion(categories: _kCategories),
      );
      await tester.pumpAndSettle();

      // Service name below is local fixture data (_kCategories, this file).
      // i18n-finder-ok: service name is fixture data, not translated UI copy.
      final nameFinder = find.text('Класичний манікюр');
      expect(nameFinder, findsOneWidget);

      final Text nameText = tester.widget<Text>(nameFinder);
      final TextStyle? resolvedStyle = nameText.style;

      expect(
        resolvedStyle,
        isNotNull,
        reason: 'service name Text must have an explicit style',
      );
      expect(
        resolvedStyle!.fontSize,
        12,
        reason:
            'service name must stay at the reduced 12 sp, matching the '
            'reference screen\'s _ServiceInfo._nameStyle (services_list_screen.dart).',
      );

      // The point size alone (15 sp) coincidentally matches bodyStrong()'s
      // 15 sp, so fontSize cannot catch this regression on its own — the
      // actual bug is the 30% looser line-height (1.5 vs 1.15) plus the
      // wrong font family (Nunito vs Comfortaa), which visibly bulks up
      // each row even though the size "matches".
      expect(
        resolvedStyle.height,
        1.15,
        reason:
            'service name must use the reference screen\'s tight 1.15 '
            'line-height, not VelvetText.bodyStrong()\'s 1.5 — the looser '
            'line-height is what makes each row render visibly taller even '
            'though the fontSize alone matches.',
      );

      // Guard against the regression reappearing under a different guise:
      // the resolved style must not equal bodyStrong()'s resolved style.
      final TextStyle bodyStrongStyle = VelvetText.bodyStrong();
      expect(
        resolvedStyle,
        isNot(equals(bodyStrongStyle)),
        reason:
            'service name style must not match VelvetText.bodyStrong() — '
            'that is the pre-fix regression style (Nunito 15 sp / 1.5 '
            'line-height).',
      );
    },
  );

  // Regression: the duration label (`_durationStyle`) was re-styled to match
  // the reference screen's compact metadata scale
  // (`services_list_screen._MetaItem._valueStyle`,
  // `VelvetText.pill().copyWith(fontSize: 12.5)`, `BrandColors.accentDeep`,
  // w800) instead of a muted `feedback()` label — mirroring the price/name
  // fixes above, which this file already pinned but the duration label was
  // "missed" per the source doc comment. Pins all three axes (size/weight/
  // color) plus the icon's size/color so none can silently drift back.
  testWidgets('duration text renders at the compact pill scale (11sp/w800/'
      'accentDeep), not a muted feedback() label', (tester) async {
    await tester.pumpApp(
      const SalonServicesAccordion(categories: _kCategories),
    );
    await tester.pumpAndSettle();

    // i18n-finder-ok: fixture duration string, not UI copy
    final durationFinder = find.text('1 год');
    expect(durationFinder, findsOneWidget);

    final Text durationText = tester.widget<Text>(durationFinder);
    final TextStyle? resolvedStyle = durationText.style;

    expect(
      resolvedStyle,
      isNotNull,
      reason: 'duration Text must have an explicit style',
    );
    expect(
      resolvedStyle!.fontSize,
      11,
      reason:
          'duration must use the compact pill/metadata scale (11 sp), '
          'matching services_list_screen._MetaItem._valueStyle.',
    );
    expect(
      resolvedStyle.fontWeight,
      FontWeight.w800,
      reason:
          'duration must use the pill scale\'s bold weight (w800), not '
          'a muted feedback() label\'s w700.',
    );
    expect(
      resolvedStyle.color,
      BrandColors.accentDeep,
      reason:
          'duration must use the camel pill color '
          '(BrandColors.accentDeep), not a muted/secondary feedback() '
          'color.',
    );

    final Icon durationIcon = tester.widget<Icon>(
      find.byIcon(Icons.schedule_outlined),
    );
    expect(
      durationIcon.size,
      13,
      reason:
          'duration icon must match the reference _MetaItem icon size '
          '(13), not a larger default.',
    );
    expect(
      durationIcon.color,
      BrandColors.accent,
      reason: 'duration icon must use the accent (not accentDeep) tone.',
    );
  });

  // Regression guard for the `Flexible(maxLines: 1, overflow: ellipsis)`
  // wrapper this fix introduced around the duration label: before the wrap,
  // a long duration string (a service with a note baked into its duration
  // label) could push the row past its available width. Pumped at a narrow
  // 320dp width — well below typical-phone — with a deliberately long
  // duration label to stress the wrap.
  testWidgets('a long duration label ellipsizes inside its Flexible instead of '
      'overflowing the row', (tester) async {
    const String longDuration =
        '2 год 45 хв (попередній запис за 3 дні до візиту)';
    const longDurationCategories = <SalonServiceCategoryEntry>[
      SalonServiceCategoryEntry(
        category: 'Манікюр',
        displayName: 'Манікюр',
        count: 1,
        services: <SalonCatalogService>[
          SalonCatalogService(
            id: 'svc-long',
            name: 'Класичний манікюр',
            durationLabel: longDuration,
            priceDisplay: '500 ₴',
          ),
        ],
      ),
    ];

    await tester.pumpApp(
      const SalonServicesAccordion(categories: longDurationCategories),
      width: 320,
    );
    await tester.pumpAndSettle();

    expect(
      tester.takeException(),
      isNull,
      reason:
          'a pathologically long duration label must not overflow the '
          'row — it must be constrained by the Flexible + ellipsis '
          'wrapper introduced alongside the compact pill restyle.',
    );

    final durationFinder = find.text(longDuration);
    expect(durationFinder, findsOneWidget);
    final Text durationText = tester.widget<Text>(durationFinder);
    expect(
      durationText.maxLines,
      1,
      reason: 'duration must stay single-line even when very long',
    );
    expect(
      durationText.overflow,
      TextOverflow.ellipsis,
      reason: 'duration must ellipsize rather than wrap or overflow',
    );
  });

  // Phase 13.6 fix regression guard — the actual user-facing bug: the
  // category header must render `SalonServiceCategoryEntry.displayName`
  // ("Апаратна косметологія"), never the raw platform-category slug
  // ("HARDWARE_COSMETOLOGY") the entity also carries in `.category`. This is
  // the only test in the suite that uses distinct category/displayName
  // values, so it is the only one that can actually catch a regression back
  // to rendering `cat.category`.
  testWidgets(
    'category header renders displayName, not the raw category slug',
    (tester) async {
      await tester.pumpApp(
        const SalonServicesAccordion(categories: _kDistinctLabelCategories),
      );
      await tester.pumpAndSettle();

      // The header's Key is built from the label the widget renders
      // (`Key('salon-service-category-$label')` in
      // `_SalonCategoryHeader`) — keying on the resolved displayName proves
      // the widget was actually constructed with `label: cat.displayName`.
      final headerKeyFinder = find.byKey(
        const Key('salon-service-category-Апаратна косметологія'),
      );
      expect(
        headerKeyFinder,
        findsOneWidget,
        reason:
            'the header GestureDetector key is derived from the label it '
            'was built with — finding it by the displayName-based key '
            'proves the widget received cat.displayName, not cat.category.',
      );

      // Belt-and-braces: assert the rendered Text directly too, so the
      // guard does not depend solely on the Key derivation staying wired up
      // to `label`.
      // displayName below is local fixture data (_kDistinctLabelCategories,
      // this test file) — asserting the resolved literal is the point of
      // this regression guard, not translated UI copy.
      final displayNameFinder = find.descendant(
        of: headerKeyFinder,
        // i18n-finder-ok: displayName is fixture data, not translated UI copy.
        matching: find.text('Апаратна косметологія'),
      );
      expect(
        displayNameFinder,
        findsOneWidget,
        reason:
            'the header must render the resolved Ukrainian displayName '
            'text.',
      );

      // The actual regression guard: the raw slug must be absent from the
      // header entirely. A regression that swapped `cat.displayName` back
      // to `cat.category` would make this assertion fail.
      final rawSlugFinder = find.descendant(
        of: headerKeyFinder,
        matching: find.text('HARDWARE_COSMETOLOGY'),
      );
      expect(
        rawSlugFinder,
        findsNothing,
        reason:
            'the raw platform-category slug must never be rendered in the '
            'header — this is the exact pre-fix bug (accordion showing '
            '"HARDWARE_COSMETOLOGY" instead of "Апаратна косметологія").',
      );
    },
  );

  // mobile-qa (2026-09-14). Without `onBook` the accordion renders
  // `_SalonServiceRow`, which is the entire salon-management «Послуги» tab.
  // That row once carried NO key, so an owner's own service rows were
  // unreachable by `find.byKey` in every tier. The key exists only so tests
  // can find the row, which is exactly the kind of line that gets deleted as
  // "unused". This pins it.
  testWidgets(
    'the inert row (onBook == null) carries salon-service-row-<id>, the key '
    'the booking row also uses',
    (tester) async {
      await tester.pumpApp(
        const SalonServicesAccordion(categories: _kCategories),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('salon-service-row-svc-1')),
        findsOneWidget,
        reason:
            'a read-only row (onBook == null) must still be findable by '
            'key — without it the ONLY handle on a salon-management service '
            'row is its localised name, which M2 bans',
      );
      // Not a tappable row: the management arm has nothing to tap.
      expect(
        tester
            .widgetList(
              find.descendant(
                of: find.byKey(const Key('salon-service-row-svc-1')),
                matching: find.byWidgetPredicate(
                  (Widget w) => w is GestureDetector && w.onTap != null,
                ),
              ),
            )
            .isEmpty,
        isTrue,
        reason: 'the read-only arm must remain non-interactive',
      );
    },
  );
}
