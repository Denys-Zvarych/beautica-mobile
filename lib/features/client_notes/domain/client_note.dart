// M623 — the client-note domain (backend B622): ONE note per booking, written
// by the viewing master about the client. Pure Dart, mapped from the generated
// `ClientNoteResponse` / `ClientNoteBlockResponse` — never a hand-written DTO.
//
// PII: the text, the service name and the signed photo URLs are personal data.
// `toString` prints nothing of them and nothing in this feature logs them.

import 'package:freezed_annotation/freezed_annotation.dart';

part 'client_note.freezed.dart';

/// Most photos one note holds (B622 D5).
const int kClientNoteMaxPhotos = 2;

/// Longest note text (B622 D5).
const int kClientNoteMaxChars = 2000;

/// One stored note photo: its id (the image-cache key, D6) and the current
/// signed GET URL (changes on every fetch).
@Freezed(toStringOverride: false)
abstract class ClientNotePhoto with _$ClientNotePhoto {
  const factory ClientNotePhoto({required String id, required String url}) =
      _ClientNotePhoto;

  const ClientNotePhoto._();

  /// The image-cache key of this photo (D6): the URL changes every fetch.
  String get cacheKey => 'client-note-photo:$id';

  @override
  String toString() => 'ClientNotePhoto(<redacted>)';
}

/// Who wrote the note (an independent master: always the viewer; in a salon
/// the performing master, possibly a former one).
@Freezed(toStringOverride: false)
abstract class ClientNoteAuthor with _$ClientNoteAuthor {
  const factory ClientNoteAuthor({
    String? userId,
    String? fullName,
    @Default(false) bool left,

    /// The author is the salon owner (the owner-as-master row, CLI-123).
    @Default(false) bool isOwner,
  }) = _ClientNoteAuthor;

  const ClientNoteAuthor._();

  @override
  String toString() => 'ClientNoteAuthor(<redacted>)';
}

/// A whole note, as every write and read returns it.
@Freezed(toStringOverride: false)
abstract class ClientNote with _$ClientNote {
  const factory ClientNote({
    required String id,
    required String bookingId,
    required DateTime startsAt,
    required String serviceName,
    String? categoryKey,
    String? text,
    @Default(<ClientNotePhoto>[]) List<ClientNotePhoto> photos,

    /// When the signed photo URLs stop working.
    DateTime? photoUrlsExpireAt,
    ClientNoteAuthor? author,
    @Default(false) bool editable,

    /// The optimistic-lock version each write must echo.
    @Default(0) int version,
  }) = _ClientNote;

  const ClientNote._();

  @override
  String toString() => 'ClientNote(<redacted>)';
}

/// What «Деталі запису» shows (B622 D9).
@Freezed(toStringOverride: false)
abstract class ClientNoteBlock with _$ClientNoteBlock {
  const factory ClientNoteBlock({
    /// This booking's note, or `null`.
    ClientNote? note,

    /// The newest readable note about the same client when [note] is null.
    ClientNote? latestNote,
    @Default(0) int notesCount,

    /// The server's verdict (CLI-109): a create is allowed on this booking.
    @Default(false) bool writable,
  }) = _ClientNoteBlock;

  const ClientNoteBlock._();

  /// No block at all (a role that never sees notes, no request made).
  static const ClientNoteBlock none = ClientNoteBlock();

  /// D5 — the block renders when there is a note, the viewer may add one, or
  /// the client has readable notes.
  bool get visible => note != null || writable || notesCount > 0;

  @override
  String toString() => 'ClientNoteBlock(count: $notesCount)';
}

/// Who the notes page speaks to (the response's `viewerRole`, D5): a master
/// (own notes) or the salon-wide owner / admin page (M625).
enum ClientNotesViewerRole { master, owner, admin }

/// The list of one client (CLI-108): the viewer's readable notes, the distinct
/// authors (incl. former masters on the salon page) and the page's role.
@Freezed(toStringOverride: false)
abstract class ClientNotesList with _$ClientNotesList {
  const factory ClientNotesList({
    @Default(<ClientNote>[]) List<ClientNote> items,
    @Default(<ClientNoteAuthor>[]) List<ClientNoteAuthor> authors,
    @Default(ClientNotesViewerRole.master) ClientNotesViewerRole viewerRole,
  }) = _ClientNotesList;

  const ClientNotesList._();

  /// Owner / admin see the salon-wide page: author rows + the master filter.
  bool get showsAuthors => viewerRole != ClientNotesViewerRole.master;

  @override
  String toString() => 'ClientNotesList(count: ${items.length})';
}
