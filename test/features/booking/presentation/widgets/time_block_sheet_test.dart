// Phase 612 — the calendar-note sheet: validation, save as Kyiv instants,
// 409 conflict dialog, delete confirm, read-only mode.
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/time_blocks_week_notifier.dart';
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart'
    show periodDayCellKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/booking/data/time_block_providers.dart';
import 'package:beautica_mobile/features/booking/data/time_block_repository.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/time_block_sheet.dart';
import 'package:dio/dio.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

/// Mon 9 Nov 2026 10:00 Kyiv.
// future-date-ok: fixed wire/clipping instant, never compared to the real clock.
final DateTime _now = DateTime.utc(2026, 11, 9, 8);

class _FakeRepo implements TimeBlockRepository {
  final List<({DateTime s, DateTime e, String d, String? id})> saved =
      <({DateTime s, DateTime e, String d, String? id})>[];
  final List<String> deleted = <String>[];
  Object? throwOnWrite;

  /// When set, create / update / delete complete only once it does.
  Completer<void>? gate;
  int lists = 0;

  @override
  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
    await gate?.future;
    if (throwOnWrite case final Object e) throw e;
    saved.add((s: startsAt, e: endsAt, d: description, id: null));
    return TimeBlock(
      id: 'new',
      startsAt: startsAt,
      endsAt: endsAt,
      description: description,
    );
  }

  @override
  Future<TimeBlock> update({
    required String masterId,
    required String id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
    await gate?.future;
    saved.add((s: startsAt, e: endsAt, d: description, id: id));
    return TimeBlock(
      id: id,
      startsAt: startsAt,
      endsAt: endsAt,
      description: description,
    );
  }

  @override
  Future<void> delete({required String masterId, required String id}) async {
    await gate?.future;
    if (throwOnWrite case final Object e) throw e;
    deleted.add(id);
  }

  @override
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) async {
    lists++;
    return const <TimeBlock>[];
  }
}

class _RoleAuth extends AuthNotifier {
  _RoleAuth(this.role);
  final UserRole role;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(
      id: 'u1',
      email: 'u1@beautica.ua',
      role: role,
      firstName: 'Оля',
      lastName: 'Коваль',
    ),
    accessToken: 't',
  );
}

bool? _result;
bool _closed = false;

Future<_FakeRepo> _open(
  WidgetTester tester, {
  TimeBlock? existing,
  bool readOnly = false,
  _FakeRepo? repo,
  UserRole? role,
  bool routed = false,
  DateTime? initialDay,
  int? initialMinute,
}) async {
  _result = null;
  _closed = false;
  final _FakeRepo r = repo ?? _FakeRepo();
  final Widget home = Builder(
    builder: (BuildContext context) => TextButton(
      key: const Key('open'),
      onPressed: () async {
        _result = await showTimeBlockSheet(
          context,
          masterId: 'm1',
          existing: existing,
          readOnly: readOnly,
          initialDay: initialDay,
          initialMinute: initialMinute,
        );
        _closed = true;
      },
      child: const Text('open'),
    ),
  );
  final List<Object> overrides = <Object>[
    timeBlockRepositoryProvider.overrideWithValue(r),
    clockProvider.overrideWithValue(() => _now),
    if (role != null) authProvider.overrideWith(() => _RoleAuth(role)),
  ];
  if (routed) {
    await tester.pumpRoutedApp(
      GoRouter(
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(body: home),
          ),
        ],
      ),
      overrides: overrides,
    );
  } else {
    await tester.pumpApp(home, overrides: overrides);
  }
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
  return r;
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(TimeBlockSheet.saveKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(TimeBlockSheet.saveKey));
  await tester.pumpAndSettle();
}

TimeBlock _existing({
  DateTime? start,
  DateTime? end,
  String description = 'Лікар',
}) => TimeBlock(
  id: 'b1',
  startsAt: start ?? kyivInstant(DateTime(2026, 11, 10), 10, 0),
  endsAt: end ?? kyivInstant(DateTime(2026, 11, 11), 18, 0),
  description: description,
);

void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('uk'));
  });

  testWidgets('blank description is refused client-side, nothing is sent', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(tester);
    await _tapSave(tester);
    expect(find.text(l10n.timeBlockErrDescriptionRequired), findsOneWidget);
    expect(repo.saved, isEmpty);
  });

  testWidgets('a 200-char limit is enforced by the field', (
    WidgetTester tester,
  ) async {
    await _open(tester);
    await tester.enterText(
      find.byKey(TimeBlockSheet.descriptionKey),
      'а' * 250,
    );
    await tester.pump();
    final EditableText field = tester.widget(find.byType(EditableText).first);
    expect(field.controller.text.length, kTimeBlockMaxDescription);
  });

  testWidgets('creating saves Kyiv wall-clock as UTC instants', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(tester);
    await tester.enterText(
      find.byKey(TimeBlockSheet.descriptionKey),
      '  Відпустка ',
    );
    await _tapSave(tester);
    expect(repo.saved, hasLength(1));
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    // Seed: next half hour after 10:00 Kyiv = 10:30 → 11:30, 9 Nov (UTC+2).
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.s, DateTime.utc(2026, 11, 9, 8, 30));
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.e, DateTime.utc(2026, 11, 9, 9, 30));
    expect(repo.saved.single.d, 'Відпустка');
    expect(find.byKey(TimeBlockSheet.saveKey), findsNothing, reason: 'closed');
  });

  testWidgets(
    'a tapped slot prefills day + start, end = start + 1 h (SCH-74)',
    (WidgetTester tester) async {
      final _FakeRepo repo = await _open(
        tester,
        initialDay: DateTime(2026, 11, 12),
        initialMinute: 14 * 60 + 30,
      );
      await tester.enterText(
        find.byKey(TimeBlockSheet.descriptionKey),
        'Нотатка',
      );
      await _tapSave(tester);
      // future-date-ok: fixed wire instant, never compared to the real clock.
      expect(repo.saved.single.s, DateTime.utc(2026, 11, 12, 12, 30));
      // future-date-ok: fixed wire instant, never compared to the real clock.
      expect(repo.saved.single.e, DateTime.utc(2026, 11, 12, 13, 30));
    },
  );

  testWidgets('a tapped late slot clamps the end to 23:55 (SCH-74)', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(
      tester,
      initialDay: DateTime(2026, 11, 12),
      initialMinute: 23 * 60 + 30,
    );
    await tester.enterText(
      find.byKey(TimeBlockSheet.descriptionKey),
      'Нотатка',
    );
    await _tapSave(tester);
    // future-date-ok: fixed wire instant, never compared to the real clock.
    expect(repo.saved.single.s, DateTime.utc(2026, 11, 12, 21, 30));
    // future-date-ok: fixed wire instant, never compared to the real clock.
    expect(repo.saved.single.e, DateTime.utc(2026, 11, 12, 21, 55));
  });

  testWidgets('a tapped minute snaps down to the 5-min grid (SCH-74)', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(
      tester,
      initialDay: DateTime(2026, 11, 12),
      initialMinute: 10 * 60 + 7,
    );
    await tester.enterText(
      find.byKey(TimeBlockSheet.descriptionKey),
      'Нотатка',
    );
    await _tapSave(tester);
    // future-date-ok: fixed wire instant, never compared to the real clock.
    expect(repo.saved.single.s, DateTime.utc(2026, 11, 12, 8, 5));
    // future-date-ok: fixed wire instant, never compared to the real clock.
    expect(repo.saved.single.e, DateTime.utc(2026, 11, 12, 9, 5));
  });

  testWidgets('a tapped 23:59 keeps end > start, on the grid, same day', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(
      tester,
      initialDay: DateTime(2026, 11, 12),
      initialMinute: 23 * 60 + 59,
    );
    await tester.enterText(
      find.byKey(TimeBlockSheet.descriptionKey),
      'Нотатка',
    );
    await _tapSave(tester);
    final DateTime s = repo.saved.single.s;
    final DateTime e = repo.saved.single.e;
    expect(e.isAfter(s), isTrue);
    // future-date-ok: fixed wire instants, never compared to the real clock.
    expect(s, DateTime.utc(2026, 11, 12, 21, 50));
    // future-date-ok: fixed wire instants, never compared to the real clock.
    expect(e, DateTime.utc(2026, 11, 12, 21, 55));
    expect(s.minute % 5, 0);
    expect(e.minute % 5, 0);
  });

  testWidgets('editing seeds the form from the note and sends its id', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(tester, existing: _existing());
    // i18n-finder-ok: user-typed note text, not UI copy
    expect(find.text('Лікар'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text('18:00'), findsOneWidget);
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(find.text('10.11.2026 – 11.11.2026'), findsOneWidget);
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    await _tapSave(tester);
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.id, 'b1');
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.s, DateTime.utc(2026, 11, 10, 8));
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.e, DateTime.utc(2026, 11, 11, 16));
  });

  testWidgets(
    'editing: the date range can move and widen; the PUT carries the new '
    'startsAt/endsAt with the unchanged times and the new description',
    (WidgetTester tester) async {
      final _FakeRepo repo = await _open(
        tester,
        existing: _existing(),
        routed: true,
      );
      await tester.tap(find.byKey(TimeBlockSheet.datesKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(periodDayCellKey(DateTime(2026, 11, 12))));
      await tester.pump();
      await tester.tap(find.byKey(periodDayCellKey(DateTime(2026, 11, 14))));
      await tester.pump();
      await tester.tap(find.byKey(const Key('btn-range-picker-save')));
      await tester.pumpAndSettle();
      // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
      expect(find.text('12.11.2026 – 14.11.2026'), findsOneWidget);
      await tester.enterText(
        find.byKey(TimeBlockSheet.descriptionKey),
        'Відпустка',
      );
      await _tapSave(tester);
      expect(repo.saved.single.id, 'b1');
      expect(repo.saved.single.d, 'Відпустка');
      // 12 Nov 10:00 Kyiv (UTC+2) → 08:00Z; 14 Nov 18:00 → 16:00Z.
      // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
      expect(repo.saved.single.s, DateTime.utc(2026, 11, 12, 8));
      // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
      expect(repo.saved.single.e, DateTime.utc(2026, 11, 14, 16));
    },
  );

  testWidgets('editing: a multi-day note turns into a one-day note', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(
      tester,
      existing: _existing(),
      routed: true,
    );
    await tester.tap(find.byKey(TimeBlockSheet.datesKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(periodDayCellKey(DateTime(2026, 11, 13))));
    await tester.pump();
    await tester.tap(find.byKey(const Key('btn-range-picker-save')));
    await tester.pumpAndSettle();
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(find.text('13.11.2026'), findsOneWidget, reason: 'start == end');
    await _tapSave(tester);
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.s, DateTime.utc(2026, 11, 13, 8));
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.e, DateTime.utc(2026, 11, 13, 16));
  });

  testWidgets('end in the past is refused', (WidgetTester tester) async {
    final _FakeRepo repo = await _open(
      tester,
      existing: _existing(
        start: kyivInstant(DateTime(2026, 11, 1), 10, 0),
        end: kyivInstant(DateTime(2026, 11, 1), 11, 0),
      ),
    );
    await _tapSave(tester);
    expect(find.text(l10n.timeBlockErrEndInPast), findsOneWidget);
    expect(repo.saved, isEmpty);
  });

  testWidgets('end not after start is refused', (WidgetTester tester) async {
    final DateTime t = kyivInstant(DateTime(2026, 11, 12), 10, 0);
    final _FakeRepo repo = await _open(
      tester,
      existing: _existing(start: t, end: t),
    );
    await _tapSave(tester);
    expect(find.text(l10n.timeBlockErrEndNotAfterStart), findsOneWidget);
    expect(repo.saved, isEmpty);
  });

  testWidgets('end beyond the 730-day horizon is refused', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(
      tester,
      existing: _existing(
        start: kyivInstant(DateTime(2028, 12, 20), 10, 0),
        end: kyivInstant(DateTime(2028, 12, 21), 10, 0),
      ),
    );
    await _tapSave(tester);
    expect(find.text(l10n.timeBlockErrEndTooFar), findsOneWidget);
    expect(repo.saved, isEmpty);
  });

  testWidgets('409 lists the conflicting bookings and keeps the sheet', (
    WidgetTester tester,
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
  ) async {
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    final _FakeRepo repo = _FakeRepo()
      // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
      ..throwOnWrite = TimeBlockConflictException(<TimeBlockConflict>[
        // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
        TimeBlockConflict(
          // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
          bookingId: 'bk1',
          // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
          startsAt: DateTime.utc(2026, 11, 10, 8),
          // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
          endsAt: DateTime.utc(2026, 11, 10, 9),
          serviceName: 'Манікюр',
          clientDisplayName: 'Олена К.',
        ),
      ]);
    await _open(tester, repo: repo);
    await tester.enterText(find.byKey(TimeBlockSheet.descriptionKey), 'Лікар');
    await _tapSave(tester);
    expect(find.byKey(TimeBlockSheet.conflictDialogKey), findsOneWidget);
    expect(find.textContaining('Манікюр, Олена К.'), findsOneWidget);
    expect(find.textContaining('10.11 10:00–11:00'), findsOneWidget);
    await tester.tap(find.byKey(TimeBlockSheet.conflictDismissKey));
    await tester.pumpAndSettle();
    expect(find.byKey(TimeBlockSheet.conflictDialogKey), findsNothing);
    expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget);
  });

  Future<void> failWith(
    WidgetTester tester,
    Object failure,
    String expectedText,
  ) async {
    final _FakeRepo repo = _FakeRepo()..throwOnWrite = failure;
    await _open(tester, repo: repo);
    await tester.enterText(find.byKey(TimeBlockSheet.descriptionKey), 'Лікар');
    await _tapSave(tester);
    expect(find.text(expectedText), findsOneWidget);
    expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget, reason: 'open');
    // i18n-finder-ok: user-typed note text, not UI copy
    expect(find.text('Лікар'), findsOneWidget, reason: 'input kept');
  }

  ServerFailure serverFailure(int status, {String? code}) {
    final RequestOptions ro = RequestOptions(path: '/x');
    return ServerFailure(
      statusCode: status,
      cause: DioException(
        requestOptions: ro,
        response: Response<Object?>(
          requestOptions: ro,
          statusCode: status,
          data: <String, Object?>{
            'success': false,
            'data': <String, Object?>{'code': ?code},
          },
        ),
      ),
    );
  }

  testWidgets('409 TIME_BLOCK_LIMIT_REACHED: inline error, sheet stays', (
    WidgetTester tester,
  ) async {
    await failWith(
      tester,
      serverFailure(409, code: 'TIME_BLOCK_LIMIT_REACHED'),
      l10n.timeBlockLimitReached,
    );
  });

  testWidgets('429: inline error, sheet stays', (WidgetTester tester) async {
    await failWith(tester, serverFailure(429), l10n.timeBlockTooManyRequests);
  });

  testWidgets('400 field error on description / startsAt maps to the field', (
    WidgetTester tester,
  ) async {
    await failWith(
      tester,
      const ValidationFailure(
        fieldErrors: <String, String>{'description': 'x'},
      ),
      l10n.timeBlockErrDescriptionInvalid,
    );
  });

  testWidgets('400 field error on startsAt', (WidgetTester tester) async {
    await failWith(
      tester,
      const ValidationFailure(fieldErrors: <String, String>{'startsAt': 'x'}),
      l10n.timeBlockErrStartTooEarly,
    );
  });

  testWidgets('delete asks first, then deletes and closes', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(tester, existing: _existing());
    await tester.ensureVisible(find.byKey(TimeBlockSheet.deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TimeBlockSheet.deleteKey));
    await tester.pumpAndSettle();
    expect(find.byKey(TimeBlockSheet.deleteDialogKey), findsOneWidget);
    expect(repo.deleted, isEmpty);

    await tester.tap(find.byKey(TimeBlockSheet.deleteKeepKey));
    await tester.pumpAndSettle();
    expect(repo.deleted, isEmpty);

    await tester.tap(find.byKey(TimeBlockSheet.deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TimeBlockSheet.deleteConfirmKey));
    await tester.pumpAndSettle();
    expect(repo.deleted, <String>['b1']);
    expect(find.byKey(TimeBlockSheet.deleteKey), findsNothing);
  });

  testWidgets('read-only: shows the note, no save, no delete', (
    WidgetTester tester,
  ) async {
    await _open(tester, existing: _existing(), readOnly: true);
    // i18n-finder-ok: user-typed note text, not UI copy
    expect(find.text('Лікар'), findsOneWidget);
    expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
    expect(find.byKey(TimeBlockSheet.deleteKey), findsNothing);
  });

  testWidgets(
    'a slow create: the sheet closes with true and the week refetches',
    (WidgetTester tester) async {
      final _FakeRepo repo = _FakeRepo()..gate = Completer<void>();
      await _open(tester, repo: repo);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('open'))),
      );
      // The week the master is looking at: watched, so a write must refetch it.
      final ProviderSubscription<AsyncValue<List<TimeBlock>>> sub = container
          .listen(
            timeBlocksWeekProvider('m1', DateTime(2026, 11, 9)),
            (_, _) {},
          );
      addTearDown(sub.close);
      await tester.pump();
      await tester.pump();
      final int listsBefore = repo.lists;

      await tester.enterText(
        find.byKey(TimeBlockSheet.descriptionKey),
        'Лікар',
      );
      await tester.ensureVisible(find.byKey(TimeBlockSheet.saveKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(TimeBlockSheet.saveKey));
      // The request is in flight; frames pass (the writer is unlistened).
      for (int i = 0; i < 6; i++) {
        await tester.pump();
      }
      expect(
        find.byKey(TimeBlockSheet.saveKey),
        findsOneWidget,
        reason: 'busy',
      );

      repo.gate!.complete();
      await tester.pumpAndSettle();

      expect(
        find.byKey(TimeBlockSheet.saveKey),
        findsNothing,
        reason: 'closed',
      );
      expect(_closed, isTrue);
      expect(_result, isTrue);
      expect(repo.saved, hasLength(1), reason: 'saved once, no duplicate');
      expect(repo.lists, greaterThan(listsBefore), reason: 'week invalidated');
    },
  );

  testWidgets('a slow delete closes with true too', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = _FakeRepo()..gate = Completer<void>();
    await _open(tester, existing: _existing(), repo: repo);
    await tester.ensureVisible(find.byKey(TimeBlockSheet.deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TimeBlockSheet.deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TimeBlockSheet.deleteConfirmKey));
    for (int i = 0; i < 6; i++) {
      await tester.pump();
    }
    repo.gate!.complete();
    await tester.pumpAndSettle();
    expect(_result, isTrue);
    expect(repo.deleted, <String>['b1']);
  });

  testWidgets(
    'a non-Failure error on save: generic inline error, sheet stays',
    (WidgetTester tester) async {
      await failWith(tester, StateError('boom'), l10n.errUnknown);
    },
  );

  testWidgets('a non-Failure error on delete: generic inline error', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = _FakeRepo()..throwOnWrite = StateError('boom');
    await _open(tester, existing: _existing(), repo: repo);
    await tester.ensureVisible(find.byKey(TimeBlockSheet.deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TimeBlockSheet.deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TimeBlockSheet.deleteConfirmKey));
    await tester.pumpAndSettle();
    expect(find.text(l10n.errUnknown), findsOneWidget);
    expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget, reason: 'open');
  });

  testWidgets('picking ONE date + save gives a one-day note', (
    WidgetTester tester,
  ) async {
    final _FakeRepo repo = await _open(tester, routed: true);
    await tester.tap(find.byKey(TimeBlockSheet.datesKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(periodDayCellKey(DateTime(2026, 11, 12))));
    await tester.pump();
    await tester.tap(find.byKey(const Key('btn-range-picker-save')));
    await tester.pumpAndSettle();
    expect(find.text('12.11.2026'), findsOneWidget, reason: 'start == end');
    await tester.enterText(find.byKey(TimeBlockSheet.descriptionKey), 'Лікар');
    await _tapSave(tester);
    // 12 Nov 10:30 Kyiv (UTC+2) → 8:30Z; end same day 11:30 → 9:30Z.
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.s, DateTime.utc(2026, 11, 12, 8, 30));
    // future-date-ok: fixed wire/clipping instant, never compared to the real clock.
    expect(repo.saved.single.e, DateTime.utc(2026, 11, 12, 9, 30));
  });

  testWidgets('hint: own calendar vs salon staff writing for a master', (
    WidgetTester tester,
  ) async {
    await _open(tester, role: UserRole.independentMaster);
    expect(find.text(l10n.timeBlockHintOwn), findsOneWidget);
    expect(find.text(l10n.timeBlockHintStaff), findsNothing);
  });

  testWidgets('hint: salon owner sees the staff wording', (
    WidgetTester tester,
  ) async {
    await _open(tester, role: UserRole.salonOwner);
    expect(find.text(l10n.timeBlockHintStaff), findsOneWidget);
    expect(find.text(l10n.timeBlockHintOwn), findsNothing);
  });

  testWidgets('hint: salon admin sees the staff wording', (
    WidgetTester tester,
  ) async {
    await _open(tester, role: UserRole.salonAdmin);
    expect(find.text(l10n.timeBlockHintStaff), findsOneWidget);
  });

  testWidgets('hint: salon master (read-only own view) sees the own wording', (
    WidgetTester tester,
  ) async {
    await _open(
      tester,
      existing: _existing(),
      readOnly: true,
      role: UserRole.salonMaster,
    );
    expect(find.text(l10n.timeBlockHintOwn), findsOneWidget);
  });
}
