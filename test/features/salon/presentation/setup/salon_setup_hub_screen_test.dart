// Phase 669 — the SALON_OWNER setup hub screen (`/owner/setup`, SAL-57/58).
//
// Real salonSetupHubProvider + real readiness hints (owner path) + real
// BookingLinkCard over the fake world in `salon_setup_hub_test_world.dart`;
// go_router with stub task / home routes. Finders are Keys / ARB strings; the
// literal Ukrainian copy appears only where the phase doc pins it exactly.

import 'dart:async';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/widgets/booking_link_card.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart'
    show SalonImageSlot;
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon_setup_hub.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_setup_hub_screen.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderContainer, ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/fakes/fake_notification_repository.dart'
    show FixedRoleAuth;
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/velvet_snack_matchers.dart';
import 'salon_setup_hub_test_world.dart';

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
  kind: BookingLinkKind.salon,
  slug: 'lumiere-kyiv',
  url: 'https://beautica.app/book/s/lumiere-kyiv',
  displayName: 'Studio Lumière',
  salonId: salonHubSalonId,
  // The server flag lags a just-saved task; the hub must not show a warning.
  bookable: false,
);

void main() {
  late SalonHubWorld world;
  late _MockLinks links;
  late _MockClipboard clipboard;
  late List<String> visited;
  late List<Object?> extras;

  setUp(() {
    world = SalonHubWorld();
    links = _MockLinks();
    clipboard = _MockClipboard();
    visited = <String>[];
    extras = <Object?>[];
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
      extras.add(s.extra);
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
    List<Object> extraOverrides = const <Object>[],
    Size size = const Size(800, 2600),
  }) async {
    // Tall surface by default; the one-screen-fit tests pass a phone size.
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GoRouter router = GoRouter(
      initialLocation: RouteNames.ownerSetupFromRegistration,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.ownerSetup,
          builder: (_, _) => const SalonSetupHubScreen(),
        ),
        stub(RouteNames.salonHome),
        stub('/salons/:salonId/manage/staff/:memberId/weekly'),
        stub(RouteNames.ownerMasterServiceSetup),
        stub(RouteNames.ownerSetupPhotos),
        stub(RouteNames.ownerSetupAbout),
        stub(RouteNames.ownerSetupTeam),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        authProvider.overrideWith(
          () => FixedRoleAuth(UserRole.salonOwner, salonId: salonHubSalonId),
        ),
        bookingLinksRepositoryProvider.overrideWithValue(links),
        clipboardServiceProvider.overrideWithValue(clipboard),
        ...salonHubWorldOverrides((_) => world),
        ...extraOverrides,
      ],
    );
    await tester.pumpAndSettle();
    return router;
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(SalonSetupHubScreen)));

  String? bodyText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('salon-hub-status-body'))).data;

  String ringLabel(WidgetTester tester) =>
      tester.getSemantics(find.byKey(const Key('salon-hub-ring'))).label.trim();

  group('states (preview ?s=1..4)', () {
    testWidgets('0 of 5: one not-ready line, five cards, the one CTA', (
      tester,
    ) async {
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(bodyText(tester), l10n.salonSetupHubNotReadyBoth);
      expect(find.text(l10n.setupHubRingCount(0, 5)), findsOneWidget);
      expect(find.text(l10n.setupHubRequiredNote(0)), findsOneWidget);
      expect(find.text(l10n.salonSetupHubTitle), findsOneWidget);
      expect(find.byKey(const Key('salon-hub-to-salon')), findsOneWidget);
      expect(find.text(l10n.salonSetupHubCtaSalon), findsOneWidget);
      for (final SalonHubTask t in SalonHubTask.values) {
        expect(find.byKey(Key('hub-task-${t.name}')), findsOneWidget);
      }
      expect(find.byType(BookingLinkCard), findsNothing);
      // Open cards show their captions, not a done summary.
      expect(find.text(l10n.salonSetupHubTaskScheduleCaption), findsOneWidget);
      expect(find.text(l10n.salonSetupHubTaskServicesCaption), findsOneWidget);
      expect(find.text(l10n.salonSetupHubTaskPhotosCaption), findsOneWidget);
      expect(find.text(l10n.salonSetupHubTaskAboutCaption), findsOneWidget);
      expect(find.text(l10n.salonSetupHubTaskTeamCaption), findsOneWidget);
      expect(ringLabel(tester), l10n.setupHubRingSemantics(0, 5));
    });

    testWidgets('SAL-60: a saved owner title is the «Про салон» caption '
        'while open; the task stays not done', (tester) async {
      world.ownerTitle = 'Колорист';
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      // i18n-finder-ok: the owner's own title is user data, not UI copy.
      expect(find.text('Колорист'), findsOneWidget);
      expect(find.text(l10n.salonSetupHubTaskAboutCaption), findsNothing);
      expect(find.text(l10n.setupHubRingCount(0, 5)), findsOneWidget);
    });

    testWidgets('the three not-yet lines are the doc copy, exactly', (
      tester,
    ) async {
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);
      // i18n-finder-ok: the phase doc (D6) pins this copy literally.
      expect(
        l10n.salonSetupHubNotReadyBoth,
        'Налаштуйте свій графік і додайте хоча б одну послугу, і клієнти зможуть записатися.',
      );
      expect(
        l10n.salonSetupHubNotReadySchedule,
        // i18n-finder-ok: the phase doc (D6) pins this copy literally.
        'Залишилось налаштувати свій графік, і клієнти зможуть записатися.',
      );
      expect(
        l10n.salonSetupHubNotReadyServices,
        // i18n-finder-ok: the phase doc (D6) pins this copy literally.
        'Залишилось додати хоча б одну послугу, і клієнти зможуть записатися.',
      );
      // i18n-finder-ok: the phase doc (D6) pins the CTA / title copy.
      expect(l10n.salonSetupHubCtaSalon, 'Перейти до салону');
      // i18n-finder-ok: the phase doc (D6) pins the CTA / title copy.
      expect(l10n.salonSetupHubTitle, 'Налаштування салону');
    });

    testWidgets('schedule only: the services line, 1 of 5 / 1 of 2', (
      tester,
    ) async {
      world = SalonHubWorld(hasSchedule: true);
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);
      expect(bodyText(tester), l10n.salonSetupHubNotReadyServices);
      expect(find.text(l10n.setupHubRingCount(1, 5)), findsOneWidget);
      expect(find.text(l10n.setupHubRequiredNote(1)), findsOneWidget);
      expect(ringLabel(tester), l10n.setupHubRingSemantics(1, 5));
      expect(find.byKey(const Key('salon-hub-later')), findsOneWidget);
    });

    testWidgets('services only: the schedule line', (tester) async {
      world = SalonHubWorld(hasServices: true);
      await pump(tester);
      expect(bodyText(tester), l10nOf(tester).salonSetupHubNotReadySchedule);
    });

    testWidgets('bookable, photos missing the cover: 2 of 5, the compact '
        'SALON link row, no «Пізніше»', (tester) async {
      world = SalonHubWorld(
        hasSchedule: true,
        hasServices: true,
        logoUrl: 'https://x.test/l.jpg',
      );
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.byKey(const Key('salon-hub-status-body')), findsNothing);
      final BookingLinkCard card = tester.widget(find.byType(BookingLinkCard));
      expect(card.compact, isTrue);
      expect(card.showCompactCaption, isFalse);
      final Finder caption = find.byKey(
        const Key('salon-hub-booking-link-caption'),
      );
      expect(tester.widget<Text>(caption).data, l10n.setupHubReadyTitle);
      expect(
        tester.getBottomLeft(caption).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const Key('salon-hub-booking-link'))).dy,
        ),
      );
      expect(card.link.kind, BookingLinkKind.salon);
      expect(card.setupHints, isEmpty);
      expect(
        tester.getSize(find.byKey(const Key('booking-link-compact'))).height,
        72,
      );
      expect(find.text(l10n.salonSetupHubTaskPhotosNeedCover), findsOneWidget);
      expect(find.byKey(const Key('salon-hub-later')), findsNothing);
      expect(find.text(l10n.setupHubRequiredNote(2)), findsOneWidget);
      expect(ringLabel(tester), l10n.setupHubRingSemanticsReady(2, 5));
    });

    testWidgets('5 of 5: the compact row and every summary', (tester) async {
      world = SalonHubWorld(
        hasSchedule: true,
        hasServices: true,
        logoUrl: 'l',
        coverUrl: 'c',
        ownerAvatarUrl: 'o',
        description: 'Затишний салон\nДругий рядок',
        pendingInvites: 1,
        staff: 2,
      );
      await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.byType(BookingLinkCard), findsOneWidget);
      expect(find.text(l10n.setupHubRingCount(5, 5)), findsNothing);
      expect(ringLabel(tester), l10n.setupHubRingSemanticsReady(5, 5));
      expect(
        find.text(l10n.salonSetupHubSummaryPhotosWithOwner),
        findsOneWidget,
      );
      expect(
        find.text(
          'Затишний салон',
        ), // i18n-finder-ok: fixture data (salon description), not UI copy
        findsOneWidget,
      );
      expect(
        find.text(l10n.salonSetupHubSummaryTeamBoth(2, 1)),
        findsOneWidget,
      );
    });
  });

  group('«Фото» captions', () {
    testWidgets('logo only → no cover', (tester) async {
      world = SalonHubWorld(logoUrl: 'l');
      await pump(tester);
      expect(
        find.text(l10nOf(tester).salonSetupHubTaskPhotosNeedCover),
        findsOneWidget,
      );
    });

    testWidgets('cover only → no logo', (tester) async {
      world = SalonHubWorld(coverUrl: 'c');
      await pump(tester);
      expect(
        find.text(l10nOf(tester).salonSetupHubTaskPhotosNeedLogo),
        findsOneWidget,
      );
    });

    testWidgets('done, owner avatar missing → nudge for their own photo', (
      tester,
    ) async {
      world = SalonHubWorld(logoUrl: 'l', coverUrl: 'c');
      await pump(tester);
      expect(
        find.text(l10nOf(tester).salonSetupHubSummaryPhotosSalonOnly),
        findsOneWidget,
      );
    });

    testWidgets('done, owner avatar set → both photos', (tester) async {
      world = SalonHubWorld(logoUrl: 'l', coverUrl: 'c', ownerAvatarUrl: 'o');
      await pump(tester);
      expect(
        find.text(l10nOf(tester).salonSetupHubSummaryPhotosWithOwner),
        findsOneWidget,
      );
    });
  });

  group('«Команда» summary', () {
    testWidgets('invites only', (tester) async {
      world = SalonHubWorld(pendingInvites: 1);
      await pump(tester);
      expect(
        find.text(l10nOf(tester).salonSetupHubSummaryTeamPending(1)),
        findsOneWidget,
      );
    });

    testWidgets('staff only', (tester) async {
      world = SalonHubWorld(staff: 2);
      await pump(tester);
      expect(
        find.text(l10nOf(tester).salonSetupHubSummaryTeamJoined(2)),
        findsOneWidget,
      );
    });
  });

  group('chrome', () {
    testWidgets('no back arrow; «Пізніше» goes to the salon home', (
      tester,
    ) async {
      final GoRouter router = await pump(tester);
      expect(
        tester.widget<VelvetTopBar>(find.byType(VelvetTopBar)).onBack,
        isNull,
      );
      expect(find.byKey(salonHubBackKey), findsNothing);
      expect(find.byKey(const Key('salon-hub-later')), findsOneWidget);

      await tester.tap(find.byKey(const Key('salon-hub-later')));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RouteNames.salonHome);
    });

    testWidgets('system back goes to the salon home too', (tester) async {
      final GoRouter router = await pump(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RouteNames.salonHome);
    });

    testWidgets('«Перейти до салону» goes to the salon home in every state', (
      tester,
    ) async {
      final List<SalonHubWorld> worlds = <SalonHubWorld>[
        SalonHubWorld(),
        SalonHubWorld(hasSchedule: true),
        SalonHubWorld(hasSchedule: true, hasServices: true, logoUrl: 'l'),
        SalonHubWorld(
          hasSchedule: true,
          hasServices: true,
          logoUrl: 'l',
          coverUrl: 'c',
          description: 'd',
          pendingInvites: 1,
        ),
      ];
      for (final SalonHubWorld w in worlds) {
        world = w;
        final GoRouter router = await pump(tester);
        await tester.tap(find.byKey(const Key('salon-hub-to-salon')));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, RouteNames.salonHome);
      }
    });

    testWidgets('an owner without a primary salon is sent to the salon home', (
      tester,
    ) async {
      world = SalonHubWorld(hasSalon: false);
      final GoRouter router = await pump(tester);
      expect(router.state.uri.path, RouteNames.salonHome);
    });

    testWidgets('a failing required source shows the error state with retry', (
      tester,
    ) async {
      world.failCatalog = true;
      await pump(tester);
      expect(find.byKey(const Key('salon-hub-error')), findsOneWidget);
      expect(find.byKey(const Key('salon-hub-to-salon')), findsNothing);
    });

    testWidgets('no hub string claims search visibility (SRCH-30)', (
      tester,
    ) async {
      for (final SalonHubWorld w in <SalonHubWorld>[
        SalonHubWorld(),
        SalonHubWorld(hasSchedule: true, hasServices: true),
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
  });

  group('actions', () {
    testWidgets('«Ваш графік» opens the salon-manage weekly editor with '
        '?from=setup and the owner scope; a `true` pop re-builds the hints '
        'exactly once (invalidated)', (tester) async {
      _CountingHints.builds = 0;
      final GoRouter router = await pump(
        tester,
        extraOverrides: <Object>[
          bookingLinkSetupHintsProvider.overrideWith2((_) => _CountingHints()),
        ],
      );
      await tester.tap(find.byKey(const Key('hub-task-schedule')));
      await tester.pumpAndSettle();
      expect(
        visited.single,
        RouteNames.fromSetup(
          RouteNames.salonManageStaffScheduleWeekly(
            salonHubSalonId,
            salonHubMasterId('u1'),
          ),
        ),
      );
      expect(
        extras.single,
        ScheduleScope.salonMaster(
          salonId: salonHubSalonId,
          masterId: salonHubMasterId('u1'),
        ),
      );

      final int before = _CountingHints.builds;
      expect(before, greaterThan(0));
      await tester.tap(find.byKey(const Key('stub-save')));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RouteNames.ownerSetup);
      expect(_CountingHints.builds, before + 1);
    });

    testWidgets('a plain back (no save) leaves the hub unchanged', (
      tester,
    ) async {
      await pump(tester);
      world.hasSchedule = true;
      await tester.tap(find.byKey(const Key('hub-task-schedule')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stub-back')));
      await tester.pumpAndSettle();
      expect(find.text(l10nOf(tester).setupHubRingCount(0, 5)), findsOneWidget);
    });

    testWidgets('«Ваші послуги» opens the owner own service setup with '
        '?from=setup; a plain back rebuilds nothing', (tester) async {
      _CountingHints.builds = 0;
      await pump(
        tester,
        extraOverrides: <Object>[
          bookingLinkSetupHintsProvider.overrideWith2((_) => _CountingHints()),
        ],
      );
      final int fetches = world.catalogFetches;
      await tester.tap(find.byKey(const Key('hub-task-services')));
      await tester.pumpAndSettle();
      expect(
        visited.single,
        RouteNames.fromSetup(RouteNames.ownerMasterServiceSetup),
      );

      final int before = _CountingHints.builds;
      expect(before, greaterThan(0));
      await tester.tap(find.byKey(const Key('stub-back')));
      await tester.pumpAndSettle();
      expect(_CountingHints.builds, before);
      expect(world.catalogFetches, fetches);
    });

    testWidgets('a `true` pop from «Ваші послуги»: the hub keeps its previous '
        'value while the catalogue refetches (no loading flash), then shows '
        'the SETTLED state — new summary, one step further, +1 fetch', (
      tester,
    ) async {
      world = SalonHubWorld(hasSchedule: true);
      final GoRouter router = await pump(tester);
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.salonSetupHubTaskServicesCaption), findsOneWidget);
      expect(ringLabel(tester), l10n.setupHubRingSemantics(1, 5));
      final int fetches = world.catalogFetches;

      await tester.tap(find.byKey(const Key('hub-task-services')));
      await tester.pumpAndSettle();
      // The owner saved a service; the refetch is slow.
      world
        ..hasServices = true
        ..catalogGate = Completer<void>();
      await tester.tap(find.byKey(const Key('stub-save')));
      await tester.pump();
      await tester.pump();
      expect(router.state.uri.path, RouteNames.ownerSetup);

      // In flight: the previous hub is still on screen.
      expect(find.byKey(const Key('salon-hub-loading')), findsNothing);
      expect(find.byKey(const Key('salon-hub-ring')), findsOneWidget);
      expect(find.text(l10n.salonSetupHubTaskServicesCaption), findsOneWidget);
      expect(ringLabel(tester), l10n.setupHubRingSemantics(1, 5));

      world.catalogGate!.complete();
      await tester.pumpAndSettle();
      expect(world.catalogFetches, fetches + 1);
      expect(
        find.text(l10n.setupHubSummaryServicesPrice(1, '500 ₴')),
        findsOneWidget,
      );
      expect(find.text(l10n.salonSetupHubTaskServicesCaption), findsNothing);
      expect(ringLabel(tester), l10n.setupHubRingSemanticsReady(2, 5));
    });

    testWidgets('«Фото» and «Про салон» open their own pages (no `from` '
        'query: they are the hub\'s pages, not reused screens)', (
      tester,
    ) async {
      await pump(tester);

      await tester.tap(find.byKey(const Key('hub-task-photos')));
      await tester.pumpAndSettle();
      expect(visited, <String>[RouteNames.ownerSetupPhotos]);
      await tester.tap(find.byKey(const Key('stub-back')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('hub-task-about')));
      await tester.pumpAndSettle();
      expect(visited, <String>[
        RouteNames.ownerSetupPhotos,
        RouteNames.ownerSetupAbout,
      ]);
      expect(find.byType(SalonSetupHubScreen), findsNothing);
    });

    testWidgets('a `true` pop from «Фото» leaves the booking readiness alone '
        'and the hub follows the profile the page patched in place: the '
        'previous hub stays up (no loading flash), then the caption names '
        'the missing cover', (tester) async {
      world = SalonHubWorld(hasSchedule: true, hasServices: true);
      _CountingHints.builds = 0;
      final GoRouter router = await pump(
        tester,
        extraOverrides: <Object>[
          bookingLinkSetupHintsProvider.overrideWith2((_) => _CountingHints()),
        ],
      );
      final AppLocalizations l10n = l10nOf(tester);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(SalonSetupHubScreen)),
      );
      final int hintBuilds = _CountingHints.builds;
      final int fetches = world.catalogFetches;
      expect(find.text(l10n.salonSetupHubTaskPhotosCaption), findsOneWidget);

      await tester.tap(find.byKey(const Key('hub-task-photos')));
      await tester.pumpAndSettle();
      // The page's logo editor patches the management profile in place.
      expect(
        container
            .read(salonManagementProfileProvider(salonHubSalonId).notifier)
            .patchImage(SalonImageSlot.logo, 'https://media.test/logo.jpg'),
        isTrue,
      );
      await tester.tap(find.byKey(const Key('stub-save')));
      await tester.pump();
      expect(router.state.uri.path, RouteNames.ownerSetup);
      expect(find.byKey(const Key('salon-hub-loading')), findsNothing);
      expect(find.byKey(const Key('salon-hub-ring')), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text(l10n.salonSetupHubTaskPhotosNeedCover), findsOneWidget);
      expect(find.text(l10n.salonSetupHubTaskPhotosCaption), findsNothing);
      // Photos never touch readiness: no catalogue refetch, no hints rebuild.
      expect(world.catalogFetches, fetches);
      expect(_CountingHints.builds, hintBuilds);
    });

    testWidgets('«Команда» opens its own page (672); a `true` pop keeps the '
        'previous hub up with no loading flash', (tester) async {
      world = SalonHubWorld(pendingInvites: 1);
      await pump(tester);
      await tester.tap(find.byKey(Key('hub-task-${SalonHubTask.team.name}')));
      await tester.pumpAndSettle();
      expect(visited, <String>[RouteNames.ownerSetupTeam]);
      expect(find.byType(SalonSetupHubScreen), findsNothing);

      await tester.tap(find.byKey(const Key('stub-save')));
      await tester.pump();
      expect(find.byType(SalonSetupHubScreen), findsOneWidget);
      expect(find.byKey(const Key('salon-hub-loading')), findsNothing);
      await tester.pumpAndSettle();
      expect(
        find.text(l10nOf(tester).salonSetupHubSummaryTeamPending(1)),
        findsOneWidget,
      );
    });

    testWidgets('bookable: the compact copy writes the SALON share link', (
      tester,
    ) async {
      world = SalonHubWorld(hasSchedule: true, hasServices: true);
      await pump(tester);
      await tester.tap(
        find.byKey(const Key('btn-booking-link-copy-lumiere-kyiv')),
      );
      await pumpVelvetSnackIn(tester);
      final String copied =
          verify(() => clipboard.copyText(captureAny())).captured.single
              as String;
      expect(copied, startsWith('https://beautica.app/book/s/lumiere-kyiv'));
      await pumpPastVelvetSnack(tester);
    });
  });

  group('SAL-57 primary salon link', () {
    testWidgets('two salon links, primary listed SECOND: the hub card shows '
        "the primary's link", (tester) async {
      when(() => links.getMine()).thenAnswer(
        (_) async => const BookingLinks(
          shareEnabled: true,
          links: <BookingLink>[
            BookingLink(
              kind: BookingLinkKind.salon,
              slug: 'other-salon',
              url: 'https://beautica.app/book/s/other-salon',
              displayName: 'Other Salon',
              salonId: 'salon-b',
              bookable: true,
            ),
            _link,
          ],
        ),
      );
      world = SalonHubWorld(hasSchedule: true, hasServices: true);
      await pump(tester);
      final BookingLinkCard card = tester.widget(find.byType(BookingLinkCard));
      expect(card.link.salonId, salonHubSalonId);
      expect(card.link.slug, 'lumiere-kyiv');
    });
  });

  group('one-screen fit (feedback #3)', () {
    for (final Size size in const <Size>[
      Size(360, 740),
      Size(320, 740),
      Size(414, 740),
    ]) {
      testWidgets('${size.width}x${size.height}: no scrolling, no overflow, '
          'ring 96..148, 60 dp cards, CTA on screen', (tester) async {
        world = SalonHubWorld(hasSchedule: true, hasServices: true);
        await pump(tester, size: size);

        expect(
          tester
              .state<ScrollableState>(find.byType(Scrollable))
              .position
              .maxScrollExtent,
          0,
        );
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byKey(const Key('salon-hub-ring'))).width,
          inInclusiveRange(96, 148),
        );
        for (final SalonHubTask t in SalonHubTask.values) {
          expect(
            tester.getSize(find.byKey(Key('hub-task-${t.name}'))).height,
            60,
            reason: t.name,
          );
        }
        expect(
          tester.getRect(find.byKey(const Key('salon-hub-to-salon'))).bottom,
          lessThanOrEqualTo(size.height),
        );
      });
    }

    testWidgets('360x740 not bookable: fits too (two-line status)', (
      tester,
    ) async {
      await pump(tester, size: const Size(360, 740));
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .maxScrollExtent,
        0,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('R3/R4: at 1.3x text nothing overflows, the ring centre fits '
        'the inner disc and the title stops before «Пізніше»', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, size: const Size(360, 740));

      expect(tester.takeException(), isNull);
      final double ring = tester
          .getSize(find.byKey(const Key('salon-hub-ring')))
          .width;
      final Rect centre = tester.getRect(find.byType(RingCenter));
      expect(centre.width, lessThanOrEqualTo(ring * 0.6 + 0.01));
      expect(centre.height, lessThanOrEqualTo(ring * 0.6 + 0.01));
      final Rect disc = tester
          .getRect(find.byKey(const Key('salon-hub-ring')))
          .deflate(ring * 0.2);
      for (final Finder t in <Finder>[
        find.descendant(
          of: find.byType(RingCenter),
          matching: find.byType(Text),
        ),
      ]) {
        for (final Element e in t.evaluate()) {
          final Rect r = tester.getRect(
            find.byElementPredicate((Element x) => x == e),
          );
          expect(disc.inflate(0.5).contains(r.topLeft), isTrue);
          expect(disc.inflate(0.5).contains(r.bottomRight), isTrue);
        }
      }
      final Rect title = tester.getRect(
        find.text(
          lookupAppLocalizations(const Locale('uk')).salonSetupHubTitle,
        ),
      );
      final Rect later = tester.getRect(
        find.byKey(const Key('salon-hub-later')),
      );
      expect(title.right, lessThanOrEqualTo(later.left));
      expect(
        tester
            .getRect(
              find.text(
                lookupAppLocalizations(const Locale('uk')).salonSetupHubTitle,
              ),
            )
            .overlaps(later),
        isFalse,
      );
    });

    testWidgets('a short screen falls back to the scroll view', (tester) async {
      await pump(tester, size: const Size(360, 520));
      expect(find.byKey(const Key('salon-hub-list')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
