// M626 — one background save of a client note's photos: the adds, the removals
// and the deferred text clear that the editor handed to `ClientNotePhotoQueue`
// instead of awaiting them. The per-photo shape mirrors the portfolio's
// `PendingPortfolioUpload` (`failure == null` = uploading), so the note view
// and the editor render a pending / failed photo with the portfolio's own
// `PortfolioTile`.
//
// PII: scratch paths and ids never reach `toString`.

import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'note_photo_job.freezed.dart';

/// One picked photo not (yet) stored on the server.
@Freezed(toStringOverride: false)
abstract class PendingNotePhoto with _$PendingNotePhoto {
  const factory PendingNotePhoto({
    /// Local, per-queue id (`retry` / `discard` key) — never a media id.
    required String id,

    /// The re-encoded scratch photo being (re-)sent.
    required PickedImage image,

    /// 0.0–1.0 send progress; >= 1.0 still means "waiting for the server".
    @Default(0.0) double progress,

    /// Why the last attempt failed; `null` while uploading / waiting.
    ClientNoteFailure? failure,
  }) = _PendingNotePhoto;

  const PendingNotePhoto._();

  File get file => image.file;

  /// In flight or waiting its turn (not failed).
  bool get isUploading => failure == null;

  @override
  String toString() =>
      'PendingNotePhoto(uploading: $isUploading, progress: $progress)';
}

/// One save's background work for ONE booking's note.
@Freezed(toStringOverride: false)
abstract class NotePhotoJob with _$NotePhotoJob {
  const factory NotePhotoJob({
    required int id,
    required String bookingId,

    /// The version the first call sends (`null` = no note exists yet). A
    /// [followUp] job starts from the earlier job's final version instead.
    int? baseVersion,

    /// How many photos the server note held when the job was made (the cap).
    @Default(0) int baseCount,

    /// R12: the job already saw the note on the server (made with a version, or
    /// a write landed). A retry then never recreates a note deleted elsewhere.
    @Default(false) bool hadNote,

    /// Made while an earlier job of the same booking was still queued: it runs
    /// after that one, from the version it ended at (no 409).
    @Default(false) bool followUp,

    /// A retry re-reads the note first: the version it holds is fresh.
    @Default(false) bool reload,

    /// A non-blank text `PUT` carried by a [followUp] job (a plain save sends
    /// it synchronously). `null` = none.
    String? text,
    @Default(<PendingNotePhoto>[]) List<PendingNotePhoto> adds,

    /// Stored photos still to be removed — hidden from every surface at once.
    @Default(<ClientNotePhoto>[]) List<ClientNotePhoto> deletes,

    /// The text-clearing `PUT` (`text: null`) is still armed: it goes last, and
    /// only once the note keeps a photo (CLI-105).
    @Default(false) bool clearText,
  }) = _NotePhotoJob;

  const NotePhotoJob._();

  Set<String> get deleteIds => <String>{
    for (final ClientNotePhoto p in deletes) p.id,
  };

  @override
  String toString() => 'NotePhotoJob(adds: ${adds.length})';
}

/// What the surfaces of one booking's note show on top of the server note.
@immutable
final class ClientNoteDisplay {
  const ClientNoteDisplay({
    this.hiddenIds = const <String>{},
    this.adds = const <PendingNotePhoto>[],
  });

  static const ClientNoteDisplay none = ClientNoteDisplay();

  /// Stored photos a job is removing — hidden at once.
  final Set<String> hiddenIds;

  /// Pending / failed adds, in job order.
  final List<PendingNotePhoto> adds;

  /// [stored] minus the photos a job is removing.
  List<ClientNotePhoto> visible(List<ClientNotePhoto> stored) =>
      hiddenIds.isEmpty
      ? stored
      : <ClientNotePhoto>[
          for (final ClientNotePhoto p in stored)
            if (!hiddenIds.contains(p.id)) p,
        ];
}
