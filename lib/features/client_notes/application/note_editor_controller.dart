// M623 (D7, MED-68) / M626 — the client-note editor controller: dirty tracking
// and «Зберегти». Save makes ONE blocking call at most: the text `PUT`, only
// for NON-BLANK text that changed (or a new note); a photo-only new note skips
// it. Everything else — each new photo `POST`, the removals, the text-CLEARING
// `PUT` — is handed to `ClientNotePhotoQueue` (CLI-129), which keeps the
// CLI-105 order, so the editor closes at once. A failed text save, a 409, a
// 403 / 404 / 401 keep the editor open and hand nothing over. A save made
// while a job of the same booking is still queued sends nothing synchronously:
// its text goes into a follow-up job (CLI-131). A 429 follows MED-54.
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
import 'package:beautica_mobile/features/client_notes/application/client_note_display_provider.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_photo_queue.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderListenableSelect, ProviderSubscription;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'note_editor_controller.g.dart';

typedef _Res = ({ClientNote? note, ClientNoteFailure? failure});

@riverpod
class NoteEditorController extends _$NoteEditorController {
  bool _cancelled = false;
  Completer<void>? _rateWait;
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
      return _fromNote(_withoutHidden(note));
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
    if (s == null || s.saving || s.freeSlots - _jobAdds <= 0) {
      return const PickManyResult();
    }
    final PickManyResult r = await ref
        .read(mediaPickServiceProvider)
        .pickMany(MediaKind.portfolio, limit: s.freeSlots - _jobAdds);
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
      if (next.length + _jobAdds < kClientNoteMaxPhotos && !s.saving) {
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
    // The note is gone: its background jobs must not outlive it (M626).
    ref.read(clientNotePhotoQueueProvider.notifier).purge(bookingId);
    _invalidateReads();
  }

  void _invalidateReads() {
    ref.invalidate(clientNoteBlockProvider(bookingId));
    ref.invalidate(clientNotesProvider);
  }

  // ── save (M626: text leg + hand-off) ──────────────────────────────────

  /// The queue's photo adds (pending or failed) of this booking: they hold
  /// photo slots until retried or removed.
  int get _jobAdds =>
      ref.read(clientNotePhotoQueueProvider.notifier).addCount(bookingId);

  Future<NoteSaveOutcome> save() async {
    final NoteEditorState? s0 = state.value;
    final ClientNotePhotoQueue queue = ref.read(
      clientNotePhotoQueueProvider.notifier,
    );
    final bool jobBusy = queue.hasJobs(bookingId);
    if (s0 == null || s0.saving || !(s0.canSave || _jobAdds > 0)) {
      return NoteSaveOutcome.stopped;
    }

    final List<ClientNotePhoto> removed = <ClientNotePhoto>[
      for (final ClientNotePhoto p
          in s0.baseline?.photos ?? const <ClientNotePhoto>[])
        if (!s0.photos.any(
          (NoteEditorPhoto e) => e is StoredNotePhoto && e.photo.id == p.id,
        ))
          p,
    ];
    final List<PickedImage> adds = <PickedImage>[
      for (final NoteEditorPhoto p in s0.photos)
        if (p is NewNotePhoto) p.image,
    ];
    final bool doText = s0.baseline == null
        ? s0.text.trim().isNotEmpty
        : noteTextNorm(s0.text) != noteTextNorm(s0.baseline?.text);
    final String? text = s0.text.trim().isEmpty ? null : s0.text;
    final bool clearText = doText && text == null;
    final bool syncText = doText && !clearText && !jobBusy;

    // 1. The only blocking call: a non-blank text PUT. A job of this booking
    // still in the queue takes it as a follow-up instead (CLI-131).
    ClientNote? server = s0.baseline;
    if (syncText) {
      _cancelled = false;
      state = AsyncData<NoteEditorState>(s0.copyWith(saving: true));
      final RateLimitSleep sleep = ref.read(rateLimitSleepProvider);
      final ClientNoteRepository repo = ref.read(clientNoteRepositoryProvider);
      final _Res r = await retryOnRateLimit<_Res>(
        maxAttempts: kRateLimitMaxAttempts,
        send: (_) async {
          try {
            return (
              note: await repo.saveText(bookingId, text, server?.version),
              failure: null,
            );
          } on ClientNoteFailure catch (f) {
            return (note: null, failure: f);
          }
        },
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
      if (!ref.mounted) return NoteSaveOutcome.stopped;
      final ClientNoteFailure? failure = r.failure;
      if (failure != null) return _textFailed(s0, failure);
      server = r.note;
      _invalidateReads();
    }

    // 2. Everything else — adds, removals, a text clear, a follow-up's text —
    // leaves with the queue, so the editor closes at once.
    final bool followUpText = doText && !clearText && jobBusy;
    queue.enqueue(
      bookingId: bookingId,
      baseVersion: server?.version,
      baseCount: server?.photos.length ?? 0,
      adds: adds,
      deletes: removed,
      clearText: clearText,
      text: followUpText ? text : null,
    );
    if (!ref.mounted) return NoteSaveOutcome.stopped;

    // The queue owns the new photos' scratch files now; the editor rebases on
    // what is saved, so it is clean and can close.
    final List<NoteEditorPhoto> kept = <NoteEditorPhoto>[
      for (final NoteEditorPhoto p in s0.photos)
        if (p is StoredNotePhoto) p,
    ];
    final ClientNote? b0 = server;
    state = AsyncData<NoteEditorState>(
      s0.copyWith(
        baseline: b0?.copyWith(
          text: text,
          photos: <ClientNotePhoto>[
            for (final NoteEditorPhoto p in kept)
              if (p is StoredNotePhoto) p.photo,
          ],
        ),
        text: s0.text,
        photos: kept,
        saving: false,
        savedSomething: true,
      ),
    );
    return NoteSaveOutcome.saved;
  }

  /// The text PUT failed: nothing was handed to the queue and the editor stays
  /// open, unchanged (a 409 reloads it from the server).
  Future<NoteSaveOutcome> _textFailed(
    NoteEditorState s0,
    ClientNoteFailure stop,
  ) async {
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
              _withoutHidden(b.note),
            ).copyWith(savedSomething: s0.savedSomething),
          );
        }
      } on Object {
        if (ref.mounted) {
          state = AsyncData<NoteEditorState>(s0.copyWith(saving: false));
        }
      }
      return NoteSaveOutcome.conflict;
    }
    if (ref.mounted) {
      state = AsyncData<NoteEditorState>(s0.copyWith(saving: false));
    }
    return stop is ClientNoteNotWritable
        ? NoteSaveOutcome.notWritable
        : NoteSaveOutcome.stopped;
  }

  /// [note] without the stored photos a background job is removing.
  ClientNote? _withoutHidden(ClientNote? note) {
    if (note == null) return null;
    final ClientNoteDisplay d = ref.read(clientNoteDisplayProvider(bookingId));
    return note.copyWith(photos: d.visible(note.photos));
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
