// M626 QA gaps — what the queue must do when the world changes under a job:
// a user change (logout), a deleted note, a note that stopped being editable.
// CLI-129..132, MED-48 / MED-50.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/core/media/portfolio/photo_upload_progress.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart'
    show rateLimitSleepProvider;
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_photo_queue.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_controller.dart';
import 'package:beautica_mobile/features/client_notes/application/note_photo_job.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_notification_repository.dart';
import '../../../helpers/test_container.dart';
import '../helpers/fake_client_note_repository.dart';

typedef _Env = ({
  ProviderContainer c,
  FakeClientNoteRepository repo,
  Directory dir,
});

ClientNoteBlock _block() => ClientNoteBlock(note: noteOf(text: 'x'));

Future<_Env> _open() async {
  final FakeClientNoteRepository repo = FakeClientNoteRepository(
    block: _block(),
  )..current = _block().note;
  final Directory dir = Directory.systemTemp.createTempSync('note_q_life');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final ProviderContainer c = makeTestContainer(
    overrides: <Object>[
      authProvider.overrideWith(
        () => FixedRoleAuth(UserRole.independentMaster),
      ),
      clientNoteRepositoryProvider.overrideWithValue(repo),
      rateLimitSleepProvider.overrideWithValue(
        (Duration d, Future<void> _) async {},
      ),
    ],
  );
  await c.read(authProvider.future);
  c.listen(clientNotePhotoQueueProvider, (_, _) {});
  c.listen(photoUploadProgressProvider, (_, _) {});
  return (c: c, repo: repo, dir: dir);
}

PickedImage _file(_Env e, String name) {
  final File f = File('${e.dir.path}/$name.jpg')..writeAsBytesSync(<int>[1]);
  return PickedImage(file: f, bytes: 1);
}

ClientNotePhotoQueue _q(ProviderContainer c) =>
    c.read(clientNotePhotoQueueProvider.notifier);

Future<void> _idle(ProviderContainer c) async {
  for (var i = 0; i < 400 && _q(c).isRunning; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(_q(c).isRunning, isFalse, reason: 'the queue never went idle');
}

Future<void> _gone(File f) async {
  final watch = Stopwatch()..start();
  while (f.existsSync()) {
    if (watch.elapsed > const Duration(seconds: 5)) {
      fail(
        'scratch file ${f.path} still exists after 5s — unawaited discard in '
        'client_note_photo_queue.dart:628-635 never completed',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

List<NotePhotoJob> _jobs(ProviderContainer c) =>
    c.read(clientNotePhotoQueueProvider)['b1'] ?? const <NotePhotoJob>[];

void _enqueueTwo(_Env e, {bool clear = false}) => _q(e.c).enqueue(
  bookingId: 'b1',
  baseVersion: 1,
  baseCount: 0,
  adds: <PickedImage>[_file(e, 'a'), _file(e, 'b')],
  clearText: clear,
);

void main() {
  group('logout / user change during an upload', () {
    test('no further request goes out after the user changes', () async {
      final _Env e = await _open();
      final Completer<void> gate = Completer<void>();
      e.repo.addGate = () => gate.future;
      _enqueueTwo(e, clear: true);
      await Future<void>.delayed(Duration.zero);
      expect(e.repo.calls, <String>['add@1'], reason: 'first add in flight');

      (e.c.read(authProvider.notifier) as FixedRoleAuth).switchUser('u2');
      await Future<void>.delayed(Duration.zero);
      e.repo.addGate = null;
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(e.repo.calls, <String>['add@1'], reason: 'no add, no clear PUT');
      expect(e.repo.lastCancelToken?.isCancelled, isTrue);
      expect(_jobs(e.c), isEmpty);
    });

    test('a user change stops the old pump: the next user\'s job starts at '
        'once while the old call still hangs', () async {
      final _Env e = await _open();
      final Completer<void> gate = Completer<void>();
      e.repo.addGate = () => gate.future;
      _enqueueTwo(e);
      await Future<void>.delayed(Duration.zero);
      expect(e.repo.calls, <String>['add@1']);

      (e.c.read(authProvider.notifier) as FixedRoleAuth).switchUser('u2');
      await Future<void>.delayed(Duration.zero);
      e.repo.addGate = null;
      _enqueueTwo(e);
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(e.repo.calls.length, greaterThan(1), reason: 'a fresh pump ran');
      gate.complete();
    });

    test(
      'a user change deletes the scratch files of the running job',
      () async {
        final _Env e = await _open();
        final Completer<void> gate = Completer<void>();
        e.repo.addGate = () => gate.future;
        _enqueueTwo(e);
        final List<File> files = <File>[
          for (final PendingNotePhoto a in _jobs(e.c).single.adds) a.file,
        ];
        await Future<void>.delayed(Duration.zero);

        (e.c.read(authProvider.notifier) as FixedRoleAuth).switchUser('u2');
        await Future<void>.delayed(Duration.zero);
        for (final File f in files) {
          await _gone(f);
        }

        expect(files.map((File f) => f.existsSync()), everyElement(isFalse));
        gate.complete();
      },
    );

    test(
      'logout with only FAILED jobs: their scratch files are deleted',
      () async {
        final _Env e = await _open();
        e.repo.failNext('add', const ClientNoteNetworkFailure());
        _q(e.c).enqueue(
          bookingId: 'b1',
          baseVersion: 1,
          baseCount: 0,
          adds: <PickedImage>[_file(e, 'f')],
          clearText: true,
        );
        await _idle(e.c);
        final NotePhotoJob job = _jobs(e.c).single;
        expect(job.adds.single.isUploading, isFalse, reason: 'a failed job');
        final File f = job.adds.single.file;
        expect(f.existsSync(), isTrue);

        (e.c.read(authProvider.notifier) as FixedRoleAuth).switchUser('u2');
        await Future<void>.delayed(Duration.zero);
        await _gone(f);

        expect(_jobs(e.c), isEmpty);
        expect(f.existsSync(), isFalse);
        expect(e.repo.calls, hasLength(1), reason: 'nothing is re-sent');
      },
    );
  });

  group('deleting a note with queued jobs', () {
    Future<NoteEditorController> editor(_Env e) async {
      e.c.listen(noteEditorControllerProvider('b1'), (_, _) {});
      await e.c.read(noteEditorControllerProvider('b1').future);
      return e.c.read(noteEditorControllerProvider('b1').notifier);
    }

    test('queued and running jobs are dropped, files deleted, pill entries '
        'cancelled, nothing is sent after the delete', () async {
      final _Env e = await _open();
      final NoteEditorController ctl = await editor(e);
      final Completer<void> gate = Completer<void>();
      e.repo.addGate = () => gate.future;
      _enqueueTwo(e, clear: true);
      _q(e.c).enqueue(
        bookingId: 'b1',
        baseVersion: 1,
        baseCount: 0,
        text: 'follow-up',
      );
      final List<File> files = <File>[
        for (final PendingNotePhoto a in _jobs(e.c).first.adds) a.file,
      ];
      await Future<void>.delayed(Duration.zero);
      expect(e.c.read(photoUploadProgressProvider).isActive, isTrue);

      await ctl.delete();
      e.repo.addGate = null;
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      for (final File f in files) {
        await _gone(f);
      }

      expect(_jobs(e.c), isEmpty);
      expect(files.map((File f) => f.existsSync()), everyElement(isFalse));
      expect(e.c.read(photoUploadProgressProvider).isIdle, isTrue);
      expect(
        e.repo.calls,
        <String>['add@1', 'delete'],
        reason: 'no second add, no follow-up text PUT after the delete',
      );
    });

    test(
      'a retry of a failed photo cannot recreate the deleted note',
      () async {
        final _Env e = await _open();
        final NoteEditorController ctl = await editor(e);
        e.repo.failNext('add', const ClientNoteNetworkFailure());
        _q(e.c).enqueue(
          bookingId: 'b1',
          baseVersion: 1,
          baseCount: 0,
          adds: <PickedImage>[_file(e, 'f')],
        );
        await _idle(e.c);
        final String photoId = _jobs(e.c).single.adds.single.id;
        final File f = _jobs(e.c).single.adds.single.file;

        await ctl.delete();
        await _gone(f);
        _q(e.c).retry('b1', photoId);
        await _idle(e.c);

        expect(_jobs(e.c), isEmpty);
        expect(f.existsSync(), isFalse);
        expect(e.repo.calls, <String>['add@1', 'delete']);
      },
    );
  });

  group('a retry after the note stopped being editable', () {
    Future<(_Env, String, File)> failedJob() async {
      final _Env e = await _open();
      e.repo.failNext('add', const ClientNoteNetworkFailure());
      _q(e.c).enqueue(
        bookingId: 'b1',
        baseVersion: 1,
        baseCount: 0,
        adds: <PickedImage>[_file(e, 'f')],
        clearText: true,
      );
      await _idle(e.c);
      final PendingNotePhoto a = _jobs(e.c).single.adds.single;
      return (e, a.id, a.file);
    }

    test('403 on the retry: stops with access denied, job and file '
        'discarded, no clear PUT', () async {
      final (_Env e, String id, File f) = await failedJob();
      // The reload still shows an editable note; the server refuses the add.
      e.repo.failNext('add', const ClientNoteAccessDenied(status: 403));

      _q(e.c).retry('b1', id);
      await _idle(e.c);
      await _gone(f);

      expect(_jobs(e.c), isEmpty);
      expect(f.existsSync(), isFalse);
      expect(e.repo.calls, <String>['add@1', 'add@1']);
      expect(
        e.c
            .read(photoUploadProgressProvider)
            .result
            ?.text(AppLocalizationsUk()),
        AppLocalizationsUk().uploadErrorForbidden,
      );
    });

    test(
      'the reload already shows editable=false: nothing is sent, the job and '
      'file are discarded, the pill says no rights',
      () async {
        final (_Env e, String id, File f) = await failedJob();
        e.repo.current = e.repo.current!.copyWith(editable: false);

        _q(e.c).retry('b1', id);
        await _idle(e.c);
        await _gone(f);

        expect(e.repo.calls, <String>['add@1'], reason: 'no request goes out');
        expect(_jobs(e.c), isEmpty);
        expect(f.existsSync(), isFalse);
        expect(
          e.c
              .read(photoUploadProgressProvider)
              .result
              ?.text(AppLocalizationsUk()),
          AppLocalizationsUk().uploadErrorForbidden,
        );
      },
    );
  });
  group('R12: a retry never recreates a note deleted elsewhere', () {
    Future<(_Env, String, File)> failedAdd({required int? baseVersion}) async {
      final _Env e = await _open();
      if (baseVersion == null) {
        e.repo
          ..current = null
          ..block = const ClientNoteBlock(writable: true);
      }
      e.repo.failNext('add', const ClientNoteNetworkFailure());
      _q(e.c).enqueue(
        bookingId: 'b1',
        baseVersion: baseVersion,
        baseCount: 0,
        adds: <PickedImage>[_file(e, 'f')],
      );
      await _idle(e.c);
      final PendingNotePhoto a = _jobs(e.c).single.adds.single;
      return (e, a.id, a.file);
    }

    test('hadNote and the reload finds no note: nothing is sent, job and '
        'file discarded, pill is the failed summary (not forbidden)', () async {
      final (_Env e, String id, File f) = await failedAdd(baseVersion: 1);
      expect(_jobs(e.c).single.hadNote, isTrue);
      // The note was deleted on another device.
      e.repo
        ..current = null
        ..block = const ClientNoteBlock(writable: true);

      _q(e.c).retry('b1', id);
      await _idle(e.c);
      await _gone(f);

      expect(e.repo.calls, <String>['add@1'], reason: 'no addPhoto is sent');
      expect(_jobs(e.c), isEmpty);
      expect(f.existsSync(), isFalse);
      final AppLocalizationsUk l10n = AppLocalizationsUk();
      final String? text = e.c
          .read(photoUploadProgressProvider)
          .result
          ?.text(l10n);
      expect(text, l10n.portfolioPhotosAddFailed(1, 1));
      expect(text, isNot(l10n.uploadErrorForbidden));
    });

    test('hadNote false (a photo-only new note): the retry still creates the '
        'note with no version', () async {
      final (_Env e, String id, _) = await failedAdd(baseVersion: null);
      expect(_jobs(e.c).single.hadNote, isFalse);

      _q(e.c).retry('b1', id);
      await _idle(e.c);

      expect(e.repo.calls, <String>['add@null', 'add@null']);
      expect(_jobs(e.c), isEmpty);
    });
  });
}
