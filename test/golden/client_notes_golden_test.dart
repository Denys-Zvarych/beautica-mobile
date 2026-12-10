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
// CI golden mode obscures text, so these pin geometry, photo slots, the
// indicator, counters and colours — not glyphs.

import 'dart:async';

import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_notes_screen.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/client_note_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/client_notes_section.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_detail_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_privacy_hint.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:flutter/material.dart';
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

Widget _section(ClientNoteBlock block) => SizedBox(
  width: 328,
  child: ClientNotesBlockView(
    bookingId: 'b1',
    client: const ClientRef.guest('b1'),
    block: block,
    onRefresh: () {},
  ),
);

List<NoteEditorPhoto> _stored(int n) => <NoteEditorPhoto>[
  for (int i = 0; i < n; i++)
    StoredNotePhoto(ClientNotePhoto(id: 'd$i', url: kGoldenAllowedUrl)),
];

Widget _detail({
  String? text,
  int photos = 0,
  bool editable = false,
  String editorText = '',
}) => SizedBox(
  width: 328,
  child: NoteDetailCard(
    serviceName: 'Манікюр з покриттям',
    categoryKey: 'nails',
    visitLabel: '7 грудня 2026, 14:00',
    text: text,
    photos: _stored(photos),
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
    () => hanging.listForClient(any(), cancelToken: any(named: 'cancelToken')),
  ).thenAnswer((_) => Completer<List<ClientNote>>().future);
  photoGolden(
    'client_notes_screen_loading_360',
    _screen,
    size: const Size(360, 780),
    settle: false,
    overrides: _screenOverrides(hanging),
  );
}
