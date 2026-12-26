// Phase 663 — the setup hub screen (`/master/setup`).
//
// Real setupHubProvider + real readiness hints + real BookingLinkCard over the
// fake world in `setup_hub_test_world.dart`; go_router with stub task routes.
// Finders are Keys / ARB strings, never raw Ukrainian literals.

import 'dart:async';

import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/widgets/booking_link_card.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/setup/setup_hub_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/fakes/fake_notification_repository.dart'
    show FixedRoleAuth;
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/velvet_snack_matchers.dart';
import 'setup_hub_test_world.dart';

class _MockLinks extends Mock implements BookingLinksRepository {}

class _MockClipboard extends Mock implements ClipboardService {}

/// The REAL hints notifier, counting how many times it is (re)built.
class _CountingHints extends BookingLinkSetupHintsNotifier {
  static int builds = 0;

  @override
  BookingLinkSetupHints build(
    BookingLinkKind kind,
    String salonId,
    String userId,
  ) {
    builds++;
    return super.build(kind, salonId, userId);
  }
}

const BookingLink _link = BookingLink(
  kind: BookingLinkKind.master,
  slug: 'olena-x7k2',
  url: 'https://beautica.app/book/olena-x7k2',
  displayName: 'Олена',
  // The server flag lags a just-saved task; the hub must not show a warning.
  bookable: false,
);

void main() {
  late HubWorld world;
  late _MockLinks links;
  late _MockClipboard clipboard;
  late List<String> visited;

  setUp(() {
    world = HubWorld();
    links = _MockLinks();
    clipboard = _MockClipboard();
    visited = <String>[];
    when(() => links.getMine()).thenAnswer(
      (_) async =>
          const BookingLinks(shareEnabled: true, links: <BookingLink>[_link]),
    );
    when(() => clipboard.copyText(any())).thenAnswer((_) async => true);
  });

  GoRoute stub(String path) => GoRoute(
    path: path,
    builder: (_, GoRouterState s) {
      visited.add(s.uri.toString());
      return Scaffold(
        body: Column(
          children: <Widget>[
            Text('stub:$path', key: const Key('stub-title')),
            Builder(
              builder: (BuildContext context) => TextButton(
                key: const Key('stub-save'),
                onPressed: () => context.pop(true),
                child: const Text('save'),
              ),
            ),
            Builder(
              builder: (BuildContext context) => TextButton(
                key: const Key('stub-back'),
                onPressed: () => context.pop(),
                child: const Text('back'),
              ),
            ),
          ],
        ),
      );
    },
  );

  Future<GoRouter> pump(
    WidgetTester tester, {
    bool registration = true,
    List<Object> extraOverrides = const <Object>[],
    Size size = const Size(800, 2600),
  }) async {
    // Tall surface by default; the one-screen-fit tests pass a phone size.
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GoRouter router = GoRouter(
      initialLocation: registration
          ? RouteNames.masterSetupFromRegistration
          : '/start',
      routes: <RouteBase>[
        GoRoute(
          path: '/start',
          builder: (_, _) => const Scaffold(body: SizedBox(key: Key('start'))),
        ),
        GoRoute(
          path: RouteNames.masterSetup,
          builder: (_, GoRouterState s) => SetupHubScreen(
            fromRegistration:
                s.uri.queryParameters[RouteNames.setupEntryParam] ==
                RouteNames.setupEntryRegistration,
          ),
        ),
        stub(RouteNames.scheduleWeeklyEditor),
        stub(RouteNames.serviceSetup),
        stub(RouteNames.masterEditPersonal),
        stub(RouteNames.masterSetupPhotos),
        stub(RouteNames.masterSchedule),
        stub(RouteNames.masterProfile),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        authProvider.overrideWith(
          () => FixedRoleAuth(UserRole.independentMaster),
        ),
        bookingLinksRepositoryProvider.overrideWithValue(links),
        clipboardServiceProvider.overrideWithValue(clipboard),
        ...hubWorldOverrides((_) => world),
        ...extraOverrides,
      ],
    );
    await tester.pumpAndSettle();
    if (!registration) {
      unawaited(router.push(RouteNames.masterSetup));
      await tester.pumpAndSettle();
    }
    return router;
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(SetupHubScreen)));

  String? bodyText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('hub-status-body'))).data;

  String ringLabel(WidgetTester tester) =>
      tester.getSemantics(find.byKey(const Key('hub-ring'))).label.trim();

  group('states', () {
    testWidgets('0 of 4: one not-ready line, four cards, the one CTA', (
      tester,
    ) async {
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(bodyText(tester), l10n.setupHubNotReadyBoth);
      expect(find.byKey(const Key('hub-status-title')), findsNothing);
      // i18n-finder-ok: absence probe for the REMOVED title copy.
      expect(find.text('Ще не готово до записів'), findsNothing);
      expect(find.text(l10n.setupHubRingCount(0, 4)), findsOneWidget);
      expect(find.text(l10n.setupHubRequiredNote(0)), findsOneWidget);
      // user 2026-12-16: no «Необов’язково» header, one CTA in every state.
      // i18n-finder-ok: absence probe for the REMOVED header copy.
      expect(find.text('Необов’язково'), findsNothing);
      expect(find.byKey(const Key('hub-profile')), findsOneWidget);
      expect(find.text(l10n.setupHubCtaProfile), findsOneWidget);
      expect(find.byKey(const Key('hub-next')), findsNothing);
      expect(find.byKey(const Key('hub-calendar')), findsNothing);
      for (final HubTask t in HubTask.values) {
        expect(find.byKey(Key('hub-task-${t.name}')), findsOneWidget);
      }
      expect(find.byType(BookingLinkCard), findsNothing);
      // Open cards show their captions, not a done summary.
      expect(find.text(l10n.setupHubTaskScheduleCaption), findsOneWidget);
      expect(find.text(l10n.setupHubTaskPhotosCaption), findsOneWidget);
    });

    testWidgets('«Фото» with only the avatar: half ring segment, names the '
        'missing part, not counted', (tester) async {
      world.avatarUrl = 'https://x.test/a.jpg';
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.text(l10n.setupHubTaskPhotosNeedWorks), findsOneWidget);
      expect(find.text(l10n.setupHubRingCount(0, 4)), findsOneWidget);
      expect(ringLabel(tester), l10n.setupHubRingSemantics(0, 4));
    });

    testWidgets('MAS-61: a title-only save shows the title as the «Про себе» '
        'caption; not done, ring segment empty', (tester) async {
      world.title = 'Колорист';
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      // i18n-finder-ok: the owner's own title is user data, not UI copy.
      expect(find.text('Колорист'), findsOneWidget);
      expect(find.text(l10n.setupHubTaskAboutCaption), findsNothing);
      expect(find.text(l10n.setupHubRingCount(0, 4)), findsOneWidget);
      expect(ringLabel(tester), l10n.setupHubRingSemantics(0, 4));
    });

    testWidgets('«Фото» with only work photos names the avatar', (
      tester,
    ) async {
      world.portfolio = 2;
      await pump(tester);
      expect(
        find.text(l10nOf(tester).setupHubTaskPhotosNeedAvatar),
        findsOneWidget,
      );
    });

    testWidgets('partial (schedule only): services line, 1 of 2', (
      tester,
    ) async {
      world.hasSchedule = true;
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(bodyText(tester), l10n.setupHubNotReadyServices);
      expect(find.text(l10n.setupHubRequiredNote(1)), findsOneWidget);
      // The done schedule card shows the summary, «Пн–Пт 9:00–18:00».
      expect(
        find.text(
          l10n.setupHubScheduleSummary(
            l10n.setupHubScheduleDaysRange(
              l10n.weekdayShortMon,
              l10n.weekdayShortFri,
            ),
            l10n.setupHubScheduleHoursRange('9:00', '18:00'),
          ),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('hub-profile')), findsOneWidget);
    });

    testWidgets('services only: the schedule line', (tester) async {
      world.hasServices = true;
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(bodyText(tester), l10n.setupHubNotReadySchedule);
      // ONE priced service: the server price, not a «від» floor (R2).
      expect(
        find.text(l10n.setupHubSummaryServicesPrice(1, '500 ₴')),
        findsOneWidget,
      );
    });

    testWidgets('bookable only: the compact link row, no setup hints', (
      tester,
    ) async {
      world
        ..hasSchedule = true
        ..hasServices = true;
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.byKey(const Key('hub-status-body')), findsNothing);
      expect(find.byKey(const Key('hub-status-title')), findsNothing);
      expect(find.byType(BookingLinkCard), findsOneWidget);
      final BookingLinkCard card = tester.widget(find.byType(BookingLinkCard));
      expect(card.compact, isTrue);
      expect(card.showCompactCaption, isFalse);
      expect(card.setupHints, isEmpty);
      expect(card.onSetup, isNull);
      expect(card.onRegenerate, isNull);
      expect(find.byKey(const Key('booking-link-compact')), findsOneWidget);
      // The caption now sits ABOVE the card, not inside it.
      expect(
        find.descendant(
          of: find.byKey(const Key('booking-link-compact')),
          matching: find.text(l10n.setupHubReadyTitle),
        ),
        findsNothing,
      );
      final Finder caption = find.byKey(const Key('hub-booking-link-caption'));
      expect(caption, findsOneWidget);
      expect(tester.widget<Text>(caption).data, l10n.setupHubReadyTitle);
      expect(
        tester.getBottomLeft(caption).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const Key('hub-booking-link'))).dy,
        ),
      );
      expect(
        tester.getSize(find.byKey(const Key('booking-link-compact'))).height,
        72,
      );
      // No not-bookable warning even though the cached flag says false.
      expect(find.text(l10n.bookingLinkNotBookableMaster), findsNothing);
      expect(find.byKey(const Key('hub-profile')), findsOneWidget);
      expect(ringLabel(tester), l10n.setupHubRingSemanticsReady(2, 4));
    });

    testWidgets('320 dp at 2.0x text: the link caption wraps above the card, '
        'whole and unclipped', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      world
        ..hasSchedule = true
        ..hasServices = true;
      await pump(tester, size: const Size(320, 740));
      final AppLocalizations l10n = l10nOf(tester);

      expect(tester.takeException(), isNull);
      final Finder captionFinder = find.byKey(
        const Key('hub-booking-link-caption'),
      );
      expect(captionFinder, findsOneWidget);
      final Rect card = tester.getRect(
        find.byKey(const Key('hub-booking-link')),
      );
      final Rect caption = tester.getRect(captionFinder);
      expect(caption.bottom, lessThanOrEqualTo(card.top));
      // Within the card's width (no horizontal clipping) and the screen.
      expect(caption.left, greaterThanOrEqualTo(card.left));
      expect(caption.right, lessThanOrEqualTo(card.right));
      expect(caption.top, greaterThanOrEqualTo(0));
      expect(card.bottom, lessThanOrEqualTo(740));
      // The full string renders: never ellipsized, never truncated.
      expect(tester.widget<Text>(captionFinder).data, l10n.setupHubReadyTitle);
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        captionFinder,
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      // At 2.0x on 320 dp the caption MUST wrap (>1 line); a production
      // maxLines: 1 + ellipsis would collapse it to one line / exceed.
      final Set<double> lineTops = paragraph
          .getBoxesForSelection(
            TextSelection(
              baseOffset: 0,
              extentOffset: l10n.setupHubReadyTitle.length,
            ),
          )
          .map((TextBox b) => b.top)
          .toSet();
      expect(lineTops.length, greaterThan(1));
      // The compact card keeps its 72 dp row at large text.
      expect(
        tester.getSize(find.byKey(const Key('booking-link-compact'))).height,
        72,
      );
    });

    testWidgets('4 of 4: the compact row and the summaries', (tester) async {
      world = HubWorld(
        hasSchedule: true,
        hasServices: true,
        avatarUrl: 'a',
        bio: 'b',
        portfolio: 2,
      );
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(ringLabel(tester), l10n.setupHubRingSemanticsReady(4, 4));
      expect(find.text(l10n.setupHubSummaryPhotos(2)), findsOneWidget);
      expect(find.byKey(const Key('booking-link-compact')), findsOneWidget);
      expect(find.byKey(const Key('hub-profile')), findsOneWidget);
    });

    testWidgets('ring semantics while setting up', (tester) async {
      world.hasSchedule = true;
      await pump(tester);
      expect(ringLabel(tester), l10nOf(tester).setupHubRingSemantics(1, 4));
    });

    testWidgets('no hub string claims search visibility (SRCH-30)', (
      tester,
    ) async {
      for (final HubWorld w in <HubWorld>[
        HubWorld(),
        HubWorld(hasSchedule: true, hasServices: true),
      ]) {
        world = w;
        await pump(tester);
        for (final Text t in tester.widgetList<Text>(find.byType(Text))) {
          expect(
            (t.data ?? '').toLowerCase(),
            isNot(contains('пошук')),
            reason: 'hub text «${t.data}»',
          );
        }
      }
    });

    testWidgets('a failing required source shows the error state with retry', (
      tester,
    ) async {
      world.failCatalog = true;
      await pump(tester);
      expect(find.byKey(const Key('hub-error')), findsOneWidget);
      expect(find.byKey(const Key('hub-profile')), findsNothing);
    });
  });

  group('chrome', () {
    testWidgets(
      '«Пізніше»: right edge is tappable, no Transform.translate ancestor',
      (tester) async {
        final GoRouter router = await pump(tester);
        final Finder later = find.byKey(const Key('hub-later'));
        expect(
          find.ancestor(
            of: later,
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w.runtimeType.toString() == '_TranslateTransform' ||
                  (w is Transform && w.transform.getTranslation().x != 0),
            ),
          ),
          findsNothing,
        );
        final Rect r = tester.getRect(later);
        await tester.tapAt(Offset(r.right - 1, r.center.dy));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, RouteNames.masterProfile);
      },
    );

    testWidgets(
      'registration entry: «Пізніше», no back arrow; goes to profile',
      (tester) async {
        final GoRouter router = await pump(tester);
        expect(find.byKey(const Key('hub-later')), findsOneWidget);
        expect(
          tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).onBack,
          isNull,
        );

        await tester.tap(find.byKey(const Key('hub-later')));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, RouteNames.masterProfile);
      },
    );

    testWidgets('registration entry: system back also leaves to the profile', (
      tester,
    ) async {
      final GoRouter router = await pump(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RouteNames.masterProfile);
    });

    testWidgets('registration entry, once bookable: no «Пізніше»', (
      tester,
    ) async {
      world
        ..hasSchedule = true
        ..hasServices = true;
      await pump(tester);
      expect(find.byKey(const Key('hub-later')), findsNothing);
    });

    testWidgets('pushed: back arrow, no «Пізніше»; back pops', (tester) async {
      final GoRouter router = await pump(tester, registration: false);
      expect(find.byKey(const Key('hub-later')), findsNothing);
      expect(
        tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).onBack,
        isNotNull,
      );
      tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).onBack!();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/start');
    });
  });

  group('actions', () {
    testWidgets('«Графік» card opens the weekly editor with ?from=setup; a '
        '`true` pop '
        're-builds the hints exactly once (invalidated)', (tester) async {
      _CountingHints.builds = 0;
      await pump(
        tester,
        extraOverrides: <Object>[
          bookingLinkSetupHintsProvider.overrideWith2((_) => _CountingHints()),
        ],
      );

      await tester.tap(find.byKey(const Key('hub-task-schedule')));
      await tester.pumpAndSettle();
      expect(visited.last, '${RouteNames.scheduleWeeklyEditor}?from=setup');

      final int before = _CountingHints.builds;
      expect(before, greaterThan(0));
      await tester.tap(find.byKey(const Key('stub-save')));
      await tester.pumpAndSettle();

      expect(_CountingHints.builds, before + 1);
    });

    testWidgets('a plain back (no save) leaves the hub unchanged', (
      tester,
    ) async {
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);
      await tester.tap(find.byKey(const Key('hub-task-schedule')));
      await tester.pumpAndSettle();
      world.hasSchedule = true; // a change the hub must NOT have re-read
      await tester.tap(find.byKey(const Key('stub-back')));
      await tester.pumpAndSettle();
      expect(bodyText(tester), l10n.setupHubNotReadyBoth);
    });

    testWidgets('«Послуги» card opens service setup with ?from=setup', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('hub-task-services')));
      await tester.pumpAndSettle();
      expect(visited.last, '${RouteNames.serviceSetup}?from=setup');
    });

    testWidgets('optional cards open their task routes (phases 664 / 666)', (
      tester,
    ) async {
      await pump(tester);
      final Map<String, String> expected = <String, String>{
        'photos': RouteNames.masterSetupPhotos,
        'about': '${RouteNames.masterEditPersonal}?from=setup&section=about',
      };
      for (final MapEntry<String, String> e in expected.entries) {
        await tester.ensureVisible(find.byKey(Key('hub-task-${e.key}')));
        await tester.tap(find.byKey(Key('hub-task-${e.key}')));
        await tester.pumpAndSettle();
        expect(visited.last, e.value, reason: e.key);
        // A plain back leaves the hub where it was.
        await tester.tap(find.byKey(const Key('stub-back')));
        await tester.pumpAndSettle();
        expect(find.byType(SetupHubScreen), findsOneWidget);
      }
      expect(visited, hasLength(2));
    });

    testWidgets('bookable: the compact copy writes the share link and shows '
        'the check', (tester) async {
      world
        ..hasSchedule = true
        ..hasServices = true;
      await pump(tester);

      final Finder copy = find.byKey(
        const Key('btn-booking-link-copy-olena-x7k2'),
      );
      await tester.tap(copy);
      await pumpVelvetSnackIn(tester);
      final String copied =
          verify(() => clipboard.copyText(captureAny())).captured.single
              as String;
      expect(copied, startsWith('https://beautica.app/book/olena-x7k2'));
      expect(copied, contains('s=c'));
      expect(find.byIcon(Icons.check_rounded), findsWidgets);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('«Перейти до профілю» goes to the profile in every state', (
      tester,
    ) async {
      final List<HubWorld> worlds = <HubWorld>[
        HubWorld(),
        HubWorld(hasSchedule: true),
        HubWorld(hasSchedule: true, hasServices: true),
        HubWorld(
          hasSchedule: true,
          hasServices: true,
          avatarUrl: 'a',
          bio: 'b',
          portfolio: 1,
        ),
      ];
      for (final HubWorld w in worlds) {
        world = w;
        final GoRouter router = await pump(tester);
        await tester.tap(find.byKey(const Key('hub-profile')));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, RouteNames.masterProfile);
      }
    });
  });

  group('one-screen fit (user 2026-12-16)', () {
    for (final Size size in const <Size>[Size(360, 800), Size(360, 690)]) {
      testWidgets('${size.width}x${size.height}: no scrolling, no overflow, '
          'ring 96..148, 60 dp cards', (tester) async {
        world = HubWorld(hasSchedule: true, hasServices: true);
        await pump(tester, size: size);

        // One tree for both modes: the scroll view exists but has nothing to
        // scroll when the content fits.
        expect(
          tester
              .state<ScrollableState>(find.byType(Scrollable))
              .position
              .maxScrollExtent,
          0,
        );
        expect(tester.takeException(), isNull);
        final double ring = tester
            .getSize(find.byKey(const Key('hub-ring')))
            .width;
        expect(ring, inInclusiveRange(96, 148));
        for (final HubTask t in HubTask.values) {
          expect(
            tester.getSize(find.byKey(Key('hub-task-${t.name}'))).height,
            60,
            reason: t.name,
          );
        }
        // The CTA is on screen.
        final Rect cta = tester.getRect(find.byKey(const Key('hub-profile')));
        expect(cta.bottom, lessThanOrEqualTo(size.height));
      });
    }

    testWidgets('crossing the scroll threshold keeps the ring State (no arc '
        'replay) and never overflows', (tester) async {
      world = HubWorld(hasSchedule: true, hasServices: true);
      await pump(tester, size: const Size(360, 690));
      final Finder tween = find.descendant(
        of: find.byKey(const Key('hub-ring')),
        matching: find.byWidgetPredicate(
          (Widget w) =>
              w.runtimeType.toString().startsWith('TweenAnimationBuilder'),
        ),
      );
      expect(tween, findsWidgets);
      final State<StatefulWidget> before = tester.state(tween.first);
      final double ringTall = tester
          .getSize(find.byKey(const Key('hub-ring')))
          .width;

      tester.view.physicalSize = const Size(360, 520);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.state(tween.first), same(before));
      expect(
        tester.getSize(find.byKey(const Key('hub-ring'))).width,
        isNot(ringTall),
      );

      tester.view.physicalSize = const Size(360, 690);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.state(tween.first), same(before));
    });

    testWidgets('R3/R4: at 1.3x text nothing overflows, the ring centre fits '
        'the inner disc and the title stops before «Пізніше»', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, size: const Size(360, 740));

      expect(tester.takeException(), isNull);
      final double ring = tester
          .getSize(find.byKey(const Key('hub-ring')))
          .width;
      final Rect centre = tester.getRect(find.byType(RingCenter));
      expect(centre.width, lessThanOrEqualTo(ring * 0.6 + 0.01));
      expect(centre.height, lessThanOrEqualTo(ring * 0.6 + 0.01));
      final Rect disc = tester
          .getRect(find.byKey(const Key('hub-ring')))
          .deflate(ring * 0.2);
      final Finder centreTexts = find.descendant(
        of: find.byType(RingCenter),
        matching: find.byType(Text),
      );
      for (int i = 0; i < centreTexts.evaluate().length; i++) {
        final Rect r = tester.getRect(centreTexts.at(i));
        expect(disc.inflate(0.5).contains(r.topLeft), isTrue);
        expect(disc.inflate(0.5).contains(r.bottomRight), isTrue);
      }
      final Rect title = tester.getRect(
        find.text(lookupAppLocalizations(const Locale('uk')).setupHubTitle),
      );
      final Rect later = tester.getRect(find.byKey(const Key('hub-later')));
      expect(title.right, lessThanOrEqualTo(later.left));
    });

    testWidgets('a short screen falls back to the scroll view', (tester) async {
      await pump(tester, size: const Size(360, 520));
      expect(find.byKey(const Key('hub-list')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
