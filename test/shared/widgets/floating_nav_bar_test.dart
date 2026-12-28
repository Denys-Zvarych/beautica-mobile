// Phase 752 — the shared floating bar behind all three role bars: geometry
// across widths, text scales and system insets; hit testing around the pill;
// selection look; badge and dot on a selected tile; reduced motion; semantics.

import 'dart:math' as math;

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/count_badge.dart';
import 'package:beautica_mobile/shared/widgets/floating_nav_bar/floating_nav_bar.dart';
import 'package:beautica_mobile/shared/widgets/floating_nav_bar/nav_tile.dart';
import 'package:beautica_mobile/shared/widgets/floating_nav_bar/search_disc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const List<String> _labels = <String>[
  'Головна',
  'Улюблені',
  'Пошук',
  'Записи',
  'BEAUTY PASSPORT',
];

const Key _disc = Key('disc');
Key _tile(int i) => Key('tile-$i');

Widget _bar({
  int current = 0,
  bool hasDisc = false,
  List<FloatingNavItem>? items,
  ValueChanged<int>? onTap,
  bool growOnMount = false,
}) => FloatingNavBar(
  items:
      items ??
      <FloatingNavItem>[
        for (final String l in _labels)
          FloatingNavItem(label: l, icon: Icons.circle_outlined),
      ],
  currentIndex: current,
  discIndex: hasDisc ? 2 : null,
  discKey: _disc,
  tileKeyFor: _tile,
  growOnMount: growOnMount,
  tapFor: (int i) =>
      () => onTap?.call(i),
);

Future<void> _pump(
  WidgetTester tester,
  Widget bar, {
  double width = 360,
  double textScale = 1,
  double inset = 0,
  bool reducedMotion = false,
  VoidCallback? onPageTap,
  bool settle = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  tester.view.padding = FakeViewPadding(bottom: inset);
  tester.view.viewPadding = FakeViewPadding(bottom: inset);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('uk'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reducedMotion,
        ),
        child: child!,
      ),
      home: Scaffold(
        extendBody: true,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPageTap,
          child: const SizedBox.expand(),
        ),
        bottomNavigationBar: bar,
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

/// The pill is the bar's only ClipRRect.
Rect _pill(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.byType(FloatingNavBar),
    matching: find.byType(ClipRRect),
  ),
);

double _labelScale(WidgetTester tester) => tester
    .renderObject<RenderParagraph>(find.text(_labels.first))
    .textScaler
    .scale(1);

void main() {
  for (final double width in <double>[320, 360, 412]) {
    for (final double scale in <double>[1.0, 1.3]) {
      for (final double inset in <double>[0, 24, 48]) {
        testWidgets('geometry at $width dp, text $scale, inset $inset', (
          tester,
        ) async {
          await _pump(
            tester,
            _bar(hasDisc: true),
            width: width,
            textScale: scale,
            inset: inset,
          );
          expect(tester.takeException(), isNull);

          final Rect pill = _pill(tester);
          final double side = width < 360 ? 16 : 32;
          expect(pill.left, side);
          expect(pill.right, width - side);
          expect(pill.bottom, 800 - math.max(16, inset + 8));
          expect(pill.height, inInclusiveRange(68, 75));
          for (final int i in <int>[0, 1, 3, 4]) {
            final Size tile = tester.getSize(find.byKey(_tile(i)));
            expect(tile.width, greaterThanOrEqualTo(48));
            expect(tile.height, greaterThanOrEqualTo(48));
          }
          expect(tester.getSize(find.byKey(_disc)), const Size(52, 52));
          expect(
            tester.getRect(find.byKey(_disc)).top,
            pill.top - SearchDisc.size / 2,
          );
        });
      }
    }
  }

  testWidgets('labels at 320 dp are not smaller than at 360 dp', (
    tester,
  ) async {
    await _pump(tester, _bar(hasDisc: true), width: 360, textScale: 1.3);
    final double at360 = _labelScale(tester);
    await _pump(tester, _bar(hasDisc: true), width: 320, textScale: 1.3);
    expect(_labelScale(tester), greaterThanOrEqualTo(at360));
  });

  testWidgets('taps around the pill reach the page, taps inside do not', (
    tester,
  ) async {
    int page = 0;
    final List<int> tabs = <int>[];
    await _pump(
      tester,
      _bar(onTap: tabs.add),
      width: 400,
      inset: 24,
      onPageTap: () => page++,
    );
    final Rect pill = _pill(tester);

    final List<Offset> outside = <Offset>[
      pill.topLeft + const Offset(2, 2), // cut corners
      pill.topRight + const Offset(-2, 2),
      pill.bottomLeft + const Offset(2, -2),
      pill.bottomRight + const Offset(-2, -2),
      Offset(8, pill.center.dy), // side margins
      Offset(392, pill.center.dy),
      Offset(200, pill.bottom + 4), // below
      const Offset(200, 790), // system strip
    ];
    for (final Offset p in outside) {
      final int before = page;
      await tester.tapAt(p);
      await tester.pump();
      expect(page, before + 1, reason: 'the page must take the tap at $p');
    }

    page = 0;
    await tester.tapAt(Offset(pill.left + 3, pill.center.dy)); // inner padding
    await tester.pumpAndSettle();
    expect(page, 0);
    expect(tabs, isEmpty);

    await tester.tap(find.byKey(_tile(3)));
    await tester.pumpAndSettle();
    expect(tabs, <int>[3]);
  });

  testWidgets('only the selected tab carries the mocha capsule, at full size', (
    tester,
  ) async {
    await _pump(tester, _bar(current: 1, growOnMount: true));

    final Finder capsule = find.descendant(
      of: find.byType(NavTile),
      matching: find.byWidgetPredicate(
        (Widget w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).gradient ==
                VelvetGradients.accentDiscFace,
      ),
    );
    expect(capsule, findsOneWidget);
    expect(
      find.descendant(of: find.byKey(_tile(1)), matching: capsule),
      findsOneWidget,
    );
    expect(tester.getSize(capsule), const Size(48, 32));
    final Opacity opacity = tester.widget<Opacity>(
      find.ancestor(of: capsule, matching: find.byType(Opacity)).first,
    );
    expect(opacity.opacity, 1);
  });

  testWidgets('switching tabs never moves a tile or the pill', (tester) async {
    await _pump(tester, _bar());
    final List<Rect> before = <Rect>[
      _pill(tester),
      for (int i = 0; i < 5; i++) tester.getRect(find.byKey(_tile(i))),
    ];
    await _pump(tester, _bar(current: 4), settle: false);
    for (int f = 0; f < 16; f++) {
      // fixed-wait-ok: samples one animation frame
      await tester.pump(const Duration(milliseconds: 16));
      expect(<Rect>[
        _pill(tester),
        for (int i = 0; i < 5; i++) tester.getRect(find.byKey(_tile(i))),
      ], before);
    }
  });

  testWidgets('a 99+ badge and the setup dot on the selected tile', (
    tester,
  ) async {
    const Key badge = Key('badge');
    const Key dot = Key('dot');
    final List<FloatingNavItem> items = <FloatingNavItem>[
      const FloatingNavItem(
        label: 'Записи',
        icon: Icons.event_note_outlined,
        activeIcon: Icons.event_note_outlined,
        badgeCount: 120,
        badgeKey: badge,
      ),
      const FloatingNavItem(
        label: 'Графік',
        icon: Icons.calendar_month_outlined,
        setupDotKey: dot,
      ),
    ];

    await _pump(tester, _bar(items: items));
    expect(find.text('99+'), findsOneWidget);
    final Rect icon = tester.getRect(find.byIcon(Icons.event_note_outlined));
    final Rect pill = tester.getRect(find.byKey(badge));
    expect(pill.left, greaterThanOrEqualTo(icon.left + 11 - 0.01));
    expect(tester.widget<CountBadge>(_dotBadge(dot)).color, isNull);

    await _pump(tester, _bar(items: items, current: 1));
    expect(tester.widget<CountBadge>(_dotBadge(dot)).color, BrandColors.accent);
  });

  testWidgets('reduced motion: the capsule appears at once', (tester) async {
    await _pump(
      tester,
      _bar(growOnMount: true),
      reducedMotion: true,
      settle: false,
    );
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('semantics: one node per tile with label, selected, button', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _pump(tester, _bar(current: 1));
    expect(
      tester.getSemantics(find.byKey(_tile(1))),
      matchesSemantics(
        label: 'Улюблені',
        isSelected: true,
        hasSelectedState: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('the «Пошук» caption shows only while search is selected', (
    tester,
  ) async {
    await _pump(tester, _bar(hasDisc: true));
    expect(find.text(_labels[2]), findsNothing);
    await _pump(tester, _bar(hasDisc: true, current: 2));
    expect(find.text(_labels[2]), findsOneWidget);
  });
}

Finder _dotBadge(Key dot) =>
    find.ancestor(of: find.byKey(dot), matching: find.byType(CountBadge));
