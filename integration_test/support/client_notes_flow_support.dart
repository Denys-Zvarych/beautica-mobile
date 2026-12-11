// M626 — PROMOTED out of `client_notes_flow_test.dart` (M623) so the
// background-photo flow boots the same way instead of copying the boot code:
// INDEPENDENT_MASTER on a seeded booking, the client-note repository and the
// fixture photo gateway wired, «Деталі запису» open.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_detail_screen.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'app_harness.dart';
import 'fixture_avatar_gateway.dart';

/// Boots as INDEPENDENT_MASTER with [repo] as the note backend and opens
/// «Деталі запису» of [bookingId]. [blockReads] reports how often the block was
/// asked for (the block is an add-on: the flow waits for the first read).
/// [gateway] is the fixture pick gateway the editor's «Додати фото» runs
/// through (a fresh one when omitted).
Future<GoRouter> openClientNoteBookingDetail(
  WidgetTester tester, {
  required ClientNoteRepository repo,
  required int Function() blockReads,
  required String bookingId,
  required String status,
  required DateTime startsAt,
  FixtureAvatarGateway? gateway,
  bool mountUploadPill = false,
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
  final FixtureAvatarGateway pick = gateway ?? FixtureAvatarGateway();
  final Directory scratch = Directory.systemTemp.createTempSync('cn_flow');
  addTearDown(() => scratch.deleteSync(recursive: true));
  final GoRouter router = await AppHarness.boot(
    tester,
    fb,
    // M626 — the background-photo flow reads the 617 pill.
    mountUploadPill: mountUploadPill,
    extraOverrides: <Object>[
      clientNoteRepositoryProvider.overrideWithValue(repo),
      imagePickGatewayProvider.overrideWithValue(pick),
      mediaPickServiceProvider.overrideWithValue(
        MediaPickService(pick, tempDir: () async => scratch),
      ),
    ],
  );
  await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
  unawaited(router.push(RouteNames.masterBookingDetail(bookingId)));
  await AppHarness.settle(tester);
  await AppHarness.pumpUntilFound(tester, find.byType(BookingDetailScreen));
  for (int i = 0; i < 600 && blockReads() == 0; i++) {
    await tester.pump();
  }
  expect(blockReads(), greaterThan(0), reason: 'the block was requested');
  await AppHarness.settle(tester);
  return router;
}

const Key kNoteTextFieldKey = Key('client-note-text-field');
const Key kNotePhoto0Key = Key('client-note-photo-0');

Future<void> tapNoteKey(WidgetTester tester, Key key) async {
  final Finder f = find.byKey(key);
  await tester.ensureVisible(f);
  await AppHarness.settle(tester);
  await tester.tap(f);
  await AppHarness.settle(tester);
}

/// The pick -> re-encode pipeline does real file I/O and image decoding: on
/// the host fake-clock binding it only advances in real time, so poll it with
/// `runAsync` (a no-op wrapper on the live emulator binding).
Future<void> waitForPickedNotePhoto(WidgetTester tester) async {
  for (
    int i = 0;
    i < 200 && find.byKey(kNotePhoto0Key).evaluate().isEmpty;
    i++
  ) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    // fixed-wait-ok: the re-encode is real async (runAsync); one frame step per poll
    await tester.pump(const Duration(milliseconds: 50));
  }
  await AppHarness.pumpUntilFound(tester, find.byKey(kNotePhoto0Key));
}

Future<void> typeNoteText(WidgetTester tester, String text) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(kNoteTextFieldKey),
      matching: find.byType(EditableText),
    ),
    text,
  );
  await tester.pump();
}
