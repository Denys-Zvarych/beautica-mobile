// M623 (CLI-114) — «Нотатки про клієнта»: loading, error + retry (re-fetches),
// the list, the empty state and a card tap opening the note view route.
import 'dart:async';

import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_notes_screen.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/fakes/fake_notification_repository.dart';
import '../../../helpers/pump_app.dart';
import '../helpers/fake_client_note_repository.dart';
import '../../../helpers/back_router.dart';

class _MockRepo extends Mock implements ClientNoteRepository {}

class _NoOpScreenProtection extends ScreenProtectionManager {
  @override
  void acquire() {}
  @override
  void release() {}
}

const ClientRef _client = ClientRef.guest('b1');
const Key _errorKey = Key('client-notes-error');
const Key _retryKey = Key('error_state_retry_button');
const Key _cardKey = Key('client-note-card-b1');

Future<void> _pump(
  WidgetTester tester,
  ClientNoteRepository repo, {
  UserRole role = UserRole.independentMaster,
  String? salonId,
}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => ClientNotesScreen(client: _client, salonId: salonId),
      ),
      GoRoute(
        path: RouteNames.masterBookingNote('b1'),
        builder: (_, _) => const Scaffold(key: Key('note-view-stub')),
      ),
    ],
  );
  await tester.pumpRoutedApp(
    router,
    // Exact call counts: no provider auto-retry of the failed fetch.
    retry: (_, _) => null,
    overrides: <Object>[
      screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
      authProvider.overrideWith(() => FixedRoleAuth(role)),
      clientNoteRepositoryProvider.overrideWithValue(repo),
    ],
  );
}

_MockRepo _repo() {
  registerFallbackValue(_client);
  return _MockRepo();
}

void main() {
  testWidgets('loading: the skeleton shows while the list is pending', (
    tester,
  ) async {
    final _MockRepo repo = _repo();
    when(
      () => repo.listForClient(
        any(),
        salonId: any(named: 'salonId'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) => Completer<ClientNotesList>().future);

    await _pump(tester, repo);
    await tester.pump();

    expect(find.byKey(const Key('client-notes-loading')), findsOneWidget);
    expect(find.byKey(_errorKey), findsNothing);
  });

  testWidgets('error: retry re-fetches and the list replaces the error', (
    tester,
  ) async {
    final _MockRepo repo = _repo();
    int calls = 0;
    when(
      () => repo.listForClient(
        any(),
        salonId: any(named: 'salonId'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw const ClientNoteNetworkFailure();
      return ClientNotesList(items: <ClientNote>[noteOf()]);
    });

    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.byKey(_errorKey), findsOneWidget);
    expect(calls, 1);

    await tester.tap(find.byKey(_retryKey));
    await tester.pumpAndSettle();

    expect(calls, 2, reason: 'retry fetched again');
    expect(find.byKey(_errorKey), findsNothing);
    expect(find.byKey(_cardKey), findsOneWidget);
  });

  testWidgets('empty: the notice shows, no card, no call to action', (
    tester,
  ) async {
    await _pump(tester, FakeClientNoteRepository());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('client-notes-empty')), findsOneWidget);
    expect(find.byKey(_cardKey), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('a card tap opens the note view route for that booking', (
    tester,
  ) async {
    final FakeClientNoteRepository repo = FakeClientNoteRepository()
      ..list = <ClientNote>[noteOf()];
    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('note-view-stub')), findsNothing);

    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('note-view-stub')), findsOneWidget);
  });

  group('salon-wide page (M625 D3–D5)', () {
    const ClientNoteAuthor anna = ClientNoteAuthor(
      userId: 'u-anna',
      fullName: 'Анна Литвин',
    );
    const ClientNoteAuthor marta = ClientNoteAuthor(
      userId: 'u-marta',
      fullName: 'Марта Гнатюк',
      left: true,
    );
    ClientNote by(String booking, ClientNoteAuthor a) => noteOf().copyWith(
      id: 'n-$booking',
      bookingId: booking,
      author: a,
      editable: false,
    );
    const Key chipAll = Key('client-master-chip-all');
    const Key chipMarta = Key('client-master-chip-u-marta');
    const Key chipAnna = Key('client-master-chip-u-anna');

    FakeClientNoteRepository repoWith(
      List<ClientNoteAuthor> authors, {
      ClientNotesViewerRole role = ClientNotesViewerRole.admin,
    }) => FakeClientNoteRepository()
      ..viewerRole = role
      ..authors = authors
      ..list = <ClientNote>[
        by('b1', anna),
        if (authors.length > 1) by('b2', marta),
      ];

    testWidgets('the salon route is read with the salonId (owner)', (
      tester,
    ) async {
      final FakeClientNoteRepository repo = repoWith(<ClientNoteAuthor>[
        anna,
        marta,
      ], role: ClientNotesViewerRole.owner);
      await _pump(tester, repo, role: UserRole.salonOwner, salonId: 's-1');
      await tester.pumpAndSettle();
      expect(repo.lastListSalonId, 's-1');
    });

    testWidgets('one author: no chips, but the author row shows', (
      tester,
    ) async {
      await _pump(
        tester,
        repoWith(<ClientNoteAuthor>[anna]),
        role: UserRole.salonAdmin,
        salonId: 's-1',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(chipAll), findsNothing);
      expect(find.byKey(const Key('client-note-author-row')), findsOneWidget);
    });

    testWidgets('2+ authors: «Усі» + a chip per author, a former master '
        'marked; a chip filters on the device; «Усі» restores', (tester) async {
      final FakeClientNoteRepository repo = repoWith(<ClientNoteAuthor>[
        anna,
        marta,
      ]);
      await _pump(tester, repo, role: UserRole.salonAdmin, salonId: 's-1');
      await tester.pumpAndSettle();
      expect(find.byKey(chipAll), findsOneWidget);
      expect(find.byKey(chipAnna), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(chipMarta),
          matching: find.text(
            AppLocalizations.of(
              tester.element(find.byType(ClientNotesScreen)),
            ).clientNoteAuthorChipLeft('Марта Гнатюк'),
          ),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('client-note-card-b1')), findsOneWidget);
      expect(find.byKey(const Key('client-note-card-b2')), findsOneWidget);

      await tester.tap(find.byKey(chipMarta));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('client-note-card-b1')), findsNothing);
      expect(find.byKey(const Key('client-note-card-b2')), findsOneWidget);
      expect(repo.listReads, 1, reason: 'filtered on device, no refetch');

      await tester.tap(find.byKey(chipAll));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('client-note-card-b1')), findsOneWidget);
      expect(find.byKey(const Key('client-note-card-b2')), findsOneWidget);
    });

    testWidgets('an author with a null userId (account deleted): keyed '
        '`left:<name>`, shown as former, filters only its own notes', (
      tester,
    ) async {
      const ClientNoteAuthor ghost = ClientNoteAuthor(fullName: 'Олена Коваль');
      const Key chipGhost = Key('client-master-chip-left:Олена Коваль');
      final FakeClientNoteRepository repo = FakeClientNoteRepository()
        ..viewerRole = ClientNotesViewerRole.admin
        ..authors = <ClientNoteAuthor>[anna, ghost]
        ..list = <ClientNote>[by('b1', anna), by('b2', ghost)];
      await _pump(tester, repo, role: UserRole.salonAdmin, salonId: 's-1');
      await tester.pumpAndSettle();

      expect(find.byKey(chipGhost), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(chipGhost),
          matching: find.text(
            AppLocalizations.of(
              tester.element(find.byType(ClientNotesScreen)),
            ).clientNoteAuthorChipLeft('Олена Коваль'),
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(chipGhost));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('client-note-card-b1')), findsNothing);
      expect(find.byKey(const Key('client-note-card-b2')), findsOneWidget);

      await tester.tap(find.byKey(chipAnna));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('client-note-card-b1')), findsOneWidget);
      expect(find.byKey(const Key('client-note-card-b2')), findsNothing);
    });

    testWidgets('a former master\'s card carries the «· колишній» mark', (
      tester,
    ) async {
      await _pump(
        tester,
        repoWith(<ClientNoteAuthor>[anna, marta]),
        role: UserRole.salonAdmin,
        salonId: 's-1',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('колишній', findRichText: true), findsOne);
    });

    for (final (ClientNotesViewerRole, String) c
        in <(ClientNotesViewerRole, String)>[
          (ClientNotesViewerRole.owner, 'власника'),
          (ClientNotesViewerRole.admin, 'адміністратора'),
        ]) {
      testWidgets('viewerRole ${c.$1.name}: the page semantics say ${c.$2}', (
        tester,
      ) async {
        await _pump(
          tester,
          repoWith(<ClientNoteAuthor>[anna], role: c.$1),
          role: UserRole.salonOwner,
          salonId: 's-1',
        );
        await tester.pumpAndSettle();
        final SemanticsHandle h = tester.ensureSemantics();
        expect(
          find.byWidgetPredicate(
            (Widget w) =>
                w is Semantics &&
                w.key == const Key('client-notes-page-role') &&
                (w.properties.label ?? '').contains(c.$2),
          ),
          findsOneWidget,
        );
        h.dispose();
      });
    }

    testWidgets('a master\'s own page (viewerRole MASTER): no author row, no '
        'chips', (tester) async {
      await _pump(
        tester,
        repoWith(<ClientNoteAuthor>[
          anna,
          marta,
        ], role: ClientNotesViewerRole.master),
        role: UserRole.salonMaster,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(chipAll), findsNothing);
      expect(find.byKey(const Key('client-note-author-row')), findsNothing);
    });
  });

  // M684 (C11).
  group('lone page back (M684)', () {
    lonePageBackCases(
      backKey: const Key('client-notes-back'),
      fallback: '/card',
      pump: (tester, lone) async {
        final GoRouter router = backRouter(
          location: '/notes',
          path: '/notes',
          lone: lone,
          fallbacks: <String>['/card'],
          builder: (_, _) => const ClientNotesScreen(
            client: _client,
            backFallbackRoute: '/card',
          ),
        );
        await tester.pumpWithRouter(
          router,
          push: lone ? null : '/notes',
          overrides: <Object>[
            screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
            authProvider.overrideWith(
              () => FixedRoleAuth(UserRole.independentMaster),
            ),
            clientNoteRepositoryProvider.overrideWithValue(
              FakeClientNoteRepository()..list = <ClientNote>[noteOf()],
            ),
          ],
        );
        return router;
      },
    );
  });
}
