// M623 — why a client-note call failed. A feature-level sealed type (the
// core `Failure` hierarchy is sealed to its own library); the repository maps
// `DioException` to one of these so the editor's save queue (D7) can branch on
// the kind without probing Dio. Never carries server text.

/// Base of every client-note failure.
sealed class ClientNoteFailure implements Exception {
  const ClientNoteFailure();

  /// D7 — a failure that ends the save queue at once (a failed text `PUT`
  /// is handled by the queue itself).
  bool get stopsQueue => false;
}

/// 429 — [retryAfterSeconds] is the server's `Retry-After` (`null` when
/// absent / unusable).
final class ClientNoteRateLimited extends ClientNoteFailure {
  const ClientNoteRateLimited({this.retryAfterSeconds});

  final int? retryAfterSeconds;
}

/// 409 `CLIENT_NOTE_CONFLICT` or `CLIENT_NOTE_PHOTO_LIMIT_REACHED`: the note
/// moved under the editor — reload.
final class ClientNoteConflict extends ClientNoteFailure {
  const ClientNoteConflict();

  @override
  bool get stopsQueue => true;
}

/// 409 `CLIENT_NOTE_NOT_WRITABLE` — a create the server refuses (CLI-106).
final class ClientNoteNotWritable extends ClientNoteFailure {
  const ClientNoteNotWritable();

  @override
  bool get stopsQueue => true;
}

/// 400 `CLIENT_NOTE_EMPTY` — the write would leave the note with neither text
/// nor photo.
final class ClientNoteEmpty extends ClientNoteFailure {
  const ClientNoteEmpty();
}

/// 401 / 403 / 404 — the viewer lost access; nothing more is sent.
final class ClientNoteAccessDenied extends ClientNoteFailure {
  const ClientNoteAccessDenied({required this.status});

  final int status;

  @override
  bool get stopsQueue => true;
}

/// R12 — a retry found the note deleted elsewhere; nothing is sent and the
/// job is discarded (a domain type, not UI).
final class ClientNoteGone extends ClientNoteFailure {
  const ClientNoteGone();

  @override
  bool get stopsQueue => true;
}

/// A photo the server refused (400 / 413 / unsupported).
final class ClientNoteFileRejected extends ClientNoteFailure {
  const ClientNoteFileRejected();
}

/// Timeout / no connection.
final class ClientNoteNetworkFailure extends ClientNoteFailure {
  const ClientNoteNetworkFailure();
}

/// The call was cancelled (logout / dispose).
final class ClientNoteCancelled extends ClientNoteFailure {
  const ClientNoteCancelled();

  @override
  bool get stopsQueue => true;
}

/// Anything else; [status] is the HTTP status when there was one.
final class ClientNoteUnknownFailure extends ClientNoteFailure {
  const ClientNoteUnknownFailure([this.status]);

  final int? status;
}
