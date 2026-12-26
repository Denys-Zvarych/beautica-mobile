// Phase 625 — client notes for salon roles, end to end on the fake backend
// (headless: `flutter test integration_test/client_notes_salon_flow_test.dart
// -d flutter-tester`).
//
//   1. SALON_OWNER opens a salon master's COMPLETED booking: the read-only
//      card with the author row, no add row, the performing-master strip →
//      «Усі нотатки» → the salon list (3 authors, one former) → the former
//      master's chip → her card → the view: «Майстер» row, no edit.
//   2. SALON_OWNER as the performing master (owner-typed booking): no strip,
//      «+ Додати нотатку» → save → the card appears, still no strip.
//   3. SALON_ADMIN on a master's booking: the salon list excludes the
//      owner's notes (the admin page).
//   4. SALON_ADMIN on the OWNER's booking: the author row shows on the
//      note he can read (R-F2: only the performing master hides it).
//   5. SALON_OWNER deep-linking to the editor on a note-less booking with
//      `writable=false`: refused (D2).
//
// The repository is faked at its interface, but — unlike the 623 fake — it
// answers PER SALON AND PER CLIENT: a call for another salon or another
// client gets an EMPTY list, and the owner/admin visibility rule (B624) is
// applied server-side, so a screen that asked for the wrong list fails here.
// Every finder is a Key; every copy assertion goes through l10n. Settled end
// states only (no animation timing).

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_detail_screen.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/features/clients/presentation/widgets/master_chips.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:dio/dio.dart' show CancelToken, ProgressCallback;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

const String _bookingId = 'booking-1';
const String _clientUserId = 'client-1';
const String _adminSalonId = 'salon-admin-1';

// Fixture people — test data, not UI copy.
const ClientNoteAuthor _sofia = ClientNoteAuthor(
  userId: 'u-sofia',
  fullName: 'Софія Бондар',
);
const ClientNoteAuthor _olena = ClientNoteAuthor(
  userId: 'u-olena',
  fullName: 'Олена Мельник',
  left: true,
);
const ClientNoteAuthor _owner = ClientNoteAuthor(
  userId: 'u-owner',
  fullName: 'Ірина Шевчук',
  isOwner: true,
);

const Key _stripKey = Key('booking-detail-performing-master-strip');
const Key _addRowKey = Key('client-note-add');
const Key _allLinkKey = Key('client-notes-all-link');
const Key _listKey = Key('client-notes-list');
const Key _pageRoleKey = Key('client-notes-page-role');
const Key _authorRowKey = Key('client-note-author-row');
const Key _viewKey = Key('client-note-view');
const Key _editKey = Key('client-note-edit');
const Key _masterRowKey = Key('client-note-master-row');
const Key _textFieldKey = Key('client-note-text-field');
const Key _saveKey = Key('client-note-save');

Key _cardKey(String bookingId) => Key('client-note-card-$bookingId');

ClientNote _note(
  String bookingId,
  ClientNoteAuthor author, {
  required String text,
  required DateTime startsAt,
  bool editable = false,
}) => ClientNote(
  id: 'note-$bookingId',
  bookingId: bookingId,
  startsAt: startsAt,
  serviceName: 'Манікюр з покриттям',
  categoryKey: 'nails',
  text: text,
  author: author,
  editable: editable,
  version: 1,
);

/// The server side of B622 / B624 for ONE salon and ONE registered client.
final class _SalonNotesServer implements ClientNoteRepository {
  _SalonNotesServer({
    required this.salonId,
    required this.viewerRole,
    required List<ClientNote> stored,
    this.writableBookings = const <String>{},
    this.createAs,
  }) : _stored = <ClientNote>[...stored];

  final String salonId;
  final ClientNotesViewerRole viewerRole;
  final Set<String> writableBookings;

  /// Who a note created through this fake is attributed to.
  final ClientNoteAuthor? createAs;

  final List<ClientNote> _stored;
  final List<String> calls = <String>[];
  final List<(ClientRef, String?)> listCalls = <(ClientRef, String?)>[];
  int blockReads = 0;
  int _version = 0;

  /// B624: the admin never reads the owner's notes; the owner reads all.
  List<ClientNote> get _readable => <ClientNote>[
    for (final ClientNote n in _stored)
      if (viewerRole != ClientNotesViewerRole.admin ||
          !(n.author?.isOwner ?? false))
        n,
  ];

  ClientNote? _byBooking(String bookingId) {
    for (final ClientNote n in _readable) {
      if (n.bookingId == bookingId) return n;
    }
    return null;
  }

  @override
  Future<ClientNoteBlock> getBlock(
    String bookingId, {
    CancelToken? cancelToken,
  }) async {
    blockReads++;
    return ClientNoteBlock(
      note: _byBooking(bookingId),
      notesCount: _readable.length,
      writable: writableBookings.contains(bookingId),
    );
  }

  @override
  Future<ClientNotesList> listForClient(
    ClientRef client, {
    String? salonId,
    CancelToken? cancelToken,
  }) async {
    listCalls.add((client, salonId));
    final bool rightClient =
        client is RegisteredClientRef && client.userId == _clientUserId;
    // Wrong salon / wrong client / the master's own route → nothing: the
    // screen asked for a list this viewer must not get.
    if (!rightClient || salonId != this.salonId) return const ClientNotesList();
    final List<ClientNote> items = _readable;
    final List<ClientNoteAuthor> authors = <ClientNoteAuthor>[];
    for (final ClientNote n in items) {
      final ClientNoteAuthor? a = n.author;
      if (a != null && !authors.contains(a)) authors.add(a);
    }
    return ClientNotesList(
      items: items,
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
    final ClientNote created = ClientNote(
      id: 'note-$bookingId',
      bookingId: bookingId,
      startsAt: kFixedNow.subtract(const Duration(days: 2)),
      serviceName: 'Манікюр з покриттям',
      categoryKey: 'nails',
      text: text,
      author: createAs,
      editable: true,
      version: ++_version,
    );
    _stored
      ..removeWhere((ClientNote n) => n.bookingId == bookingId)
      ..add(created);
    return created;
  }

  @override
  Future<ClientNote> addPhoto(
    String bookingId,
    File file,
    int? version, {
    ProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) => throw UnimplementedError('no photo in the salon flow');

  @override
  Future<ClientNote> deletePhoto(
    String bookingId,
    String photoId,
    int version, {
    CancelToken? cancelToken,
  }) => throw UnimplementedError('no photo in the salon flow');

  @override
  Future<void> delete(String bookingId) =>
      throw UnimplementedError('no delete in the salon flow');
}

DateTime get _visit => kFixedNow.subtract(const Duration(days: 2));

/// Boots as [role] on a seeded COMPLETED booking and opens «Деталі запису»
/// through the salon staff route; waits until the server was asked the block.
Future<(_SalonNotesServer, GoRouter)> _openDetail(
  WidgetTester tester, {
  required UserRole role,
  required FakeBackend fb,
  required _SalonNotesServer Function() server,
}) async {
  fb
    ..currentRole = role
    ..bookingStatus = 'COMPLETED'
    ..bookingStartsAt = _visit.toUtc().toIso8601String()
    ..bookingEndsAt = _visit
        .add(const Duration(minutes: 90))
        .toUtc()
        .toIso8601String();
  final _SalonNotesServer s = server();
  final GoRouter router = await AppHarness.boot(
    tester,
    fb,
    extraOverrides: <Object>[clientNoteRepositoryProvider.overrideWithValue(s)],
  );
  await AppHarness.loginAs(tester, fb, role);
  unawaited(router.push(RouteNames.salonStaffBookingDetail(_bookingId)));
  await AppHarness.settle(tester);
  await AppHarness.pumpUntilFound(tester, find.byType(BookingDetailScreen));
  for (int i = 0; i < 600 && s.blockReads == 0; i++) {
    await tester.pump();
  }
  expect(s.blockReads, greaterThan(0), reason: 'the block was requested');
  await AppHarness.settle(tester);
  return (s, router);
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

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'SALON_OWNER on a salon master booking: read-only card with the author '
    'row + strip → «Усі нотатки» → filter by the former master → her note '
    'opens with no edit',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend()
          ..bookingMasterType = 'SALON_MASTER'
          ..bookingSalonName = 'Салон Камелія'
          ..bookingSalonId = FakeBackend.kOwnerSalonId;
        final (_SalonNotesServer server, GoRouter _) = await _openDetail(
          tester,
          role: UserRole.salonOwner,
          fb: fb,
          server: () => _SalonNotesServer(
            salonId: FakeBackend.kOwnerSalonId,
            viewerRole: ClientNotesViewerRole.owner,
            stored: <ClientNote>[
              _note(
                _bookingId,
                _sofia,
                text: 'Любить холодні відтінки',
                startsAt: _visit,
              ),
              _note(
                'booking-former',
                _olena,
                text: 'Алергія на ацетон',
                startsAt: _visit.subtract(const Duration(days: 30)),
              ),
              _note(
                'booking-own',
                _owner,
                text: 'Приходить із собакою',
                startsAt: _visit.subtract(const Duration(days: 60)),
                editable: true,
              ),
            ],
          ),
        );
        final AppLocalizations l10n = _l10n(tester);

        // ── booking detail: read-only block + strip ───────────────────────
        expect(find.byKey(_stripKey), findsOneWidget, reason: 'strip shown');
        final Finder card = find.byKey(_cardKey(_bookingId));
        expect(card, findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.byKey(_authorRowKey)),
          findsOneWidget,
          reason: 'the author row shows on a salon master note',
        );
        expect(find.byKey(_addRowKey), findsNothing, reason: 'no add row');
        expect(find.text(l10n.clientNoteEditCta), findsNothing);
        expect(find.byKey(_editKey), findsNothing);
        expect(find.text(l10n.clientNotesAllLink(3)), findsOneWidget);

        // ── «Усі нотатки (3) ›» → the SALON list for THIS client ──────────
        await _tap(tester, _allLinkKey);
        expect(find.byKey(_listKey), findsOneWidget);
        expect(server.listCalls, <(ClientRef, String?)>[
          (
            const ClientRef.registered(_clientUserId),
            FakeBackend.kOwnerSalonId,
          ),
        ]);
        expect(
          tester.widget<Semantics>(find.byKey(_pageRoleKey)).properties.label,
          l10n.clientNotesPageOwnerSemantics,
        );
        expect(find.byKey(_cardKey(_bookingId)), findsOneWidget);
        expect(find.byKey(_cardKey('booking-former')), findsOneWidget);
        expect(find.byKey(_cardKey('booking-own')), findsOneWidget);
        expect(find.byKey(MasterChips.rowKey), findsOneWidget);
        expect(find.byKey(MasterChips.allKey), findsOneWidget);
        expect(find.byKey(MasterChips.chipKey('u-sofia')), findsOneWidget);
        expect(find.byKey(MasterChips.chipKey('u-olena')), findsOneWidget);
        expect(find.byKey(MasterChips.chipKey('u-owner')), findsOneWidget);

        // ── filter by the former master ───────────────────────────────────
        await _tap(tester, MasterChips.chipKey('u-olena'));
        expect(find.byKey(_cardKey('booking-former')), findsOneWidget);
        expect(find.byKey(_cardKey(_bookingId)), findsNothing);
        expect(find.byKey(_cardKey('booking-own')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(_cardKey('booking-former')),
            matching: find.textContaining(
              l10n.clientNoteAuthorFormerSuffix,
              findRichText: true,
            ),
          ),
          findsOneWidget,
          reason: 'the former master is marked on her card',
        );

        // ── her note → the view: «Майстер» row, no edit ───────────────────
        await _tap(tester, _cardKey('booking-former'));
        expect(find.byKey(_viewKey), findsOneWidget);
        expect(find.byKey(_masterRowKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(_masterRowKey),
            matching: find.textContaining(
              l10n.clientNoteAuthorLeftSuffix,
              findRichText: true,
            ),
          ),
          findsOneWidget,
        );
        expect(find.byKey(_editKey), findsNothing, reason: 'no edit');
        expect(find.text(l10n.clientNoteEditCta), findsNothing);
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'SALON_OWNER as the performing master: no strip, adds a note on his own '
    'booking and the card appears (still no strip)',
    (tester) async {
      await mockNetworkImagesFor(() async {
        // The owner's own master row id == the seeded booking's masterId, and
        // the booking is owner-typed (`masterType` SALON_OWNER).
        final FakeBackend fb = FakeBackend(masterRowId: 'master-aaa')
          ..bookingMasterType = 'SALON_OWNER'
          ..bookingSalonName = 'Салон Камелія'
          ..bookingSalonId = FakeBackend.kOwnerSalonId;
        final (_SalonNotesServer server, GoRouter _) = await _openDetail(
          tester,
          role: UserRole.salonOwner,
          fb: fb,
          server: () => _SalonNotesServer(
            salonId: FakeBackend.kOwnerSalonId,
            viewerRole: ClientNotesViewerRole.owner,
            stored: const <ClientNote>[],
            writableBookings: const <String>{_bookingId},
            createAs: _owner,
          ),
        );

        expect(find.byType(BookingDetailScreen), findsOneWidget);
        expect(find.byKey(_stripKey), findsNothing, reason: 'owner performs');
        expect(find.byKey(_addRowKey), findsOneWidget);
        expect(find.byKey(_cardKey(_bookingId)), findsNothing);

        await _tap(tester, _addRowKey);
        expect(find.byKey(_saveKey), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byKey(_textFieldKey),
            matching: find.byType(EditableText),
          ),
          'Просить без блиску',
        );
        await tester.pump();
        await _tap(tester, _saveKey);

        expect(server.calls, <String>['text:Просить без блиску@null']);
        await AppHarness.pumpUntilFound(
          tester,
          find.byKey(_cardKey(_bookingId)),
        );
        expect(find.byKey(_saveKey), findsNothing, reason: 'editor closed');
        expect(find.byKey(_addRowKey), findsNothing);
        expect(find.byKey(_stripKey), findsNothing, reason: 'still no strip');
        expect(
          find.descendant(
            of: find.byKey(_cardKey(_bookingId)),
            matching: find.byKey(_authorRowKey),
          ),
          findsNothing,
          reason: 'his own note carries no author row',
        );
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets('SALON_ADMIN: the salon list holds the master note and never the '
      "owner's note", (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend()
        ..bookingMasterType = 'SALON_MASTER'
        ..bookingSalonName = 'Салон Камелія'
        ..bookingSalonId = _adminSalonId;
      final (_SalonNotesServer server, GoRouter _) = await _openDetail(
        tester,
        role: UserRole.salonAdmin,
        fb: fb,
        server: () => _SalonNotesServer(
          salonId: _adminSalonId,
          viewerRole: ClientNotesViewerRole.admin,
          stored: <ClientNote>[
            _note(
              _bookingId,
              _sofia,
              text: 'Любить холодні відтінки',
              startsAt: _visit,
            ),
            _note(
              'booking-own',
              _owner,
              text: 'Приходить із собакою',
              startsAt: _visit.subtract(const Duration(days: 60)),
              editable: true,
            ),
          ],
        ),
      );
      final AppLocalizations l10n = _l10n(tester);

      expect(find.byKey(_cardKey(_bookingId)), findsOneWidget);
      expect(find.byKey(_addRowKey), findsNothing);
      // The count is the READABLE notes: the owner's is not among them.
      expect(find.text(l10n.clientNotesAllLink(1)), findsOneWidget);

      await _tap(tester, _allLinkKey);

      expect(find.byKey(_listKey), findsOneWidget);
      expect(server.listCalls, <(ClientRef, String?)>[
        (const ClientRef.registered(_clientUserId), _adminSalonId),
      ]);
      expect(
        tester.widget<Semantics>(find.byKey(_pageRoleKey)).properties.label,
        l10n.clientNotesPageAdminSemantics,
      );
      expect(find.byKey(_cardKey(_bookingId)), findsOneWidget);
      expect(find.byKey(_cardKey('booking-own')), findsNothing);
      expect(
        find.byKey(MasterChips.rowKey),
        findsNothing,
        reason: 'one author: no filter',
      );
    });
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets(
    'SALON_ADMIN on the OWNER\'s booking: the author row shows (the viewer is '
    'not the performing master)',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend(masterRowId: 'master-aaa')
          ..bookingMasterType = 'SALON_OWNER'
          ..bookingSalonName = 'Салон Камелія'
          ..bookingSalonId = _adminSalonId;
        await _openDetail(
          tester,
          role: UserRole.salonAdmin,
          fb: fb,
          server: () => _SalonNotesServer(
            salonId: _adminSalonId,
            viewerRole: ClientNotesViewerRole.admin,
            stored: <ClientNote>[
              _note(
                _bookingId,
                _sofia,
                text: 'Любить холодні відтінки',
                startsAt: _visit,
              ),
            ],
          ),
        );
        expect(find.byKey(_stripKey), findsOneWidget, reason: 'admin: strip');
        expect(
          find.descendant(
            of: find.byKey(_cardKey(_bookingId)),
            matching: find.byKey(_authorRowKey),
          ),
          findsOneWidget,
          reason: 'author row on the owner-typed booking for an admin',
        );
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'SALON_OWNER deep-linking to the editor on a note-less, non-writable '
    'booking is refused',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend(masterRowId: 'master-aaa')
          ..bookingMasterType = 'SALON_OWNER'
          ..bookingSalonName = 'Салон Камелія'
          ..bookingSalonId = FakeBackend.kOwnerSalonId;
        final (_SalonNotesServer server, GoRouter router) = await _openDetail(
          tester,
          role: UserRole.salonOwner,
          fb: fb,
          server: () => _SalonNotesServer(
            salonId: FakeBackend.kOwnerSalonId,
            viewerRole: ClientNotesViewerRole.owner,
            stored: const <ClientNote>[],
          ),
        );
        unawaited(router.push(RouteNames.masterBookingNoteEdit(_bookingId)));
        await AppHarness.settle(tester);
        await AppHarness.pumpUntilFound(
          tester,
          find.byKey(const Key('client-note-editor-error')),
        );
        expect(find.byKey(_textFieldKey), findsNothing, reason: 'no field');
        expect(find.byKey(_saveKey), findsNothing, reason: 'no save');
        expect(server.calls, isEmpty, reason: 'nothing written');
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets('M684: back walks lone client notes -> card -> salon shell', (
    tester,
  ) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend()..currentRole = UserRole.salonOwner;
      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        extraOverrides: <Object>[
          clientNoteRepositoryProvider.overrideWithValue(
            _SalonNotesServer(
              salonId: FakeBackend.kOwnerSalonId,
              viewerRole: ClientNotesViewerRole.owner,
              stored: <ClientNote>[],
            ),
          ),
        ],
      );
      await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
      await AppHarness.settle(tester);

      router.go(
        '${RouteNames.salonClients(FakeBackend.kOwnerSalonId)}'
        '/user/$_clientUserId/notes',
      );
      await AppHarness.settle(tester);
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('client-notes-back')),
      );
      await tester.tap(find.byKey(const Key('client-notes-back')));
      await AppHarness.settle(tester);
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('btn-back-client-card')),
      );
      await tester.tap(find.byKey(const Key('btn-back-client-card')));
      await AppHarness.settle(tester);
      AppHarness.expectLocation(
        router,
        '/salons/${FakeBackend.kOwnerSalonId}/shell',
      );
    });
  });
}
