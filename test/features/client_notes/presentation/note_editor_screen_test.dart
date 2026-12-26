import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickedImage;
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_photo_queue.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart'
    show PortfolioTile;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderContainer, ProviderScope;
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/booking_detail_notifier.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_note_navigation.dart';
import 'package:beautica_mobile/features/client_notes/presentation/note_editor_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/back_router.dart';
import '../../../helpers/fakes/fake_notification_repository.dart';
import '../../../helpers/pump_app.dart';
import '../helpers/fake_client_note_repository.dart';

NoteEditorResult? _result;

final DateTime _start = DateTime.utc(2099, 3, 14, 10);
final Booking _booking = Booking(
  id: 'b1',
  masterId: 'm1',
  masterFirstName: 'Марія',
  masterLastName: 'Іванюк',
  masterType: 'INDEPENDENT_MASTER',
  clientFirstName: 'Ірина',
  clientLastName: 'Коваль',
  serviceId: 's1',
  serviceName: 'Манікюр',
  categoryName: 'NAIL_SERVICE',
  cityLabel: 'Львів',
  durationMinutes: 90,
  price: 650,
  startAt: _start,
  endAt: _start.add(const Duration(minutes: 90)),
  status: BookingStatus.confirmed,
  canReview: false,
);

Future<FakeClientNoteRepository> _open(
  WidgetTester tester,
  ClientNoteBlock block, {
  List<Object> extra = const <Object>[],
  UserRole role = UserRole.independentMaster,
}) async {
  final FakeClientNoteRepository repo = FakeClientNoteRepository(block: block)
    ..current = block.note;
  _result = null;
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Builder(
            builder: (BuildContext c) => TextButton(
              key: const Key('open'),
              onPressed: () async =>
                  _result = await c.push<NoteEditorResult>('/e'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/e',
        builder: (_, _) => const NoteEditorScreen(bookingId: 'b1'),
      ),
    ],
  );
  await tester.pumpRoutedApp(
    router,
    overrides: <Object>[
      authProvider.overrideWith(() => FixedRoleAuth(role)),
      clientNoteRepositoryProvider.overrideWithValue(repo),
      ...extra,
    ],
  );
  await tester.pumpAndSettle(); // the session settles before the editor opens
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
  return repo;
}

Finder _text(String t) =>
    find.byWidgetPredicate((Widget w) => w is Text && w.data == t);

String _counter(WidgetTester t) =>
    t.widget<Text>(find.byKey(const Key('client-note-photo-counter'))).data!;

Finder get _field => find.byKey(const Key('client-note-text-field'));

void _expectHint(WidgetTester tester) {
  final AppLocalizations l10n = AppLocalizations.of(
    tester.element(find.byType(NoteEditorScreen)),
  );
  expect(
    tester
        .widget<Text>(find.byKey(const Key('client-note-hint-visibility')))
        .data,
    l10n.clientNoteHintVisibility,
  );
  expect(
    tester.widget<Text>(find.byKey(const Key('client-note-hint-purpose'))).data,
    l10n.clientNoteHintPurpose,
  );
  expect(find.byKey(const Key('client-note-hint-lock')), findsOneWidget);
}

void main() {
  testWidgets('privacy hint shows in edit mode', (WidgetTester tester) async {
    await _open(tester, ClientNoteBlock(note: noteOf()));
    _expectHint(tester);
  });

  testWidgets('privacy hint shows in create mode', (WidgetTester tester) async {
    await _open(
      tester,
      const ClientNoteBlock(writable: true),
      extra: <Object>[
        bookingDetailProvider('b1').overrideWith((_) async => _booking),
      ],
    );
    _expectHint(tester);
  });

  testWidgets(
    'edit mode: delete icon shown, field prefilled, no photos tile at 2',
    (WidgetTester tester) async {
      await _open(
        tester,
        ClientNoteBlock(note: noteOf(photoIds: <String>['p1', 'p2'])),
      );
      expect(find.byKey(const Key('btn-delete-client-note')), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'Старий текст',
      );
      expect(find.byKey(const Key('client-note-add-photo')), findsNothing);
      expect(_counter(tester), contains('2 / 2'));
      await tester.tap(find.byKey(const Key('client-note-remove-photo-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('client-note-add-photo')), findsOneWidget);
      expect(_counter(tester), contains('1 / 2'));
    },
  );

  testWidgets('add mode: no delete icon, visit from the booking, save off', (
    WidgetTester tester,
  ) async {
    await _open(
      tester,
      const ClientNoteBlock(writable: true),
      extra: <Object>[
        bookingDetailProvider('b1').overrideWith((_) async => _booking),
      ],
    );
    expect(find.byKey(const Key('btn-delete-client-note')), findsNothing);
    expect(_text('Манікюр'), findsOneWidget);
    expect(_counter(tester), contains('0 / 2'));
    // Save is disabled until text or a photo exists: tapping does nothing.
    await tester.tap(find.byKey(const Key('client-note-save')));
    await tester.pumpAndSettle();
    expect(_result, isNull);
    expect(find.byKey(const Key('client-note-save')), findsOneWidget);
  });

  testWidgets('2001st character is blocked', (WidgetTester tester) async {
    await _open(tester, ClientNoteBlock(note: noteOf(text: 'a')));
    await tester.enterText(_field, 'x' * 2005);
    await tester.pump();
    final TextField tf = tester.widget<TextField>(
      find
              .descendant(of: _field, matching: find.byType(TextField))
              .evaluate()
              .isEmpty
          ? _field
          : find.descendant(of: _field, matching: find.byType(TextField)),
    );
    expect(tf.controller!.text.length, 2000);
  });

  testWidgets('clean back pops with no dialog', (WidgetTester tester) async {
    await _open(tester, ClientNoteBlock(note: noteOf()));
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unsaved-changes-dialog')), findsNothing);
    expect(find.byKey(const Key('open')), findsOneWidget);
  });

  testWidgets('dirty back asks with the note body; discard leaves', (
    WidgetTester tester,
  ) async {
    await _open(tester, ClientNoteBlock(note: noteOf()));
    await tester.enterText(_field, 'змінено');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unsaved-changes-dialog')), findsOneWidget);
    expect(find.textContaining('нотатк'), findsWidgets);
    await tester.tap(find.byKey(const Key('btn-discard-changes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open')), findsOneWidget);
    expect(_result, isNull);
  });

  testWidgets('delete asks, confirm deletes and returns deleted', (
    WidgetTester tester,
  ) async {
    final FakeClientNoteRepository repo = await _open(
      tester,
      ClientNoteBlock(note: noteOf()),
    );
    await tester.tap(find.byKey(const Key('btn-delete-client-note')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-client-note-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-client-note-confirm')));
    await tester.pumpAndSettle();
    expect(repo.calls, <String>['delete']);
    expect(_result, NoteEditorResult.deleted);
  });

  testWidgets('save sends the edited text and returns saved', (
    WidgetTester tester,
  ) async {
    final FakeClientNoteRepository repo = await _open(
      tester,
      ClientNoteBlock(note: noteOf()),
    );
    await tester.enterText(_field, 'Нове');
    await tester.pump();
    await tester.tap(find.byKey(const Key('client-note-save')));
    await tester.pumpAndSettle();
    expect(repo.calls, <String>['text:Нове@1']);
    expect(_result, NoteEditorResult.saved);
  });

  group('background photos (M626)', () {
    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(NoteEditorScreen)),
        );

    void enqueue(WidgetTester tester) => container(tester)
        .read(clientNotePhotoQueueProvider.notifier)
        .enqueue(
          bookingId: 'b1',
          baseVersion: 1,
          baseCount: 0,
          adds: <PickedImage>[
            PickedImage(
              file: File('/nonexistent/media_upload/a.jpg'),
              bytes: 1,
            ),
          ],
        );

    testWidgets('a pending job photo is the portfolio tile; edit and save '
        'stay enabled; the slot counts', (WidgetTester tester) async {
      final FakeClientNoteRepository repo = await _open(
        tester,
        ClientNoteBlock(note: noteOf()),
      );
      final Completer<void> gate = Completer<void>();
      repo.addGate = () => gate.future;
      enqueue(tester);
      await tester.pump();
      await tester.pump();
      expect(find.byType(PortfolioTile), findsOneWidget);
      expect(_counter(tester), contains('1 / 2'));
      await tester.enterText(_field, 'Нове');
      await tester.pump();
      final NeumorphicButton save = tester.widget<NeumorphicButton>(
        find.byKey(const Key('client-note-save')),
      );
      expect(save.onPressed, isNotNull);
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('a failed job photo: retry re-sends it, remove drops it with '
        'no server call', (WidgetTester tester) async {
      final FakeClientNoteRepository repo = await _open(
        tester,
        ClientNoteBlock(note: noteOf()),
      );
      repo.failNext('add', const ClientNoteNetworkFailure());
      enqueue(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('upload-retry')), findsOneWidget);
      final int calls = repo.calls.length;
      await tester.tap(find.byKey(const Key('upload-retry')));
      await tester.pumpAndSettle();
      expect(repo.calls.length, greaterThan(calls), reason: 'sent again');
      expect(find.byType(PortfolioTile), findsNothing, reason: 'stored now');

      repo.failNext('add', const ClientNoteNetworkFailure());
      repo.current = noteOf(); // a clean note for the second photo
      enqueue(tester);
      await tester.pumpAndSettle();
      final int before = repo.calls.length;
      await tester.tap(
        find.byWidgetPredicate(
          (Widget w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'client-note-pending-discard-',
              ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioTile), findsNothing);
      expect(repo.calls.length, before, reason: 'remove calls no server');
    });
  });

  group('salon roles (M625 D2, D3)', () {
    testWidgets('a deep link to a note with editable=false is refused: the '
        'error state shows, no field, no save', (tester) async {
      await _open(
        tester,
        ClientNoteBlock(note: noteOf(editable: false), notesCount: 1),
        role: UserRole.salonAdmin,
      );
      expect(find.byKey(const Key('client-note-editor-error')), findsOne);
      expect(_field, findsNothing);
      expect(find.byKey(const Key('client-note-save')), findsNothing);
    });

    testWidgets('no note and writable=false (owner/admin deep link) is '
        'refused: error state, no field', (tester) async {
      await _open(tester, const ClientNoteBlock(), role: UserRole.salonOwner);
      expect(find.byKey(const Key('client-note-editor-error')), findsOne);
      expect(_field, findsNothing);
      expect(find.byKey(const Key('client-note-save')), findsNothing);
    });

    testWidgets('the owner edits his OWN note: «Майстер» row with his name', (
      tester,
    ) async {
      await _open(
        tester,
        ClientNoteBlock(
          note: noteOf().copyWith(
            author: const ClientNoteAuthor(
              userId: 'u-oleh',
              fullName: 'Олег Ткаченко',
              isOwner: true,
            ),
          ),
          notesCount: 1,
        ),
        role: UserRole.salonOwner,
      );
      expect(_field, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('client-note-master-row')),
          matching: find.textContaining('Олег Ткаченко', findRichText: true),
        ),
        findsOneWidget,
      );
    });

    testWidgets('an independent master: no «Майстер» row', (tester) async {
      await _open(tester, ClientNoteBlock(note: noteOf(), notesCount: 1));
      expect(find.byKey(const Key('client-note-master-row')), findsNothing);
    });
  });

  // ── M684 (C10, DC11, DC12) — the lone editor. Falsified: FC7 (lone delete
  // goes to the note) turns the delete rows red.
  group('lone page back (M684)', () {
    const String page = '/master/bookings/b1/note/edit';
    const String note = '/master/bookings/b1/note';
    const Key back = Key('note-editor-back');

    Future<GoRouter> lone(
      WidgetTester tester, {
      ClientNoteRepository? repo,
      UserRole role = UserRole.independentMaster,
      List<Object> extra = const <Object>[],
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final GoRouter router = backRouter(
        location: page,
        path: page,
        builder: (_, _) => const NoteEditorScreen(bookingId: 'b1'),
        fallbacks: const <String>[
          note,
          '/master/bookings/b1',
          '/salon/bookings/b1',
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        retry: (_, _) => null,
        overrides: <Object>[
          authProvider.overrideWith(() => FixedRoleAuth(role)),
          clientNoteRepositoryProvider.overrideWithValue(
            repo ??
                (FakeClientNoteRepository(
                  block: ClientNoteBlock(note: noteOf()),
                )..current = noteOf()),
          ),
          ...extra,
        ],
      );
      // The loading branch spins: no settle here.
      await tester.pump();
      // fixed-wait-ok: route transition; the loading branch spinner never settles
      await tester.pump(const Duration(milliseconds: 300));
      return router;
    }

    Future<void> leave(WidgetTester tester, {required bool system}) async {
      if (system) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byKey(back));
      }
      await tester.pumpAndSettle();
    }

    final Map<String, (ClientNoteRepository Function(), List<Object>)> states =
        <String, (ClientNoteRepository Function(), List<Object>)>{
          'clean data': (
            () =>
                FakeClientNoteRepository(block: ClientNoteBlock(note: noteOf()))
                  ..current = noteOf(),
            const <Object>[],
          ),
          'note loading': (() => _pendingBlockRepo(), const <Object>[]),
          'note error': (() => _failingBlockRepo(), const <Object>[]),
          'booking loading': (
            () => FakeClientNoteRepository(
              block: const ClientNoteBlock(writable: true),
            ),
            <Object>[
              bookingDetailProvider(
                'b1',
              ).overrideWith((_) => Completer<Booking>().future),
            ],
          ),
          'booking error': (
            () => FakeClientNoteRepository(
              block: const ClientNoteBlock(writable: true),
            ),
            <Object>[
              bookingDetailProvider(
                'b1',
              ).overrideWith((_) async => throw const NetworkFailure()),
            ],
          ),
        };

    for (final MapEntry<String, (ClientNoteRepository Function(), List<Object>)>
        state
        in states.entries) {
      for (final bool system in <bool>[false, true]) {
        testWidgets('${state.key}: ${system ? 'system' : 'tap'} back → note', (
          tester,
        ) async {
          final GoRouter router = await lone(
            tester,
            repo: state.value.$1(),
            extra: state.value.$2,
          );
          await leave(tester, system: system);
          expect(locationOf(router), note);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('save → note', (tester) async {
      final GoRouter router = await lone(tester);
      await tester.pumpAndSettle();
      await tester.enterText(_field, 'Нове');
      await tester.pump();
      await tester.tap(find.byKey(const Key('client-note-save')));
      await tester.pumpAndSettle();
      expect(locationOf(router), note);
      expect(tester.takeException(), isNull);
    });

    for (final (UserRole role, String to) in <(UserRole, String)>[
      (UserRole.independentMaster, '/master/bookings/b1'),
      (UserRole.salonOwner, '/salon/bookings/b1'),
    ]) {
      testWidgets('delete as ${role.name} → $to', (tester) async {
        final GoRouter router = await lone(tester, role: role);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn-delete-client-note')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete-client-note-confirm')));
        await tester.pumpAndSettle();
        expect(locationOf(router), to);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('dirty system back asks first; discard → note', (tester) async {
      final GoRouter router = await lone(tester);
      await tester.pumpAndSettle();
      await tester.enterText(_field, 'змінено');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(locationOf(router), page);
      await tester.tap(find.byKey(const Key('btn-discard-changes')));
      await tester.pumpAndSettle();
      expect(locationOf(router), note);
      expect(tester.takeException(), isNull);
    });

    testWidgets('saving: back is ignored', (tester) async {
      final _MockNoteRepo repo = _MockNoteRepo();
      when(
        () => repo.getBlock(any(), cancelToken: any(named: 'cancelToken')),
      ).thenAnswer((_) async => ClientNoteBlock(note: noteOf()));
      when(
        () => repo.saveText(
          any(),
          any(),
          any(),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) => Completer<ClientNote>().future);
      final GoRouter router = await lone(tester, repo: repo);
      await tester.pumpAndSettle();
      await tester.enterText(_field, 'Нове');
      await tester.pump();
      await tester.tap(find.byKey(const Key('client-note-save')));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.tap(find.byKey(back));
      await tester.pump();
      expect(locationOf(router), page);
      expect(tester.takeException(), isNull);
    });
  });
}

class _MockNoteRepo extends Mock implements ClientNoteRepository {}

ClientNoteRepository _pendingBlockRepo() {
  final _MockNoteRepo repo = _MockNoteRepo();
  when(
    () => repo.getBlock(any(), cancelToken: any(named: 'cancelToken')),
  ).thenAnswer((_) => Completer<ClientNoteBlock>().future);
  return repo;
}

ClientNoteRepository _failingBlockRepo() {
  final _MockNoteRepo repo = _MockNoteRepo();
  when(
    () => repo.getBlock(any(), cancelToken: any(named: 'cancelToken')),
  ).thenAnswer((_) async => throw const ClientNoteNetworkFailure());
  return repo;
}
