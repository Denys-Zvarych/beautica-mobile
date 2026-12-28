// Phase 752 — the three bottom bars keep their pre-752 look; only the selected
// tab changed (the «Капсула») and the pill gained its lit edge. Covered here:
// selecting moves nothing, the capsule takes no layout, taps around the pill
// reach the page behind, and the capsule's motion.

import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/shell/presentation/widgets/client_bottom_nav.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/nav_selection_capsule.dart';
import 'package:beautica_mobile/shared/widgets/salon_bottom_nav.dart';
import 'package:beautica_mobile/shared/widgets/velvet_bottom_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const Key _page = Key('page');
final Finder _capsule = find.byKey(NavSelectionCapsule.capsuleKey);
final Finder _pill = find.byWidgetPredicate(
  (Widget w) => w is CustomPaint && w.painter is NavRimPainter,
);

typedef _Bar = Widget Function(int selected);

/// Client index 2 is the search disc; the others share the tile layout.
final Map<String, (_Bar, String, int, int)> _bars =
    <String, (_Bar, String, int, int)>{
      'client': (
        (int i) => ClientBottomNav(
          activeIndex: i,
          onTap: (_) {},
          homeLabel: 'Головна',
          favoritesLabel: 'Улюблені',
          searchLabel: 'Пошук',
          bookingsLabel: 'Записи',
        ),
        'client-nav-tile-',
        0,
        3,
      ),
      'salon': (
        (int i) => Builder(
          builder: (BuildContext context) => SalonBottomNav(
            currentIndex: i,
            onSelect: (_) {},
            items: SalonBottomNav.ownerAdminItems(AppLocalizations.of(context)),
          ),
        ),
        'salon-nav-tile-',
        0,
        1,
      ),
      'master': (
        (int i) => VelvetBottomNavBar(activeIndex: i),
        'master-nav-tile-',
        0,
        1,
      ),
    };

Future<void> _pump(
  WidgetTester tester,
  Widget bar, {
  VoidCallback? onPageTap,
  bool reducedMotion = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: const Locale('uk'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reducedMotion),
          child: child!,
        ),
        home: Scaffold(
          extendBody: true,
          body: GestureDetector(
            key: _page,
            behavior: HitTestBehavior.opaque,
            onTap: onPageTap,
            child: const SizedBox.expand(),
          ),
          bottomNavigationBar: bar,
        ),
      ),
    ),
  );
}

Rect _icon(WidgetTester tester, Key tile) => tester.getRect(
  find.descendant(
    of: find.byKey(tile),
    matching: find.byWidgetPredicate((Widget w) => w is Icon || w is AppIcon),
  ),
);

Rect _label(WidgetTester tester, Key tile) => tester.getRect(
  find.descendant(of: find.byKey(tile), matching: find.byType(Text)).last,
);

void main() {
  for (final MapEntry<String, (_Bar, String, int, int)> entry
      in _bars.entries) {
    final (_Bar bar, String prefix, int a, int b) = entry.value;

    group(entry.key, () {
      testWidgets('selecting a tab moves no icon and no label', (tester) async {
        final Key tile = Key('$prefix$b');
        await _pump(tester, bar(a));
        await tester.pumpAndSettle();
        final Rect icon = _icon(tester, tile);
        final Rect label = _label(tester, tile);
        final Rect pill = tester.getRect(_pill);

        await _pump(tester, bar(b));
        await tester.pumpAndSettle();

        expect(_icon(tester, tile), icon);
        expect(_label(tester, tile).top, label.top);
        expect(_label(tester, tile).center.dx, label.center.dx);
        expect(tester.getRect(_pill), pill);
      });

      testWidgets('one capsule, behind the selected icon only', (tester) async {
        await _pump(tester, bar(b));
        await tester.pumpAndSettle();

        expect(_capsule, findsOneWidget);
        final Rect capsule = tester.getRect(_capsule);
        final Rect icon = _icon(tester, Key('$prefix$b'));
        expect(capsule.center, icon.center);
        expect(capsule.size, const Size(48, 28));
        expect(tester.getRect(_pill).contains(capsule.topLeft), isTrue);
      });

      testWidgets('taps beside and below the pill reach the page, taps inside '
          'it do not', (tester) async {
        int taps = 0;
        await _pump(tester, bar(a), onPageTap: () => taps++);
        await tester.pumpAndSettle();
        final Rect pill = tester.getRect(_pill);
        final Size screen =
            tester.view.physicalSize / tester.view.devicePixelRatio;

        for (final Offset outside in <Offset>[
          Offset(pill.left / 2, pill.center.dy),
          Offset(pill.center.dx, screen.height - 4),
          pill.topLeft + const Offset(2, 2),
          pill.topRight + const Offset(-2, 2),
        ]) {
          final int before = taps;
          await tester.tapAt(outside);
          expect(taps, before + 1, reason: '$outside');
        }
        final int before = taps;
        await tester.tapAt(Offset(pill.left + 4, pill.center.dy));
        expect(taps, before, reason: 'the pill absorbs its own taps');
      });
    });
  }

  testWidgets('the selected icon is cream and its label dark and heavy', (
    tester,
  ) async {
    await _pump(tester, const VelvetBottomNavBar(activeIndex: 1));
    await tester.pumpAndSettle();

    Icon icon(int i) => tester.widget<Icon>(
      find.descendant(
        of: find.byKey(Key('master-nav-tile-$i')),
        matching: find.byType(Icon),
      ),
    );
    TextStyle label(int i) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(Key('master-nav-tile-$i')),
            matching: find.byType(Text),
          ),
        )
        .style!;

    expect(icon(1).color, BrandColors.white);
    expect(icon(0).color, BrandColors.muted);
    expect(label(1).color, BrandColors.text);
    expect(label(1).fontWeight, FontWeight.w800);
    expect(label(1).fontSize, label(0).fontSize);
  });

  testWidgets('the search disc takes no capsule when search is selected', (
    tester,
  ) async {
    await _pump(tester, _bars['client']!.$1(2));
    await tester.pumpAndSettle();
    expect(_capsule, findsNothing);
  });

  const Key fill = Key('client-nav-search-fill');
  final Finder disc = find.byKey(const Key('client-nav-search-center'));
  Color? glyph(WidgetTester tester) => tester
      .widget<AppIcon>(
        find.descendant(of: disc, matching: find.byType(AppIcon)),
      )
      .color;

  for (final int tab in <int>[0, 1, 3, 4]) {
    testWidgets('tab $tab open: the search disc is unfilled, its icon dark', (
      tester,
    ) async {
      await _pump(tester, _bars['client']!.$1(tab));
      await tester.pumpAndSettle();

      expect(find.byKey(fill), findsNothing);
      expect(glyph(tester), BrandColors.accentDeep);
    });
  }

  testWidgets('search open: the disc is filled from its first frame, icon '
      'cream', (tester) async {
    await _pump(tester, _bars['client']!.$1(2));

    final Finder opacity = find.descendant(
      of: find.byKey(fill),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    expect(glyph(tester), BrandColors.white);
    expect(tester.getRect(find.byKey(fill)), tester.getRect(disc));
  });

  testWidgets('opening search fills the disc over time, without moving it; '
      'reduced motion fills it at once', (tester) async {
    for (final bool reduced in <bool>[false, true]) {
      await _pump(tester, _bars['client']!.$1(0), reducedMotion: reduced);
      await tester.pumpAndSettle();
      final Rect rest = tester.getRect(disc);

      await _pump(tester, _bars['client']!.$1(2), reducedMotion: reduced);
      // fixed-wait-ok: samples the middle of the 220 ms fill
      await tester.pump(const Duration(milliseconds: 60));
      final double opacity = tester
          .widget<Opacity>(
            find.descendant(
              of: find.byKey(fill),
              matching: find.byType(Opacity),
            ),
          )
          .opacity;
      expect(opacity == 1, reduced, reason: 'reduced=$reduced: $opacity');
      expect(tester.getRect(disc), rest);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the master capsule grows in when its bar mounts', (
    tester,
  ) async {
    await _pump(tester, const VelvetBottomNavBar(activeIndex: 0));
    await tester.pump();
    // fixed-wait-ok: samples the middle of the 220 ms arrival
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(_capsule, findsOneWidget);
  });

  testWidgets('reduced motion: the capsule is there at once', (tester) async {
    await _pump(
      tester,
      const VelvetBottomNavBar(activeIndex: 0),
      reducedMotion: true,
    );
    // A zero duration still lands on the frame after the mounting one.
    await tester.pump();

    final Opacity opacity = tester.widget<Opacity>(
      find.descendant(of: _capsule, matching: find.byType(Opacity)),
    );
    expect(opacity.opacity, 1);
  });
}
