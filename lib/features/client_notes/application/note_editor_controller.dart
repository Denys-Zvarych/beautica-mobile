// M623 (D7, MED-68) — the client-note editor controller: dirty tracking and
// the SAVE QUEUE. The user taps «Зберегти» once; the controller then sends a
// sequence of calls, each carrying the `version` of the previous response
// (`null` while no note exists):
//   1. the text `PUT`, only for NON-BLANK text that changed (or a new note);
//      a photo-only new note skips it;
//   2. each new photo `POST` in editor order, one per request, a removed photo
//      `DELETE`d first whenever the server note already holds 2;
//   3. the remaining removals;
//   4. a text-CLEARING `PUT` (`text: null`) LAST — the server refuses a note
//      with neither text nor a stored photo (CLI-105), so the old text keeps
//      the note non-empty while the photo calls run. If every add failed the
//      clearing PUT is refused (`ClientNoteEmpty`): the save ends `partial`
//      with the text change still pending.
// A 429 follows MED-54 (the shared `retryOnRateLimit`); a failed photo call
// does not stop the queue; a failed text save, a 409, a 403 / 404 / 401 does.
// If anything failed the editor stays open, rebased on the last server note:
// what was saved is the baseline, the rest stays pending.
//
// PII: nothing here logs text, ids or `$e`.

import 'dart:async';

import 'package:beautica_mobile/core/media/beautica_image.dart'
    show evictClientNotePhoto;
import 'package:beautica_mobile/core/media/pick/media_kind.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart'
    show rateLimitSleepProvider;
import 'package:beautica_mobile/core/media/rate_limit_retry.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderListenableSelect, ProviderSubscription;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'note_editor_controller.g.dart';

typedef _Res = ({ClientNote? note, ClientNoteFailure? failure});

@riverpod
class NoteEditorController extends _$NoteEditorController {
  bool _cancelled = false;
  Completer<void>? _rateWait;
  CancelToken? _token;
  int _seq = 0;
  NoteEditorState? _last;

  @override
  Future<NoteEditorState> build(String bookingId) async {
    // Logout / account switch cancels a running queue and a 429 wait (MED-50).
    ref.listen<String?>(authProvider.select(authUserIdOrNull), (
      String? prev,
      String? next,
    ) {
      if (prev != next) _abort();
    });
    // `state` may not be read inside `onDispose`; mirror it instead.
    listenSelf((AsyncValue<NoteEditorState>? _, AsyncValue<NoteEditorState> n) {
      _last = n.value ?? _last;
    });
    ref.onDispose(() {
      _abort();
      final NoteEditorState? s = _last;
      if (s != null) _discardAll(s.photos);
    });
    // Read ONCE (a watch would rebuild — and wipe — the editor when a save
    // invalidates the block). The listener only keeps the auto-dispose
    // provider alive until its first value lands.
    final ProviderSubscription<AsyncValue<ClientNoteBlock>> hold = ref.listen(
      clientNoteBlockProvider(bookingId),
      (_, _) {},
    );
    try {
      final ClientNoteBlock block = await ref.read(
        clientNoteBlockProvider(bookingId).future,
      );
      final ClientNote? note = block.note;
      // M625 (D2) — read-only comes ONLY from the server's `editable` flag: a
      // deep link to the editor of a note the viewer cannot edit is refused.
      // No note yet: only a viewer allowed to write one (`writable`) may open
      // the editor — an owner/admin deep-linking to a note-less booking is
      // refused. Fail closed.
      if (note == null ? !block.writable : !note.editable) {
        throw const ClientNoteAccessDenied(status: 403);
      }
      return _fromNote(note);
    } finally {
      hold.close();
    }
  }

  static NoteEditorState _fromNote(ClientNote? note) => NoteEditorState(
    baseline: note,
    text: note?.text ?? '',
    photos: <NoteEditorPhoto>[
      for (final ClientNotePhoto p in note?.photos ?? const <ClientNotePhoto>[])
        StoredNotePhoto(p),
    ],
  );

  void _abort() {
    _cancelled = true;
    _token?.cancel();
    final Completer<void>? w = _rateWait;
    _rateWait = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  void _discardAll(List<NoteEditorPhoto> photos) {
    for (final NoteEditorPhoto p in photos) {
      if (p is NewNotePhoto) unawaited(_discard(p));
    }
  }

  Future<void> _discard(NewNotePhoto p) async {
    try {
      await ref.read(mediaPickServiceProvider).discard(p.image);
    } on Object {
      // Scratch cleanup is best-effort (the pick service sweeps stale files).
    }
  }

  // ── edits ─────────────────────────────────────────────────────────────

  void setText(String text) {
    final NoteEditorState? s = state.value;
    if (s == null || s.saving || s.text == text) return;
    state = AsyncData<NoteEditorState>(s.copyWith(text: text));
  }

  /// Opens the gallery for up to the free slots (the portfolio pick +
  /// re-encode pipeline, no crop) and adds what came back.
  Future<PickManyResult> pickPhotos() async {
    final NoteEditorState? s = state.value;
    if (s == null || s.saving || s.freeSlots <= 0) {
      return const PickManyResult();
    }
    final PickManyResult r = await ref
        .read(mediaPickServiceProvider)
        .pickMany(MediaKind.portfolio, limit: s.freeSlots);
    addPicked(r.images);
    return r;
  }

  /// Adds [images] to the free slots; the extras are discarded.
  void addPicked(List<PickedImage> images) {
    final NoteEditorState? s = state.value;
    if (s == null || !ref.mounted) return;
    final List<NoteEditorPhoto> next = <NoteEditorPhoto>[...s.photos];
    for (final PickedImage img in images) {
      final NewNotePhoto p = NewNotePhoto(localId: 'n${_seq++}', image: img);
      if (next.length < kClientNoteMaxPhotos && !s.saving) {
        next.add(p);
      } else {
        unawaited(_discard(p));
      }
    }
    state = AsyncData<NoteEditorState>(s.copyWith(photos: next));
  }

  void removePhoto(int index) {
    final NoteEditorState? s = state.value;
    if (s == null || s.saving || index < 0 || index >= s.photos.length) return;
    final List<NoteEditorPhoto> next = <NoteEditorPhoto>[...s.photos];
    final NoteEditorPhoto gone = next.removeAt(index);
    if (gone is NewNotePhoto) unawaited(_discard(gone));
    state = AsyncData<NoteEditorState>(s.copyWith(photos: next));
  }

  // ── delete ────────────────────────────────────────────────────────────

  /// Deletes the whole note. Throws a [ClientNoteFailure].
  Future<void> delete() async {
    final NoteEditorState? s = state.value;
    if (s == null || s.saving) return;
    state = AsyncData<NoteEditorState>(s.copyWith(saving: true));
    try {
      await ref.read(clientNoteRepositoryProvider).delete(bookingId);
      for (final ClientNotePhoto p
          in s.baseline?.photos ?? const <ClientNotePhoto>[]) {
        unawaited(evictClientNotePhoto(p.cacheKey));
      }
    } on ClientNoteFailure {
      if (ref.mounted) {
        state = AsyncData<NoteEditorState>(s.copyWith(saving: false));
      }
      rethrow;
    }
    _invalidateReads();
  }

  void _invalidateReads() {
    ref.invalidate(clientNoteBlockProvider(bookingId));
    ref.invalidate(clientNotesProvider);
  }

  // ── the save queue (D7) ───────────────────────────────────────────────

  Future<NoteSaveOutcome> save() async {
    final NoteEditorState? s0 = state.value;
    if (s0 == null || !s0.canSave) return NoteSaveOutcome.stopped;
    _cancelled = false;
    state = AsyncData<NoteEditorState>(s0.copyWith(saving: true));

    final ClientNoteRepository repo = ref.read(clientNoteRepositoryProvider);
    final RateLimitSleep sleep = ref.read(rateLimitSleepProvider);
    final CancelToken token = _token = CancelToken();

    ClientNote? current = s0.baseline;
    var any = false;
    var failed = false;
    var tripped = false; // MED-54 breaker
    ClientNoteFailure? stop;
    final Map<String, ClientNotePhoto> replaced = <String, ClientNotePhoto>{};
    final List<ClientNotePhoto> keepBack = <ClientNotePhoto>[];

    Future<_Res> attempt(Future<ClientNote> Function(int? v) op) async {
      try {
        return (note: await op(current?.version), failure: null);
      } on ClientNoteFailure catch (f) {
        return (note: null, failure: f);
      }
    }

    /// One call with the MED-54 429 retry; updates [current] / flags.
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
        alive: () => !_cancelled && ref.mounted,
        onCancelled: () async =>
            (note: null, failure: const ClientNoteCancelled()),
      );
      final ClientNote? n = r.note;
      if (n != null) {
        current = n;
        any = true;
      }
      if (r.failure is ClientNoteRateLimited) tripped = true;
      return r;
    }

    final List<ClientNotePhoto> removed = <ClientNotePhoto>[
      for (final ClientNotePhoto p
          in s0.baseline?.photos ?? const <ClientNotePhoto>[])
        if (!s0.photos.any(
          (NoteEditorPhoto e) => e is StoredNotePhoto && e.photo.id == p.id,
        ))
          p,
    ];
    final List<NewNotePhoto> adds = <NewNotePhoto>[
      for (final NoteEditorPhoto p in s0.photos)
        if (p is NewNotePhoto) p,
    ];

    // 1. Text — non-blank only; a clearing PUT waits for step 4.
    final bool doText = current == null
        ? s0.text.trim().isNotEmpty
        : noteTextNorm(s0.text) != noteTextNorm(current?.text);
    final String? text = s0.text.trim().isEmpty ? null : s0.text;
    final bool clearText = doText && text == null;
    if (doText && !clearText) {
      final _Res r = await call((int? v) => repo.saveText(bookingId, text, v));
      if (r.failure != null) {
        stop = r.failure; // a failed text PUT stops the queue, whatever it is
        failed = true;
      }
    }

    // 2. Adds, interleaved with removals so the cap and D5 hold.
    if (stop == null) {
      for (final NewNotePhoto add in adds) {
        if (_cancelled || !ref.mounted) {
          stop = const ClientNoteCancelled();
          break;
        }
        if ((current?.photos.length ?? 0) >= kClientNoteMaxPhotos &&
            removed.isNotEmpty) {
          final ClientNotePhoto rp = removed.removeAt(0);
          final _Res d = await call(
            (int? v) => v == null
                ? Future<ClientNote>.error(const ClientNoteConflict())
                : repo.deletePhoto(bookingId, rp.id, v),
          );
          final ClientNoteFailure? df = d.failure;
          if (df == null) unawaited(evictClientNotePhoto(rp.cacheKey));
          if (df != null) {
            failed = true;
            if (df is ClientNoteEmpty) keepBack.add(rp);
            if (df.stopsQueue) {
              stop = df;
              break;
            }
          }
        }
        final Set<String> before = <String>{
          for (final ClientNotePhoto p
              in current?.photos ?? const <ClientNotePhoto>[])
            p.id,
        };
        final _Res r = await call(
          (int? v) =>
              repo.addPhoto(bookingId, add.image.file, v, cancelToken: token),
        );
        final ClientNoteFailure? f = r.failure;
        if (f != null) {
          failed = true;
          if (f.stopsQueue) {
            stop = f;
            break;
          }
        } else {
          for (final ClientNotePhoto p
              in r.note?.photos ?? const <ClientNotePhoto>[]) {
            if (!before.contains(p.id)) replaced[add.localId] = p;
          }
          unawaited(_discard(add));
        }
      }
    }

    // 3. Remaining removals.
    if (stop == null) {
      for (final ClientNotePhoto rp in removed) {
        if (_cancelled || !ref.mounted) {
          stop = const ClientNoteCancelled();
          break;
        }
        final _Res d = await call(
          (int? v) => v == null
              ? Future<ClientNote>.error(const ClientNoteConflict())
              : repo.deletePhoto(bookingId, rp.id, v),
        );
        final ClientNoteFailure? df = d.failure;
        if (df == null) unawaited(evictClientNotePhoto(rp.cacheKey));
        if (df != null) {
          failed = true;
          // The matching add failed: the note would be empty — keep it.
          if (df is ClientNoteEmpty) keepBack.add(rp);
          if (df.stopsQueue) {
            stop = df;
            break;
          }
        }
      }
    }

    // 4. Text-clearing PUT, last: the old text kept the note non-empty until
    // now. `ClientNoteEmpty` = every add failed, so no photo remains: the
    // clear stays pending (partial), the queue does not crash.
    if (stop == null && clearText) {
      if (_cancelled || !ref.mounted) {
        stop = const ClientNoteCancelled();
      } else {
        final _Res r = await call(
          (int? v) => repo.saveText(bookingId, null, v),
        );
        final ClientNoteFailure? tf = r.failure;
        if (tf != null) {
          failed = true;
          if (tf is! ClientNoteEmpty) stop = tf;
        }
      }
    }

    _token = null;
    if (!ref.mounted) return NoteSaveOutcome.stopped;
    if (any) _invalidateReads();

    // A 409: the note moved under the editor — reload and reset to it.
    if (stop is ClientNoteConflict) {
      try {
        ref.invalidate(clientNoteBlockProvider(bookingId));
        final ClientNoteBlock b = await ref.read(
          clientNoteBlockProvider(bookingId).future,
        );
        if (ref.mounted) {
          _discardAll(s0.photos);
          state = AsyncData<NoteEditorState>(
            _fromNote(
              b.note,
            ).copyWith(savedSomething: s0.savedSomething || any),
          );
        }
      } on Object {
        if (ref.mounted) {
          state = AsyncData<NoteEditorState>(
            s0.copyWith(
              saving: false,
              savedSomething: s0.savedSomething || any,
            ),
          );
        }
      }
      return NoteSaveOutcome.conflict;
    }

    // Rebase on the last server note: saved parts become the baseline,
    // failed adds / removals stay pending.
    final ClientNote? server = current;
    final Map<String, ClientNotePhoto> fresh = <String, ClientNotePhoto>{
      for (final ClientNotePhoto p
          in server?.photos ?? const <ClientNotePhoto>[])
        p.id: p,
    };
    final List<NoteEditorPhoto> photos = <NoteEditorPhoto>[
      for (final NoteEditorPhoto p in s0.photos)
        switch (p) {
          StoredNotePhoto(:final ClientNotePhoto photo) => StoredNotePhoto(
            fresh[photo.id] ?? photo,
          ),
          NewNotePhoto(:final String localId) =>
            replaced[localId] != null ? StoredNotePhoto(replaced[localId]!) : p,
        },
    ];
    // An empty-guard 400 means a matching add failed: the removal is not
    // applied, so the photo is shown again (while a slot is free).
    for (final ClientNotePhoto k in keepBack) {
      if (photos.length < kClientNoteMaxPhotos) {
        photos.add(StoredNotePhoto(fresh[k.id] ?? k));
      }
    }
    state = AsyncData<NoteEditorState>(
      s0.copyWith(
        baseline: server,
        text: s0.text,
        photos: photos,
        saving: false,
        savedSomething: s0.savedSomething || any,
      ),
    );

    if (stop is ClientNoteNotWritable) return NoteSaveOutcome.notWritable;
    if (stop != null) return NoteSaveOutcome.stopped;
    return failed ? NoteSaveOutcome.partial : NoteSaveOutcome.saved;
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
}
