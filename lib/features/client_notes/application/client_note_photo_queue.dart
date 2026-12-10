// M626 (CLI-129..132) — the keep-alive background queue behind «Зберегти» of a
// client note. Save sends only the non-blank text `PUT` synchronously
// (`NoteEditorController`) and hands everything else here, so the editor closes
// at once. The sequencing is MOVED out of the editor's former save queue
// (M623 D7, CLI-105), not copied:
//   1. adds in editor order — a removal first whenever the note already holds
//      2 (the cap);
//   2. the remaining removals;
//   3. the text-CLEARING `PUT` (`text: null`) LAST, and only while the note
//      keeps a photo — the server refuses a note with neither (CLI-105), so
//      the old text keeps it valid until an add landed. If every add failed
//      the clear stays armed for the failed photo's retry.
// Every call sends the version the previous call returned; calls run one at a
// time across all bookings (FIFO, the B618 upload limiter), a 429 follows
// MED-54 (the shared `retryOnRateLimit`).
//
// Progress rides the 617 pill (`PhotoUploadProgressNotifier`, one key per
// batch so overlapping batches add up); logout stops the queue through the
// shared `PortfolioUploadAborts` (registered for the provider's lifetime, so a
// queue holding only failed jobs is stopped too). Deleting a note purges its
// jobs ([purge]). Queued work is NOT resumed after an app kill
// (MED-E12): the text is already saved and the server note stays valid.
//
// PII: nothing here logs text, ids, paths or `$e`.

import 'dart:async';
import 'dart:developer';

import 'package:beautica_mobile/core/media/beautica_image.dart'
    show evictClientNotePhoto;
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/portfolio/photo_upload_progress.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_batch_summary.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart'
    show kPortfolioProgressStep, rateLimitSleepProvider;
import 'package:beautica_mobile/core/media/rate_limit_retry.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart';
import 'package:beautica_mobile/features/client_notes/application/note_photo_job.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'client_note_photo_queue.g.dart';

const String _tag = 'feature.client_notes';

/// The key the queue registers its abort under in `PortfolioUploadAborts`.
const String _abortKey = 'client-note-photo-queue';

typedef _Res = ({ClientNote? note, ClientNoteFailure? failure});

/// Where a booking's version chain stands.
typedef _Cur = ({int? version, int count});

/// One queued run: a job and the pill batch it reports under.
typedef _Run = ({int jobId, String pillKey});

/// The queue's state: the jobs of each booking, oldest first. A job leaves the
/// map when it is done; a job holding failed photos (or an armed clear) stays.
@Riverpod(keepAlive: true)
class ClientNotePhotoQueue extends _$ClientNotePhotoQueue {
  final List<_Run> _fifo = <_Run>[];
  final Map<String, _Cur> _chain = <String, _Cur>{};
  int _gen = 0;
  int _pumpGen = -1;
  int _seq = 0;
  CancelToken? _token;
  Completer<void>? _rateWait;
  late MediaPickService _pick;
  late PhotoUploadProgressNotifier _progress;
  final Set<String> _pillKeys = <String>{};

  /// Every scratch file the queue still owns (identity set): a teardown deletes
  /// them all without reading `state` (gone when the rebuild disposes us).
  final Set<PickedImage> _scratch = Set<PickedImage>.identity();
  _Run? _running;
  final Set<int> _purged = <int>{};

  @override
  Map<String, List<NotePhotoJob>> build() {
    // Sign-out / account switch drops everything (the 617 notifier's rule).
    ref.watch(authProvider.select(authUserIdOrNull));
    _pick = ref.read(mediaPickServiceProvider);
    _progress = ref.read(photoUploadProgressProvider.notifier);
    // Logout's abort covers the provider's whole life: a queue holding only
    // failed jobs (no pump running) is torn down too.
    final PortfolioUploadAborts aborts = ref.read(
      portfolioUploadAbortsProvider,
    );
    void abort() => _teardown(notify: true);
    aborts.register(_abortKey, abort);
    ref.onDispose(() {
      aborts.unregister(_abortKey, abort);
      _teardown(notify: false);
    });
    return const <String, List<NotePhotoJob>>{};
  }

  // ── public API ────────────────────────────────────────────────────────

  /// [bookingId] has a job queued, running or failed.
  bool hasJobs(String bookingId) =>
      (state[bookingId] ?? const <NotePhotoJob>[]).isNotEmpty;

  /// A run is in progress or queued (the queue is not idle).
  bool get isRunning => _pumpGen == _gen;

  /// How many photo adds (pending or failed) [bookingId]'s jobs hold.
  int addCount(String bookingId) => <PendingNotePhoto>[
    for (final NotePhotoJob j in state[bookingId] ?? const <NotePhotoJob>[])
      ...j.adds,
  ].length;

  /// Queues one save's background work. [baseVersion] / [baseCount] are the
  /// server note's version and photo count the save started from (after its
  /// synchronous text PUT, if any). A job queued while another of the same
  /// booking exists becomes a follow-up of it (CLI-131).
  void enqueue({
    required String bookingId,
    required int? baseVersion,
    required int baseCount,
    List<PickedImage> adds = const <PickedImage>[],
    List<ClientNotePhoto> deletes = const <ClientNotePhoto>[],
    bool clearText = false,
    String? text,
  }) {
    if (adds.isEmpty && deletes.isEmpty && !clearText && text == null) return;
    final List<NotePhotoJob> existing =
        state[bookingId] ?? const <NotePhotoJob>[];
    final NotePhotoJob job = NotePhotoJob(
      id: _seq++,
      bookingId: bookingId,
      baseVersion: baseVersion,
      baseCount: baseCount,
      hadNote: baseVersion != null,
      followUp: existing.isNotEmpty,
      text: text,
      adds: <PendingNotePhoto>[
        for (final PickedImage i in adds)
          PendingNotePhoto(id: 'a${_seq++}', image: i),
      ],
      deletes: deletes,
      clearText: clearText,
    );
    _scratch.addAll(adds);
    state = <String, List<NotePhotoJob>>{
      ...state,
      bookingId: <NotePhotoJob>[...existing, job],
    };
    _schedule(job.id, job.adds.length);
  }

  /// The note of [bookingId] was deleted: its jobs must not outlive it. Cancels
  /// the call in flight when it belongs to this booking, drops its queued and
  /// failed jobs, deletes their scratch files and withdraws their pill
  /// entries. Nothing is sent for them afterwards, and no retry can recreate
  /// the note.
  void purge(String bookingId) {
    final List<NotePhotoJob> jobs = state[bookingId] ?? const <NotePhotoJob>[];
    if (jobs.isEmpty) return;
    final Set<int> ids = <int>{for (final NotePhotoJob j in jobs) j.id};
    _fifo.removeWhere((_Run r) {
      if (!ids.contains(r.jobId)) return false;
      _withdrawPill(r.pillKey);
      return true;
    });
    final _Run? running = _running;
    if (running != null && ids.contains(running.jobId)) {
      _purged.add(running.jobId);
      _withdrawPill(running.pillKey);
      _token?.cancel();
      final Completer<void>? w = _rateWait;
      _rateWait = null;
      if (w != null && !w.isCompleted) w.complete();
    }
    _chain.remove(bookingId);
    for (final NotePhotoJob j in jobs) {
      for (final PendingNotePhoto a in j.adds) {
        _discardFile(a.image);
      }
    }
    state = <String, List<NotePhotoJob>>{...state}..remove(bookingId);
  }

  /// Re-sends a failed photo: it goes to the FIFO tail, on a version read
  /// fresh first. No picker — the same file again (D12).
  void retry(String bookingId, String photoId) {
    final NotePhotoJob? job = _jobWithAdd(bookingId, photoId);
    if (job == null) return;
    _putJob(
      job.copyWith(
        reload: true,
        adds: <PendingNotePhoto>[
          for (final PendingNotePhoto a in job.adds)
            if (a.id == photoId) a.copyWith(progress: 0, failure: null) else a,
        ],
      ),
    );
    _schedule(job.id, 1);
  }

  /// Drops a failed photo and its scratch file. No server call. When it was
  /// the job's last photo the job ends and an armed clear is dropped — the
  /// note keeps its old text (CLI-105).
  void discard(String bookingId, String photoId) {
    final NotePhotoJob? job = _jobWithAdd(bookingId, photoId);
    if (job == null) return;
    PendingNotePhoto? gone;
    final List<PendingNotePhoto> rest = <PendingNotePhoto>[];
    for (final PendingNotePhoto a in job.adds) {
      if (a.id == photoId) {
        gone = a;
      } else {
        rest.add(a);
      }
    }
    if (gone == null || gone.isUploading) return;
    _discardFile(gone.image);
    if (rest.isEmpty && job.deletes.isEmpty) {
      _removeJob(job);
    } else {
      _putJob(
        job.copyWith(
          adds: rest,
          clearText: rest.isEmpty ? false : job.clearText,
        ),
      );
    }
  }

  // ── scheduling ────────────────────────────────────────────────────────

  void _schedule(int jobId, int addCount) {
    String? key;
    if (addCount > 0) {
      key = 'client-note-batch-${_seq++}';
      _pillKeys.add(key);
      _progress.begin(key, addCount);
    }
    _fifo.add((jobId: jobId, pillKey: key ?? ''));
    if (_pumpGen != _gen) {
      _pumpGen = _gen;
      unawaited(_pump(_gen));
    }
  }

  Future<void> _pump(int gen) async {
    try {
      while (gen == _gen && _fifo.isNotEmpty) {
        final _Run run = _fifo.removeAt(0);
        _running = run;
        try {
          await _runJob(gen, run);
        } finally {
          _running = null;
          _purged.remove(run.jobId);
        }
      }
    } on Object catch (e) {
      if (gen == _gen) {
        log('photo queue stopped: ${e.runtimeType}', name: _tag, level: 1000);
      }
    } finally {
      if (_pumpGen == gen) _pumpGen = -1;
    }
  }

  /// Logout / user change / dispose: cancels the call in flight and the 429
  /// wait, deletes every scratch file (running, queued and failed jobs alike),
  /// forgets every job. `_gen++` is NOT redundant with the state wipe: it stops
  /// the old pump, so an enqueue of the next user starts a fresh one at once.
  void _teardown({required bool notify}) {
    _gen++;
    _token?.cancel();
    _token = null;
    final Completer<void>? w = _rateWait;
    _rateWait = null;
    if (w != null && !w.isCompleted) w.complete();
    _fifo.clear();
    _chain.clear();
    for (final PickedImage i in _scratch.toList()) {
      _discardFile(i);
    }
    if (notify) {
      for (final String k in _pillKeys) {
        _progress.cancel(k);
      }
      state = const <String, List<NotePhotoJob>>{};
    }
    _pillKeys.clear();
  }

  // ── one run ───────────────────────────────────────────────────────────

  Future<void> _runJob(int gen, _Run run) async {
    bool alive() => gen == _gen && !_purged.contains(run.jobId);
    NotePhotoJob? job = _find(run.jobId);
    if (job == null) {
      _pillDone(run.pillKey, null);
      return;
    }
    final String bookingId = job.bookingId;
    final ClientNoteRepository repo = ref.read(clientNoteRepositoryProvider);
    final RateLimitSleep sleep = ref.read(rateLimitSleepProvider);
    final CancelToken token = _token = CancelToken();
    var tripped = false; // MED-54 breaker
    var any = false; // a write succeeded
    var added = 0;
    var failed = 0;
    ClientNoteFailure? stop;
    var settled = false; // the last write's reads were already refetched
    _Cur cur = job.followUp
        ? (_chain[bookingId] ??
              (version: job.baseVersion, count: job.baseCount))
        : (version: job.baseVersion, count: job.baseCount);
    // R12: this job (or the chain it follows) already saw the note.
    final bool hadNote = job.hadNote || cur.version != null;
    final int total = job.adds
        .where((PendingNotePhoto a) => a.isUploading)
        .length;

    Future<_Res> attempt(Future<ClientNote> Function(int? v) op) async {
      try {
        return (note: await op(cur.version), failure: null);
      } on ClientNoteFailure catch (f) {
        return (note: null, failure: f);
      }
    }

    /// One call with the MED-54 429 retry; chains [cur].
    Future<_Res> call(Future<ClientNote> Function(int? v) op) async {
      final _Res r = await retryOnRateLimit<_Res>(
        maxAttempts: tripped ? 1 : kRateLimitMaxAttempts,
        send: (_) => attempt(op),
        retryAfterOf: (_Res r) => switch (r.failure) {
          ClientNoteRateLimited(:final int? retryAfterSeconds) =>
            rateLimitWaitSeconds(retryAfterSeconds),
          _ => null,
        },
        wait: (Duration d) => _wait(d, sleep),
        alive: alive,
        onCancelled: () async =>
            (note: null, failure: const ClientNoteCancelled()),
      );
      final ClientNote? n = r.note;
      if (n != null) {
        cur = (version: n.version, count: n.photos.length);
        any = true;
        settled = false;
      }
      if (r.failure is ClientNoteRateLimited) tripped = true;
      return r;
    }

    Future<void> removeOne(ClientNotePhoto rp) async {
      final _Res d = await call(
        (int? v) => v == null
            ? Future<ClientNote>.error(const ClientNoteConflict())
            : repo.deletePhoto(bookingId, rp.id, v, cancelToken: token),
      );
      if (!alive()) return;
      final ClientNoteFailure? df = d.failure;
      if (df == null) {
        unawaited(evictClientNotePhoto(rp.cacheKey));
        await _settle(bookingId);
        settled = true;
      } else if (df.stopsQueue) {
        stop = df;
      }
      // A failed removal is not retried (R5): the photo reappears from server
      // truth. Either way it leaves the job.
      if (alive()) _dropDelete(run.jobId, rp.id);
    }

    // 0. A retry reads the note first: its version is fresh (D12).
    if (job.reload) {
      try {
        final ClientNoteBlock b = await repo.getBlock(
          bookingId,
          cancelToken: token,
        );
        final ClientNote? n = b.note;
        if (!(n?.editable ?? b.writable)) {
          // The note stopped being editable meanwhile: send nothing.
          stop = const ClientNoteAccessDenied(status: 403);
        } else if (n == null && hadNote) {
          // R12: the note was deleted elsewhere — a retry must not recreate it.
          stop = const ClientNoteGone();
        } else {
          cur = (version: n?.version, count: n?.photos.length ?? 0);
        }
      } on ClientNoteFailure catch (f) {
        stop = f;
      }
      if (!alive()) return;
    }

    // 1. A follow-up job carries the non-blank text of its save.
    final String? text = job.text;
    if (stop == null && text != null) {
      final _Res r = await call(
        (int? v) => repo.saveText(bookingId, text, v, cancelToken: token),
      );
      if (!alive()) return;
      if (r.failure != null) stop = r.failure;
    }

    // 2. Adds, interleaved with removals so the cap holds.
    final Set<String> attempted = <String>{};
    while (stop == null) {
      if (!alive()) return;
      job = _find(run.jobId);
      if (job == null) break;
      final PendingNotePhoto? add = job.adds
          .where(
            (PendingNotePhoto a) => a.isUploading && !attempted.contains(a.id),
          )
          .firstOrNull;
      if (add == null) break;
      attempted.add(add.id);
      if (cur.count >= kClientNoteMaxPhotos && job.deletes.isNotEmpty) {
        await removeOne(job.deletes.first);
        if (!alive()) return;
        if (stop != null) break;
      }
      final _Res r = await call(
        (int? v) => repo.addPhoto(
          bookingId,
          add.file,
          v,
          cancelToken: token,
          onSendProgress: (int sent, int all) =>
              _progressOf(run.jobId, add.id, all <= 0 ? 0 : sent / all),
        ),
      );
      if (!alive()) return;
      if (run.pillKey.isNotEmpty) _progress.step(run.pillKey);
      final ClientNoteFailure? f = r.failure;
      if (f == null) {
        added++;
        // Waits for the new block so the tile hands over to the stored photo
        // with no gap; the run's end does not repeat this refetch.
        await _settle(bookingId);
        settled = true;
        if (!alive()) return;
        _dropAdd(run.jobId, add.id);
        _discardFile(add.image);
      } else {
        failed++;
        _editJob(
          run.jobId,
          (NotePhotoJob j) => j.copyWith(
            adds: <PendingNotePhoto>[
              for (final PendingNotePhoto a in j.adds)
                if (a.id == add.id) a.copyWith(failure: f, progress: 0) else a,
            ],
          ),
        );
        if (f.stopsQueue) stop = f;
      }
    }

    // 3. Remaining removals.
    while (stop == null) {
      if (!alive()) return;
      job = _find(run.jobId);
      if (job == null || job.deletes.isEmpty) break;
      await removeOne(job.deletes.first);
      if (!alive()) return;
    }

    // 4. The text-clearing PUT, last: only while the note keeps a photo.
    job = _find(run.jobId);
    var clearArmed = job?.clearText ?? false;
    if (stop == null && clearArmed) {
      final bool canClear = added > 0 || cur.count >= 1;
      if (canClear) {
        final _Res r = await call(
          (int? v) => repo.saveText(bookingId, null, v, cancelToken: token),
        );
        if (!alive()) return;
        final ClientNoteFailure? tf = r.failure;
        if (tf == null) {
          clearArmed = false;
        } else if (tf is ClientNoteEmpty) {
          // Still armed: a failed photo's retry can complete it.
        } else {
          clearArmed = false;
          if (tf.stopsQueue) stop = tf;
        }
      }
    }

    _token = null;
    _chain[bookingId] = cur;
    if (any) _invalidateReads(bookingId, block: !settled);
    // Photos the stop kept from being tried count as failed in the summary.
    final int unsent = stop == null
        ? 0
        : (_find(
                run.jobId,
              )?.adds.where((PendingNotePhoto a) => a.isUploading).length ??
              0);
    _finishRun(
      run,
      stop: stop,
      clearArmed: clearArmed,
      sawNote: cur.version != null,
    );
    _pillDone(
      run.pillKey,
      total == 0
          ? null
          : summarize(
              PortfolioBatchResult(
                added: added,
                failed: failed + unsent,
                total: total,
                stop: stop is ClientNoteAccessDenied
                    ? const UploadForbiddenFailure()
                    : null,
              ),
            ),
    );
    // A stop means the note may have moved under us: show the server's truth.
    if (stop != null) _invalidateReads(bookingId);
    _forgetChainIfIdle(bookingId);
  }

  /// After the run: a finished job leaves the state; a 403 / 404 / not-writable
  /// stop discards it with its files; any other stop (a 409, a failed text)
  /// fails the photos not tried and drops its removals and clear (D5) — a
  /// retry rebases on a fresh read.
  void _finishRun(
    _Run run, {
    required ClientNoteFailure? stop,
    required bool clearArmed,
    required bool sawNote,
  }) {
    final NotePhotoJob? found = _find(run.jobId);
    if (found == null) return;
    final NotePhotoJob j = sawNote && !found.hadNote
        ? found.copyWith(hadNote: true)
        : found;
    if (stop is ClientNoteAccessDenied ||
        stop is ClientNoteNotWritable ||
        stop is ClientNoteGone) {
      for (final PendingNotePhoto a in j.adds) {
        _discardFile(a.image);
      }
      _removeJob(j);
      return;
    }
    if (stop != null) {
      _putJob(
        j.copyWith(
          deletes: const <ClientNotePhoto>[],
          clearText: false,
          text: null,
          adds: <PendingNotePhoto>[
            for (final PendingNotePhoto a in j.adds)
              a.isUploading ? a.copyWith(failure: stop, progress: 0) : a,
          ],
        ),
      );
      if (j.adds.isEmpty) _removeJob(j);
      return;
    }
    final bool hasFailed = j.adds.any((PendingNotePhoto a) => !a.isUploading);
    final bool pending = j.adds.any((PendingNotePhoto a) => a.isUploading);
    if (!hasFailed && !pending) {
      _removeJob(j);
      return;
    }
    // A clear that no failed photo can complete is dropped.
    _putJob(j.copyWith(clearText: clearArmed && hasFailed, text: null));
  }

  // ── helpers ───────────────────────────────────────────────────────────

  /// Refreshes the reads of [bookingId]'s note AFTER a successful call and, if
  /// a screen shows it, waits for the new block — so a photo's tile hands over
  /// to the stored photo with no gap.
  Future<void> _settle(String bookingId) async {
    ref.invalidate(clientNoteBlockProvider(bookingId));
    if (!ref.exists(clientNoteBlockProvider(bookingId))) return;
    try {
      await ref.read(clientNoteBlockProvider(bookingId).future);
    } on Object {
      // Best effort: the screen shows its own error state.
    }
  }

  void _invalidateReads(String bookingId, {bool block = true}) {
    if (block) ref.invalidate(clientNoteBlockProvider(bookingId));
    ref.invalidate(clientNotesProvider);
  }

  void _pillDone(String key, PortfolioBatchSummary? summary) {
    if (key.isEmpty) return;
    _pillKeys.remove(key);
    _progress.finish(key, summary);
  }

  void _withdrawPill(String key) {
    if (key.isEmpty) return;
    _pillKeys.remove(key);
    _progress.cancel(key);
  }

  Future<void> _wait(Duration d, RateLimitSleep sleep) {
    final Completer<void> c = Completer<void>();
    _rateWait = c;
    return Future.any<void>(<Future<void>>[
      sleep(d, c.future),
      c.future,
    ]).whenComplete(() {
      if (identical(_rateWait, c)) _rateWait = null;
    });
  }

  void _discardFile(PickedImage image) {
    _scratch.remove(image);
    unawaited(
      _pick.discard(image).catchError((Object _) {
        // Scratch cleanup is best-effort (the pick service sweeps stale files).
      }),
    );
  }

  void _forgetChainIfIdle(String bookingId) {
    if (!hasJobs(bookingId) &&
        !_fifo.any((_Run r) => _bookingOf(r) == bookingId)) {
      _chain.remove(bookingId);
    }
  }

  String? _bookingOf(_Run r) => _find(r.jobId)?.bookingId;

  NotePhotoJob? _find(int jobId) {
    for (final List<NotePhotoJob> jobs in state.values) {
      for (final NotePhotoJob j in jobs) {
        if (j.id == jobId) return j;
      }
    }
    return null;
  }

  NotePhotoJob? _jobWithAdd(String bookingId, String photoId) {
    for (final NotePhotoJob j in state[bookingId] ?? const <NotePhotoJob>[]) {
      if (j.adds.any((PendingNotePhoto a) => a.id == photoId)) return j;
    }
    return null;
  }

  void _putJob(NotePhotoJob job) {
    final List<NotePhotoJob> jobs =
        state[job.bookingId] ?? const <NotePhotoJob>[];
    state = <String, List<NotePhotoJob>>{
      ...state,
      job.bookingId: <NotePhotoJob>[
        for (final NotePhotoJob j in jobs)
          if (j.id == job.id) job else j,
      ],
    };
  }

  void _editJob(int jobId, NotePhotoJob Function(NotePhotoJob) edit) {
    final NotePhotoJob? j = _find(jobId);
    if (j != null) _putJob(edit(j));
  }

  void _removeJob(NotePhotoJob job) {
    final List<NotePhotoJob> rest = <NotePhotoJob>[
      for (final NotePhotoJob j
          in state[job.bookingId] ?? const <NotePhotoJob>[])
        if (j.id != job.id) j,
    ];
    final Map<String, List<NotePhotoJob>> next = <String, List<NotePhotoJob>>{
      ...state,
    };
    if (rest.isEmpty) {
      next.remove(job.bookingId);
    } else {
      next[job.bookingId] = rest;
    }
    state = next;
    _forgetChainIfIdle(job.bookingId);
  }

  void _dropDelete(int jobId, String photoId) => _editJob(
    jobId,
    (NotePhotoJob j) => j.copyWith(
      deletes: <ClientNotePhoto>[
        for (final ClientNotePhoto p in j.deletes)
          if (p.id != photoId) p,
      ],
    ),
  );

  void _dropAdd(int jobId, String addId) => _editJob(
    jobId,
    (NotePhotoJob j) => j.copyWith(
      adds: <PendingNotePhoto>[
        for (final PendingNotePhoto a in j.adds)
          if (a.id != addId) a,
      ],
    ),
  );

  /// Send progress in 5 % steps (a state write per 1 % would rebuild every
  /// listener up to ~100 times per upload), plus a final 100 %.
  void _progressOf(int jobId, String addId, double p) {
    final NotePhotoJob? j = _find(jobId);
    final PendingNotePhoto? a = j?.adds
        .where((PendingNotePhoto a) => a.id == addId)
        .firstOrNull;
    if (a == null || !a.isUploading) return;
    final double next = p.clamp(0.0, 1.0);
    if (next < 1 && next - a.progress < kPortfolioProgressStep) return;
    _editJob(
      jobId,
      (NotePhotoJob j) => j.copyWith(
        adds: <PendingNotePhoto>[
          for (final PendingNotePhoto x in j.adds)
            if (x.id == addId) x.copyWith(progress: next) else x,
        ],
      ),
    );
  }
}
