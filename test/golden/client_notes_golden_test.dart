// Phase 623 — pixel lock for the client-note surfaces (NEW baselines only).
//
//   • client_note_card_360_{1x,1_3x}      — 0 / 1 / 2 photos + photo-only
//                                           («Без тексту»), design states 8-9
//   • client_notes_section_state{0,1}_360 — the «Деталі запису» block, design
//                                           page 1 states 0 and 1
//   • note_detail_view_* / note_detail_editor_* — the ONE card behind the note
//                                           view (15-17) and editor (19, 21, 24)
//   • client_notes_screen_{list,empty,loading}_360 — design states 8, 10, 11
//
// Phase 625 — the salon states (NEW baselines only; 623 baselines untouched):
//   • client_note_card_salon_360          — author row, former master dimmed
//   • client_notes_section_salon_state{3,6,7}_360 — block (owner / admin)
//   • note_detail_view_salon_18_360 / note_detail_editor_master_row_360
//   • client_notes_screen_salon_{12,13,14}_360 — list + «Усі» / author chips
//
// CI golden mode obscures text, so these pin geometry, photo slots, the
// indicator, counters and colours — not glyphs.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/application/note_photo_job.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_notes_screen.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/client_note_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/client_notes_section.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_detail_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_privacy_hint.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/features/clients/presentation/widgets/master_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../features/client_notes/helpers/fake_client_note_repository.dart';
import '../helpers/fakes/fake_notification_repository.dart' show FixedRoleAuth;
import 'helpers/photo_state_golden.dart';

class _NoOpScreenProtection extends ScreenProtectionManager {
  @override
  void acquire() {}
  @override
  void release() {}
}

class _MockNotes extends Mock implements ClientNoteRepository {}

DateTime _now() => DateTime.utc(2026, 12, 9, 12);

const String _longText =
    'Алергія на гель-лак. Шкіра навколо нігтів чутлива, брати без '
    'агресивного кутикульного засобу. Бажаний нюдовий відтінок, форма '
    'мигдаль, довжина коротка. Просила не розпилювати лак у кабінеті.';

ClientNote _note({
  required String bookingId,
  String? text,
  int photos = 0,
  String service = 'Манікюр з покриттям',
  DateTime? startsAt,
}) => noteOf(text: text, version: 3).copyWith(
  id: 'n-$bookingId',
  bookingId: bookingId,
  serviceName: service,
  startsAt: startsAt ?? DateTime.utc(2026, 12, 7, 12),
  photos: <ClientNotePhoto>[
    for (int i = 0; i < photos; i++)
      ClientNotePhoto(id: '$bookingId-p$i', url: kGoldenAllowedUrl),
  ],
);

List<Object> get _clock => <Object>[clockProvider.overrideWithValue(_now)];

Widget _cards() => SizedBox(
  width: 328,
  child: Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: <Widget>[
      for (final ClientNote n in <ClientNote>[
        _note(bookingId: 'c0', text: 'Без фото, лише текст'),
        _note(bookingId: 'c1', text: 'Одне фото і текст', photos: 1),
        _note(bookingId: 'c2', text: 'Два фото, гортаються', photos: 2),
        _note(bookingId: 'c3', photos: 1),
      ])
        ClientNoteCard(note: n, onOpen: () {}, onOpenPhoto: (int _) {}),
    ],
  ),
);

Widget _section(ClientNoteBlock block, {bool showAuthor = false}) => SizedBox(
  width: 328,
  child: ClientNotesBlockView(
    bookingId: 'b1',
    client: const ClientRef.guest('b1'),
    block: block,
    showAuthor: showAuthor,
    onRefresh: () {},
  ),
);

const ClientNoteAuthor _anna = ClientNoteAuthor(
  userId: 'u-anna',
  fullName: 'Анна Литвин',
);
const ClientNoteAuthor _marta = ClientNoteAuthor(
  userId: 'u-marta',
  fullName: 'Марта Гнатюк',
  left: true,
);
const ClientNoteAuthor _oleh = ClientNoteAuthor(
  userId: 'u-oleh',
  fullName: 'Олег Ткаченко',
  isOwner: true,
);

ClientNote _by(ClientNoteAuthor a, ClientNote n) =>
    n.copyWith(author: a, editable: false);

List<NoteEditorPhoto> _stored(int n) => <NoteEditorPhoto>[
  for (int i = 0; i < n; i++)
    StoredNotePhoto(ClientNotePhoto(id: 'd$i', url: kGoldenAllowedUrl)),
];

Widget _detail({
  String? text,
  int photos = 0,
  bool editable = false,
  String editorText = '',
  ClientNoteAuthor? author,
  List<PendingNotePhoto> jobAdds = const <PendingNotePhoto>[],
}) => SizedBox(
  width: 328,
  child: NoteDetailCard(
    serviceName: 'Манікюр з покриттям',
    categoryKey: 'nails',
    visitLabel: '7 грудня 2026, 14:00',
    author: author,
    text: text,
    photos: _stored(photos),
    jobAdds: jobAdds,
    onRetryJobAdd: jobAdds.isEmpty ? null : (String _) {},
    onDiscardJobAdd: jobAdds.isEmpty ? null : (String _) {},
    editable: editable,
    fieldFooter: editable ? const NotePrivacyHint() : null,
    controller: editable ? TextEditingController(text: editorText) : null,
    onAddPhoto: editable ? () {} : null,
    onRemovePhoto: editable ? (int _) {} : null,
  ),
);

List<Object> _screenOverrides(ClientNoteRepository repo) => <Object>[
  ..._clock,
  screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
  authProvider.overrideWith(() => FixedRoleAuth(UserRole.independentMaster)),
  clientNoteRepositoryProvider.overrideWithValue(repo),
];

Widget _screen() => const SizedBox(
  width: 360,
  height: 780,
  child: ClientNotesScreen(client: ClientRef.guest('b1')),
);

Widget _salonScreen() => const SizedBox(
  width: 360,
  height: 780,
  child: ClientNotesScreen(client: ClientRef.guest('b1'), salonId: 's-1'),
);

List<Object> _salonScreenOverrides(ClientNoteRepository repo, UserRole role) =>
    <Object>[
      ..._clock,
      screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
      authProvider.overrideWith(() => FixedRoleAuth(role)),
      clientNoteRepositoryProvider.overrideWithValue(repo),
    ];

FakeClientNoteRepository _salonRepo({
  required ClientNotesViewerRole role,
  required List<ClientNote> notes,
  required List<ClientNoteAuthor> authors,
}) => FakeClientNoteRepository()
  ..list = notes
  ..authors = authors
  ..viewerRole = role;

void main() {
  registerFallbackValue(const ClientRef.guest('x'));
  registerPhotoGoldenMedia();

  photoGolden(
    'client_note_card_360_1x',
    _cards,
    size: const Size(360, 470),
    overrides: _clock,
  );
  photoGolden(
    'client_note_card_360_1_3x',
    _cards,
    size: const Size(360, 620),
    textScale: 1.3,
    overrides: _clock,
  );

  // State 0: writable, no note on this visit, the client has 2 notes.
  photoGolden(
    'client_notes_section_state0_360',
    () => _section(
      ClientNoteBlock(
        latestNote: _note(
          bookingId: 'l1',
          text: 'Педикюр: чутливі ступні',
          service: 'Педикюр',
          startsAt: DateTime.utc(2026, 12, 9, 8),
        ),
        notesCount: 2,
        writable: true,
      ),
    ),
    size: const Size(360, 230),
    overrides: _clock,
  );
  // State 1: this visit has a 2-photo note; the client has 3.
  photoGolden(
    'client_notes_section_state1_360',
    () => _section(
      ClientNoteBlock(
        note: _note(bookingId: 'b1', text: _longText, photos: 2),
        notesCount: 3,
        writable: true,
      ),
    ),
    size: const Size(360, 170),
    overrides: _clock,
  );

  photoGolden(
    'note_detail_view_text_2_photos_360',
    () => _detail(text: _longText, photos: 2),
    size: const Size(360, 560),
  );
  photoGolden(
    'note_detail_view_long_text_360',
    () => _detail(text: '$_longText\n\n$_longText\n\n$_longText'),
    size: const Size(360, 560),
  );
  photoGolden(
    'note_detail_view_photo_only_360',
    () => _detail(photos: 2),
    size: const Size(360, 480),
  );
  photoGolden(
    'note_detail_editor_new_empty_360',
    () => _detail(editable: true),
    size: const Size(360, 520),
  );
  photoGolden(
    'note_detail_editor_edit_2_photos_360',
    () => _detail(editable: true, editorText: _longText, photos: 2),
    size: const Size(360, 560),
  );
  photoGolden(
    'note_detail_editor_limit_2000_360',
    () => _detail(editable: true, editorText: 'а' * kClientNoteMaxChars),
    size: const Size(360, 600),
  );

  photoGolden(
    'client_notes_screen_list_360',
    _screen,
    size: const Size(360, 780),
    overrides: _screenOverrides(
      FakeClientNoteRepository()
        ..list = <ClientNote>[
          _note(bookingId: 's1', text: 'Алергія на гель-лак', photos: 2),
          _note(bookingId: 's2', text: 'Любить нюдові відтінки', photos: 1),
          _note(bookingId: 's3', text: 'Лише текст без фото'),
          _note(bookingId: 's4', photos: 1),
        ],
    ),
  );
  photoGolden(
    'client_notes_screen_empty_360',
    _screen,
    size: const Size(360, 780),
    overrides: _screenOverrides(FakeClientNoteRepository()),
  );
  // Loading never resolves: pump one fixed frame (no settle).
  final _MockNotes hanging = _MockNotes();
  when(
    () => hanging.listForClient(
      any(),
      salonId: any(named: 'salonId'),
      cancelToken: any(named: 'cancelToken'),
    ),
  ).thenAnswer((_) => Completer<ClientNotesList>().future);
  photoGolden(
    'client_notes_screen_loading_360',
    _screen,
    size: const Size(360, 780),
    settle: false,
    overrides: _screenOverrides(hanging),
  );

  // ── Phase 625 — the salon states ────────────────────────────────────────
  photoGolden(
    'client_note_card_salon_360',
    () => SizedBox(
      width: 328,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: <Widget>[
          for (final (ClientNoteAuthor, ClientNote) e
              in <(ClientNoteAuthor, ClientNote)>[
                (_anna, _note(bookingId: 'a1', text: 'Лише текст', photos: 1)),
                (_marta, _note(bookingId: 'a2', photos: 2)),
                (_oleh, _note(bookingId: 'a3', text: 'Власна нотатка')),
              ])
            ClientNoteCard(
              note: _by(e.$1, e.$2),
              author: e.$1,
              onOpen: () {},
              onOpenPhoto: (int _) {},
            ),
        ],
      ),
    ),
    size: const Size(360, 400),
    overrides: _clock,
  );
  // State 3: owner-as-master, not writable yet: the newest note, no add row,
  // no author row.
  photoGolden(
    'client_notes_section_salon_state3_360',
    () => _section(
      ClientNoteBlock(
        latestNote: _note(bookingId: 'l3', text: 'Минула нотатка'),
        notesCount: 4,
      ),
    ),
    size: const Size(360, 150),
    overrides: _clock,
  );
  // State 6: owner / admin on a master's booking WITH a note: read-only.
  photoGolden(
    'client_notes_section_salon_state6_360',
    () => _section(
      ClientNoteBlock(
        note: _by(_anna, _note(bookingId: 'b1', text: _longText, photos: 2)),
        notesCount: 5,
      ),
      showAuthor: true,
    ),
    size: const Size(360, 170),
    overrides: _clock,
  );
  // State 7: owner / admin, no note on this visit: the newest readable one.
  photoGolden(
    'client_notes_section_salon_state7_360',
    () => _section(
      ClientNoteBlock(
        latestNote: _by(_marta, _note(bookingId: 'l7', text: 'Стара')),
        notesCount: 5,
      ),
      showAuthor: true,
    ),
    size: const Size(360, 150),
    overrides: _clock,
  );
  // M626 — the author's background uploads: the portfolio's own pending and
  // failed tile (composition only; the tiles' pixels are the portfolio's).
  photoGolden(
    'note_detail_editor_job_uploading_failed_360',
    () => _detail(
      editable: true,
      editorText: 'Алергія на гель-лак',
      jobAdds: <PendingNotePhoto>[
        PendingNotePhoto(
          id: 'a1',
          image: PickedImage(
            file: File('/nonexistent/media_upload/a1.jpg'),
            bytes: 1,
          ),
          progress: 0.4,
        ),
        PendingNotePhoto(
          id: 'a2',
          image: PickedImage(
            file: File('/nonexistent/media_upload/a2.jpg'),
            bytes: 1,
          ),
          failure: const ClientNoteNetworkFailure(),
        ),
      ],
    ),
    size: const Size(360, 560),
  );
  photoGolden(
    'note_detail_view_salon_18_360',
    () => _detail(text: _longText, photos: 2, author: _anna),
    size: const Size(360, 620),
  );
  photoGolden(
    'note_detail_editor_master_row_360',
    () => _detail(editable: true, editorText: _longText, author: _oleh),
    size: const Size(360, 640),
  );

  final List<ClientNote> salonNotes = <ClientNote>[
    _by(_anna, _note(bookingId: 'x1', text: 'Алергія на гель-лак', photos: 2)),
    _by(_marta, _note(bookingId: 'x2', text: 'Любить нюд', photos: 1)),
    _by(_anna, _note(bookingId: 'x3', text: 'Лише текст без фото')),
  ];
  photoGolden(
    'client_notes_screen_salon_12_360',
    _salonScreen,
    size: const Size(360, 780),
    overrides: _salonScreenOverrides(
      _salonRepo(
        role: ClientNotesViewerRole.admin,
        notes: salonNotes,
        authors: <ClientNoteAuthor>[_anna, _marta],
      ),
      UserRole.salonAdmin,
    ),
  );
  photoGolden(
    'client_notes_screen_salon_13_360',
    _salonScreen,
    size: const Size(360, 780),
    overrides: _salonScreenOverrides(
      _salonRepo(
        role: ClientNotesViewerRole.admin,
        notes: salonNotes,
        authors: <ClientNoteAuthor>[_anna, _marta],
      ),
      UserRole.salonAdmin,
    ),
    afterSettle: (WidgetTester tester) =>
        tester.tap(find.byKey(MasterChips.chipKey('u-marta'))),
  );
  photoGolden(
    'client_notes_screen_salon_14_360',
    _salonScreen,
    size: const Size(360, 780),
    overrides: _salonScreenOverrides(
      _salonRepo(
        role: ClientNotesViewerRole.owner,
        notes: <ClientNote>[
          _by(_oleh, _note(bookingId: 'y1', text: 'Моя нотатка', photos: 1)),
          ...salonNotes,
        ],
        authors: <ClientNoteAuthor>[_oleh, _anna, _marta],
      ),
      UserRole.salonOwner,
    ),
  );
}
