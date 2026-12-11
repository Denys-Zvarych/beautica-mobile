// Phase 626 — saving a client note never waits for its photos (headless:
// `flutter test integration_test/client_note_background_photo_flow_test.dart
// -d flutter-tester`).
//
//   note view → «Змінити нотатку» → new text + 2 photos → «Зберегти»: the
//   editor is gone at once; the text PUT was the only call that blocked; the
//   note view shows the 2 photos as the portfolio's pending tile + the 617 pill
//   → the first add lands (a stored photo), the second fails (500: the failed
//   tile + the pill's problem summary) → retry stores it.
//
// Second case: clear the text + add one photo that fails → the clearing PUT is
// never sent (CLI-105: the old text stays), the failed tile is removed with no
// server call.
//
// The repository is the shared fake (`FakeClientNoteRepository`: it enforces
// CLI-105, the version lock and the photo cap) with a gated `addPhoto`. Every
// finder is a Key or a type, every copy assertion goes through l10n. Settled
// end states only.

import 'dart:async';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart'
    show VelvetSnackVariant;
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart'
    show PortfolioTile;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/features/client_notes/helpers/fake_client_note_repository.dart';
import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/client_notes_flow_support.dart';
import 'support/fixture_avatar_gateway.dart';
import 'support/portfolio_flow_support.dart'
    show pfExpectPillVariant, pfPill, pfWaitPill;

const String _bookingId = 'booking-1';
const String _oldText = 'Старий текст';
const String _newText = 'Нове про алергію';

const Key _cardKey = Key('client-note-card-b1');
const Key _addPhotoKey = Key('client-note-add-photo');
const Key _saveKey = Key('client-note-save');
const Key _editKey = Key('client-note-edit');
const Key _viewKey = Key('client-note-view');
const Key _viewTextKey = Key('client-note-text');
const Key _retryKey = Key('upload-retry');
const Key _stored0Key = Key('client-note-photo-0');
const Key _stored1Key = Key('client-note-photo-1');

/// Opens the view of the seeded text-only note: the editor is one tap away.
Future<(FakeClientNoteRepository, FixtureAvatarGateway)> _openView(
  WidgetTester tester,
) async {
  final DateTime startsAt = kFixedNow.subtract(const Duration(days: 2));
  final ClientNote note = noteOf(text: _oldText);
  final FakeClientNoteRepository repo = FakeClientNoteRepository(
    block: ClientNoteBlock(note: note, notesCount: 1, writable: true),
  )..current = note;
  final FixtureAvatarGateway gateway = FixtureAvatarGateway()
    ..multiPickCount = 2;
  await openClientNoteBookingDetail(
    tester,
    repo: repo,
    blockReads: () => repo.blockReads,
    bookingId: _bookingId,
    status: 'COMPLETED',
    startsAt: startsAt,
    gateway: gateway,
    mountUploadPill: true,
  );
  await tapNoteKey(tester, _cardKey);
  expect(find.byKey(_viewKey), findsOneWidget);
  return (repo, gateway);
}

AppLocalizations _l10n(WidgetTester t) =>
    AppLocalizations.of(t.element(find.byType(PortfolioTile).first));

/// Lets the queue's HTTP-free work run (gates complete on microtasks).
Future<void> _flush(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await AppHarness.settle(tester);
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
    'save closes the editor at once: 2 pending photos + the pill, one lands, '
    'one fails (the failed tile + the problem summary), retry stores it',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final (FakeClientNoteRepository repo, _) = await _openView(tester);

        await tapNoteKey(tester, _editKey);
        await tester.tap(find.byKey(_addPhotoKey));
        await waitForPickedNotePhoto(tester);
        await typeNoteText(tester, _newText);

        // The first add lands when released, the second answers 500.
        final Completer<void> first = Completer<void>();
        final Completer<void> second = Completer<void>();
        int adds = 0;
        repo.addGate = () => (adds++ == 0 ? first : second).future;

        await tapNoteKey(tester, _saveKey);

        // The editor is gone; only the text PUT was sent synchronously.
        expect(find.byKey(_saveKey), findsNothing, reason: 'editor closed');
        expect(find.byKey(_viewKey), findsOneWidget);
        expect(repo.calls.where((String c) => c.startsWith('text')), <String>[
          'text:$_newText@1',
        ]);
        expect(find.byType(PortfolioTile), findsNWidgets(2));
        expect(pfPill(), findsOneWidget);

        // The first photo is stored: a real thumb + one pending tile.
        first.complete();
        await _flush(tester);
        expect(find.byKey(_stored0Key), findsOneWidget);
        expect(find.byType(PortfolioTile), findsOneWidget);

        // The second fails: the failed tile and the pill's problem summary.
        second.completeError(const ClientNoteUnknownFailure(500));
        await AppHarness.pumpUntilFound(tester, find.byKey(_retryKey));
        final AppLocalizations l10n = _l10n(tester);
        await pfWaitPill(tester, l10n.portfolioPhotosAddFailed(1, 2));
        pfExpectPillVariant(VelvetSnackVariant.error);

        // Retry sends the same file again: two stored photos, no tile.
        repo.addGate = null;
        await tapNoteKey(tester, _retryKey);
        await _flush(tester);
        expect(find.byType(PortfolioTile), findsNothing);
        expect(find.byKey(_stored0Key), findsOneWidget);
        expect(find.byKey(_stored1Key), findsOneWidget);
        expect(repo.current?.photos, hasLength(2));
        expect(repo.current?.text, _newText);
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'clear the text + a photo that fails: no clearing PUT is ever sent (the '
    'old text stays); removing the failed tile calls no server',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final (FakeClientNoteRepository repo, FixtureAvatarGateway gateway) =
            await _openView(tester);
        gateway.multiPickCount = 1;

        await tapNoteKey(tester, _editKey);
        await tester.tap(find.byKey(_addPhotoKey));
        await waitForPickedNotePhoto(tester);
        await typeNoteText(tester, '');
        repo.failNext('add', const ClientNoteUnknownFailure(500));
        await tapNoteKey(tester, _saveKey);

        await AppHarness.pumpUntilFound(tester, find.byKey(_retryKey));
        expect(find.byKey(_saveKey), findsNothing, reason: 'editor closed');
        expect(
          repo.calls.where((String c) => c.startsWith('text')),
          isEmpty,
          reason: 'the clear waits for a stored photo',
        );
        expect(repo.current?.text, _oldText);

        final int calls = repo.calls.length;
        final Finder discard = find.byWidgetPredicate(
          (Widget w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'client-note-pending-discard-',
              ),
        );
        await tapNoteKey(tester, discard.evaluate().first.widget.key!);
        expect(find.byType(PortfolioTile), findsNothing);
        expect(repo.calls, hasLength(calls), reason: 'remove calls no server');
        expect(
          find.descendant(
            of: find.byKey(_viewTextKey),
            matching: find.text(_oldText),
          ),
          findsOneWidget,
        );
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );
}
