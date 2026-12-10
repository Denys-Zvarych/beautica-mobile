import 'dart:io';

import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:dio/dio.dart' show CancelToken, ProgressCallback;

final DateTime kNoteVisit = DateTime.utc(2026, 12, 7, 12);

ClientNote noteOf({
  String? text = 'Старий текст',
  List<String> photoIds = const <String>[],
  int version = 1,
  bool editable = true,
  DateTime? expires,
}) => ClientNote(
  id: 'n1',
  bookingId: 'b1',
  startsAt: kNoteVisit,
  serviceName: 'Манікюр',
  categoryKey: 'nails',
  text: text,
  photos: <ClientNotePhoto>[
    for (final String id in photoIds)
      ClientNotePhoto(id: id, url: 'https://x.test/$id'),
  ],
  photoUrlsExpireAt: expires,
  editable: editable,
  version: version,
);

/// A scripted [ClientNoteRepository]: every write records `kind:arg@version`
/// and returns the note the test's [apply] derives, or throws the next queued
/// failure for that kind.
final class FakeClientNoteRepository implements ClientNoteRepository {
  FakeClientNoteRepository({ClientNoteBlock? block})
    : block = block ?? ClientNoteBlock.none;

  ClientNoteBlock block;
  final List<String> calls = <String>[];
  final Map<String, List<ClientNoteFailure>> failures =
      <String, List<ClientNoteFailure>>{};
  int _ver = 1;
  ClientNote? current;
  int blockReads = 0;
  int listReads = 0;
  List<ClientNote> list = const <ClientNote>[];
  List<ClientNoteAuthor> authors = const <ClientNoteAuthor>[];
  ClientNotesViewerRole viewerRole = ClientNotesViewerRole.master;

  /// The `salonId` of the last list read (`null` = the master's own route).
  String? lastListSalonId;

  void failNext(String kind, ClientNoteFailure f) =>
      failures.putIfAbsent(kind, () => <ClientNoteFailure>[]).add(f);

  void _maybeThrow(String kind) {
    final List<ClientNoteFailure>? q = failures[kind];
    if (q != null && q.isNotEmpty) throw q.removeAt(0);
  }

  ClientNote _base() => current ?? noteOf(text: null, version: 0);

  @override
  Future<ClientNoteBlock> getBlock(
    String bookingId, {
    CancelToken? cancelToken,
  }) async {
    blockReads++;
    return block;
  }

  @override
  Future<ClientNotesList> listForClient(
    ClientRef client, {
    String? salonId,
    CancelToken? cancelToken,
  }) async {
    listReads++;
    lastListSalonId = salonId;
    return ClientNotesList(
      items: list,
      authors: authors,
      viewerRole: viewerRole,
    );
  }

  @override
  Future<ClientNote> saveText(
    String bookingId,
    String? text,
    int? version,
  ) async {
    calls.add('text:$text@$version');
    _maybeThrow('text');
    // The server's CLI-105 rule: a note needs text or at least one photo.
    if (text == null && _base().photos.isEmpty) throw const ClientNoteEmpty();
    return current = _base().copyWith(text: text, version: ++_ver);
  }

  @override
  Future<ClientNote> addPhoto(
    String bookingId,
    File file,
    int? version, {
    ProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    calls.add('add@$version');
    _maybeThrow('add');
    final ClientNote b = _base();
    return current = b.copyWith(
      photos: <ClientNotePhoto>[
        ...b.photos,
        ClientNotePhoto(id: 'new${calls.length}', url: 'https://x.test/n'),
      ],
      version: ++_ver,
    );
  }

  @override
  Future<ClientNote> deletePhoto(
    String bookingId,
    String photoId,
    int version,
  ) async {
    calls.add('del:$photoId@$version');
    _maybeThrow('del');
    final ClientNote b = _base();
    return current = b.copyWith(
      photos: <ClientNotePhoto>[
        for (final ClientNotePhoto p in b.photos)
          if (p.id != photoId) p,
      ],
      version: ++_ver,
    );
  }

  @override
  Future<void> delete(String bookingId) async {
    calls.add('delete');
    _maybeThrow('delete');
  }
}
