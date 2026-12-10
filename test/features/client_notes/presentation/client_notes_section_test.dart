// M623 (D4/D5) — the «Деталі запису» block's visibility matrix, the salon-role
// fence (no repository call at all) and the signed-photo refresh rules (D6).
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/client_notes_section.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_photo_refresh.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/fakes/fake_notification_repository.dart';
import '../../../helpers/pump_app.dart';
import '../helpers/fake_client_note_repository.dart';

class _MockRepo extends Mock implements ClientNoteRepository {}

Future<void> _pump(
  WidgetTester t,
  ClientNoteRepository repo, {
  UserRole role = UserRole.independentMaster,
  bool showAuthor = false,
}) async {
  await t.pumpApp(
    SingleChildScrollView(
      child: ClientNotesSection(bookingId: 'b1', showAuthor: showAuthor),
    ),
    overrides: <Object>[
      authProvider.overrideWith(() => FixedRoleAuth(role)),
      clientNoteRepositoryProvider.overrideWithValue(repo),
    ],
  );
  await t.pumpAndSettle();
}

final Finder _addRow = find.byKey(const Key('client-note-add'));
final Finder _card = find.byKey(const Key('client-note-card-b1'));
final Finder _all = find.byKey(const Key('client-notes-all-link'));

void main() {
  setUpAll(() => registerFallbackValue(const ClientRef.guest('x')));
  testWidgets('note on this booking: card + «Усі нотатки», no add row', (
    t,
  ) async {
    await _pump(
      t,
      FakeClientNoteRepository(
        block: ClientNoteBlock(note: noteOf(), notesCount: 3, writable: true),
      ),
    );
    expect(_card, findsOneWidget);
    expect(_all, findsNothing, reason: 'no client ref given → no list link');
    expect(_addRow, findsNothing);
  });

  testWidgets('no note, writable, others exist: add row + latest card', (
    t,
  ) async {
    await _pump(
      t,
      FakeClientNoteRepository(
        block: ClientNoteBlock(
          latestNote: noteOf(),
          notesCount: 2,
          writable: true,
        ),
      ),
    );
    expect(_addRow, findsOneWidget);
    expect(_card, findsOneWidget);
  });

  testWidgets('no note, writable, none exist: add row alone', (t) async {
    await _pump(
      t,
      FakeClientNoteRepository(block: const ClientNoteBlock(writable: true)),
    );
    expect(_addRow, findsOneWidget);
    expect(_card, findsNothing);
  });

  testWidgets('no note, not writable, others exist: card only', (t) async {
    await _pump(
      t,
      FakeClientNoteRepository(
        block: ClientNoteBlock(latestNote: noteOf(), notesCount: 1),
      ),
    );
    expect(_addRow, findsNothing);
    expect(_card, findsOneWidget);
  });

  testWidgets('state 4 — nothing to show: the block is omitted', (t) async {
    await _pump(t, FakeClientNoteRepository());
    expect(_addRow, findsNothing);
    expect(_card, findsNothing);
    expect(find.byType(ClientNotesBlockView), findsNothing);
  });

  for (final UserRole role in <UserRole>[UserRole.client]) {
    testWidgets(
      '${role.name}: renders nothing and never calls the repository',
      (t) async {
        final _MockRepo repo = _MockRepo();
        await _pump(t, repo, role: role);
        expect(_addRow, findsNothing);
        expect(_card, findsNothing);
        verifyNever(
          () => repo.getBlock('b1', cancelToken: any(named: 'cancelToken')),
        );
        verifyNever(
          () => repo.listForClient(
            any(),
            salonId: any(named: 'salonId'),
            cancelToken: any(named: 'cancelToken'),
          ),
        );
      },
    );
  }

  group('photo cache key + expiry (D6)', () {
    test('cache key is the photo id, not the URL', () {
      const ClientNotePhoto p = ClientNotePhoto(
        id: 'abc',
        url: 'https://h/x?sig=1',
      );
      expect(p.cacheKey, 'client-note-photo:abc');
      expect(
        const ClientNotePhoto(id: 'abc', url: 'https://h/x?sig=2').cacheKey,
        p.cacheKey,
      );
    });

    Future<int> pumpScope(
      WidgetTester t,
      ClientNote note,
      DateTime now, {
      int loadErrors = 0,
    }) async {
      int refreshes = 0;
      await t.pumpApp(
        NotePhotoRefreshScope(
          note: note,
          onRefresh: () => refreshes++,
          child: Builder(
            builder: (BuildContext c) => TextButton(
              key: const Key('err'),
              onPressed: () =>
                  NotePhotoRefreshScope.maybeOf(c)!.reportLoadError(),
              child: const Text('x'),
            ),
          ),
        ),
        overrides: <Object>[clockProvider.overrideWithValue(() => now)],
      );
      await t.pump();
      for (var i = 0; i < loadErrors; i++) {
        await t.tap(find.byKey(const Key('err')));
        await t.pump();
      }
      return refreshes;
    }

    final DateTime now = DateTime.utc(2026, 12, 9, 12);

    testWidgets('expired URLs → exactly one invalidate', (t) async {
      final ClientNote n = noteOf(
        photoIds: <String>['p1'],
        expires: now.subtract(const Duration(minutes: 1)),
      );
      expect(await pumpScope(t, n, now), 1);
    });

    testWidgets(
      'fresh URLs → none; one load error → one; repeats → still one',
      (t) async {
        final ClientNote n = noteOf(
          photoIds: <String>['p1'],
          expires: now.add(const Duration(minutes: 10)),
        );
        expect(await pumpScope(t, n, now), 0);
        expect(await pumpScope(t, n, now, loadErrors: 3), 1);
      },
    );
  });

  group('salon roles (M625 D1–D3)', () {
    final ClientNote masterNote = noteOf().copyWith(
      editable: false,
      author: const ClientNoteAuthor(userId: 'u-anna', fullName: 'Анна Литвин'),
    );
    final Finder authorRow = find.byKey(const Key('client-note-author-row'));

    for (final UserRole role in <UserRole>[
      UserRole.salonOwner,
      UserRole.salonAdmin,
    ]) {
      testWidgets('${role.name} on a master\'s noted booking: read-only card '
          'with the author row, never an add row', (t) async {
        final FakeClientNoteRepository repo = FakeClientNoteRepository(
          block: ClientNoteBlock(note: masterNote, notesCount: 5),
        );
        await _pump(t, repo, role: role, showAuthor: true);
        expect(repo.blockReads, 1);
        expect(_card, findsOneWidget);
        expect(authorRow, findsOneWidget);
        expect(_addRow, findsNothing);
      });

      testWidgets('${role.name}, no note here: the newest readable note, '
          'author row, no add row', (t) async {
        await _pump(
          t,
          FakeClientNoteRepository(
            block: ClientNoteBlock(latestNote: masterNote, notesCount: 5),
          ),
          role: role,
          showAuthor: true,
        );
        expect(_card, findsOneWidget);
        expect(authorRow, findsOneWidget);
        expect(_addRow, findsNothing);
      });
    }

    testWidgets('the add row follows the SERVER `writable`, not the role: an '
        'owner-as-master booking (writable, no author row)', (t) async {
      await _pump(
        t,
        FakeClientNoteRepository(
          block: ClientNoteBlock(
            latestNote: noteOf(),
            notesCount: 4,
            writable: true,
          ),
        ),
        role: UserRole.salonOwner,
      );
      expect(_addRow, findsOneWidget);
      expect(authorRow, findsNothing);
    });

    testWidgets('SALON_MASTER writes on own visits (D7)', (t) async {
      await _pump(
        t,
        FakeClientNoteRepository(block: const ClientNoteBlock(writable: true)),
        role: UserRole.salonMaster,
      );
      expect(_addRow, findsOneWidget);
    });
  });
}
