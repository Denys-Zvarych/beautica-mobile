// Phase 612 — the calendar-note sheet: validation, save as Kyiv instants,
// 409 conflict dialog, delete confirm, read-only mode.
import 'package:beautica_mobile/core/errors/failures.dart';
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

  @override
  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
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
    deleted.add(id);
  }

  @override
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) async => const <TimeBlock>[];
}

Future<_FakeRepo> _open(
  WidgetTester tester, {
  TimeBlock? existing,
  bool readOnly = false,
  _FakeRepo? repo,
}) async {
  final _FakeRepo r = repo ?? _FakeRepo();
  await tester.pumpApp(
    Builder(
      builder: (BuildContext context) => TextButton(
        key: const Key('open'),
        onPressed: () => showTimeBlockSheet(
          context,
          masterId: 'm1',
          existing: existing,
          readOnly: readOnly,
        ),
        child: const Text('open'),
      ),
    ),
    overrides: <Object>[
      timeBlockRepositoryProvider.overrideWithValue(r),
      clockProvider.overrideWithValue(() => _now),
    ],
  );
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
}
