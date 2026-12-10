// M626 (D7) — NoteDetailCard shows the author's background-upload photos as
// the portfolio's own PortfolioTile; retry and remove act on the queue
// callbacks; read-only callers pass none and see none.

import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/application/note_photo_job.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_detail_card.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart'
    show PortfolioTile;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_app.dart';

PickedImage _img() =>
    PickedImage(file: File('/nonexistent/media_upload/a.jpg'), bytes: 1);

Widget _card({
  required List<PendingNotePhoto> adds,
  bool editable = true,
  ValueChanged<String>? onRetry,
  ValueChanged<String>? onDiscard,
}) => Scaffold(
  body: SingleChildScrollView(
    child: NoteDetailCard(
      serviceName: 'Манікюр',
      visitLabel: '7 грудня 2026, 14:00',
      photos: const <NoteEditorPhoto>[],
      text: editable ? null : 'текст',
      editable: editable,
      controller: editable ? TextEditingController() : null,
      jobAdds: adds,
      onRetryJobAdd: onRetry,
      onDiscardJobAdd: onDiscard,
    ),
  ),
);

void main() {
  testWidgets('an uploading job add is a PortfolioTile with a progress ring, '
      'no remove badge', (WidgetTester tester) async {
    await tester.pumpApp(
      _card(
        adds: <PendingNotePhoto>[
          PendingNotePhoto(id: 'a1', image: _img(), progress: 0.4),
        ],
      ),
    );
    final PortfolioTile t = tester.widget<PortfolioTile>(
      find.byType(PortfolioTile),
    );
    expect(t.uploading, isTrue);
    expect(t.progress, 0.4);
    expect(t.onRemove, isNull);
    expect(find.byKey(const Key('upload-retry')), findsNothing);
  });

  testWidgets('a failed job add: retry and remove call the queue callbacks', (
    WidgetTester tester,
  ) async {
    final List<String> log = <String>[];
    await tester.pumpApp(
      _card(
        adds: <PendingNotePhoto>[
          PendingNotePhoto(
            id: 'a1',
            image: _img(),
            failure: const ClientNoteNetworkFailure(),
          ),
        ],
        onRetry: (String id) => log.add('retry:$id'),
        onDiscard: (String id) => log.add('discard:$id'),
      ),
    );
    await tester.tap(find.byKey(const Key('upload-retry')));
    await tester.tap(find.byKey(const Key('client-note-pending-discard-a1')));
    expect(log, <String>['retry:a1', 'discard:a1']);
  });

  testWidgets('no job adds: no PortfolioTile (read-only callers unchanged)', (
    WidgetTester tester,
  ) async {
    await tester.pumpApp(
      _card(adds: const <PendingNotePhoto>[], editable: false),
    );
    expect(find.byType(PortfolioTile), findsNothing);
  });
}
