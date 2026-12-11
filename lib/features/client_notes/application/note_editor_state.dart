// M623 — the note editor's state: the server note it started from (the
// baseline of every dirty check), the text and the photo slots as the user
// left them.

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'note_editor_state.freezed.dart';

/// One photo slot of the editor.
sealed class NoteEditorPhoto {
  const NoteEditorPhoto();
}

/// A photo the server already holds.
@immutable
final class StoredNotePhoto extends NoteEditorPhoto {
  const StoredNotePhoto(this.photo);

  final ClientNotePhoto photo;

  @override
  bool operator ==(Object other) =>
      other is StoredNotePhoto && other.photo == photo;

  @override
  int get hashCode => photo.hashCode;
}

/// A picked, re-encoded photo not yet uploaded. [localId] identifies the slot.
@immutable
final class NewNotePhoto extends NoteEditorPhoto {
  const NewNotePhoto({required this.localId, required this.image});

  final String localId;
  final PickedImage image;

  @override
  bool operator ==(Object other) =>
      other is NewNotePhoto && other.localId == localId;

  @override
  int get hashCode => localId.hashCode;
}

/// How a save attempt ended.
enum NoteSaveOutcome {
  /// Every call succeeded.
  saved,

  /// At least one call failed; the editor stays open, rebased.
  partial,

  /// A 409: the note moved; the editor was reset to the server's note.
  conflict,

  /// The server refused a create (CLI-106).
  notWritable,

  /// 401 / 403 / 404 / cancel — nothing more was sent.
  stopped,
}

@Freezed(toStringOverride: false)
abstract class NoteEditorState with _$NoteEditorState {
  const factory NoteEditorState({
    /// The server note the editor rebases on; `null` = none exists yet.
    ClientNote? baseline,
    @Default('') String text,
    @Default(<NoteEditorPhoto>[]) List<NoteEditorPhoto> photos,
    @Default(false) bool saving,

    /// At least one write call succeeded since the editor opened.
    @Default(false) bool savedSomething,
  }) = _NoteEditorState;

  const NoteEditorState._();

  bool get editing => baseline != null;

  /// «Зберегти» is enabled: text non-blank or at least one photo.
  bool get canSave => !saving && (text.trim().isNotEmpty || photos.isNotEmpty);

  int get freeSlots => kClientNoteMaxPhotos - photos.length;

  bool get dirty {
    if (noteTextNorm(text) != noteTextNorm(baseline?.text)) return true;
    final List<String> base = <String>[
      for (final ClientNotePhoto p
          in baseline?.photos ?? const <ClientNotePhoto>[])
        p.id,
    ];
    if (photos.length != base.length) return true;
    for (var i = 0; i < photos.length; i++) {
      final NoteEditorPhoto p = photos[i];
      if (p is! StoredNotePhoto || p.photo.id != base[i]) return true;
    }
    return false;
  }

  @override
  String toString() => 'NoteEditorState(photos: ${photos.length})';
}

/// Text as the dirty check and the save queue compare it: the server may
/// trim, so a trailing space never makes a saved note look edited.
String noteTextNorm(String? t) => (t ?? '').trim();
