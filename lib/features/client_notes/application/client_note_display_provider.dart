// M626 (D7) — what the surfaces of one booking's note show on top of the
// server note: the stored photos a background job is removing (hidden at once)
// and the job's pending / failed photo adds. The author's note view and the
// editor render the adds as the portfolio's `PortfolioTile`; cards and
// read-only views use only [ClientNoteDisplay.visible].

import 'package:beautica_mobile/features/client_notes/application/client_note_photo_queue.dart';
import 'package:beautica_mobile/features/client_notes/application/note_photo_job.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'package:beautica_mobile/features/client_notes/application/note_photo_job.dart'
    show ClientNoteDisplay, PendingNotePhoto;

part 'client_note_display_provider.g.dart';

@riverpod
ClientNoteDisplay clientNoteDisplay(Ref ref, String bookingId) {
  final List<NotePhotoJob>? jobs = ref.watch(
    clientNotePhotoQueueProvider.select(
      (Map<String, List<NotePhotoJob>> m) => m[bookingId],
    ),
  );
  if (jobs == null || jobs.isEmpty) return ClientNoteDisplay.none;
  return ClientNoteDisplay(
    hiddenIds: <String>{for (final NotePhotoJob j in jobs) ...j.deleteIds},
    adds: <PendingNotePhoto>[for (final NotePhotoJob j in jobs) ...j.adds],
  );
}
