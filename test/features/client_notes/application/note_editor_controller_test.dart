import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart'
    show rateLimitSleepProvider;
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_controller.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_notification_repository.dart';
import '../../../helpers/test_container.dart';
import '../helpers/fake_client_note_repository.dart';

PickedImage _img() => PickedImage(file: File('/nonexistent/x.jpg'), bytes: 1);

Future<(ProviderContainer, FakeClientNoteRepository, List<Duration>)> _open(
  ClientNoteBlock block,
) async {
  final FakeClientNoteRepository repo = FakeClientNoteRepository(block: block)
    ..current = block.note;
  final List<Duration> waits = <Duration>[];
  final ProviderContainer c = makeTestContainer(
    overrides: <Object>[
      authProvider.overrideWith(
        () => FixedRoleAuth(UserRole.independentMaster),
      ),
      clientNoteRepositoryProvider.overrideWithValue(repo),
      rateLimitSleepProvider.overrideWithValue((
        Duration d,
        Future<void> _,
      ) async {
        waits.add(d);
      }),
    ],
  );
  await c.read(authProvider.future);
  c.listen(noteEditorControllerProvider('b1'), (_, _) {});
  await c.read(noteEditorControllerProvider('b1').future);
  return (c, repo, waits);
}

/// A note-less block the viewer MAY write to (add mode); `ClientNoteBlock.none`
/// is `writable=false`, which the editor now refuses (M625 D2).
const ClientNoteBlock _addable = ClientNoteBlock(writable: true);

NoteEditorController _ctl(ProviderContainer c) =>
    c.read(noteEditorControllerProvider('b1').notifier);

NoteEditorState _st(ProviderContainer c) =>
    c.read(noteEditorControllerProvider('b1')).requireValue;

void main() {
  test(
    'no note and writable=false: the editor build is refused (403)',
    () async {
      final FakeClientNoteRepository repo = FakeClientNoteRepository(
        block: ClientNoteBlock.none,
      );
      final ProviderContainer c = makeTestContainer(
        overrides: <Object>[
          authProvider.overrideWith(() => FixedRoleAuth(UserRole.salonOwner)),
          clientNoteRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await c.read(authProvider.future);
      c.listen(noteEditorControllerProvider('b1'), (_, _) {});
      await expectLater(
        c.read(noteEditorControllerProvider('b1').future),
        throwsA(isA<ClientNoteAccessDenied>()),
      );
    },
  );

  test(
    'Save rules: blank + no photo disabled; text or photo enables',
    () async {
      final (ProviderContainer c, _, _) = await _open(_addable);
      expect(_st(c).canSave, isFalse);
      _ctl(c).setText('   ');
      expect(_st(c).canSave, isFalse);
      _ctl(c).setText('hi');
      expect(_st(c).canSave, isTrue);
      _ctl(c).setText('');
      _ctl(c).addPicked(<PickedImage>[_img()]);
      expect(_st(c).canSave, isTrue);
    },
  );

  test('add: at most 2 photos; extras dropped', () async {
    final (ProviderContainer c, _, _) = await _open(_addable);
    _ctl(c).addPicked(<PickedImage>[_img(), _img(), _img()]);
    expect(_st(c).photos, hasLength(2));
    expect(_st(c).freeSlots, 0);
    _ctl(c).removePhoto(0);
    expect(_st(c).freeSlots, 1);
  });

  test(
    'D7 order: text PUT, then photo POSTs, each with the last version',
    () async {
      final (ProviderContainer c, FakeClientNoteRepository repo, _) =
          await _open(_addable);
      _ctl(c).setText('новий');
      _ctl(c).addPicked(<PickedImage>[_img(), _img()]);
      expect(await _ctl(c).save(), NoteSaveOutcome.saved);
      expect(repo.calls, <String>['text:новий@null', 'add@2', 'add@3']);
    },
  );

  test('photo-only new note skips the text PUT', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      _addable,
    );
    _ctl(c).addPicked(<PickedImage>[_img()]);
    await _ctl(c).save();
    expect(repo.calls, <String>['add@null']);
  });

  test('2 stored + 1 swapped: the removal goes BEFORE the add', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      ClientNoteBlock(note: noteOf(photoIds: <String>['p1', 'p2'])),
    );
    _ctl(c).removePhoto(0);
    _ctl(c).addPicked(<PickedImage>[_img()]);
    await _ctl(c).save();
    expect(repo.calls.first, startsWith('del:p1'));
    expect(repo.calls[1], startsWith('add'));
  });

  test(
    'clear text + new photo: the add goes BEFORE the clearing PUT',
    () async {
      final (ProviderContainer c, FakeClientNoteRepository repo, _) =
          await _open(ClientNoteBlock(note: noteOf(text: 'x')));
      _ctl(c).addPicked(<PickedImage>[_img()]);
      _ctl(c).setText('');
      expect(await _ctl(c).save(), NoteSaveOutcome.saved);
      expect(repo.calls, hasLength(2));
      expect(repo.calls[0], startsWith('add'));
      expect(repo.calls[1], startsWith('text:null'));
    },
  );

  test(
    'clear text + remove a photo: the DELETE goes BEFORE text:null',
    () async {
      final (
        ProviderContainer c,
        FakeClientNoteRepository repo,
        _,
      ) = await _open(
        ClientNoteBlock(
          note: noteOf(text: 'x', photoIds: <String>['p1', 'p2']),
        ),
      );
      _ctl(c).removePhoto(0);
      _ctl(c).setText('');
      expect(await _ctl(c).save(), NoteSaveOutcome.saved);
      expect(repo.calls[0], startsWith('del:p1'));
      expect(repo.calls.last, startsWith('text:null'));
    },
  );

  test(
    'clear text + the only add fails: partial, clear stays pending',
    () async {
      final (ProviderContainer c, FakeClientNoteRepository repo, _) =
          await _open(ClientNoteBlock(note: noteOf(text: 'x')));
      repo.failNext('add', const ClientNoteNetworkFailure());
      _ctl(c).addPicked(<PickedImage>[_img()]);
      _ctl(c).setText('');
      expect(await _ctl(c).save(), NoteSaveOutcome.partial);
      expect(repo.calls.last, startsWith('text:null'));
      expect(_st(c).saving, isFalse);
      expect(_st(c).text, '');
      expect(_st(c).baseline?.text, 'x');
    },
  );

  test('unchanged text is not re-sent', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      ClientNoteBlock(note: noteOf(photoIds: <String>['p1'])),
    );
    _ctl(c).addPicked(<PickedImage>[_img()]);
    await _ctl(c).save();
    expect(repo.calls.where((String s) => s.startsWith('text')), isEmpty);
  });

  test('429 waits Retry-After (fake clock) and retries once', () async {
    final (
      ProviderContainer c,
      FakeClientNoteRepository repo,
      List<Duration> w,
    ) = await _open(
      _addable,
    );
    repo.failNext('text', const ClientNoteRateLimited(retryAfterSeconds: 7));
    _ctl(c).setText('a');
    expect(await _ctl(c).save(), NoteSaveOutcome.saved);
    expect(w, <Duration>[const Duration(seconds: 7)]);
    expect(repo.calls, hasLength(2));
  });

  test(
    '429 with no header waits the default 20 s; 3 attempts then fail',
    () async {
      final (
        ProviderContainer c,
        FakeClientNoteRepository repo,
        List<Duration> w,
      ) = await _open(
        _addable,
      );
      for (var i = 0; i < 3; i++) {
        repo.failNext('text', const ClientNoteRateLimited());
      }
      _ctl(c).setText('a');
      expect(await _ctl(c).save(), isNot(NoteSaveOutcome.saved));
      expect(w, everyElement(const Duration(seconds: 20)));
      expect(repo.calls, hasLength(3));
    },
  );

  test('failed text PUT stops the queue; editor stays dirty', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      _addable,
    );
    repo.failNext('text', const ClientNoteNetworkFailure());
    _ctl(c).setText('a');
    _ctl(c).addPicked(<PickedImage>[_img()]);
    expect(
      await _ctl(c).save(),
      isIn(<NoteSaveOutcome>[NoteSaveOutcome.partial, NoteSaveOutcome.stopped]),
    );
    expect(repo.calls, hasLength(1));
    expect(_st(c).dirty, isTrue);
    expect(_st(c).saving, isFalse);
  });

  test('failed photo POST continues; failed item stays pending', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      _addable,
    );
    repo.failNext('add', const ClientNoteNetworkFailure());
    _ctl(c).setText('a');
    _ctl(c).addPicked(<PickedImage>[_img(), _img()]);
    expect(await _ctl(c).save(), NoteSaveOutcome.partial);
    expect(repo.calls.where((String s) => s.startsWith('add')), hasLength(2));
    expect(_st(c).photos.whereType<NewNotePhoto>(), hasLength(1));
    expect(_st(c).baseline, isNotNull);
  });

  test('409 stops and reports conflict', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      ClientNoteBlock(note: noteOf()),
    );
    repo.failNext('text', const ClientNoteConflict());
    _ctl(c).setText('b');
    expect(await _ctl(c).save(), NoteSaveOutcome.conflict);
    expect(repo.calls, hasLength(1));
  });

  test('delete calls the repository once', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      ClientNoteBlock(note: noteOf()),
    );
    await _ctl(c).delete();
    expect(repo.calls, <String>['delete']);
  });

  test('successful write invalidates the block read', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      _addable,
    );
    c.listen(clientNoteBlockProvider('b1'), (_, _) {});
    await c.read(clientNoteBlockProvider('b1').future);
    final int before = repo.blockReads;
    _ctl(c).setText('a');
    await _ctl(c).save();
    await c.read(clientNoteBlockProvider('b1').future);
    expect(repo.blockReads, greaterThan(before));
  });
}
