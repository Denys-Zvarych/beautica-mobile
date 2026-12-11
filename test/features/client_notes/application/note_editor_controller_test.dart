import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart'
    show rateLimitSleepProvider;
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_photo_queue.dart';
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

ClientNotePhotoQueue _q(ProviderContainer c) =>
    c.read(clientNotePhotoQueueProvider.notifier);

int _c(ProviderContainer c) =>
    c.read(clientNotePhotoQueueProvider)['b1']?.length ?? 0;

Future<void> _idle(ProviderContainer c) async {
  for (var i = 0; i < 400 && _q(c).isRunning; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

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

  test('M626: the non-blank text PUT is the only sync call; photos are queued, '
      'then the save reports saved (the pop signal)', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      _addable,
    );
    final Completer<void> gate = Completer<void>();
    repo.addGate = () => gate.future;
    _ctl(c).setText('новий');
    _ctl(c).addPicked(<PickedImage>[_img(), _img()]);
    expect(await _ctl(c).save(), NoteSaveOutcome.saved);
    expect(repo.calls.where((String s) => !s.startsWith('add')), <String>[
      'text:новий@null',
    ]);
    gate.complete();
    expect(_q(c).hasJobs('b1'), isTrue);
    expect(_st(c).photos, isEmpty, reason: 'the queue owns the new photos');
    expect(_st(c).dirty, isFalse);
    await _idle(c);
    expect(repo.calls, <String>['text:новий@null', 'add@2', 'add@3']);
  });

  test('photo-only new note: zero sync calls', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      _addable,
    );
    final Completer<void> gate = Completer<void>();
    repo.addGate = () => gate.future;
    _ctl(c).addPicked(<PickedImage>[_img()]);
    expect(await _ctl(c).save(), NoteSaveOutcome.saved);
    expect(repo.calls, <String>['add@null'], reason: 'no text PUT, only a add');
    gate.complete();
    await _idle(c);
    expect(repo.calls, <String>['add@null']);
  });

  test('unchanged text: zero sync calls, only the queue works', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      ClientNoteBlock(note: noteOf(photoIds: <String>['p1'])),
    );
    final Completer<void> gate = Completer<void>();
    repo.addGate = () => gate.future;
    _ctl(c).addPicked(<PickedImage>[_img()]);
    expect(await _ctl(c).save(), NoteSaveOutcome.saved);
    expect(repo.calls, <String>['add@1'], reason: 'no text PUT, only an add');
    gate.complete();
    await _idle(c);
    expect(repo.calls.where((String s) => s.startsWith('text')), isEmpty);
  });

  test('2 stored + 1 swapped: the removal is queued BEFORE the add', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      ClientNoteBlock(note: noteOf(photoIds: <String>['p1', 'p2'])),
    );
    _ctl(c).removePhoto(0);
    _ctl(c).addPicked(<PickedImage>[_img()]);
    await _ctl(c).save();
    await _idle(c);
    expect(repo.calls.first, startsWith('del:p1'));
    expect(repo.calls[1], startsWith('add'));
  });

  test(
    'clear text + new photo: the add goes BEFORE the clearing PUT',
    () async {
      final (ProviderContainer c, FakeClientNoteRepository repo, _) =
          await _open(ClientNoteBlock(note: noteOf(text: 'x')));
      final Completer<void> gate = Completer<void>();
      repo.addGate = () => gate.future;
      _ctl(c).addPicked(<PickedImage>[_img()]);
      _ctl(c).setText('');
      expect(await _ctl(c).save(), NoteSaveOutcome.saved);
      expect(
        repo.calls.where((String s) => s.startsWith('text')),
        isEmpty,
        reason: 'a clear is never synchronous (R1)',
      );
      gate.complete();
      await _idle(c);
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
      await _idle(c);
      expect(repo.calls[0], startsWith('del:p1'));
      expect(repo.calls.last, startsWith('text:null'));
    },
  );

  test('clear text + the only add fails: no clear is sent, the old text stays '
      'and the failed photo waits in the queue', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      ClientNoteBlock(note: noteOf(text: 'x')),
    );
    repo.failNext('add', const ClientNoteNetworkFailure());
    _ctl(c).addPicked(<PickedImage>[_img()]);
    _ctl(c).setText('');
    expect(await _ctl(c).save(), NoteSaveOutcome.saved);
    await _idle(c);
    expect(repo.calls.where((String s) => s.startsWith('text:null')), isEmpty);
    expect(repo.current?.text, 'x');
    expect(_q(c).addCount('b1'), 1);
    expect(_st(c).saving, isFalse);
  });

  test('save while the booking has a job: zero sync calls, the text goes into '
      'a follow-up job', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      _addable,
    );
    final Completer<void> gate = Completer<void>();
    repo.addGate = () => gate.future;
    _ctl(c).setText('a');
    _ctl(c).addPicked(<PickedImage>[_img()]);
    expect(await _ctl(c).save(), NoteSaveOutcome.saved);
    await Future<void>.delayed(Duration.zero);
    expect(repo.calls, <String>['text:a@null', 'add@2']);
    _ctl(c).setText('b');
    expect(await _ctl(c).save(), NoteSaveOutcome.saved);
    expect(repo.calls, <String>['text:a@null', 'add@2'], reason: 'no sync');
    expect(_c(c), 2, reason: 'the save became a follow-up job');
    gate.complete();
    await _idle(c);
    expect(repo.calls, <String>['text:a@null', 'add@2', 'text:b@3']);
  });

  test('the photo cap counts the queue\'s pending and failed adds', () async {
    final (ProviderContainer c, FakeClientNoteRepository repo, _) = await _open(
      ClientNoteBlock(note: noteOf(text: 'x')),
    );
    repo.failNext('add', const ClientNoteNetworkFailure());
    _ctl(c).addPicked(<PickedImage>[_img()]);
    await _ctl(c).save();
    await _idle(c);
    expect(_q(c).addCount('b1'), 1, reason: 'a failed tile holds its slot');
    _ctl(c).addPicked(<PickedImage>[_img(), _img()]);
    expect(_st(c).photos, hasLength(1), reason: '1 failed + 1 new = the cap');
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
    expect(_q(c).hasJobs('b1'), isFalse, reason: 'nothing was handed over');
    expect(_st(c).photos.whereType<NewNotePhoto>(), hasLength(1));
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
