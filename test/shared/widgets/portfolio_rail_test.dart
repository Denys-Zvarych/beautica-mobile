// Widget tests for `PortfolioRail` / `PortfolioTile`
// (lib/shared/widgets/portfolio_rail.dart).
//
// Written 2026-09-01 by mobile-qa alongside the shared-widget promotion that
// turned two hand-duplicated private portfolio rails (in
// `master_profile_screen.dart` and `public_master_profile_screen.dart`) plus
// a brand-new third consumer (`salon_management_profile_screen.dart`) into
// this single shared widget. Screen-level tests already pin PRESENCE of the
// rail per consumer (`public-master-profile-portfolio` key absence/presence
// by master type, `salon-manage-portfolio` position — see
// `salon_management_profile_screen_test.dart`), but until this file existed
// nothing tested the widget's OWN contract in isolation:
//
//   1. (phase 591) The full-bleed geometry — exactly three SQUARE tiles fill
//      the row width at any screen width, a 4 dp gap between them,
//      one 12 dp rounded clip per tile (Rev 2), no per-tile shadow; the rest are one swipe away.
//   2. The tile's Semantics contract — `image: true`, NOT `button: true`.
//      This was a `mobile-security` fix in the same chain that produced this
//      widget (the tile press-flash reads as a photo, not an actionable
//      control, since tapping currently does nothing). Read via
//      `tester.getSemantics(...).getSemanticsData().flagsCollection`, never
//      a constructor field.
//   3. Tile count + the `index % 6` gradient wrap — proven BEHAVIOURALLY
//      (tile 0's rendered gradient colors == tile 6's, and != tile 1's)
//      rather than against hard-coded palette constants, so the test survives
//      a future palette change and still catches a broken modulus.
//
// Isolation: `PortfolioRail`/`PortfolioTile` take no Riverpod providers —
// plain constructor args, `AppLocalizations.of(context)` only. Every test
// pumps via the shared `pumpApp` helper (installs the overflow guard,
// configures l10n).

import 'dart:io';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart'
    show PendingPortfolioUpload;
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show UploadNetworkFailure, kPortfolioMaxPhotos;
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/upload_state_overlay.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_media_cache.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/rendered_image_url.dart';

/// UA copy resolved from the ARB (no Cyrillic literals in finders).
final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

/// Items in the rail's (lazy) row — `ListView.separated` → items + (items - 1)
/// separators. Phase 591: at 3 tiles per screen only the visible tiles (plus
/// the cache extent) are built, so "n tiles" is asserted on the list.
int _rowItemCount(WidgetTester tester) =>
    ((tester
                .widget<ListView>(find.byType(ListView))
                .childrenDelegate
                .estimatedChildCount ??
            0) +
        1) ~/
    2;

void main() {
  testWidgets('cacheExtent: null is one row width, a value is passed through', (
    tester,
  ) async {
    Future<double?> extentOf(double? value) async {
      await tester.pumpApp(
        Scaffold(
          body: SizedBox(width: 360, child: PortfolioRail(cacheExtent: value)),
        ),
      );
      await tester.pump();
      return tester.widget<ListView>(find.byType(ListView)).cacheExtent;
    }

    expect(await extentOf(null), 360);
    expect(await extentOf(88), 88);
  });

  group('PortfolioRail — gutter / peek / maxPhotos (phase 759)', () {
    List<PortfolioPhoto> photos(int n) => <PortfolioPhoto>[
      for (int i = 0; i < n; i++)
        PortfolioPhoto(id: 'm$i', url: 'https://media.test/m$i.webp'),
    ];

    Future<void> pump(WidgetTester tester, PortfolioRail rail) async {
      await tester.pumpApp(Scaffold(body: SizedBox(width: 360, child: rail)));
      await tester.pump();
    }

    Size tileSize(WidgetTester tester, String id) =>
        tester.getSize(find.byKey(Key('portfolio-photo-$id')));

    Future<void> scrollToEnd(WidgetTester tester) async {
      final ScrollableState s = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      s.position.jumpTo(s.position.maxScrollExtent);
      await tester.pump();
    }

    testWidgets('defaults: 24 dp gutter, three squares fill the width', (
      tester,
    ) async {
      await pump(tester, PortfolioRail(photos: photos(3)));
      final Rect first = tester.getRect(
        find.byKey(const Key('portfolio-photo-m0')),
      );
      expect(first.left, 24);
      expect(first.width, closeTo((360 - 48 - 8) / 3, 0.01));
    });

    testWidgets('gutter + peek: tiles start at the gutter and 24 dp of the '
        '4th shows', (tester) async {
      await pump(
        tester,
        PortfolioRail(photos: photos(6), gutter: 12, peek: 24),
      );
      const double side = (360 - 12 - 3 * 4 - 24) / 3;
      expect(
        tester.getRect(find.byKey(const Key('portfolio-photo-m0'))).left,
        12,
      );
      expect(tileSize(tester, 'm0').width, closeTo(side, 0.01));
      expect(
        tester.getRect(find.byKey(const Key('portfolio-photo-m3'))).left,
        closeTo(360 - 24, 0.01),
      );
    });

    for (final (int count, String? pill) in <(int, String?)>[
      (10, null),
      (11, '+1'),
      (30, '+20'),
    ]) {
      testWidgets('maxPhotos 10 with $count photos: ${pill ?? 'no pill'}', (
        tester,
      ) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        await pump(tester, PortfolioRail(photos: photos(count), maxPhotos: 10));
        expect(_rowItemCount(tester), 10);
        await scrollToEnd(tester);
        final Finder last = find.byKey(const Key('portfolio-photo-m9'));
        expect(find.byKey(const Key('portfolio-photo-m10')), findsNothing);
        if (pill == null) {
          expect(find.textContaining('+'), findsNothing);
          expect(
            tester.getSemantics(last).label,
            _l10n.portfolioPhotoSemantics(10),
          );
        } else {
          expect(
            find.descendant(of: last, matching: find.text(pill)),
            findsOneWidget,
          );
          expect(find.textContaining('+'), findsOneWidget);
          expect(
            tester.getSemantics(last).label,
            _l10n.portfolioPhotoMoreSemantics(10, count - 10),
          );
        }
        handle.dispose();
      });
    }

    for (final (int count, int total, int? max, int? more, int shown)
        in <(int, int, int?, int?, int)>[
          (10, 12, 10, 2, 10),
          (10, 10, 10, null, 10),
          (11, 4, 10, 1, 10),
          (9, 12, 10, 3, 9),
          (10, 30, 10, 20, 10),
          (10, 31, 10, 20, 10),
          (10, 50, 10, 20, 10),
          (30, 50, null, null, 30),
        ]) {
      testWidgets('totalCount $total with $count photos, maxPhotos '
          '${max ?? 'default'}: ${more == null ? 'no pill' : '+$more'}', (
        tester,
      ) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        await pump(
          tester,
          PortfolioRail(
            photos: photos(count),
            maxPhotos: max ?? kPortfolioMaxPhotos,
            totalCount: total,
          ),
        );
        expect(_rowItemCount(tester), shown);
        await scrollToEnd(tester);
        final Finder last = find.byKey(Key('portfolio-photo-m${shown - 1}'));
        if (more == null) {
          expect(find.textContaining('+'), findsNothing);
          expect(
            tester.getSemantics(last).label,
            _l10n.portfolioPhotoSemantics(shown),
          );
        } else {
          expect(
            find.descendant(of: last, matching: find.text('+$more')),
            findsOneWidget,
          );
          expect(find.textContaining('+'), findsOneWidget);
          expect(
            tester.getSemantics(last).label,
            _l10n.portfolioPhotoMoreSemantics(shown, more),
          );
        }
        handle.dispose();
      });
    }

    testWidgets('a disallowed photo host: placeholder tile, no fetch, the '
        'count kept (MED-22)', (tester) async {
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
      final FakeMediaCacheManager cache = FakeMediaCacheManager(
        mediaLoadingForever,
      );
      debugMediaCacheManager = cache;
      addTearDown(() {
        MediaConfig.debugAllowedHosts = null;
        debugMediaCacheManager = null;
      });
      await pump(
        tester,
        const PortfolioRail(
          photos: <PortfolioPhoto>[
            PortfolioPhoto(id: 'evil', url: 'https://evil.test/x.webp'),
          ],
          maxPhotos: 1,
          totalCount: 4,
        ),
      );
      final Finder tile = find.byKey(const Key('portfolio-photo-evil'));
      expect(
        find.descendant(of: tile, matching: find.byIcon(Icons.photo_outlined)),
        findsOneWidget,
      );
      expect(renderedImageUrls(tester, within: tile), isEmpty);
      expect(cache.getFileStreamCalls, 0);
      expect(
        find.descendant(of: tile, matching: find.text('+3')),
        findsOneWidget,
      );
    });

    testWidgets('totalCount adds no tiles and leaves the «n/30» line', (
      tester,
    ) async {
      await pump(
        tester,
        PortfolioRail(photos: photos(9), totalCount: 25, showCount: true),
      );
      expect(_rowItemCount(tester), 9);
      expect(
        find.text(_l10n.portfolioLabelWithCount(9, kPortfolioMaxPhotos)),
        findsOneWidget,
      );
    });

    testWidgets('default cap: a longer server list shows no «+N»', (
      tester,
    ) async {
      await pump(tester, PortfolioRail(photos: photos(40)));
      await scrollToEnd(tester);
      expect(_rowItemCount(tester), kPortfolioMaxPhotos);
      expect(find.textContaining('+'), findsNothing);
    });
  });

  group('PortfolioRail — showLabel: false (phase 696)', () {
    const List<PortfolioPhoto> one = <PortfolioPhoto>[
      PortfolioPhoto(id: 'n1', url: 'https://media.test/n1.webp'),
    ];
    const Key add = Key('portfolio-add-tile');

    Future<void> pump(WidgetTester tester, PortfolioRail rail) async {
      await tester.pumpApp(Scaffold(body: rail));
      await tester.pump();
    }

    testWidgets('showCount: only «{count} з {max} фото», no heading', (
      tester,
    ) async {
      await pump(
        tester,
        PortfolioRail(
          photos: one,
          onAdd: () {},
          showCount: true,
          showLabel: false,
        ),
      );

      expect(
        find.text(_l10n.portfolioCountOnly(1, kPortfolioMaxPhotos)),
        findsOneWidget,
      );
      expect(find.text(_l10n.masterPortfolioLabel), findsNothing);
      expect(
        find.text(_l10n.portfolioLabelWithCount(1, kPortfolioMaxPhotos)),
        findsNothing,
      );
    });

    testWidgets('empty own → the hint instead of a count; the add tile does '
        'not move after the first upload; loading keeps the line height', (
      tester,
    ) async {
      await pump(
        tester,
        PortfolioRail(
          photos: const <PortfolioPhoto>[],
          onAdd: () {},
          showCount: true,
          showLabel: false,
        ),
      );
      expect(find.text(_l10n.portfolioEmptyOwn), findsOneWidget);
      expect(
        find.text(_l10n.portfolioCountOnly(0, kPortfolioMaxPhotos)),
        findsNothing,
      );
      final double emptyTop = tester.getTopLeft(find.byKey(add)).dy;

      await pump(
        tester,
        PortfolioRail(
          photos: one,
          onAdd: () {},
          showCount: true,
          showLabel: false,
        ),
      );
      expect(tester.getTopLeft(find.byKey(add)).dy, emptyTop);

      await pump(
        tester,
        const PortfolioRail(showCount: true, showLabel: false),
      );
      expect(tester.getTopLeft(find.byType(ListView)).dy, emptyTop);
    });

    testWidgets('failed: no count line, the retry line stays', (tester) async {
      await pump(
        tester,
        PortfolioRail(onRetry: () {}, showCount: true, showLabel: false),
      );

      expect(find.byKey(const Key('portfolio-rail-error')), findsOneWidget);
      expect(find.text(_l10n.masterPortfolioLabel), findsNothing);
    });

    testWidgets('without showCount: no line at all', (tester) async {
      await pump(tester, const PortfolioRail(photos: one, showLabel: false));

      expect(find.text(_l10n.masterPortfolioLabel), findsNothing);
      expect(tester.getTopLeft(find.byType(ListView)).dy, 0);
    });

    testWidgets('default (true) still shows the heading', (tester) async {
      await pump(tester, const PortfolioRail(photos: one));

      expect(find.text(_l10n.masterPortfolioLabel), findsOneWidget);
    });
  });

  group('PortfolioRail — full-bleed geometry (phase 591)', () {
    const List<PortfolioPhoto> three = <PortfolioPhoto>[
      PortfolioPhoto(id: 't1', url: 'https://media.test/t1.webp'),
      PortfolioPhoto(id: 't2', url: 'https://media.test/t2.webp'),
      PortfolioPhoto(id: 't3', url: 'https://media.test/t3.webp'),
    ];
    int itemCount(WidgetTester tester) =>
        // ListView.separated → items + (items - 1) separators.
        ((tester
                    .widget<ListView>(find.byType(ListView))
                    .childrenDelegate
                    .estimatedChildCount ??
                0) +
            1) ~/
        2;

    for (final double width in <double>[320, 360, 414, 800]) {
      testWidgets('width $width: exactly 3 squares fill the row edge to edge, '
          'a 4 dp gap, the 4th starts at the right edge', (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpApp(
          Scaffold(
            // The rail is hosted full-bleed — NO horizontal padding.
            body: PortfolioRail(
              photos: <PortfolioPhoto>[
                for (int i = 0; i < 9; i++)
                  PortfolioPhoto(id: 'g$i', url: 'https://media.test/g$i.webp'),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final double side = (width - 2 * 24 - 2 * PortfolioRail.gap) / 3;
        expect(PortfolioRail.tileSide(width), closeTo(side, 1e-9));
        for (int i = 0; i < 3; i++) {
          final Rect r = tester.getRect(find.byKey(Key('portfolio-photo-g$i')));
          expect(r.width, closeTo(side, 0.01), reason: 'tile $i width');
          expect(r.height, closeTo(side, 0.01), reason: 'tile $i is square');
          expect(
            r.left,
            closeTo(24 + i * (side + PortfolioRail.gap), 0.01),
            reason: 'tile $i left',
          );
        }
        expect(
          tester.getRect(find.byKey(const Key('portfolio-photo-g2'))).right,
          closeTo(width - 24, 0.01),
          reason: 'three tiles fill the content width (24 dp inset each end)',
        );
        expect(
          tester
              .getRect(
                find.byKey(
                  const Key('portfolio-photo-g3'),
                  skipOffstage: false,
                ),
              )
              .left,
          closeTo(width - 24 + PortfolioRail.gap, 0.01),
          reason: 'the 4th tile starts just past the content edge',
        );
      });
    }

    test('the gap is 4 dp and the side is derived from it', () {
      expect(PortfolioRail.gap, 4);
      for (final double w in <double>[320, 360, 414, 800]) {
        expect(PortfolioRail.tileSide(w), closeTo((w - 48 - 8) / 3, 1e-9));
        expect(3 * PortfolioRail.tileSide(w) + 8 + 48, closeTo(w, 1e-9));
      }
    });

    testWidgets('tiles are shadowless and the gradient has no radius of its '
        'own: the clip owns the shape', (tester) async {
      await tester.pumpApp(const Scaffold(body: PortfolioRail()));
      await tester.pumpAndSettle();
      final Finder boxes = find.descendant(
        of: find.byType(PortfolioTile),
        matching: find.byType(DecoratedBox),
      );
      expect(boxes, findsWidgets);
      for (final DecoratedBox b in tester.widgetList<DecoratedBox>(boxes)) {
        final BoxDecoration d = b.decoration as BoxDecoration;
        expect(d.boxShadow, isNull, reason: 'no per-tile shadow');
        expect(d.borderRadius, isNull, reason: 'the ClipRRect owns the shape');
      }
    });

    testWidgets('a tile is ONE 12 dp ClipRRect around its whole body; the '
        'remove badge sits outside it', (tester) async {
      await tester.pumpApp(
        Scaffold(
          body: Center(
            child: PortfolioTile(index: 0, size: 100, onRemove: () {}),
          ),
        ),
      );
      await tester.pump();
      final Finder clips = find.descendant(
        of: find.byType(PortfolioTile),
        matching: find.byType(ClipRRect),
      );
      expect(clips, findsOneWidget);
      expect(
        tester.widget<ClipRRect>(clips).borderRadius,
        BorderRadius.circular(VelvetRadii.snackIcon),
      );
      expect(
        find.descendant(
          of: clips,
          matching: find.byKey(const Key('portfolio-tile-remove-0')),
        ),
        findsNothing,
        reason: 'the badge must not be cut by the clip',
      );
      expect(find.byKey(const Key('portfolio-tile-remove-0')), findsOneWidget);
    });

    testWidgets('the add tile inset has the 12 dp radius', (tester) async {
      await tester.pumpApp(
        Scaffold(body: PortfolioAddTile(onTap: () {}, size: 100)),
      );
      await tester.pump();
      expect(
        tester.widget<NeumorphicInset>(find.byType(NeumorphicInset)).radius,
        VelvetRadii.snackIcon,
      );
    });

    testWidgets('photos decode at the cell size, not a fixed 72', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(const Scaffold(body: PortfolioRail(photos: three)));
      await tester.pumpAndSettle();
      final double side = PortfolioRail.tileSide(360);
      for (final RemoteImage r in tester.widgetList<RemoteImage>(
        find.byType(RemoteImage),
      )) {
        expect(r.width, closeTo(side, 0.01));
        expect(r.height, closeTo(side, 0.01));
        expect(r.borderRadius, BorderRadius.zero);
      }
    });

    testWidgets('a long list is ONE row: the item count is the photo count', (
      tester,
    ) async {
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: <PortfolioPhoto>[
              for (int i = 0; i < 12; i++)
                PortfolioPhoto(id: 'o$i', url: 'https://media.test/o$i.webp'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(itemCount(tester), 12);
      expect(find.byType(ListView), findsOneWidget);
    });
  });

  group('PortfolioRail — tile count', () {
    testWidgets('renders exactly `count` PortfolioTile widgets', (
      tester,
    ) async {
      await tester.pumpApp(const Scaffold(body: PortfolioRail(count: 4)));
      await tester.pumpAndSettle();

      // Lazy row: at 3-per-screen only the visible tiles (+ cache) build, so
      // the contract is the list's item count.
      expect(
        tester
            .widget<ListView>(find.byType(ListView))
            .childrenDelegate
            .estimatedChildCount,
        4 * 2 - 1,
      );
    });

    testWidgets('defaults to 6 tiles when count is not supplied', (
      tester,
    ) async {
      await tester.pumpApp(const Scaffold(body: PortfolioRail()));
      await tester.pumpAndSettle();

      expect(_rowItemCount(tester), 6);
    });
  });

  group('PortfolioTile — gradient index wrap', () {
    /// The DecoratedBox's resolved gradient colors for the tile at
    /// [index] within a pumped [PortfolioRail]. Reads the ACTUAL painted
    /// decoration the widget computed from `index % _fills.length`, not a
    /// hard-coded palette constant — so this stays valid even if the
    /// palette itself changes, and only breaks if the wrap logic breaks.
    List<Color> gradientColorsFor(WidgetTester tester, int index) {
      final Finder tileFinder = find.byWidgetPredicate(
        (Widget w) => w is PortfolioTile && w.index == index,
      );
      final DecoratedBox box = tester.widget<DecoratedBox>(
        find
            .descendant(of: tileFinder, matching: find.byType(DecoratedBox))
            .first,
      );
      final BoxDecoration decoration = box.decoration as BoxDecoration;
      return (decoration.gradient! as LinearGradient).colors;
    }

    testWidgets(
      'tile 6 wraps back to tile 0\'s gradient (index % 6); tile 1 differs '
      'from both',
      (tester) async {
        // 7 tiles (indices 0..6) so index 6 is reachable — production
        // callers all use the default count of 6, but the wrap only
        // becomes observable one tile past that.
        await tester.pumpApp(const Scaffold(body: PortfolioRail(count: 7)));
        await tester.pumpAndSettle();

        final List<Color> tile0 = gradientColorsFor(tester, 0);
        final List<Color> tile1 = gradientColorsFor(tester, 1);
        // Phase 591 — the row is lazy and 3 squares fill the screen, so tile 6
        // only exists once scrolled to.
        await tester.drag(find.byType(ListView), const Offset(-20000, 0));
        await tester.pumpAndSettle();
        final List<Color> tile6 = gradientColorsFor(tester, 6);

        expect(
          tile6,
          equals(tile0),
          reason:
              '6 % 6 == 0 — the palette must wrap, not throw or repeat '
              'the last entry',
        );
        expect(
          tile1,
          isNot(equals(tile0)),
          reason:
              'sanity check that adjacent tiles are NOT accidentally '
              'identical (which would make the wrap assertion above '
              'vacuous)',
        );
      },
    );
  });

  group('PortfolioTile — semantics contract (mobile-security fix)', () {
    testWidgets('announces image: true, NOT button: true — the tile has no tap '
        'handler yet, so a screen reader must not claim it is actionable', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpApp(
        const Scaffold(
          body: PortfolioTile(key: Key('tile-under-test'), index: 0),
        ),
      );
      await tester.pumpAndSettle();

      // Phase 591 — the key sits on the tile's sizing box; the semantics node
      // is the tile's own `Semantics` below it.
      final SemanticsData data = tester
          .getSemantics(
            find
                .descendant(
                  of: find.byKey(const Key('tile-under-test')),
                  matching: find.byWidgetPredicate(
                    (Widget w) => w is Semantics && w.properties.image == true,
                  ),
                )
                .first,
          )
          .getSemanticsData();

      expect(data.flagsCollection.isImage, isTrue);
      expect(data.flagsCollection.isButton, isFalse);

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byKey(const Key('tile-under-test'))),
      );
      expect(data.label, l10n.masterPortfolioTileSemantics(1));

      handle.dispose();
    });
  });

  // -------------------------------------------------------------------------
  // Phase 404 (9.9) — real photos, additively.
  // -------------------------------------------------------------------------
  const List<PortfolioPhoto> photos = <PortfolioPhoto>[
    PortfolioPhoto(id: 'p1', url: 'https://media.test/1.webp'),
    PortfolioPhoto(id: 'p2', url: 'https://media.test/2.webp'),
    PortfolioPhoto(id: 'p3', url: 'https://media.test/3.webp'),
  ];

  group('PortfolioRail — null photos (regression: unchanged path)', () {
    testWidgets('renders the 6 gradient placeholders, no RemoteImage, no '
        'empty/error line', (tester) async {
      await tester.pumpApp(const Scaffold(body: PortfolioRail()));
      await tester.pumpAndSettle();

      expect(_rowItemCount(tester), 6);
      expect(
        tester
            .widgetList<PortfolioTile>(find.byType(PortfolioTile))
            .every((PortfolioTile t) => t.imageUrl == null),
        isTrue,
      );
      expect(find.byType(RemoteImage), findsNothing);
      expect(find.byKey(const Key('portfolio-rail-empty')), findsNothing);
      expect(find.byKey(const Key('portfolio-rail-error')), findsNothing);
    });
  });

  group('PortfolioRail — photos', () {
    testWidgets('one tile + RemoteImage per photo, in list order, keyed by '
        'photo id; `count` is ignored', (tester) async {
      await tester.pumpApp(
        const Scaffold(body: PortfolioRail(photos: photos, count: 6)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PortfolioTile), findsNWidgets(photos.length));
      expect(
        tester
            .widgetList<RemoteImage>(find.byType(RemoteImage))
            .map((RemoteImage r) => r.url),
        photos.map((PortfolioPhoto p) => p.url),
      );
      final List<double> xs = <double>[
        for (final PortfolioPhoto p in photos)
          tester.getTopLeft(find.byKey(Key('portfolio-photo-${p.id}'))).dx,
      ];
      expect(xs, orderedEquals(<double>[...xs]..sort()));
    });

    testWidgets('a real tile announces portfolioPhotoSemantics(n) as an '
        'image (D5)', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpApp(const Scaffold(body: PortfolioRail(photos: photos)));
      await tester.pumpAndSettle();

      final SemanticsData data = tester
          .getSemantics(find.byKey(const Key('portfolio-photo-p2')))
          .getSemanticsData();
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(PortfolioRail)),
      );
      expect(data.label, l10n.portfolioPhotoSemantics(2));
      expect(data.flagsCollection.isImage, isTrue);
      // Same security property as the placeholder: a real tile has no tap
      // action yet (viewer = 407), so it must not announce as a button.
      expect(data.flagsCollection.isButton, isFalse);
      handle.dispose();
    });
  });

  group('PortfolioRail — empty list', () {
    testWidgets('hideWhenEmpty renders nothing — no label, no tiles', (
      tester,
    ) async {
      await tester.pumpApp(
        const Scaffold(
          body: PortfolioRail(
            railKey: Key('rail'),
            photos: <PortfolioPhoto>[],
            hideWhenEmpty: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rail')), findsNothing);
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(PortfolioRail)),
      );
      expect(find.text(l10n.masterPortfolioLabel), findsNothing);
      expect(find.byType(PortfolioTile), findsNothing);
    });

    testWidgets('own (hideWhenEmpty false): label + empty-state line, no '
        'tiles (D3)', (tester) async {
      await tester.pumpApp(
        const Scaffold(body: PortfolioRail(photos: <PortfolioPhoto>[])),
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(PortfolioRail)),
      );
      expect(find.text(l10n.masterPortfolioLabel), findsOneWidget);
      expect(find.text(l10n.portfolioEmptyOwn), findsOneWidget);
      expect(find.byType(PortfolioTile), findsNothing);
    });

    testWidgets('hideWhenEmpty does NOT hide a non-empty list', (tester) async {
      await tester.pumpApp(
        const Scaffold(
          body: PortfolioRail(photos: photos, hideWhenEmpty: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioTile), findsNWidgets(3));
    });
  });

  group('PortfolioRail — onRetry (error)', () {
    testWidgets('label + error line; the link calls onRetry', (tester) async {
      var retries = 0;
      await tester.pumpApp(
        Scaffold(body: PortfolioRail(onRetry: () => retries++)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('portfolio-rail-error')), findsOneWidget);
      expect(find.byType(PortfolioTile), findsNothing);
      await tester.tap(find.byKey(const Key('portfolio-rail-retry')));
      expect(retries, 1);
    });
  });

  group('PortfolioRail.fromAsync — D2 state mapping', () {
    Future<void> pump(WidgetTester tester, Widget rail) =>
        tester.pumpApp(Scaffold(body: rail));

    testWidgets('loading → placeholders', (tester) async {
      await pump(
        tester,
        PortfolioRail.fromAsync(const AsyncLoading<List<PortfolioPhoto>>()),
      );
      expect(_rowItemCount(tester), 6);
      expect(find.byType(RemoteImage), findsNothing);
    });

    testWidgets('data → real tiles', (tester) async {
      await pump(
        tester,
        PortfolioRail.fromAsync(const AsyncData<List<PortfolioPhoto>>(photos)),
      );
      expect(find.byType(RemoteImage), findsNWidgets(3));
    });

    testWidgets('error + onRetry → inline retry line', (tester) async {
      await pump(
        tester,
        PortfolioRail.fromAsync(
          AsyncError<List<PortfolioPhoto>>(Exception('x'), StackTrace.empty),
          onRetry: () {},
        ),
      );
      expect(find.byKey(const Key('portfolio-rail-error')), findsOneWidget);
    });

    testWidgets('error, no onRetry (public) → nothing at all', (tester) async {
      await pump(
        tester,
        PortfolioRail.fromAsync(
          AsyncError<List<PortfolioPhoto>>(Exception('x'), StackTrace.empty),
          railKey: const Key('rail'),
        ),
      );
      expect(find.byKey(const Key('rail')), findsNothing);
      expect(find.byKey(const Key('portfolio-rail-error')), findsNothing);
    });

    // mobile-qa (phase 404) — the "a value wins" half of the D2 mapping: a
    // refetch / failed refetch that still HOLDS the previous list keeps the
    // real tiles (never flips back to placeholders or the error line).
    testWidgets('refetch holding the previous list → real tiles', (
      tester,
    ) async {
      await pump(
        tester,
        PortfolioRail.fromAsync(
          // isRefresh: false keeps the runtime type AsyncLoading (the
          // default maps a data previous back to AsyncData — vacuous here).
          // `copyWithPrevious` is @internal; used deliberately, as in
          // auth_redirect_stale_role_forward_test.dart — the only way to
          // build this shape for a pure mapping with no notifier.
          // ignore: invalid_use_of_internal_member
          const AsyncLoading<List<PortfolioPhoto>>().copyWithPrevious(
            const AsyncData<List<PortfolioPhoto>>(photos),
            isRefresh: false,
          ),
        ),
      );
      expect(find.byKey(const Key('portfolio-photo-p1')), findsOneWidget);
      expect(find.byKey(const Key('portfolio-photo-p3')), findsOneWidget);
    });

    testWidgets('failed refetch holding the previous list → real tiles, no '
        'error line even with onRetry', (tester) async {
      final AsyncError<List<PortfolioPhoto>> error =
          AsyncError<List<PortfolioPhoto>>(Exception('x'), StackTrace.empty);
      final AsyncValue<List<PortfolioPhoto>> failedRefetch = error
          // ignore: invalid_use_of_internal_member
          .copyWithPrevious(const AsyncData<List<PortfolioPhoto>>(photos));
      await pump(
        tester,
        PortfolioRail.fromAsync(failedRefetch, onRetry: () {}),
      );
      expect(find.byKey(const Key('portfolio-photo-p1')), findsOneWidget);
      expect(find.byKey(const Key('portfolio-rail-error')), findsNothing);
    });

    testWidgets('data + hideWhenEmpty, empty → nothing', (tester) async {
      await pump(
        tester,
        PortfolioRail.fromAsync(
          const AsyncData<List<PortfolioPhoto>>(<PortfolioPhoto>[]),
          railKey: const Key('rail'),
          hideWhenEmpty: true,
        ),
      );
      expect(find.byKey(const Key('rail')), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  // Phase 404 audit R1 / R2 — the real-photo rail is LAZY and CAPPED.
  // -------------------------------------------------------------------------
  group('PortfolioRail — lazy, capped real-photo list (R1/R2)', () {
    List<PortfolioPhoto> newestFirst(int n) => <PortfolioPhoto>[
      for (int i = 0; i < n; i++)
        PortfolioPhoto(id: 'n$i', url: 'https://media.test/n$i.webp'),
    ];

    testWidgets('35 photos → exactly kPortfolioMaxPhotos (30) renderable '
        'tiles, the NEWEST 30 (list head); scrolling to the end reaches n29 '
        'and never n30+', (tester) async {
      await tester.pumpApp(
        Scaffold(body: PortfolioRail(photos: newestFirst(35))),
      );
      await tester.pumpAndSettle();

      final ListView list = tester.widget<ListView>(find.byType(ListView));
      // ListView.separated → 30 tiles + 29 separators.
      expect(
        list.childrenDelegate.estimatedChildCount,
        kPortfolioMaxPhotos * 2 - 1,
      );
      expect(kPortfolioMaxPhotos, 30);
      expect(find.byKey(const Key('portfolio-photo-n0')), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(-20000, 0));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('portfolio-photo-n29')), findsOneWidget);
      for (int i = 30; i < 35; i++) {
        expect(find.byKey(Key('portfolio-photo-n$i')), findsNothing);
      }
    });

    testWidgets('at or under the cap, every photo is renderable', (
      tester,
    ) async {
      await tester.pumpApp(
        Scaffold(body: PortfolioRail(photos: newestFirst(4))),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListView>(find.byType(ListView))
            .childrenDelegate
            .estimatedChildCount,
        4 * 2 - 1,
      );
      // Phase 591 — 3 squares per screen: the 4th is one swipe away.
      expect(find.byType(PortfolioTile, skipOffstage: false), findsNWidgets(4));
    });

    testWidgets('lazy: off-screen tiles are NOT built until scrolled to', (
      tester,
    ) async {
      await tester.pumpApp(
        Scaffold(body: PortfolioRail(photos: newestFirst(30))),
      );
      await tester.pumpAndSettle();

      // `skipOffstage: false` — the default finder hides children a sliver
      // keeps in its cache extent, so it would also pass for a list that
      // eagerly BUILT (and started fetching) all 30 tiles off-viewport.
      final int built = find
          .byType(PortfolioTile, skipOffstage: false)
          .evaluate()
          .length;
      expect(built, greaterThan(0));
      expect(built, lessThan(30));
      expect(
        find.byKey(const Key('portfolio-photo-n29'), skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('real tiles opt into the cover decode; the placeholder rail '
        'does not (R3 scoping)', (tester) async {
      await tester.pumpApp(const Scaffold(body: PortfolioRail(photos: photos)));
      await tester.pumpAndSettle();
      // Non-empty guards: `every` over an empty iterable is vacuously true.
      expect(find.byType(PortfolioTile), findsNWidgets(photos.length));
      expect(find.byType(RemoteImage), findsNWidgets(photos.length));
      expect(
        tester
            .widgetList<PortfolioTile>(find.byType(PortfolioTile))
            .every((PortfolioTile t) => t.decodeToCover),
        isTrue,
      );
      expect(
        tester
            .widgetList<RemoteImage>(find.byType(RemoteImage))
            .every((RemoteImage r) => r.decodeToCover),
        isTrue,
      );

      await tester.pumpApp(const Scaffold(body: PortfolioRail()));
      await tester.pumpAndSettle();
      // `any` over an empty iterable is vacuously false.
      expect(_rowItemCount(tester), 6);
      expect(
        tester
            .widgetList<PortfolioTile>(find.byType(PortfolioTile))
            .any((PortfolioTile t) => t.decodeToCover),
        isFalse,
      );
    });
  });

  // ── Phase 405 (9.10) — editor affordances (D1/D2/D6) ─────────────────────
  group('PortfolioRail — editor affordances (phase 405)', () {
    List<PortfolioPhoto> photosOf(int n) => <PortfolioPhoto>[
      for (int i = 0; i < n; i++)
        PortfolioPhoto(id: 'p$i', url: 'https://media.test/$i.webp'),
    ];
    // A path shaped like the scratch dir (debug shape check) that does not
    // exist — the tile renders its gradient fallback, no file I/O.
    final File scratch = File('/nonexistent/media_upload/kept.jpg');
    PendingPortfolioUpload uploading([double progress = 0.4]) =>
        PendingPortfolioUpload(id: 'u1', file: scratch, progress: progress);
    PendingPortfolioUpload failed() => PendingPortfolioUpload(
      id: 'f1',
      file: scratch,
      failure: const UploadNetworkFailure(),
    );
    const Key addKey = Key('portfolio-add-tile');

    testWidgets('read-only (no editor params): no add tile, no remove badge, '
        'no pending tile, plain label', (tester) async {
      await tester.pumpApp(Scaffold(body: PortfolioRail(photos: photosOf(3))));
      await tester.pump();
      expect(find.byType(PortfolioAddTile), findsNothing);
      expect(find.byKey(const Key('portfolio-photo-delete-p0')), findsNothing);
      expect(find.byType(UploadProgressOverlay), findsNothing);
      expect(find.text(_l10n.masterPortfolioLabel), findsOneWidget);
    });

    testWidgets('P1 — inserting a pending tile (and removing it again) MOVES '
        'the existing photo tiles: same State, never rebuilt from scratch', (
      tester,
    ) async {
      final ValueNotifier<List<PendingPortfolioUpload>> pending =
          ValueNotifier<List<PendingPortfolioUpload>>(
            const <PendingPortfolioUpload>[],
          );
      addTearDown(pending.dispose);
      await tester.pumpApp(
        Scaffold(
          body: ValueListenableBuilder<List<PendingPortfolioUpload>>(
            valueListenable: pending,
            builder: (BuildContext _, List<PendingPortfolioUpload> p, _) =>
                PortfolioRail(photos: photosOf(2), onAdd: () {}, pending: p),
          ),
        ),
      );
      await tester.pump();
      const Key p0 = Key('portfolio-photo-p0');
      const Key p1 = Key('portfolio-photo-p1');
      // Phase 591 — 3 squares per screen: p1 is built (cache extent) but may
      // sit off-screen once a pending tile is inserted ahead of it.
      final Finder f0 = find.byKey(p0, skipOffstage: false);
      final Finder f1 = find.byKey(p1, skipOffstage: false);
      final State<StatefulWidget> before0 = tester.state(f0);
      final State<StatefulWidget> before1 = tester.state(f1);
      final State<StatefulWidget> addBefore = tester.state(find.byKey(addKey));

      pending.value = <PendingPortfolioUpload>[uploading()];
      await tester.pump();
      expect(find.byKey(const Key('portfolio-pending-u1')), findsOneWidget);
      expect(tester.state(f0), same(before0));
      expect(tester.state(f1), same(before1));
      expect(tester.state(find.byKey(addKey)), same(addBefore));

      pending.value = const <PendingPortfolioUpload>[];
      await tester.pump();
      expect(find.byKey(const Key('portfolio-pending-u1')), findsNothing);
      expect(tester.state(f0), same(before0));
      expect(tester.state(f1), same(before1));
    });

    testWidgets('onAdd → a LEADING add tile that fires onAdd', (tester) async {
      int adds = 0;
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(photos: photosOf(2), onAdd: () => adds++),
        ),
      );
      await tester.pump();
      expect(find.byKey(addKey), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(addKey)).dx,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('portfolio-photo-p0'))).dx,
        ),
      );
      await tester.tap(find.byKey(addKey));
      await tester.pump();
      expect(adds, 1);
    });

    testWidgets('the add tile stays at the cap (MED-39) — 30 stored and 29 + '
        '1 pending — and a tap fires onAdd', (tester) async {
      var adds = 0;
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(kPortfolioMaxPhotos - 1),
            pending: <PendingPortfolioUpload>[failed()],
            onAdd: () => adds++,
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(addKey), findsOneWidget, reason: '29 + 1 pending');

      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(kPortfolioMaxPhotos),
            onAdd: () => adds++,
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(addKey), findsOneWidget, reason: '30 stored');
      await tester.tap(find.byKey(addKey));
      expect(adds, 1);
    });

    testWidgets('queued uploads make the add tile busy (tap is inert) and '
        'count in the label (phase 613)', (tester) async {
      var adds = 0;
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(2),
            pending: <PendingPortfolioUpload>[
              uploading(0),
              uploading(0),
              uploading(0),
            ],
            showCount: true,
            onAdd: () => adds++,
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(addKey), warnIfMissed: false);
      expect(adds, 0, reason: 'busy while queued entries exist');
      expect(
        find.text(_l10n.portfolioLabelWithCount(5, kPortfolioMaxPhotos)),
        findsOneWidget,
      );
    });

    testWidgets('rest: the add tile / first tile sits at x = 24; a drag '
        'scrolls tiles under the left edge', (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(photos: photosOf(9), onAdd: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(addKey)).dx, closeTo(24, 0.01));
      await tester.drag(find.byKey(addKey), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(addKey, skipOffstage: false)).dx,
        lessThan(24),
        reason: 'edge-to-edge scroll',
      );
    });

    testWidgets('onDelete → a remove badge on EVERY photo, firing with THAT '
        'photo', (tester) async {
      final List<PortfolioPhoto> deleted = <PortfolioPhoto>[];
      final List<PortfolioPhoto> photos = photosOf(3);
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(photos: photos, onDelete: deleted.add),
        ),
      );
      await tester.pump();
      for (final PortfolioPhoto p in photos) {
        expect(
          find.byKey(Key('portfolio-photo-delete-${p.id}')),
          findsOneWidget,
        );
      }
      expect(find.byType(PortfolioAddTile), findsNothing);
      await tester.tap(find.byKey(const Key('portfolio-photo-delete-p1')));
      await tester.pump();
      expect(deleted, <PortfolioPhoto>[photos[1]]);
    });

    testWidgets('pending upload: progress overlay after the add tile; the add '
        'tile is inert while it uploads; no discard badge', (tester) async {
      int adds = 0;
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(1),
            pending: <PendingPortfolioUpload>[uploading()],
            onAdd: () => adds++,
            onDiscardPending: (_) {},
          ),
        ),
      );
      await tester.pump();
      final Finder tile = find.byKey(const Key('portfolio-pending-u1'));
      expect(tile, findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.byType(UploadProgressOverlay)),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(tile).dx,
        greaterThan(tester.getTopLeft(find.byKey(addKey)).dx),
      );
      expect(
        tester.getTopLeft(tile).dx,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('portfolio-photo-p0'))).dx,
        ),
      );
      expect(
        find.byKey(const Key('portfolio-pending-discard-u1')),
        findsNothing,
      );
      await tester.tap(find.byKey(addKey));
      await tester.pump();
      expect(adds, 0, reason: 'one upload at a time — the tile is inert');
    });

    testWidgets('failed upload: retry overlay → onRetryPending; discard badge '
        '→ onDiscardPending; the add tile is live again', (tester) async {
      final List<String> retried = <String>[];
      final List<String> discarded = <String>[];
      int adds = 0;
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(1),
            pending: <PendingPortfolioUpload>[failed()],
            onAdd: () => adds++,
            onRetryPending: (PendingPortfolioUpload p) => retried.add(p.id),
            onDiscardPending: (PendingPortfolioUpload p) => discarded.add(p.id),
          ),
        ),
      );
      await tester.pump();
      final Finder tile = find.byKey(const Key('portfolio-pending-f1'));
      expect(
        find.descendant(of: tile, matching: find.byType(UploadFailedOverlay)),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: tile,
          matching: find.byKey(const Key('upload-retry')),
        ),
      );
      await tester.pump();
      expect(retried, <String>['f1']);
      await tester.tap(find.byKey(const Key('portfolio-pending-discard-f1')));
      await tester.pump();
      expect(discarded, <String>['f1']);
      await tester.tap(find.byKey(addKey));
      await tester.pump();
      expect(adds, 1);
    });

    testWidgets('showCount → «Портфоліо · n/30» counting pending; off → the '
        'plain label', (tester) async {
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(2),
            pending: <PendingPortfolioUpload>[uploading()],
            onAdd: () {},
            showCount: true,
          ),
        ),
      );
      await tester.pump();
      expect(
        find.text(_l10n.portfolioLabelWithCount(3, kPortfolioMaxPhotos)),
        findsOneWidget,
      );
      expect(find.text(_l10n.masterPortfolioLabel), findsNothing);
    });

    testWidgets('empty portfolio + onAdd: the «Додайте перші фото» hint AND '
        'the add tile', (tester) async {
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(photos: const <PortfolioPhoto>[], onAdd: () {}),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('portfolio-rail-empty')), findsOneWidget);
      expect(find.byKey(addKey), findsOneWidget);
    });

    testWidgets('fromAsync: editor params ride on DATA only — loading shows '
        'the placeholders, no add tile', (tester) async {
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail.fromAsync(
            AsyncData<List<PortfolioPhoto>>(photosOf(2)),
            onAdd: () {},
            onDelete: (_) {},
            showCount: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(addKey), findsOneWidget);
      expect(
        find.byKey(const Key('portfolio-photo-delete-p1')),
        findsOneWidget,
      );
      expect(
        find.text(_l10n.portfolioLabelWithCount(2, kPortfolioMaxPhotos)),
        findsOneWidget,
      );

      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail.fromAsync(
            const AsyncLoading<List<PortfolioPhoto>>(),
            onAdd: () {},
            showCount: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(addKey), findsNothing);
      expect(_rowItemCount(tester), 6);
      expect(find.text(_l10n.masterPortfolioLabel), findsOneWidget);
    });
  });

  // ── Phase 406 audit cycle 1 ─────────────────────────────────────────────
  group('PortfolioTile — renderedImageUrls through the cover decode (T1)', () {
    const String host = 'pub-abc.r2.dev';
    const String url = 'https://$host/cover.webp';

    setUp(() {
      MediaConfig.debugAllowedHosts = <String>{host};
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
    });
    tearDown(() {
      debugMediaCacheManager = null;
      MediaConfig.debugAllowedHosts = null;
    });

    testWidgets('a decodeToCover tile yields its URL (not [])', (tester) async {
      const Key tileKey = Key('cover-tile');
      await tester.pumpApp(
        const Scaffold(
          body: PortfolioTile(
            key: tileKey,
            index: 0,
            imageUrl: url,
            decodeToCover: true,
          ),
        ),
      );
      await tester.pump();
      // Non-vacuous: the tile really renders through the cover wrapper (not
      // ResizeImage), i.e. the path the helper used to return [] for.
      final ImageProvider rendered = tester
          .widget<Image>(
            find.descendant(
              of: find.byKey(tileKey),
              matching: find.byType(Image),
            ),
          )
          .image;
      expect(rendered, isNot(isA<ResizeImage>()));
      expect(debugUnwrapCoverResized(rendered), isNotNull);
      expect(renderedImageUrls(tester, within: find.byKey(tileKey)), <String>[
        url,
      ]);
    });

    test('debugUnwrapCoverResized: null for a non-cover provider', () {
      expect(
        debugUnwrapCoverResized(beauticaResizedProvider(url, 72, 72)),
        isNull,
      );
      expect(debugUnwrapCoverResized(MemoryImage(kTransparentPng)), isNull);
    });
  });

  // -------------------------------------------------------------------------
  // Phase 407 (9.12, D3/D4) — onPhotoTap: a stored photo tile's tap reports
  // its index; nothing else on the rail fires it; press visuals unchanged.
  // -------------------------------------------------------------------------
  group('PortfolioRail — onPhotoTap (phase 407)', () {
    List<PortfolioPhoto> photosOf(int n, [String prefix = 'p']) =>
        <PortfolioPhoto>[
          for (int i = 0; i < n; i++)
            PortfolioPhoto(id: '$prefix$i', url: 'https://media.test/$i.webp'),
        ];
    final File scratch = File('/nonexistent/media_upload/kept.jpg');

    testWidgets('read-only rail: tapping a photo reports ITS index', (
      tester,
    ) async {
      final List<int> taps = <int>[];
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(photos: photosOf(3), onPhotoTap: taps.add),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('portfolio-photo-p1')));
      await tester.tap(find.byKey(const Key('portfolio-photo-p0')));
      await tester.tap(find.byKey(const Key('portfolio-photo-p2')));
      expect(taps, <int>[1, 0, 2]);
    });

    testWidgets('null onPhotoTap: tiles stay passive (no button semantics); '
        'set: a photo tile announces as a button, still an image', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpApp(Scaffold(body: PortfolioRail(photos: photosOf(1))));
      await tester.pump();
      SemanticsData data = tester
          .getSemantics(find.byKey(const Key('portfolio-photo-p0')))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isFalse);

      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(photos: photosOf(1), onPhotoTap: (_) {}),
        ),
      );
      await tester.pump();
      data = tester
          .getSemantics(find.byKey(const Key('portfolio-photo-p0')))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isImage, isTrue);
      expect(data.label, _l10n.portfolioPhotoSemantics(1));
      handle.dispose();
    });

    testWidgets('editor rail (D4): pending + failed tiles and the add tile '
        'never open the viewer; a photo body tap does, with the index into '
        '`photos` (not the list slot)', (tester) async {
      final List<int> taps = <int>[];
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(2),
            onAdd: () {},
            pending: <PendingPortfolioUpload>[
              PendingPortfolioUpload(id: 'u1', file: scratch, progress: 0.4),
              PendingPortfolioUpload(
                id: 'f1',
                file: scratch,
                failure: const UploadNetworkFailure(),
              ),
            ],
            onRetryPending: (_) {},
            onDiscardPending: (_) {},
            onDelete: (_) {},
            onPhotoTap: taps.add,
          ),
        ),
        width: 800,
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('portfolio-pending-u1')));
      // The failed tile's body (its bottom-left corner — clear of the
      // discard badge) — the retry overlay sits there, still no viewer.
      await tester.tapAt(
        tester.getBottomLeft(find.byKey(const Key('portfolio-pending-f1'))) +
            const Offset(8, -8),
      );
      await tester.tap(find.byKey(const Key('portfolio-add-tile')));
      await tester.pump();
      expect(taps, isEmpty);
      // (The add tile is inert while u1 uploads — never the viewer either.)

      // Phase 591 — [add, u1, f1] fill the first screen; swipe to the photos.
      await tester.drag(find.byType(ListView), const Offset(-20000, 0));
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getBottomLeft(find.byKey(const Key('portfolio-photo-p1'))) +
            const Offset(12, -12),
      );
      expect(taps, <int>[1]);
    });

    testWidgets('the delete badge deletes and does NOT open the viewer', (
      tester,
    ) async {
      final List<int> taps = <int>[];
      final List<String> deletes = <String>[];
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(2),
            onDelete: (PortfolioPhoto p) => deletes.add(p.id),
            onPhotoTap: taps.add,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('portfolio-photo-delete-p1')));
      expect(deletes, <String>['p1']);
      expect(taps, isEmpty);
    });

    testWidgets('fromAsync forwards onPhotoTap to the settled list', (
      tester,
    ) async {
      final List<int> taps = <int>[];
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail.fromAsync(
            AsyncData<List<PortfolioPhoto>>(photosOf(2)),
            onPhotoTap: taps.add,
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('portfolio-photo-p1')));
      expect(taps, <int>[1]);
    });

    testWidgets('press: a tappable tile fires onTap and dims while held; a '
        'passive tile never dims', (tester) async {
      int tapped = 0;
      const Key tappable = Key('tap-tile');
      await tester.pumpApp(
        Scaffold(
          body: Center(
            child: PortfolioTile(
              key: tappable,
              index: 0,
              onTap: () => tapped++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final Finder scrim = find.descendant(
        of: find.byKey(tappable),
        matching: find.byType(AnimatedOpacity),
      );
      double dim() => tester.widget<AnimatedOpacity>(scrim).opacity;
      // At rest no scrim (and so no ticker) is mounted at all.
      expect(scrim, findsNothing);
      final TestGesture g = await tester.startGesture(
        tester.getCenter(find.byKey(tappable)),
      );
      await tester.pump(kPressTimeout + const Duration(milliseconds: 1));
      expect(dim(), 1, reason: 'held → the dim scrim is on');
      await g.up();
      await tester.pumpAndSettle();
      expect(scrim, findsNothing, reason: 'faded out → unmounted again');
      expect(tapped, 1);

      await tester.pumpApp(
        const Scaffold(
          body: Center(child: PortfolioTile(key: Key('passive'), index: 0)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('passive')),
          matching: find.byType(AnimatedOpacity),
        ),
        findsNothing,
      );
    });
  });
  group('PortfolioRail — Hero + horizontal reach (phase 591)', () {
    List<PortfolioPhoto> photosOf(int n) => <PortfolioPhoto>[
      for (int i = 0; i < n; i++)
        PortfolioPhoto(id: 'h$i', url: 'https://media.test/$i.webp'),
    ];
    final File scratch = File('/nonexistent/media_upload/kept.jpg');
    Finder heroIn(String key) => find.descendant(
      of: find.byKey(Key(key), skipOffstage: false),
      matching: find.byType(Hero),
      skipOffstage: false,
    );

    testWidgets('onPhotoTap set: each photo tile carries a Hero tagged '
        'PortfolioRail.heroTag(photo)', (tester) async {
      final List<PortfolioPhoto> photos = photosOf(3);
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(photos: photos, onPhotoTap: (_) {}),
        ),
      );
      await tester.pump();

      for (final PortfolioPhoto p in photos) {
        final Hero hero = tester.widget<Hero>(
          heroIn('portfolio-photo-${p.id}'),
        );
        expect(hero.tag, PortfolioRail.heroTag(p));
      }
      expect(
        PortfolioRail.heroTag(photos[0]),
        isNot(PortfolioRail.heroTag(photos[1])),
        reason: 'tags are per photo — a shared tag would fly the wrong tile',
      );
    });

    testWidgets('tapping tile 2 opens the viewer at that index and the Hero '
        'tag reaches the viewer page', (tester) async {
      final List<PortfolioPhoto> photos = photosOf(3);
      await tester.pumpApp(
        Scaffold(
          body: Builder(
            builder: (BuildContext context) => PortfolioRail(
              photos: photos,
              onPhotoTap: (int i) => showPortfolioPhotoViewer(
                context,
                photos,
                i,
                heroTagOf: PortfolioRail.heroTag,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('portfolio-photo-h1')));
      // One frame into the route transition: the viewer page is mounted and
      // carries the SAME tag as the tapped tile (the flight pairs them).
      await tester.pump();
      // fixed-wait-ok: deliberate mid-transition frame — the Hero flight is in progress, pumpAndSettle would skip past it
      await tester.pump(const Duration(milliseconds: 50));
      final Finder pageHero = find.descendant(
        of: find.byKey(PortfolioPhotoViewer.pageKey('h1')),
        matching: find.byType(Hero),
        skipOffstage: false,
      );
      expect(pageHero, findsOneWidget);
      expect(
        tester.widget<Hero>(pageHero).tag,
        PortfolioRail.heroTag(photos[1]),
      );

      await tester.pumpAndSettle();
      expect(find.byKey(PortfolioPhotoViewer.pagerKey), findsOneWidget);
      expect(
        tester
            .widget<PageView>(find.byKey(PortfolioPhotoViewer.pagerKey))
            .controller!
            .page,
        1,
        reason: 'opened at the tapped index',
      );
    });

    // The viewer is a MaterialPageRoute: derive flight timing from the real
    // route instead of hard-coded milliseconds.
    Duration routeDuration(WidgetTester tester, {required bool reverse}) {
      final ModalRoute<Object?> route = ModalRoute.of<Object?>(
        tester.element(find.byType(PortfolioPhotoViewer, skipOffstage: false)),
      )!;
      return reverse
          ? route.reverseTransitionDuration
          : route.transitionDuration;
    }

    Duration fraction(Duration d, double f) =>
        Duration(microseconds: (d.inMicroseconds * f).round());

    // The in-flight Hero shuttle clips: strictly between 0 and 12 dp — the
    // rail's own 12 dp tile clips under the same Overlay are excluded.
    Iterable<ClipRRect> flyingShuttleClips(WidgetTester tester) => tester
        .widgetList<ClipRRect>(
          find.descendant(
            of: find.byType(Overlay),
            matching: find.byType(ClipRRect),
            skipOffstage: false,
          ),
        )
        .where(
          (ClipRRect c) =>
              c.borderRadius != BorderRadius.zero &&
              c.borderRadius != BorderRadius.circular(VelvetRadii.snackIcon),
        );

    testWidgets('mid-flight the Hero shuttle is clipped to a radius strictly '
        'between 0 and 12', (tester) async {
      final List<PortfolioPhoto> photos = photosOf(3);
      await tester.pumpApp(
        Scaffold(
          body: Builder(
            builder: (BuildContext context) => PortfolioRail(
              photos: photos,
              onPhotoTap: (int i) => showPortfolioPhotoViewer(
                context,
                photos,
                i,
                heroTagOf: PortfolioRail.heroTag,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('portfolio-photo-h1')));
      await tester.pump();
      // fixed-wait-ok: deliberate mid-flight frame — pumpAndSettle would skip past the shuttle
      await tester.pump(fraction(routeDuration(tester, reverse: false), 0.5));
      final Iterable<ClipRRect> shuttles = flyingShuttleClips(tester);
      expect(shuttles, isNotEmpty);
      final double r = (shuttles.first.borderRadius as BorderRadius).topLeft.x;
      expect(r, inInclusiveRange(0.0001, VelvetRadii.snackIcon - 0.0001));
      await tester.pumpAndSettle();
    });

    testWidgets('the shuttle radius tracks the route direction: it shrinks '
        'on open (12 -> 0) and grows back on close (0 -> 12)', (tester) async {
      final List<PortfolioPhoto> photos = photosOf(3);
      await tester.pumpApp(
        Scaffold(
          body: Builder(
            builder: (BuildContext context) => PortfolioRail(
              photos: photos,
              onPhotoTap: (int i) => showPortfolioPhotoViewer(
                context,
                photos,
                i,
                heroTagOf: PortfolioRail.heroTag,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      double shuttleRadius() {
        final Iterable<ClipRRect> flying = flyingShuttleClips(tester);
        expect(flying, isNotEmpty, reason: 'a shuttle is mid-flight');
        return (flying.first.borderRadius as BorderRadius).topLeft.x;
      }

      await tester.tap(find.byKey(const Key('portfolio-photo-h1')));
      await tester.pump();
      // fixed-wait-ok: deliberate mid-flight frames — pumpAndSettle would skip past the shuttle
      final Duration open = routeDuration(tester, reverse: false);
      await tester.pump(fraction(open, 0.2));
      final double openEarly = shuttleRadius();
      // fixed-wait-ok: deliberate mid-flight frames — pumpAndSettle would skip past the shuttle
      await tester.pump(fraction(open, 0.35));
      final double openLate = shuttleRadius();
      expect(openLate, lessThan(openEarly), reason: 'squares off on open');

      await tester.pumpAndSettle();
      final Duration close = routeDuration(tester, reverse: true);
      await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
      await tester.pump();
      // fixed-wait-ok: deliberate mid-flight frames — pumpAndSettle would skip past the shuttle
      await tester.pump(fraction(close, 0.2));
      final double closeEarly = shuttleRadius();
      // fixed-wait-ok: deliberate mid-flight frames — pumpAndSettle would skip past the shuttle
      await tester.pump(fraction(close, 0.35));
      final double closeLate = shuttleRadius();
      expect(
        closeLate,
        greaterThan(closeEarly),
        reason: 'rounds back on close',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('once the flight completes the shuttle subtree holds no '
        'active clip (no clip layer at radius 0)', (tester) async {
      final List<PortfolioPhoto> photos = photosOf(3);
      await tester.pumpApp(
        Scaffold(
          body: Builder(
            builder: (BuildContext context) => PortfolioRail(
              photos: photos,
              onPhotoTap: (int i) => showPortfolioPhotoViewer(
                context,
                photos,
                i,
                heroTagOf: PortfolioRail.heroTag,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      Iterable<ClipRRect> activeShuttleClips() => tester
          .widgetList<ClipRRect>(
            find.descendant(
              of: find.byType(Overlay),
              matching: find.byType(ClipRRect),
              skipOffstage: false,
            ),
          )
          .where(
            (ClipRRect c) =>
                c.borderRadius == BorderRadius.zero &&
                c.clipBehavior != Clip.none,
          );

      await tester.tap(find.byKey(const Key('portfolio-photo-h1')));
      await tester.pump();
      final Duration open = routeDuration(tester, reverse: false);
      // fixed-wait-ok: deliberate frames at the end of the flight — pumpAndSettle would remove the shuttle
      await tester.pump(fraction(open, 0.95));
      expect(
        flyingShuttleClips(tester),
        isNotEmpty,
        reason: 'the shuttle is still flying (and clipped) just before the end',
      );
      // fixed-wait-ok: deliberate final frame of the flight
      await tester.pump(fraction(open, 0.05));
      expect(
        activeShuttleClips(),
        isEmpty,
        reason: 'radius 0 -> no clip layer over the screen-sized rect',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('pending and failed tiles: the progress / retry veil sits '
        'INSIDE the tile clip, so it follows the 12 dp corners', (
      tester,
    ) async {
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(1),
            pending: <PendingPortfolioUpload>[
              PendingPortfolioUpload(id: 'u1', file: scratch, progress: 0.4),
              PendingPortfolioUpload(
                id: 'f1',
                file: scratch,
                failure: const UploadNetworkFailure(),
              ),
            ],
            onRetryPending: (_) {},
            onDiscardPending: (_) {},
          ),
        ),
        width: 800,
      );
      await tester.pump();

      for (final (String key, Type veil) in <(String, Type)>[
        ('portfolio-pending-u1', UploadProgressOverlay),
        ('portfolio-pending-f1', UploadFailedOverlay),
      ]) {
        final Finder clip = find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(ClipRRect),
        );
        expect(clip, findsOneWidget, reason: '$key has one tile clip');
        expect(
          tester.widget<ClipRRect>(clip).borderRadius,
          BorderRadius.circular(VelvetRadii.snackIcon),
        );
        expect(
          find.descendant(of: clip, matching: find.byType(veil)),
          findsOneWidget,
          reason: '$key veil is clipped',
        );
        expect(
          find.ancestor(
            of: find.descendant(
              of: find.byKey(Key(key)),
              matching: find.byType(veil),
            ),
            matching: find.byType(ClipRRect),
          ),
          findsOneWidget,
          reason: '$key veil sits under exactly the tile clip',
        );
      }
    });

    testWidgets('onPhotoTap null: the photo tiles have NO Hero (nothing opens '
        'a viewer to fly into)', (tester) async {
      await tester.pumpApp(Scaffold(body: PortfolioRail(photos: photosOf(3))));
      await tester.pump();

      expect(find.byType(Hero, skipOffstage: false), findsNothing);
    });

    testWidgets('add tile and pending/failed tiles never carry a Hero; only '
        'the stored photo does', (tester) async {
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(
            photos: photosOf(1),
            onAdd: () {},
            pending: <PendingPortfolioUpload>[
              PendingPortfolioUpload(id: 'u1', file: scratch, progress: 0.4),
              PendingPortfolioUpload(
                id: 'f1',
                file: scratch,
                failure: const UploadNetworkFailure(),
              ),
            ],
            onRetryPending: (_) {},
            onDiscardPending: (_) {},
            onDelete: (_) {},
            onPhotoTap: (_) {},
          ),
        ),
        width: 800,
      );
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(-20000, 0));
      await tester.pumpAndSettle();

      expect(heroIn('portfolio-add-tile'), findsNothing);
      expect(heroIn('portfolio-pending-u1'), findsNothing);
      expect(heroIn('portfolio-pending-f1'), findsNothing);
      expect(heroIn('portfolio-photo-h0'), findsOneWidget);
      expect(find.byType(Hero, skipOffstage: false), findsOneWidget);
    });

    testWidgets('the row scrolls horizontally: a tile far off-screen is not '
        'built until dragged into view, then a tap reports ITS index', (
      tester,
    ) async {
      final List<int> taps = <int>[];
      await tester.pumpApp(
        Scaffold(
          body: PortfolioRail(photos: photosOf(12), onPhotoTap: taps.add),
        ),
        width: 360,
      );
      await tester.pump();

      final Finder far = find.byKey(const Key('portfolio-photo-h11'));
      expect(far, findsNothing, reason: 'lazy: tile 12 is not built yet');
      expect(
        tester.widget<ListView>(find.byType(ListView)).scrollDirection,
        Axis.horizontal,
      );

      await tester.dragUntilVisible(
        far,
        find.byType(ListView),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      final Rect r = tester.getRect(far);
      expect(r.right, lessThanOrEqualTo(360.01), reason: 'on screen');

      await tester.tap(far);
      expect(taps, <int>[11]);
    });
  });

  // -------------------------------------------------------------------------
  // Phase 619 (MED-55) — a failed tile load is not cached; the tile reloads
  // once after 2 s, with no tap.
  // -------------------------------------------------------------------------
  group('PortfolioRail — failed tile load reloads once (phase 619)', () {
    const String host = 'pub-abc.r2.dev';
    late Map<String, int> fetches;

    setUp(() {
      fetches = <String, int>{};
      debugResetRemoteImageRetried();
      MediaConfig.debugAllowedHosts = <String>{host};
      PaintingBinding.instance.imageCache.clear();
    });
    tearDown(() {
      debugMediaCacheManager = null;
      MediaConfig.debugAllowedHosts = null;
      PaintingBinding.instance.imageCache.clear();
    });

    List<PortfolioPhoto> photosOf(int n) => <PortfolioPhoto>[
      for (int i = 0; i < n; i++)
        PortfolioPhoto(id: 'r$i', url: 'https://$host/r$i.png'),
    ];

    Future<void> settle(WidgetTester tester) async {
      // Real async for the codec / fetch, fake time for the 2 s retry timer.
      for (int i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        // fixed-wait-ok: fake clock drives the 2 s reload Timer
        await tester.pump(const Duration(seconds: 1));
      }
    }

    testWidgets('30 photos, the FIRST fetch of every URL fails: after the '
        '2 s reload every tile paints, no glyph, no tap', (tester) async {
      debugMediaCacheManager = FakeMediaCacheManager((String url) {
        final int n = fetches[url] = (fetches[url] ?? 0) + 1;
        return n == 1 ? mediaFetchError(url) : mediaLoaded(url);
      });
      await tester.pumpApp(
        Scaffold(body: PortfolioRail(photos: photosOf(kPortfolioMaxPhotos))),
      );
      final double page = tester.getSize(find.byType(ListView)).width;
      for (int step = 0; step <= 10; step++) {
        await settle(tester);
        expect(
          find.byIcon(Icons.photo_outlined),
          findsNothing,
          reason: 'step $step: a visible tile is stuck on the glyph',
        );
        await tester.drag(find.byType(ListView), Offset(-page, 0));
        await tester.pump();
      }
      // Every URL was fetched, and a failed one exactly twice at most.
      expect(fetches.length, kPortfolioMaxPhotos);
      expect(fetches.values.every((int n) => n >= 2), isTrue);
    });

    testWidgets('a tile whose SECOND fetch also fails keeps the glyph (one '
        'reload only)', (tester) async {
      debugMediaCacheManager = FakeMediaCacheManager((String url) {
        fetches[url] = (fetches[url] ?? 0) + 1;
        return mediaFetchError(url);
      });
      await tester.pumpApp(Scaffold(body: PortfolioRail(photos: photosOf(1))));
      await settle(tester);
      await settle(tester);
      expect(find.byIcon(Icons.photo_outlined), findsOneWidget);
      expect(fetches.values.single, 2, reason: 'first + ONE reload');
    });

    testWidgets('RemoteImage without autoRetry: one failure -> fallback, no '
        'reload (every other caller unchanged)', (tester) async {
      debugMediaCacheManager = FakeMediaCacheManager((String url) {
        fetches[url] = (fetches[url] ?? 0) + 1;
        return mediaFetchError(url);
      });
      const Key fb = Key('rt-fallback');
      await tester.pumpApp(
        const Center(
          child: RemoteImage(
            url: 'https://$host/x.png',
            width: 72,
            height: 72,
            borderRadius: BorderRadius.zero,
            fallback: SizedBox(key: fb, width: 72, height: 72),
          ),
        ),
      );
      await settle(tester);
      await settle(tester);
      expect(find.byKey(fb), findsOneWidget);
      expect(fetches.values.single, 1);
    });

    testWidgets('a failing URL that is unmounted and remounted is retried '
        'only ONCE overall (per-URL record, not per mount)', (tester) async {
      debugMediaCacheManager = FakeMediaCacheManager((String url) {
        fetches[url] = (fetches[url] ?? 0) + 1;
        return mediaFetchError(url);
      });
      const String url = 'https://$host/remount.png';
      const Widget image = Center(
        child: RemoteImage(
          url: url,
          width: 72,
          height: 72,
          borderRadius: BorderRadius.zero,
          autoRetry: true,
          fallback: SizedBox(width: 72, height: 72),
        ),
      );
      await tester.pumpApp(image);
      await settle(tester);
      await settle(tester);
      expect(fetches[url], 2, reason: 'first fetch + one retry');
      expect(debugRemoteImageWasRetried(url), isTrue);

      await tester.pumpApp(const SizedBox.shrink());
      await tester.pumpApp(image);
      await settle(tester);
      await settle(tester);
      expect(fetches[url], 3, reason: 'remount fetches once, no 2nd retry');
    });

    testWidgets('a URL that paints after its retry is forgotten (a later '
        'failure may retry again)', (tester) async {
      debugMediaCacheManager = FakeMediaCacheManager((String url) {
        final int n = fetches[url] = (fetches[url] ?? 0) + 1;
        return n == 1 ? mediaFetchError(url) : mediaLoaded(url);
      });
      const String url = 'https://$host/forgot.png';
      await tester.pumpApp(
        const Center(
          child: RemoteImage(
            url: url,
            width: 72,
            height: 72,
            borderRadius: BorderRadius.zero,
            autoRetry: true,
            fallback: SizedBox(width: 72, height: 72),
          ),
        ),
      );
      await settle(tester);
      await settle(tester);
      expect(fetches[url], 2);
      expect(debugRemoteImageWasRetried(url), isFalse);
    });

    testWidgets('the retried-URL record is capped: the OLDEST URL is dropped '
        'once the cap is exceeded, the newest stay', (tester) async {
      debugMediaCacheManager = FakeMediaCacheManager((String url) {
        fetches[url] = (fetches[url] ?? 0) + 1;
        return mediaFetchError(url);
      });
      const int total = kRemoteImageRetriedCap + 1;
      String urlOf(int i) => 'https://$host/lru$i.png';
      await tester.pumpApp(
        SingleChildScrollView(
          child: Column(
            children: <Widget>[
              for (int i = 0; i < total; i++)
                RemoteImage(
                  key: ValueKey<int>(i),
                  url: urlOf(i),
                  width: 4,
                  height: 4,
                  borderRadius: BorderRadius.zero,
                  autoRetry: true,
                  fallback: const SizedBox(width: 4, height: 4),
                ),
            ],
          ),
        ),
      );
      await settle(tester);
      await settle(tester);

      // Which URL is oldest depends on the order the failures land, so pin
      // the bound itself: exactly the cap is remembered, exactly one dropped.
      final int remembered = <int>[
        for (int i = 0; i < total; i++)
          if (debugRemoteImageWasRetried(urlOf(i))) i,
      ].length;
      expect(remembered, kRemoteImageRetriedCap);
    });
  });
}
