// Phase 623 — the independent master's client notes end to end on the fake
// backend (headless: `flutter test integration_test/client_notes_flow_test.dart
// -d flutter-tester`).
//
//   completed booking → «+ Додати нотатку» → text + one photo (the real
//   pick → re-encode pipeline over a fixture gateway) → «Зберегти» → the block
//   shows «Нотатка до візиту» + the card → «Усі нотатки (1) ›» → the list →
//   the card → the view → «Змінити нотатку» → remove the photo, edit the text
//   → save → the app-bar delete → confirm → the block is back to the add row.
//
// Second case: a started CONFIRMED booking can add; a future booking shows no
// add row (the server's `writable` verdict, CLI-109).
//
// The repository is faked at its interface ([ClientNoteRepository]) — the wire
// shape (`HttpClientNoteRepository`) has no test of its own yet. Every finder
// is a Key, every copy assertion goes through l10n. Settled end states only.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_detail_screen.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/features/clients/presentation/client_card_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:dio/dio.dart' show CancelToken, ProgressCallback;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/clients_flow_support.dart';
import 'support/fixture_avatar_gateway.dart';

const String _bookingId = 'booking-1';
const String _firstText = 'Алергія на гель-лак';
const String _editedText = 'Алергія на гель-лак, брати без покриття';

const Key _addRowKey = Key('client-note-add');
const Key _allLinkKey = Key('client-notes-all-link');
const Key _cardKey = Key('client-note-card-$_bookingId');
const Key _textFieldKey = Key('client-note-text-field');
const Key _addPhotoKey = Key('client-note-add-photo');
const Key _photo0Key = Key('client-note-photo-0');
const Key _removePhoto0Key = Key('client-note-remove-photo-0');
const Key _saveKey = Key('client-note-save');
const Key _editKey = Key('client-note-edit');
const Key _viewKey = Key('client-note-view');
const Key _viewTextKey = Key('client-note-text');
const Key _listKey = Key('client-notes-list');
const Key _listEmptyKey = Key('client-notes-empty');
const Key _deleteKey = Key('btn-delete-client-note');
const Key _deleteConfirmKey = Key('delete-client-note-confirm');

/// The server's side of B622 for ONE booking: the note, its version, and the
/// `writable` verdict. Every write threads `version`, as the real backend does.
final class _ServerNotes implements ClientNoteRepository {
  _ServerNotes({required this.writable, required this.startsAt});

  final bool writable;
  final DateTime startsAt;
  final List<String> calls = <String>[];
  final List<ClientRef> listedFor = <ClientRef>[];
  ClientNote? note;
  int blockReads = 0;
  int _version = 0;
  int _photoSeq = 0;

  ClientNote _write(ClientNote Function(ClientNote base) edit) {
    final ClientNote base =
        note ??
        ClientNote(
          id: 'note-1',
          bookingId: _bookingId,
          startsAt: startsAt,
          serviceName: 'Манікюр з покриттям',
          categoryKey: 'nails',
          editable: true,
        );
    return note = edit(base).copyWith(version: ++_version);
  }

  @override
  Future<ClientNoteBlock> getBlock(
    String bookingId, {
    CancelToken? cancelToken,
  }) async {
    blockReads++;
    final ClientNote? n = note;
    return ClientNoteBlock(
      note: n,
      notesCount: n == null ? 0 : 1,
      writable: writable,
    );
  }

  @override
  Future<ClientNotesList> listForClient(
    ClientRef client, {
    String? salonId,
    CancelToken? cancelToken,
  }) async {
    listedFor.add(client);
    return ClientNotesList(items: <ClientNote>[?note]);
  }

  @override
  Future<ClientNote> saveText(
    String bookingId,
    String? text,
    int? version,
  ) async {
    calls.add('text:$text@$version');
    // The server's CLI-105 rule: a note needs text or at least one photo.
    if (text == null && (note?.photos.isEmpty ?? true)) {
      throw const ClientNoteEmpty();
    }
    return _write((ClientNote b) => b.copyWith(text: text));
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
    final String id = 'photo-${++_photoSeq}';
    return _write(
      (ClientNote b) => b.copyWith(
        photos: <ClientNotePhoto>[
          ...b.photos,
          ClientNotePhoto(id: id, url: 'https://media.test/$id.jpg'),
        ],
      ),
    );
  }

  @override
  Future<ClientNote> deletePhoto(
    String bookingId,
    String photoId,
    int version,
  ) async {
    calls.add('del:$photoId@$version');
    return _write(
      (ClientNote b) => b.copyWith(
        photos: <ClientNotePhoto>[
          for (final ClientNotePhoto p in b.photos)
            if (p.id != photoId) p,
        ],
      ),
    );
  }

  @override
  Future<void> delete(String bookingId) async {
    calls.add('delete');
    note = null;
  }
}

/// Boots as INDEPENDENT_MASTER on a seeded booking, with the note repository
/// and the fixture photo gateway wired, and opens «Деталі запису».
Future<(_ServerNotes, GoRouter)> _openDetail(
  WidgetTester tester, {
  required String status,
  required DateTime startsAt,
  bool seedTextOnlyNote = false,
}) async {
  final String start = startsAt.toUtc().toIso8601String();
  final FakeBackend fb = FakeBackend()
    ..currentRole = UserRole.independentMaster
    ..bookingStatus = status
    ..bookingStartsAt = start
    ..bookingEndsAt = startsAt
        .add(const Duration(minutes: 90))
        .toUtc()
        .toIso8601String();
  // What the server answers for `writable` (CLI-109): the visit has started
  // and is COMPLETED or CONFIRMED. The app adds no rule of its own (D5).
  final bool writable =
      (status == 'COMPLETED' || status == 'CONFIRMED') &&
      !startsAt.isAfter(kFixedNow);
  final _ServerNotes notes = _ServerNotes(
    writable: writable,
    startsAt: startsAt,
  );
  if (seedTextOnlyNote) {
    notes.note = ClientNote(
      id: 'note-1',
      bookingId: _bookingId,
      startsAt: startsAt,
      serviceName: 'Манікюр з покриттям',
      categoryKey: 'nails',
      text: _firstText,
      editable: true,
      version: 1,
    );
    notes._version = 1;
  }
  final FixtureAvatarGateway gateway = FixtureAvatarGateway();
  final Directory scratch = Directory.systemTemp.createTempSync('cn_flow');
  addTearDown(() => scratch.deleteSync(recursive: true));
  final GoRouter router = await AppHarness.boot(
    tester,
    fb,
    extraOverrides: <Object>[
      clientNoteRepositoryProvider.overrideWithValue(notes),
      imagePickGatewayProvider.overrideWithValue(gateway),
      mediaPickServiceProvider.overrideWithValue(
        MediaPickService(gateway, tempDir: () async => scratch),
      ),
    ],
  );
  await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
  unawaited(router.push(RouteNames.masterBookingDetail(_bookingId)));
  await AppHarness.settle(tester);
  await AppHarness.pumpUntilFound(tester, find.byType(BookingDetailScreen));
  // The block is an add-on: wait until the server was asked, then settle.
  for (int i = 0; i < 600 && notes.blockReads == 0; i++) {
    await tester.pump();
  }
  expect(notes.blockReads, greaterThan(0), reason: 'the block was requested');
  await AppHarness.settle(tester);
  return (notes, router);
}

AppLocalizations _l10n(WidgetTester t) =>
    AppLocalizations.of(t.element(find.byType(BookingDetailScreen)));

Future<void> _tap(WidgetTester tester, Key key) async {
  final Finder f = find.byKey(key);
  await tester.ensureVisible(f);
  await AppHarness.settle(tester);
  await tester.tap(f);
  await AppHarness.settle(tester);
}

/// The pick -> re-encode pipeline does real file I/O and image decoding: on
/// the host fake-clock binding it only advances in real time, so poll it with
/// `runAsync` (a no-op wrapper on the live emulator binding).
Future<void> _waitForPickedPhoto(WidgetTester tester) async {
  for (int i = 0; i < 200 && find.byKey(_photo0Key).evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    // fixed-wait-ok: the re-encode is real async (runAsync); one frame step per poll
    await tester.pump(const Duration(milliseconds: 50));
  }
  await AppHarness.pumpUntilFound(tester, find.byKey(_photo0Key));
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(_textFieldKey),
      matching: find.byType(EditableText),
    ),
    text,
  );
  await tester.pump();
}

void main() {
  ensureE2eBinding();

  setUp(() {
    installOverflowGuard();
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
  });
  tearDown(() async {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    await AppHarness.tearDownHarness();
  });

  testWidgets(
    'INDEPENDENT_MASTER: add (text + photo) → block + card → list → view → '
    'edit (remove photo, new text) → delete → back to the add row',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final (_ServerNotes server, GoRouter router) = await _openDetail(
          tester,
          status: 'COMPLETED',
          startsAt: kFixedNow.subtract(const Duration(days: 2)),
        );
        final AppLocalizations l10n = _l10n(tester);

        // ── empty block: the add row alone ────────────────────────────────
        expect(find.byKey(_addRowKey), findsOneWidget);
        expect(find.byKey(_cardKey), findsNothing);
        expect(find.text(l10n.clientNoteLabelThisVisit), findsNothing);

        // ── add: text + one photo, one «Зберегти» ─────────────────────────
        await _tap(tester, _addRowKey);
        expect(find.byKey(_saveKey), findsOneWidget);
        await _type(tester, _firstText);
        await tester.tap(find.byKey(_addPhotoKey));
        await _waitForPickedPhoto(tester);
        await _tap(tester, _saveKey);

        // text PUT creates the note (no version yet); the photo POST carries
        // the version the PUT returned.
        expect(server.calls, <String>['text:$_firstText@null', 'add@1']);
        await AppHarness.pumpUntilFound(tester, find.byKey(_cardKey));
        expect(find.byKey(_saveKey), findsNothing, reason: 'editor closed');
        expect(find.text(l10n.clientNoteLabelThisVisit), findsOneWidget);
        expect(find.byKey(_addRowKey), findsNothing);
        expect(find.text(l10n.clientNotesAllLink(1)), findsOneWidget);

        // ── «Усі нотатки (1) ›» → the list → the card → the view ──────────
        await _tap(tester, _allLinkKey);
        expect(find.byKey(_listKey), findsOneWidget);
        await _tap(tester, _cardKey);
        expect(find.byKey(_viewKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(_viewTextKey),
            matching: find.text(_firstText),
          ),
          findsOneWidget,
        );

        // ── edit: remove the photo, change the text ───────────────────────
        await _tap(tester, _editKey);
        expect(find.byKey(_photo0Key), findsOneWidget);
        await tester.tap(find.byKey(_removePhoto0Key));
        await tester.pump();
        expect(find.byKey(_photo0Key), findsNothing);
        await _type(tester, _editedText);
        await _tap(tester, _saveKey);

        expect(server.calls.skip(2), <String>[
          'text:$_editedText@2',
          'del:photo-1@3',
        ]);
        await AppHarness.pumpUntilFound(tester, find.byKey(_viewKey));
        await AppHarness.pumpUntilFound(
          tester,
          find.descendant(
            of: find.byKey(_viewTextKey),
            matching: find.text(_editedText),
          ),
        );

        // ── delete from the editor's app bar, after the confirm ───────────
        await _tap(tester, _editKey);
        await _tap(tester, _deleteKey);
        await _tap(tester, _deleteConfirmKey);

        expect(server.calls.last, 'delete');
        expect(server.note, isNull);
        // The view popped back to the list, which is now empty.
        await AppHarness.pumpUntilFound(tester, find.byKey(_listEmptyKey));
        expect(find.byKey(_viewKey), findsNothing, reason: 'view popped');
        router.pop();
        await AppHarness.settle(tester);
        await AppHarness.pumpUntilFound(tester, find.byKey(_addRowKey));
        expect(find.byKey(_cardKey), findsNothing);
        expect(find.text(l10n.clientNoteLabelThisVisit), findsNothing);
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'INDEPENDENT_MASTER: text-only note + add a photo + clear the text → the '
    'save succeeds (add BEFORE the clearing PUT) and the editor closes',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final (_ServerNotes server, _) = await _openDetail(
          tester,
          status: 'COMPLETED',
          startsAt: kFixedNow.subtract(const Duration(days: 2)),
          seedTextOnlyNote: true,
        );
        await _tap(tester, _cardKey);
        expect(find.byKey(_viewKey), findsOneWidget);
        await _tap(tester, _editKey);
        await tester.tap(find.byKey(_addPhotoKey));
        await _waitForPickedPhoto(tester);
        await _type(tester, '');
        await _tap(tester, _saveKey);

        expect(server.calls, <String>['add@1', 'text:null@2']);
        await AppHarness.pumpUntilFound(tester, find.byKey(_viewKey));
        expect(find.byKey(_saveKey), findsNothing, reason: 'editor closed');
        expect(server.note?.text, isNull);
        expect(server.note?.photos, hasLength(1));
        expect(find.byKey(_viewTextKey), findsNothing);
        expect(find.byKey(_photo0Key), findsOneWidget);
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'a started CONFIRMED booking offers «+ Додати нотатку»',
    (tester) async {
      await mockNetworkImagesFor(() async {
        await _openDetail(
          tester,
          status: 'CONFIRMED',
          startsAt: kFixedNow.subtract(const Duration(hours: 1)),
        );
        expect(find.byKey(_addRowKey), findsOneWidget);
      });
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a future CONFIRMED booking shows no add row (the server says not writable)',
    (tester) async {
      await mockNetworkImagesFor(() async {
        await _openDetail(
          tester,
          status: 'CONFIRMED',
          startsAt: kFixedNow.add(const Duration(days: 3)),
        );
        expect(find.byType(BookingDetailScreen), findsOneWidget);
        expect(find.byKey(_addRowKey), findsNothing);
        expect(find.byKey(_cardKey), findsNothing);
      });
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'INDEPENDENT_MASTER: the client card «Нотатки про клієнта» icon opens '
    "that client's notes list (CLI-119)",
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend()..wireClientList();
        seedClientsRoster(fb);
        seedEdgeClientCards(fb);
        final DateTime startsAt = kFixedNow.subtract(const Duration(days: 2));
        final _ServerNotes server =
            _ServerNotes(writable: true, startsAt: startsAt)
              ..note = ClientNote(
                id: 'note-1',
                bookingId: _bookingId,
                startsAt: startsAt,
                serviceName: 'Манікюр з покриттям',
                categoryKey: 'nails',
                text: _firstText,
                editable: true,
                version: 1,
              );
        final GoRouter router = await AppHarness.boot(
          tester,
          fb,
          extraOverrides: <Object>[
            clientNoteRepositoryProvider.overrideWithValue(server),
          ],
        );
        await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
        unawaited(
          router.push(
            RouteNames.clientCardUser(RouteNames.masterClients, 'u-2'),
          ),
        );
        await AppHarness.pumpUntilFound(
          tester,
          find.byKey(ClientCardScreen.nameKey),
        );
        await AppHarness.settle(tester);
        expect(find.byKey(_listKey), findsNothing);

        await _tap(tester, ClientCardScreen.notesKey);

        await AppHarness.pumpUntilFound(tester, find.byKey(_listKey));
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byKey(_listKey)),
        );
        expect(find.text(l10n.clientNotesTitle), findsOneWidget);
        expect(find.byKey(_cardKey), findsOneWidget);
        expect(server.listedFor, <ClientRef>[
          const ClientRef.registered('u-2'),
        ]);
      });
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
