import 'package:test/test.dart';
import 'package:beautica_api/beautica_api.dart';

/// tests for ClientNotesApi
void main() {
  final instance = BeauticaApi().getClientNotesApi();

  group(ClientNotesApi, () {
    // Add one photo to the note of a booking (own booking only)
    //
    // Multipart: `file` (exactly one JPEG/PNG/WebP, 5 MB) and optional `version` (the version of the last response; omit when no note exists yet - a photo-only note is created, D4 window). At most 2 photos per note. Sent with `Cache-Control: no-store`.
    //
    //Future<ApiResponseClientNoteResponse> addClientNotePhoto(String bookingId, BuiltList<MultipartFile> file, { int version }) async
    test('test addClientNotePhoto', () async {
      // TODO
    });

    // Delete the note of a booking (own booking only)
    //
    // Removes the note and its photos. Sent with `Cache-Control: no-store`.
    //
    //Future deleteClientNote(String bookingId) async
    test('test deleteClientNote', () async {
      // TODO
    });

    // Remove one photo of the note of a booking
    //
    // `version` (required) is the version of the last response. Removing the last photo of a note without text is 400 CLIENT_NOTE_EMPTY (delete the whole note instead). Sent with `Cache-Control: no-store`.
    //
    //Future<ApiResponseClientNoteResponse> deleteClientNotePhoto(String bookingId, String photoId, int version) async
    test('test deleteClientNotePhoto', () async {
      // TODO
    });

    // The note block of a booking (own booking only)
    //
    // This booking's note, else the newest readable note about the same client, how many notes the viewer can read about the client, and whether a note may be written on this booking now. Sent with `Cache-Control: no-store`.
    //
    //Future<ApiResponseClientNoteBlockResponse> getClientNoteBlock(String bookingId) async
    test('test getClientNoteBlock', () async {
      // TODO
    });

    // The caller's notes about a guest client
    //
    // The guest is identified by any of their bookings in the caller's scope. Newest booking first, unpaged, at most 200. Sent with `Cache-Control: no-store`.
    //
    //Future<ApiResponseClientNotesListResponse> listClientNotesOfGuest(String bookingId) async
    test('test listClientNotesOfGuest', () async {
      // TODO
    });

    // The caller's notes about a registered client
    //
    // Newest booking first, unpaged, at most 200 (one note per booking). The client is the one on the client card (same identity). Sent with `Cache-Control: no-store`.
    //
    //Future<ApiResponseClientNotesListResponse> listClientNotesOfUser(String userId) async
    test('test listClientNotesOfUser', () async {
      // TODO
    });

    // Set the note text of a booking (own booking only)
    //
    // JSON `{text, version}`. Sets the text only; photos are untouched. `version` is the version of the last response (`null` = expect no note yet). Blank text clears the text, allowed only while a photo remains. A new note is allowed only on a COMPLETED booking or a CONFIRMED one that has started. Sent with `Cache-Control: no-store`.
    //
    //Future<ApiResponseClientNoteResponse> putClientNote(String bookingId, ClientNoteTextRequest clientNoteTextRequest) async
    test('test putClientNote', () async {
      // TODO
    });
  });
}
