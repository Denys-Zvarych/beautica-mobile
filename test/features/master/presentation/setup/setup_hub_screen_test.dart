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
import 'package:beautica_mobile/features/master/presentation/setup/setup_hub_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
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
  }) async {
    // Tall surface: the list is lazy, every card must be built.
    tester.view
      ..physicalSize = const Size(800, 2600)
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
        stub(RouteNames.masterSetupPortfolio),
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

  String? titleText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('hub-status-title'))).data;
  String? bodyText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('hub-status-body'))).data;

  String ringLabel(WidgetTester tester) =>
      tester.getSemantics(find.byKey(const Key('hub-ring'))).label.trim();

  // DC-T (device check 2026-12-16): the setup-screen headlines were too big.
  // Reads the RENDERED paragraph style, not the widget field.
  group('type scale (DC-T)', () {
    double renderedFontSize(WidgetTester tester, Key key) {
      final RenderParagraph p = tester.renderObject<RenderParagraph>(
        find.byKey(key),
      );
      return p.text.style!.fontSize!;
    }

    testWidgets('the status title renders at 15 or smaller', (tester) async {
      await pump(tester);

      expect(
        renderedFontSize(tester, const Key('hub-status-title')),
        lessThanOrEqualTo(15),
      );
    });
  });

  group('states', () {
    testWidgets('0 of 5: not-ready copy, next = schedule', (tester) async {
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(titleText(tester), l10n.setupHubNotReadyTitle);
      expect(bodyText(tester), l10n.setupHubNotReadyBoth);
      expect(find.text(l10n.setupHubRingCount(0, 5)), findsOneWidget);
      expect(find.text(l10n.setupHubRequiredNote(0)), findsOneWidget);
      expect(find.byKey(const Key('hub-next')), findsOneWidget);
      expect(find.byKey(const Key('hub-calendar')), findsNothing);
      expect(find.byType(BookingLinkCard), findsNothing);
      // Open cards show their captions, not a done summary.
      expect(find.text(l10n.setupHubTaskScheduleCaption), findsOneWidget);
      expect(find.text(l10n.setupHubTaskPortfolioCaption), findsOneWidget);
    });

    testWidgets(
      'partial (schedule only): services line, 1 of 2, next = services',
      (tester) async {
        world.hasSchedule = true;
        await pump(tester);
        final AppLocalizations l10n = l10nOf(tester);

        expect(titleText(tester), l10n.setupHubNotReadyTitle);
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
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(const Key('hub-next')),
                  matching: find.byType(Text),
                ),
              )
              .data,
          l10n.setupHubCtaServices,
        );
      },
    );

    testWidgets('services only: schedule line, CTA «Налаштувати графік»', (
      tester,
    ) async {
      world.hasServices = true;
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(bodyText(tester), l10n.setupHubNotReadySchedule);
      expect(
        find.descendant(
          of: find.byKey(const Key('hub-next')),
          matching: find.text(l10n.setupHubCtaSchedule),
        ),
        findsOneWidget,
      );
      // «N послуга, від X ₴» — the price floor via the ₴ formatter.
      expect(
        find.text(l10n.setupHubSummaryServicesFrom(1, '500 ₴')),
        findsOneWidget,
      );
    });

    testWidgets('bookable only: ready copy + booking link card, no setup hints', (
      tester,
    ) async {
      world
        ..hasSchedule = true
        ..hasServices = true;
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(titleText(tester), l10n.setupHubReadyTitle);
      expect(bodyText(tester), l10n.setupHubReadyBody);
      expect(
        bodyText(tester),
        'Ваш профіль готовий до записів. Поділіться посиланням, щоб перші записи прийшли швидше.',
      );
      expect(find.byType(BookingLinkCard), findsOneWidget);
      final BookingLinkCard card = tester.widget(find.byType(BookingLinkCard));
      expect(card.setupHints, isEmpty);
      expect(card.onSetup, isNull);
      expect(card.onRegenerate, isNull);
      // No not-bookable warning even though the cached flag says false.
      expect(find.text(l10n.bookingLinkNotBookableMaster), findsNothing);
      expect(find.byKey(const Key('hub-calendar')), findsOneWidget);
      expect(find.byKey(const Key('hub-next')), findsNothing);
      expect(ringLabel(tester), l10n.setupHubRingSemanticsReady(2, 5));
    });

    testWidgets('5 of 5: «Профіль повністю налаштовано»', (tester) async {
      world = HubWorld(
        hasSchedule: true,
        hasServices: true,
        avatarUrl: 'a',
        bio: 'b',
        portfolio: 2,
      );
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(titleText(tester), l10n.setupHubAllDoneTitle);
      expect(ringLabel(tester), l10n.setupHubRingSemanticsReady(5, 5));
      expect(find.text(l10n.setupHubSummaryPortfolio(2)), findsOneWidget);
      expect(find.text(l10n.setupHubSummaryPhoto), findsOneWidget);
    });

    testWidgets('ring semantics while setting up', (tester) async {
      world.hasSchedule = true;
      await pump(tester);
      expect(ringLabel(tester), l10nOf(tester).setupHubRingSemantics(1, 5));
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
      expect(find.byKey(const Key('hub-next')), findsNothing);
    });
  });

  group('chrome', () {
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
    testWidgets('CTA opens the weekly editor with ?from=setup; a `true` pop '
        're-builds the hints exactly once (invalidated)', (tester) async {
      _CountingHints.builds = 0;
      await pump(
        tester,
        extraOverrides: <Object>[
          bookingLinkSetupHintsProvider.overrideWith2((_) => _CountingHints()),
        ],
      );

      await tester.tap(find.byKey(const Key('hub-next')));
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
      await tester.tap(find.byKey(const Key('hub-next')));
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

    testWidgets('optional cards open their task routes (phase 664)', (
      tester,
    ) async {
      await pump(tester);
      final Map<String, String> expected = <String, String>{
        'photo': '${RouteNames.masterEditPersonal}?from=setup&section=photo',
        'about': '${RouteNames.masterEditPersonal}?from=setup&section=about',
        'portfolio': RouteNames.masterSetupPortfolio,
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
      expect(visited, hasLength(3));
    });

    testWidgets('bookable: Copy writes the share link; calendar CTA goes to '
        'the calendar', (tester) async {
      world
        ..hasSchedule = true
        ..hasServices = true;
      final GoRouter router = await pump(tester);

      await tester.ensureVisible(
        find.byKey(const Key('btn-booking-link-copy-olena-x7k2')),
      );
      await tester.tap(
        find.byKey(const Key('btn-booking-link-copy-olena-x7k2')),
      );
      await pumpVelvetSnackIn(tester);
      final String copied =
          verify(() => clipboard.copyText(captureAny())).captured.single
              as String;
      expect(copied, startsWith('https://beautica.app/book/olena-x7k2'));
      expect(copied, contains('s=c'));
      await pumpPastVelvetSnack(tester);

      await tester.tap(find.byKey(const Key('hub-calendar')));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RouteNames.masterSchedule);
    });
  });
}
