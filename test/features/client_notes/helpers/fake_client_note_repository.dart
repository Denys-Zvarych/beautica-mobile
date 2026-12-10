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

  /// M626: awaited at the start of every [addPhoto] (a test's gate: the call
  /// stays in flight until it completes; a throw is the call's failure).
  Future<void> Function()? addGate;

  /// The `CancelToken` of the last [addPhoto] (a test cancels through it).
  CancelToken? lastCancelToken;

  /// The booking of every [addPhoto], in call order.
  final List<String> addBookings = <String>[];

  /// `false` turns the optimistic-lock check off (a test that drives several
  /// bookings through this one note).
  bool lockVersions = true;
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
    // Honest: once a write happened the block shows the note the server holds.
    final ClientNote? c = current;
    return c == null ? block : block.copyWith(note: c);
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
    int? version, {
    CancelToken? cancelToken,
  }) async {
    calls.add('text:$text@$version');
    _maybeThrow('text');
    final ClientNote? cur = current;
    if (cur != null && version != cur.version) {
      throw const ClientNoteConflict();
    }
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
    addBookings.add(bookingId);
    lastCancelToken = cancelToken;
    await addGate?.call();
    _maybeThrow('add');
    final ClientNote b = _base();
    // The server's version lock and photo cap (B622): a stale version or a
    // third photo is a 409.
    if (lockVersions && current != null && version != b.version) {
      throw const ClientNoteConflict();
    }
    if (b.photos.length >= kClientNoteMaxPhotos) {
      throw const ClientNoteConflict();
    }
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
    int version, {
    CancelToken? cancelToken,
  }) async {
    calls.add('del:$photoId@$version');
    _maybeThrow('del');
    final ClientNote b = _base();
    if (version != b.version) throw const ClientNoteConflict();
    // CLI-105: the last photo of a text-less note cannot go.
    if (b.text == null && b.photos.length <= 1) throw const ClientNoteEmpty();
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
