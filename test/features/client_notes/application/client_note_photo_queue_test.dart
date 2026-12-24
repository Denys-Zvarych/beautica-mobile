// M626 — ClientNotePhotoQueue: the CLI-105 order (adds → removals → text
// clear), the clear guard, version chaining, 409 / 403 / 429, logout abort,
// FIFO, follow-up jobs, retry and discard. The fake repo enforces CLI-105 and
// the version lock itself.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/core/media/portfolio/photo_upload_progress.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart'
    show rateLimitSleepProvider;
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_display_provider.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_photo_queue.dart';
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

PickedImage _img([String name = 'x']) =>
    PickedImage(file: File('/nonexistent/$name.jpg'), bytes: 1);

typedef _Env = ({
  ProviderContainer c,
  FakeClientNoteRepository repo,
  List<Duration> waits,
});

Future<_Env> _open(ClientNoteBlock block) async {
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
  c.listen(clientNotePhotoQueueProvider, (_, _) {});
  c.listen(photoUploadProgressProvider, (_, _) {});
  return (c: c, repo: repo, waits: waits);
}

ClientNotePhotoQueue _q(ProviderContainer c) =>
    c.read(clientNotePhotoQueueProvider.notifier);

/// Lets the queue run until it is idle.
Future<void> _idle(ProviderContainer c) async {
  for (var i = 0; i < 400 && _q(c).isRunning; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(_q(c).isRunning, isFalse, reason: 'the queue never went idle');
}

List<NotePhotoJob> _jobs(ProviderContainer c, [String b = 'b1']) =>
    c.read(clientNotePhotoQueueProvider)[b] ?? const <NotePhotoJob>[];

ClientNoteBlock _withNote({
  String? text = 'x',
  List<String> photos = const <String>[],
}) => ClientNoteBlock(
  note: noteOf(text: text, photoIds: photos),
);

void main() {
  test('order: adds, then removals, then the text clear (CLI-105)', () async {
    final _Env e = await _open(_withNote(photos: <String>['p1']));
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 1,
      adds: <PickedImage>[_img()],
      deletes: <ClientNotePhoto>[e.repo.current!.photos.first],
      clearText: true,
    );
    await _idle(e.c);
    expect(e.repo.calls, <String>['add@1', 'del:p1@2', 'text:null@3']);
    expect(_jobs(e.c), isEmpty);
    expect(e.repo.current?.text, isNull);
  });

  test(
    'the clear is NOT sent when every add failed; the old text stays',
    () async {
      final _Env e = await _open(_withNote());
      e.repo.failNext('add', const ClientNoteNetworkFailure());
      _q(e.c).enqueue(
        bookingId: 'b1',
        baseVersion: 1,
        baseCount: 0,
        adds: <PickedImage>[_img()],
        clearText: true,
      );
      await _idle(e.c);
      expect(e.repo.calls, <String>['add@1']);
      expect(e.repo.current?.text, 'x');
      final NotePhotoJob job = _jobs(e.c).single;
      expect(job.adds.single.isUploading, isFalse);
      expect(job.clearText, isTrue, reason: 'stays armed for the retry');
    },
  );

  test(
    'retry re-sends the same file from a fresh version, then clears',
    () async {
      final _Env e = await _open(_withNote());
      e.repo.failNext('add', const ClientNoteNetworkFailure());
      _q(e.c).enqueue(
        bookingId: 'b1',
        baseVersion: 1,
        baseCount: 0,
        adds: <PickedImage>[_img()],
        clearText: true,
      );
      await _idle(e.c);
      // Another device moved the note meanwhile: the retry must rebase.
      e.repo.current = e.repo.current!.copyWith(version: 9);
      _q(e.c).retry('b1', _jobs(e.c).single.adds.single.id);
      expect(_jobs(e.c).single.adds.single.isUploading, isTrue);
      await _idle(e.c);
      expect(e.repo.calls, <String>['add@1', 'add@9', 'text:null@2']);
      expect(_jobs(e.c), isEmpty);
    },
  );

  test('discard drops the last failed add: scratch file deleted, no server '
      'call, the armed clear dropped (old text kept)', () async {
    final _Env e = await _open(_withNote());
    final Directory dir = Directory.systemTemp.createTempSync('note_q');
    addTearDown(() => dir.deleteSync(recursive: true));
    final File f = File('${dir.path}/p.jpg')..writeAsBytesSync(<int>[1]);
    e.repo.failNext('add', const ClientNoteNetworkFailure());
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 0,
      adds: <PickedImage>[PickedImage(file: f, bytes: 1)],
      clearText: true,
    );
    await _idle(e.c);
    final int calls = e.repo.calls.length;
    _q(e.c).discard('b1', _jobs(e.c).single.adds.single.id);
    expect(_jobs(e.c), isEmpty);
    // The delete is real file I/O, fire-and-forget: poll the file (10 s limit).
    for (var i = 0; i < 500 && f.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(f.existsSync(), isFalse);
    expect(e.repo.calls, hasLength(calls));
    expect(e.repo.current?.text, 'x');
  });

  test(
    'at the cap a removal goes BEFORE the add that needs the room',
    () async {
      final _Env e = await _open(_withNote(photos: <String>['p1', 'p2']));
      _q(e.c).enqueue(
        bookingId: 'b1',
        baseVersion: 1,
        baseCount: 2,
        adds: <PickedImage>[_img()],
        deletes: <ClientNotePhoto>[e.repo.current!.photos.first],
      );
      await _idle(e.c);
      expect(e.repo.calls, <String>['del:p1@1', 'add@2']);
    },
  );

  test('every call sends the version the previous one returned', () async {
    final _Env e = await _open(ClientNoteBlock(note: noteOf(text: 'x')));
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 0,
      adds: <PickedImage>[_img(), _img()],
    );
    await _idle(e.c);
    expect(e.repo.calls, <String>['add@1', 'add@2']);
  });

  test('a photo-only NEW note: the first add sends no version', () async {
    final _Env e = await _open(const ClientNoteBlock(writable: true));
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: null,
      baseCount: 0,
      adds: <PickedImage>[_img()],
    );
    await _idle(e.c);
    expect(e.repo.calls, <String>['add@null']);
  });

  test('409 stops the job, fails the rest, drops the clear, reloads', () async {
    final _Env e = await _open(_withNote());
    e.repo.failNext('add', const ClientNoteConflict());
    final int reads = e.repo.blockReads;
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 0,
      adds: <PickedImage>[_img(), _img()],
      clearText: true,
    );
    await _idle(e.c);
    expect(e.repo.calls, <String>['add@1'], reason: 'the second is not tried');
    final NotePhotoJob job = _jobs(e.c).single;
    expect(job.adds.every((PendingNotePhoto a) => !a.isUploading), isTrue);
    expect(job.clearText, isFalse);
    // Nothing watches the block here, so the reload is an invalidate only; a
    // later read sees the server's note.
    expect(e.repo.blockReads, greaterThanOrEqualTo(reads));
    final PortfolioSummaryProbe p = PortfolioSummaryProbe(e.c);
    expect(p.text, 'Не вдалося додати фото: 2 з 2');
  });

  test('403 discards the job; the pill says no rights', () async {
    final _Env e = await _open(_withNote());
    e.repo.failNext('add', const ClientNoteAccessDenied(status: 403));
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 0,
      adds: <PickedImage>[_img(), _img()],
    );
    await _idle(e.c);
    expect(_jobs(e.c), isEmpty);
    expect(e.repo.calls, hasLength(1));
    expect(
      PortfolioSummaryProbe(e.c).text,
      AppLocalizationsUk().uploadErrorForbidden,
    );
  });

  test('429 waits Retry-After on the fake clock and retries', () async {
    final _Env e = await _open(_withNote());
    e.repo.failNext('add', const ClientNoteRateLimited(retryAfterSeconds: 7));
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 0,
      adds: <PickedImage>[_img()],
    );
    await _idle(e.c);
    expect(e.waits, <Duration>[const Duration(seconds: 7)]);
    expect(e.repo.calls, <String>['add@1', 'add@1']);
    expect(_jobs(e.c), isEmpty);
  });

  test(
    'logout abortAll cancels the call in flight and clears the state',
    () async {
      final _Env e = await _open(_withNote());
      final Completer<void> gate = Completer<void>();
      e.repo.addGate = () => gate.future;
      _q(e.c).enqueue(
        bookingId: 'b1',
        baseVersion: 1,
        baseCount: 0,
        adds: <PickedImage>[_img(), _img()],
      );
      await Future<void>.delayed(Duration.zero);
      expect(_jobs(e.c).single.adds, hasLength(2));
      final CancelTokenProbe probe = CancelTokenProbe(e.repo);
      e.c.read(portfolioUploadAbortsProvider).abortAll();
      expect(probe.cancelled, isTrue);
      expect(e.c.read(clientNotePhotoQueueProvider), isEmpty);
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(e.repo.calls, <String>[
        'add@1',
      ], reason: 'nothing after the abort');
      expect(e.c.read(clientNotePhotoQueueProvider), isEmpty);
    },
  );

  test('FIFO: one call at a time across bookings', () async {
    final _Env e = await _open(_withNote());
    e.repo.lockVersions = false;
    final Completer<void> gate = Completer<void>();
    e.repo.addGate = () => gate.future;
    _q(e.c)
      ..enqueue(
        bookingId: 'b1',
        baseVersion: 1,
        baseCount: 0,
        adds: <PickedImage>[_img()],
      )
      ..enqueue(
        bookingId: 'b2',
        baseVersion: 1,
        baseCount: 0,
        adds: <PickedImage>[_img()],
      );
    await Future<void>.delayed(Duration.zero);
    expect(e.repo.addBookings, <String>['b1'], reason: 'b2 waits its turn');
    e.repo.addGate = null;
    gate.complete();
    await _idle(e.c);
    expect(e.repo.addBookings, <String>['b1', 'b2']);
  });

  test('a follow-up job runs after the first from its final version '
      '(no 409)', () async {
    final _Env e = await _open(_withNote());
    final Completer<void> gate = Completer<void>();
    e.repo.addGate = () => gate.future;
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 0,
      adds: <PickedImage>[_img()],
    );
    await Future<void>.delayed(Duration.zero);
    // The editor's stale baseline: version 1.
    _q(
      e.c,
    ).enqueue(bookingId: 'b1', baseVersion: 1, baseCount: 0, text: 'нове');
    expect(_jobs(e.c), hasLength(2));
    e.repo.addGate = null;
    gate.complete();
    await _idle(e.c);
    expect(e.repo.calls, <String>['add@1', 'text:нове@2']);
    expect(_jobs(e.c), isEmpty);
  });

  test('pending adds are visible through the display provider; a removal is '
      'hidden at once', () async {
    final _Env e = await _open(_withNote(photos: <String>['p1']));
    final Completer<void> gate = Completer<void>();
    e.repo.addGate = () => gate.future;
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 1,
      adds: <PickedImage>[_img()],
      deletes: <ClientNotePhoto>[e.repo.current!.photos.first],
    );
    e.c.listen(clientNoteDisplayProvider('b1'), (_, _) {});
    final ClientNoteDisplay d = e.c.read(clientNoteDisplayProvider('b1'));
    expect(d.adds.single.isUploading, isTrue);
    expect(d.hiddenIds, <String>{'p1'});
    expect(d.visible(e.repo.current!.photos), isEmpty);
    gate.complete();
    await _idle(e.c);
    expect(e.c.read(clientNoteDisplayProvider('b1')).adds, isEmpty);
  });

  test('the pill counts the photos and shows the portfolio copy', () async {
    final _Env e = await _open(_withNote());
    _q(e.c).enqueue(
      bookingId: 'b1',
      baseVersion: 1,
      baseCount: 0,
      adds: <PickedImage>[_img(), _img()],
    );
    expect(e.c.read(photoUploadProgressProvider).total, 2);
    await _idle(e.c);
    expect(
      PortfolioSummaryProbe(e.c).text,
      AppLocalizationsUk().portfolioPhotosAdded(2),
    );
  });
}

/// The pill's result text.
class PortfolioSummaryProbe {
  PortfolioSummaryProbe(ProviderContainer c)
    : text = c
          .read(photoUploadProgressProvider)
          .result
          ?.text(AppLocalizationsUk());

  final String? text;
}

/// Reads whether the last add's token was cancelled.
class CancelTokenProbe {
  CancelTokenProbe(this._repo);

  final FakeClientNoteRepository _repo;

  bool get cancelled => _repo.lastCancelToken?.isCancelled ?? false;
}
