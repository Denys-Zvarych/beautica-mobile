// M623 (CLI-115) — the note view: loading, error + retry, the missing-note
// state, the note itself and «Змінити нотатку» only when the viewer may edit.
import 'dart:async';

import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/client_notes/presentation/note_view_screen.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_note_navigation.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/back_router.dart';
import '../../../helpers/fakes/fake_notification_repository.dart';
import '../../../helpers/velvet_snack_matchers.dart';
import '../../../helpers/pump_app.dart';
import '../helpers/fake_client_note_repository.dart';

class _MockRepo extends Mock implements ClientNoteRepository {}

class _NoOpScreenProtection extends ScreenProtectionManager {
  @override
  void acquire() {}
  @override
  void release() {}
}

const Key _viewKey = Key('client-note-view');
const Key _editKey = Key('client-note-edit');
const Key _errorKey = Key('client-note-view-error');
const Key _missingKey = Key('client-note-view-missing');
const Key _retryKey = Key('error_state_retry_button');

/// Fixture note text shared by the seed and the finder (not localised copy).
const String _kNoteText = 'Old note text';

Future<void> _pump(
  WidgetTester tester,
  ClientNoteRepository repo, {
  UserRole role = UserRole.independentMaster,
}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const NoteViewScreen(bookingId: 'b1'),
    retry: (_, _) => null,
    overrides: <Object>[
      screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
      authProvider.overrideWith(() => FixedRoleAuth(role)),
      clientNoteRepositoryProvider.overrideWithValue(repo),
    ],
  );
}

_MockRepo _mock() => _MockRepo();

void main() {
  testWidgets('loading: the skeleton shows while the note is pending', (
    tester,
  ) async {
    final _MockRepo repo = _mock();
    when(
      () => repo.getBlock(any(), cancelToken: any(named: 'cancelToken')),
    ).thenAnswer((_) => Completer<ClientNoteBlock>().future);

    await _pump(tester, repo);
    await tester.pump();

    expect(find.byKey(const Key('client-note-view-loading')), findsOneWidget);
    expect(find.byKey(_viewKey), findsNothing);
  });

  testWidgets('error: retry re-fetches the note and shows it', (tester) async {
    final _MockRepo repo = _mock();
    int calls = 0;
    when(
      () => repo.getBlock(any(), cancelToken: any(named: 'cancelToken')),
    ).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw const ClientNoteNetworkFailure();
      return ClientNoteBlock(note: noteOf());
    });

    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.byKey(_errorKey), findsOneWidget);
    expect(calls, 1);

    await tester.tap(find.byKey(_retryKey));
    await tester.pumpAndSettle();

    expect(calls, 2, reason: 'retry fetched again');
    expect(find.byKey(_errorKey), findsNothing);
    expect(find.byKey(_viewKey), findsOneWidget);
  });

  testWidgets('missing: no note on the booking shows the notice, no edit', (
    tester,
  ) async {
    await _pump(tester, FakeClientNoteRepository());
    await tester.pumpAndSettle();

    expect(find.byKey(_missingKey), findsOneWidget);
    expect(find.byKey(_viewKey), findsNothing);
    expect(find.byKey(_editKey), findsNothing);
  });

  testWidgets('editable note: the text and «Змінити нотатку» show', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeClientNoteRepository(
        block: ClientNoteBlock(note: noteOf(text: _kNoteText)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('client-note-text')),
        matching: find.text(_kNoteText),
      ),
      findsOneWidget,
    );
    expect(find.byKey(_editKey), findsOneWidget);
  });

  testWidgets('a long note is clamped with a toggle; a short one has none', (
    tester,
  ) async {
    final String long = List<String>.filled(120, 'word word word').join(' ');
    await _pump(
      tester,
      FakeClientNoteRepository(
        block: ClientNoteBlock(note: noteOf(text: long)),
      ),
    );
    await tester.pumpAndSettle();

    final Finder toggle = find.byWidgetPredicate(
      (Widget w) => w.runtimeType.toString() == '_NoteToggle',
    );
    final Finder text = find.byKey(const Key('client-note-text'));
    expect(text, findsOneWidget);
    expect(tester.widget<SelectableText>(text).maxLines, 6);
    expect(toggle, findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SelectableText>(text).maxLines, isNull);
  });

  testWidgets('a short note shows no expand toggle', (tester) async {
    await _pump(
      tester,
      FakeClientNoteRepository(
        block: ClientNoteBlock(note: noteOf(text: _kNoteText)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (Widget w) => w.runtimeType.toString() == '_NoteToggle',
      ),
      findsNothing,
    );
  });

  testWidgets('read-only note (editable: false): no «Змінити нотатку»', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeClientNoteRepository(
        block: ClientNoteBlock(note: noteOf(editable: false)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(_viewKey), findsOneWidget);
    expect(find.byKey(_editKey), findsNothing);
  });

  group('«Майстер» row + read-only (M625 D2, D3)', () {
    const Key masterRow = Key('client-note-master-row');
    ClientNote salonNote({bool left = false, bool editable = false}) =>
        noteOf().copyWith(
          editable: editable,
          author: ClientNoteAuthor(
            userId: 'u-anna',
            fullName: 'Анна Литвин',
            left: left,
          ),
        );

    for (final UserRole role in <UserRole>[
      UserRole.salonOwner,
      UserRole.salonAdmin,
      UserRole.salonMaster,
    ]) {
      testWidgets('${role.name}: the row shows the full name', (tester) async {
        await _pump(
          tester,
          FakeClientNoteRepository(
            block: ClientNoteBlock(note: salonNote(), notesCount: 1),
          ),
          role: role,
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(masterRow),
            matching: find.textContaining('Анна Литвин', findRichText: true),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('owner/admin on a master note (editable=false): no edit', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeClientNoteRepository(
          block: ClientNoteBlock(note: salonNote(), notesCount: 1),
        ),
        role: UserRole.salonAdmin,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_editKey), findsNothing);
    });

    testWidgets('read-only comes from the server flag, not the role: an '
        'owner on his OWN note (editable=true) may edit', (tester) async {
      await _pump(
        tester,
        FakeClientNoteRepository(
          block: ClientNoteBlock(
            note: salonNote(editable: true),
            notesCount: 1,
          ),
        ),
        role: UserRole.salonOwner,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_editKey), findsOneWidget);
    });

    testWidgets('a former master: «(більше не працює)»', (tester) async {
      await _pump(
        tester,
        FakeClientNoteRepository(
          block: ClientNoteBlock(note: salonNote(left: true), notesCount: 1),
        ),
        role: UserRole.salonOwner,
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('(більше не працює)', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('an independent master sees no «Майстер» row', (tester) async {
      await _pump(
        tester,
        FakeClientNoteRepository(
          block: ClientNoteBlock(
            note: salonNote(editable: true),
            notesCount: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(masterRow), findsNothing);
    });
  });

  // ── M684 (C9, DC11). Falsified: FC9 (every role → the master route) turns
  // the salon rows red.
  group('noteBookingDetailRoute', () {
    test('per role', () {
      final Map<UserRole?, String> expected = <UserRole?, String>{
        UserRole.independentMaster: RouteNames.masterBookingDetail('b1'),
        UserRole.salonMaster: RouteNames.salonMasterBookingDetail('b1'),
        UserRole.salonOwner: RouteNames.salonStaffBookingDetail('b1'),
        UserRole.salonAdmin: RouteNames.salonStaffBookingDetail('b1'),
        UserRole.client: RouteNames.clientHome,
        null: RouteNames.login,
      };
      for (final MapEntry<UserRole?, String> e in expected.entries) {
        expect(
          noteBookingDetailRoute(e.key, 'b1'),
          e.value,
          reason: '${e.key}',
        );
      }
    });
  });

  group('lone page back (M684)', () {
    const String page = '/master/bookings/b1/note';

    Future<GoRouter> pumpView(
      WidgetTester tester,
      UserRole role, {
      bool lone = true,
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final GoRouter router = backRouter(
        location: page,
        path: page,
        lone: lone,
        builder: (_, _) => const NoteViewScreen(bookingId: 'b1'),
        fallbacks: <String>[noteBookingDetailRoute(role, 'b1'), '$page/edit'],
      );
      await tester.pumpWithRouter(
        router,
        overrides: <Object>[
          screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
          authProvider.overrideWith(() => FixedRoleAuth(role)),
          clientNoteRepositoryProvider.overrideWithValue(
            FakeClientNoteRepository(block: ClientNoteBlock(note: noteOf())),
          ),
        ],
        push: lone ? null : page,
      );
      return router;
    }

    for (final UserRole role in <UserRole>[
      UserRole.independentMaster,
      UserRole.salonMaster,
      UserRole.salonOwner,
      UserRole.salonAdmin,
    ]) {
      for (final bool system in <bool>[false, true]) {
        testWidgets('${role.name} ${system ? 'system' : 'tap'} back', (
          tester,
        ) async {
          final GoRouter router = await pumpView(tester, role);
          if (system) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.tap(find.byKey(const Key('note-view-back')));
          }
          await tester.pumpAndSettle();
          expect(locationOf(router), noteBookingDetailRoute(role, 'b1'));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('pushed: back pops', (tester) async {
      final GoRouter router = await pumpView(
        tester,
        UserRole.independentMaster,
        lone: false,
      );
      await tester.tap(find.byKey(const Key('note-view-back')));
      await tester.pumpAndSettle();
      expect(locationOf(router), kBackStub);
    });

    testWidgets('lone + editor returns deleted → the booking', (tester) async {
      final GoRouter router = await pumpView(tester, UserRole.salonOwner);
      await tester.tap(find.byKey(_editKey));
      await tester.pumpAndSettle();
      router.pop(NoteEditorResult.deleted);
      await tester.pumpAndSettle();
      expect(locationOf(router), '/salon/bookings/b1');
      expect(tester.takeException(), isNull);
      await pumpPastVelvetSnack(tester);
    });
  });
}
