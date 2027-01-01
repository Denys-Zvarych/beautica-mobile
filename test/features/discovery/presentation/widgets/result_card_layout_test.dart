// Phase 760 — the shared result-card tree (`ResultCardLayout`), through both
// cards: the photo row, its gestures, the viewer wiring and the services rule.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/features/moderation/presentation/widgets/report_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/master_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/result_rating_row.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/salon_result_card.dart';
import 'package:beautica_mobile/features/favorites/application/favorite_toggle_notifier.dart';
import 'package:beautica_mobile/features/favorites/domain/favorite_target.dart';
import 'package:beautica_mobile/features/master/application/public_master_portfolio_provider.dart';
import 'package:beautica_mobile/features/salon/application/salon_portfolio_notifier.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/fake_media_cache.dart';
import '../../../../helpers/pump_app.dart';

import '../../../../helpers/field_focus.dart';

class _AuthFreeFavoriteToggleNotifier extends FavoriteToggleNotifier {
  @override
  Map<FavoriteTarget, FavoriteEntry> build() =>
      const <FavoriteTarget, FavoriteEntry>{};
}

class _SignedIn extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'u1',
      email: 'client@example.com',
      role: UserRole.client,
      firstName: 'T',
      lastName: 'C',
    ),
    accessToken: 'token',
  );
}

class _SignedOut extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();
}

List<PortfolioPhoto> _photos(int n, [String prefix = 'p']) => <PortfolioPhoto>[
  for (int i = 0; i < n; i++)
    PortfolioPhoto(id: '$prefix$i', url: 'https://bad.example/$i.jpg'),
];

MasterSearchItem _master({
  int photos = 0,
  int? photoCount,
  String firstName = 'Олена',
  double price = 500,
  double? priceMax,
  int reviews = 124,
}) => MasterSearchItem(
  masterId: 'm1',
  firstName: firstName,
  lastName: 'Коваль',
  avatarUrl: null,
  avgRating: 4.8,
  reviewCount: reviews,
  cityLabel: 'Київ',
  districtLabel: 'Печерський',
  minEffectivePrice: price,
  priceMax: priceMax,
  street: null,
  buildingNo: null,
  locationNote: null,
  addressLine: 'вул. Саксаганського, 24',
  servicesLine: 'Манікюр · Педикюр',
  photos: _photos(photos),
  photoCount: photoCount ?? photos,
);

SalonSearchItem _salon({int photos = 0, int? reviews, int? photoCount}) =>
    SalonSearchItem(
      salonId: 's1',
      name: 'Камелія',
      avatarUrl: null,
      avgRating: reviews == null ? null : 4.6,
      reviewCount: reviews,
      cityLabel: 'Львів',
      districtLabel: null,
      priceMin: 200,
      priceMax: 800,
      street: null,
      buildingNo: null,
      locationNote: null,
      servicesLine: 'Стрижка',
      photos: _photos(photos, 's'),
      photoCount: photoCount ?? photos,
    );

/// Portfolio reads, by id, so «nothing before a tap» is observable.
final List<String> _reads = <String>[];

Future<List<String>> _pump(
  WidgetTester tester,
  Widget card, {
  bool signedIn = true,
  List<PortfolioPhoto>? portfolio,
  double? width,
  double? textScale,
  double hostPadding = 0,
  // Non-null → these replace the two delegate fakes, so the REAL portfolio
  // providers (with their cache window) run over fake repositories.
  List<Object>? portfolioOverrides,
  // A text field above the card, for the keyboard tests (778 D9).
  bool withField = false,
}) async {
  _reads.clear();
  final List<String> pushed = <String>[];
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          // The app keeps the session watched (router); the card only reads it.
          body: Consumer(
            builder: (_, WidgetRef ref, _) {
              ref.watch(authProvider);
              return ListView(
                padding: EdgeInsets.symmetric(horizontal: hostPadding),
                children: <Widget>[
                  if (withField) const TextField(key: Key('other_field')),
                  card,
                ],
              );
            },
          ),
        ),
      ),
      for (final String path in <String>['/masters/:id', '/salons/:id'])
        GoRoute(
          path: path,
          builder: (_, GoRouterState s) {
            pushed.add(s.uri.toString());
            return const Scaffold(body: SizedBox(key: Key('profile_stub')));
          },
        ),
    ],
  );
  if (width != null) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  if (textScale != null) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpRoutedApp(
    router,
    overrides: <Object>[
      favoriteToggleProvider.overrideWith(_AuthFreeFavoriteToggleNotifier.new),
      authProvider.overrideWith(signedIn ? _SignedIn.new : _SignedOut.new),
      ...portfolioOverrides ??
          <Object>[
            publicMasterPortfolioProvider.overrideWith((ref, String id) async {
              _reads.add('master:$id');
              return portfolio ?? <PortfolioPhoto>[];
            }),
            salonPortfolioProvider.overrideWith((ref, String id) async {
              _reads.add('salon:$id');
              return portfolio ?? <PortfolioPhoto>[];
            }),
          ],
    ],
  );
  await tester.pumpAndSettle();
  return pushed;
}

class _MockMediaRepository extends Mock implements MediaUploadRepository {}

class _MockSalonRepository extends Mock implements SalonRepository {}

Finder _tile(String id) => find.byKey(Key('portfolio-photo-$id'));

PortfolioPhotoViewer _viewer(WidgetTester tester) =>
    tester.widget<PortfolioPhotoViewer>(find.byType(PortfolioPhotoViewer));

void main() {
  group('photo row', () {
    testWidgets('no photos → no row', (tester) async {
      await _pump(tester, MasterResultCard(master: _master()));
      expect(find.byKey(const Key('portfolio-photo-p0')), findsNothing);
      expect(find.byType(ListView), findsOneWidget); // the host list only
    });

    testWidgets('a photo tap opens ONLY the viewer, at that photo', (
      tester,
    ) async {
      final List<String> pushed = await _pump(
        tester,
        MasterResultCard(master: _master(photos: 3)),
      );
      await tester.tap(_tile('p1'));
      await tester.pumpAndSettle();
      expect(_viewer(tester).initialIndex, 1);
      expect(pushed, isEmpty);
      expect(_reads, isEmpty);
    });

    testWidgets('the empty end of a short row opens the profile', (
      tester,
    ) async {
      final List<String> pushed = await _pump(
        tester,
        SalonResultCard(salon: _salon(photos: 1)),
      );
      final Rect tile = tester.getRect(_tile('s0'));
      await tester.tapAt(Offset(tile.right + 60, tile.center.dy));
      await tester.pumpAndSettle();
      expect(pushed, <String>['/salons/s1']);
      expect(find.byType(PortfolioPhotoViewer), findsNothing);
    });

    testWidgets('the gap between two photos opens the profile', (tester) async {
      final List<String> pushed = await _pump(
        tester,
        MasterResultCard(master: _master(photos: 3)),
      );
      final Rect first = tester.getRect(_tile('p0'));
      await tester.tapAt(Offset(first.right + 2, first.center.dy));
      await tester.pumpAndSettle();
      expect(pushed, <String>['/masters/m1']);
    });

    testWidgets('14 photos: «+4» on the 10th, the viewer counts 14 and loads '
        'the rest only after the tap', (tester) async {
      await _pump(
        tester,
        MasterResultCard(master: _master(photos: 10, photoCount: 14)),
        portfolio: _photos(14),
      );
      expect(_reads, isEmpty);
      await tester.drag(_tile('p1'), const Offset(-2000, 0));
      await tester.pumpAndSettle();
      expect(find.text('+4'), findsOneWidget);
      expect(_tile('p10'), findsNothing);
      await tester.tap(_tile('p9'));
      await tester.pumpAndSettle();
      expect(_reads, <String>['master:m1']);
      expect(_viewer(tester).totalCount, 14);
      expect(find.text('10 / 14'), findsOneWidget);
    });

    testWidgets('10 of 10: no «+N», no portfolio request', (tester) async {
      await _pump(
        tester,
        SalonResultCard(salon: _salon(photos: 10)),
        portfolio: _photos(10, 's'),
      );
      await tester.drag(_tile('s1'), const Offset(-2000, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('+'), findsNothing);
      await tester.tap(_tile('s9'));
      await tester.pumpAndSettle();
      expect(_reads, isEmpty);
      expect(_viewer(tester).rest, isNull);
    });
  });

  // A failed load must not be what the next tap gets for the whole cache
  // window of the portfolio providers.
  group('a failed rest load is retried by the next tap', () {
    for (final bool isSalon in <bool>[false, true]) {
      testWidgets(isSalon ? 'salon' : 'master', (tester) async {
        final _MockMediaRepository media = _MockMediaRepository();
        final _MockSalonRepository salons = _MockSalonRepository();
        int calls = 0;
        Future<List<PortfolioPhoto>> answer(Invocation _) async {
          if (++calls == 1) throw const NotFoundFailure();
          return _photos(14, isSalon ? 's' : 'p');
        }

        when(() => media.getMasterPortfolio('m1')).thenAnswer(answer);
        when(() => salons.getSalonPortfolio('s1')).thenAnswer(answer);
        await _pump(
          tester,
          isSalon
              ? SalonResultCard(salon: _salon(photos: 10, photoCount: 14))
              : MasterResultCard(master: _master(photos: 10, photoCount: 14)),
          portfolioOverrides: <Object>[
            mediaUploadRepositoryProvider.overrideWithValue(media),
            salonRepositoryProvider.overrideWithValue(salons),
            portfolioCacheTtlProvider.overrideWithValue(kPortfolioCacheTtl),
          ],
        );
        final Finder first = _tile(isSalon ? 's0' : 'p0');

        await tester.tap(first);
        await tester.pumpAndSettle();
        expect(find.text('1 / 10'), findsOneWidget);
        await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
        await tester.pumpAndSettle();

        await tester.tap(first);
        await tester.pumpAndSettle();
        expect(find.text('1 / 14'), findsOneWidget);
        expect(calls, 2);

        // A successful load stays cached.
        await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
        await tester.pumpAndSettle();
        await tester.tap(first);
        await tester.pumpAndSettle();
        expect(find.text('1 / 14'), findsOneWidget);
        expect(calls, 2);
      });
    }
  });

  group('report (D4)', () {
    for (final bool signedIn in <bool>[true, false]) {
      testWidgets('signed in: $signedIn', (tester) async {
        await _pump(
          tester,
          SalonResultCard(salon: _salon(photos: 2)),
          signedIn: signedIn,
        );
        await tester.tap(_tile('s0'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(PortfolioPhotoViewer.reportKey),
          signedIn ? findsOneWidget : findsNothing,
        );
        // The same two calls as on the public profile.
        expect(
          _viewer(tester).onReport,
          signedIn ? reportPortfolioPhoto : isNull,
        );
        expect(
          _viewer(tester).isReported,
          signedIn ? isPortfolioPhotoReported : isNull,
        );
      });
    }
  });

  group('services line (D12)', () {
    for (final (String name, SearchFilters? filters, bool shown)
        in <(String, SearchFilters?, bool)>[
          ('no filters', null, true),
          (
            'one service',
            const SearchFilters(serviceTypeSlugs: <String>{'a'}),
            false,
          ),
          (
            'two services',
            const SearchFilters(serviceTypeSlugs: <String>{'a', 'b'}),
            true,
          ),
          ('category only', const SearchFilters(categoryKey: 'nails'), true),
          ('text only', const SearchFilters(query: 'ман'), true),
        ]) {
      testWidgets('$name → ${shown ? 'shown' : 'hidden'}', (tester) async {
        await _pump(
          tester,
          Column(
            children: <Widget>[
              MasterResultCard(master: _master(), activeFilters: filters),
              SalonResultCard(salon: _salon(), activeFilters: filters),
            ],
          ),
        );
        final Matcher m = shown ? findsOneWidget : findsNothing;
        expect(find.byKey(const Key('master_card_services')), m);
        expect(find.byKey(const Key('salon_card_services')), m);
      });
    }
  });

  group('salon rating (D10, D13)', () {
    testWidgets('shown with reviews', (tester) async {
      await _pump(tester, SalonResultCard(salon: _salon(reviews: 7)));
      expect(find.text('4,6'), findsOneWidget);
    });

    testWidgets('no reviews: «Без відгуків» and no rating, on a master and a '
        'salon alike', (tester) async {
      await _pump(
        tester,
        Column(
          children: <Widget>[
            MasterResultCard(master: _master(reviews: 0)),
            SalonResultCard(salon: _salon(reviews: 0)),
          ],
        ),
      );
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(SalonResultCard)),
      );
      expect(find.text(l10n.searchResultNoReviews), findsNWidgets(2));
      expect(find.text('4,6'), findsNothing);
      expect(find.text('4,8'), findsNothing);
    });
  });

  // Phase 760 — «Failure cases» of the phase doc.
  group('row gestures', () {
    testWidgets('a fast double tap on a photo opens one viewer', (
      tester,
    ) async {
      await _pump(tester, MasterResultCard(master: _master(photos: 3)));
      await tester.tap(_tile('p1'));
      await tester.tap(_tile('p1'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        find.byType(PortfolioPhotoViewer, skipOffstage: false),
        findsOneWidget,
      );
      await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
      await tester.pumpAndSettle();
      expect(
        find.byType(PortfolioPhotoViewer, skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('a photo tap and a card tap in one frame open one page', (
      tester,
    ) async {
      final List<String> pushed = await _pump(
        tester,
        MasterResultCard(master: _master(photos: 3)),
      );
      await tester.tap(_tile('p1'));
      await tester.tap(
        find.byKey(const Key('master_card_name')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
      expect(pushed, isEmpty);
    });

    testWidgets(
      'a sideways drag moves the row only, a vertical drag the list',
      (tester) async {
        final List<String> pushed = await _pump(
          tester,
          Column(
            children: <Widget>[
              for (int i = 0; i < 6; i++)
                MasterResultCard(
                  key: ValueKey<int>(i),
                  master: _master(
                    photos: 8,
                  ).copyWith(masterId: 'm$i', photos: _photos(8, 'm$i-')),
                ),
            ],
          ),
          width: 360,
        );
        final ScrollPosition list = Scrollable.of(
          tester.element(find.byType(MasterResultCard).first),
        ).position;
        ScrollPosition row() =>
            Scrollable.of(tester.element(_tile('m0-1'))).position;

        await tester.drag(_tile('m0-1'), const Offset(-80, 0));
        await tester.pumpAndSettle();
        final double offset = row().pixels;
        expect(offset, greaterThan(0));
        expect(list.pixels, 0);

        await tester.drag(_tile('m0-1'), const Offset(0, -120));
        await tester.pumpAndSettle();
        expect(list.pixels, greaterThan(0));
        expect(row().pixels, offset);
        expect(pushed, isEmpty);
        expect(find.byType(PortfolioPhotoViewer), findsNothing);
      },
    );
  });

  testWidgets('a photo that fails to load keeps the card its height', (
    tester,
  ) async {
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    final FakeMediaCacheManager cache = FakeMediaCacheManager(
      mediaLoadingForever,
    );
    debugMediaCacheManager = cache;
    addTearDown(() {
      MediaConfig.debugAllowedHosts = null;
      debugMediaCacheManager = null;
    });
    MasterResultCard card(String prefix) => MasterResultCard(
      master: _master().copyWith(
        photos: <PortfolioPhoto>[
          PortfolioPhoto(
            id: '${prefix}0',
            url: 'https://media.test/$prefix.jpg',
          ),
        ],
        photoCount: 1,
      ),
    );
    await _pump(tester, card('loading'));
    final double loading = tester.getSize(find.byType(MasterResultCard)).height;
    expect(cache.getFileStreamCalls, greaterThan(0));

    cache.responder = mediaFetchError;
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, card('broken'));
    // fixed-wait-ok: the one automatic retry of a failed photo (MED-55)
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(MasterResultCard)).height, loading);
    expect(_tile('broken0'), findsOneWidget);
  });

  testWidgets('the salon card reads the SALON\'s portfolio for the rest '
      '(MED-09)', (tester) async {
    await _pump(
      tester,
      SalonResultCard(salon: _salon(photos: 10, photoCount: 14)),
      portfolio: _photos(14, 's'),
    );
    await tester.tap(_tile('s0'));
    await tester.pumpAndSettle();
    expect(_reads, <String>['salon:s1']);
    expect(find.text('1 / 14'), findsOneWidget);
  });

  testWidgets('semantics: the header is one button, photos are separate', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _pump(tester, MasterResultCard(master: _master(photos: 1)));
    final SemanticsNode header = tester.getSemantics(
      find.byKey(const Key('master_card_name')),
    );
    expect(header, isSemantics(isButton: true, hasTapAction: true));
    final SemanticsNode photo = tester.getSemantics(_tile('p0'));
    expect(photo, isSemantics(isButton: true, isImage: true));
    expect(photo.id, isNot(header.id));
    expect(header.label, isNot(contains(photo.label)));
    handle.dispose();
  });

  group('no overflow with a long name and a long price', () {
    for (final double width in <double>[320, 360, 414]) {
      for (final double scale in <double>[1.0, 1.3]) {
        testWidgets('${width.toInt()}dp x$scale', (tester) async {
          // pumpRoutedApp's overflow guard fails the test on any overflow.
          await _pump(
            tester,
            MasterResultCard(
              master: _master(
                photos: 10,
                photoCount: 30,
                firstName: 'Олександра-Мирослава Костянтинівна',
                price: 12000,
                priceMax: 35000,
              ),
            ),
            width: width,
            textScale: scale,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  // D15 — one row when both fit, else the rating whole below, at the start.
  group('price and rating (D15)', () {
    Finder text(String data) => find.text(data);

    void expectComplete(WidgetTester tester, Finder finder) => expect(
      tester.renderObject<RenderParagraph>(finder).didExceedMaxLines,
      isFalse,
    );

    testWidgets('short price: one line at 360dp', (tester) async {
      await _pump(
        tester,
        MasterResultCard(master: _master(price: 5, reviews: 1)),
        width: 360,
        hostPadding: 24,
      );
      final Rect price = tester.getRect(text('5 ₴'));
      final Rect rating = tester.getRect(find.byType(ResultRatingRow));
      expect(rating.center.dy, moreOrLessEquals(price.center.dy, epsilon: 2));
      expect(rating.left, greaterThan(price.right));
    });

    testWidgets('long range at 320dp x1.3: the rating is below, both whole', (
      tester,
    ) async {
      await _pump(
        tester,
        MasterResultCard(master: _master(price: 12000, priceMax: 35000)),
        width: 320,
        textScale: 1.3,
        hostPadding: 24,
      );
      final Finder price = text('12000–35000 ₴');
      final Finder count = find.textContaining('124');
      final Rect priceRect = tester.getRect(price);
      final Rect rating = tester.getRect(find.byType(ResultRatingRow));
      expect(rating.top, greaterThanOrEqualTo(priceRect.bottom));
      expect(rating.left, priceRect.left);
      expectComplete(tester, price);
      expectComplete(tester, count);
    });
  });

  // D16 — the rest fails or never answers.
  group('rest of the portfolio does not arrive (D16)', () {
    Future<Completer<List<PortfolioPhoto>>> open(WidgetTester tester) async {
      final Completer<List<PortfolioPhoto>> rest =
          Completer<List<PortfolioPhoto>>();
      await _pump(
        tester,
        SalonResultCard(salon: _salon(photos: 10, photoCount: 14)),
        portfolioOverrides: <Object>[
          salonPortfolioProvider.overrideWith((ref, String id) => rest.future),
        ],
      );
      await tester.tap(_tile('s0'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 14'), findsOneWidget);
      return rest;
    }

    testWidgets('fails: the first photos stay', (tester) async {
      final Completer<List<PortfolioPhoto>> rest = await open(tester);
      rest.completeError(const NotFoundFailure());
      await tester.pumpAndSettle();
      expect(find.text('1 / 10'), findsOneWidget);
      expect(find.byKey(PortfolioPhotoViewer.pagerKey), findsOneWidget);
    });

    testWidgets('never answers: after 15 s the count falls, a late answer '
        'changes nothing', (tester) async {
      final Completer<List<PortfolioPhoto>> rest = await open(tester);
      // fixed-wait-ok: crosses the 15 s rest timeout (D16)
      await tester.pump(const Duration(seconds: 14));
      expect(find.text('1 / 14'), findsOneWidget);
      // fixed-wait-ok: crosses the 15 s rest timeout (D16)
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('1 / 10'), findsOneWidget);
      rest.complete(_photos(14, 's'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 10'), findsOneWidget);
    });
  });

  testWidgets('the row builds about one tile past the card (D6)', (
    tester,
  ) async {
    await _pump(
      tester,
      MasterResultCard(master: _master(photos: 10)),
      width: 360,
      hostPadding: 24,
    );
    expect(find.byType(PortfolioTile, skipOffstage: false), findsNWidgets(5));
  });

  group('the keyboard does not come back (778 D9)', () {
    const Key field = Key('other_field');

    Future<void> typeSomething(WidgetTester tester) async {
      await tester.enterText(find.byKey(field), 'ма');
      await tester.pump();
      expect(fieldHasFocus(tester, find.byKey(field)), isTrue);
    }

    testWidgets('after the profile', (tester) async {
      await _pump(
        tester,
        MasterResultCard(master: _master(photos: 1)),
        withField: true,
      );
      await typeSomething(tester);

      await tester.tap(find.byKey(const Key('master_card_m1')));
      await tester.pumpAndSettle();
      GoRouter.of(tester.element(find.byKey(const Key('profile_stub')))).pop();
      await tester.pumpAndSettle();

      expect(fieldHasFocus(tester, find.byKey(field)), isFalse);
    });

    testWidgets('after a photo', (tester) async {
      await _pump(
        tester,
        MasterResultCard(master: _master(photos: 1)),
        withField: true,
      );
      await typeSomething(tester);

      await tester.tap(_tile('p0'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
      await tester.pumpAndSettle();

      expect(fieldHasFocus(tester, find.byKey(field)), isFalse);
    });
  });
}
