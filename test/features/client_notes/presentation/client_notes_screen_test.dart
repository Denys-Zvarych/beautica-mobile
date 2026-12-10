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
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/fakes/fake_notification_repository.dart';
import '../../../helpers/pump_app.dart';
import '../helpers/fake_client_note_repository.dart';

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

Future<void> _pump(WidgetTester tester, ClientNoteRepository repo) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => const ClientNotesScreen(client: _client),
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
      authProvider.overrideWith(
        () => FixedRoleAuth(UserRole.independentMaster),
      ),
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
      () => repo.listForClient(any(), cancelToken: any(named: 'cancelToken')),
    ).thenAnswer((_) => Completer<List<ClientNote>>().future);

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
      () => repo.listForClient(any(), cancelToken: any(named: 'cancelToken')),
    ).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw const ClientNoteNetworkFailure();
      return <ClientNote>[noteOf()];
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
}
