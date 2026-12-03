// Phase 15.5 / M585 rev. 2 (SCH-57) — Widget tests for [ApplyScheduleSheet]
// («Період дії графіка»).
//
// LOCKED CONTRACT under test: tapping «Застосувати» only STAGES the window — it
// pops the chosen `StagedScheduleWindow` for every template (existing and first
// create) and makes NO repository / network call. Writing the range (and its
// error copy) lives in the editor's Save (`weekly_template_editor_screen_test`).
// Also pinned: the unclamped first-create range, the no-range disabled CTA.
//
// Isolation: a fresh `ProviderScope` per `testWidgets` over a mocktail
// [ScheduleRepository] mock. Finders use `Key`s, not Ukrainian `find.text`
// (M2); waits use `pumpAndSettle` (M6). `today` is injected so the presets/cap
// are deterministic (no wall-clock).

import 'dart:convert';
import 'dart:typed_data';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository_provider.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/staged_schedule_window.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/apply_schedule_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

import '../../../helpers/dim_probe.dart';

class _MockScheduleRepository extends Mock implements ScheduleRepository {}

/// Records every request that reaches the wire and answers a minimal weekly
/// template envelope — proves WHICH endpoints a flow touches (M563).
final class _RecordingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  static const Map<String, Object?> _row = <String, Object?>{
    'id': 's1',
    'validFrom': '2024-05-22',
    'days': <Object?>[],
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final bool list = options.method == 'GET';
    return ResponseBody.fromString(
      jsonEncode(<String, Object?>{
        'success': true,
        'data': list ? <Object?>[_row] : _row,
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Phase 311 — settled INDEPENDENT_MASTER session so `scheduleEditableProvider`
/// resolves `true`. This whole file exercises the EDITABLE path (the sheet
/// itself is an edit surface); without this override the new self-check
/// would resolve `false` (no Authenticated session) and hide every control
/// this suite asserts on. Mirrors `day_hours_sheet_test.dart`'s identical stub.
class _StubAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'master-1',
      email: 'master1@beautica.ua',
      role: UserRole.independentMaster,
      firstName: 'Оля',
      lastName: 'Коваль',
    ),
    accessToken: 'token-1',
  );
}

/// Fixed "today" so the presets, day-count, and far-future cap are stable.
final DateTime _today = DateTime(2024, 5, 22);

WeeklySchedule _baseSchedule({String? id = 's1', DateTime? validFrom}) =>
    WeeklySchedule(
      id: id,
      validFrom: validFrom ?? _today,
      validTo: null,
      days: <TemplateDay>[
        for (var dow = 1; dow <= 7; dow++)
          TemplateDay(
            dayOfWeek: dow,
            label: 'd$dow',
            intervals: const <WorkInterval>[],
          ),
      ],
    );

void main() {
  setUpAll(() {
    registerFallbackValue(_baseSchedule());
    registerFallbackValue(ScheduleOverride.dayOff(start: _today, end: _today));
  });

  late _MockScheduleRepository repo;

  setUp(() {
    repo = _MockScheduleRepository();
    // Default: the initial template list load succeeds.
    when(
      () => repo.listWeeklySchedules(),
    ).thenAnswer((_) async => <WeeklySchedule>[_baseSchedule()]);
  });

  /// Pumps a host screen whose button opens the apply sheet, inside a router so
  /// `context.pop(true)` (the sheet's success close) has somewhere to go.
  Future<GoRouter> pumpHost(
    WidgetTester tester, {
    List<Object> extraOverrides = const <Object>[],
    DateTime? today,
    WeeklySchedule? baseSchedule,
    ScheduleRepository? repository,
    void Function(Object?)? onResult,
  }) async {
    final DateTime sheetToday = today ?? _today;
    final router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('open-apply-sheet'),
                onPressed: () async {
                  final Object? r = await showApplyScheduleSheet(
                    context,
                    baseSchedule:
                        baseSchedule ?? _baseSchedule(validFrom: sheetToday),
                    today: sheetToday,
                  );
                  onResult?.call(r);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: beauticaProviderRetry,
        overrides: <Object>[
          scheduleRepositoryProvider.overrideWith(
            (ref, scope) => repository ?? repo,
          ),
          authProvider.overrideWith(_StubAuthNotifier.new),
          ...extraOverrides,
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('open-apply-sheet')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'existing template: preset + Застосувати pops the StagedScheduleWindow '
    'and makes NO repository call (stage only, SCH-57)',
    (tester) async {
      Object? result;
      await pumpHost(tester, onResult: (Object? r) => result = r);
      await openSheet(tester);

      // «Весь поточний місяць» (today 2024-05-22 → 22..31 May).
      await tester.tap(find.byKey(const Key('preset-this-month')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-apply-schedule')));
      await tester.pumpAndSettle();

      expect(
        result,
        StagedScheduleWindow(
          start: DateTime(2024, 5, 22),
          end: DateTime(2024, 5, 31),
        ),
      );
      // Sheet dismissed — its CTA is gone, host button is back.
      expect(find.byKey(const Key('btn-apply-schedule')), findsNothing);
      expect(find.byKey(const Key('open-apply-sheet')), findsOneWidget);
      verifyNever(
        () => repo.upsertWeeklySchedule(
          any(),
          scheduleId: any(named: 'scheduleId'),
        ),
      );
      verifyNever(() => repo.putOverride(any()));
      verifyNever(() => repo.deleteWeeklySchedule(any()));
    },
  );

  testWidgets('M563: applying a template window sends NO request at all — '
      'never /extra-hours* nor the weekly-schedules write (guard)', (
    tester,
  ) async {
    final _RecordingAdapter adapter = _RecordingAdapter();
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://fake.test'))
      ..httpClientAdapter = adapter;
    final HttpScheduleRepository real = HttpScheduleRepository(
      masterApi: MasterControllerApi(dio, standardSerializers),
      extraHoursApi: MasterExtraHoursControllerApi(dio, standardSerializers),
      masterId: 'master-1',
    );
    Object? result;
    await pumpHost(
      tester,
      repository: real,
      onResult: (Object? r) => result = r,
    );
    await openSheet(tester);
    await tester.tap(find.byKey(const Key('preset-this-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-apply-schedule')));
    await tester.pumpAndSettle();

    expect(
      result,
      isA<StagedScheduleWindow>(),
      reason: 'the apply really ran (else the no-request assert is vacuous)',
    );
    expect(
      adapter.requests.where((RequestOptions r) => r.method != 'GET'),
      isEmpty,
      reason: 'the sheet never writes; Save in the editor does',
    );
    expect(
      adapter.requests.where(
        (RequestOptions r) => r.path.contains('extra-hours'),
      ),
      isEmpty,
      reason: 'template apply must never call the extras endpoints',
    );
  });

  testWidgets('with no range selected the CTA is inert (IgnorePointer) AND '
      'shows the range placeholder — no dead-button trap', (tester) async {
    // A schedule whose seed window collapses to null → sheet opens with no
    // pre-selected range.
    final router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('open-apply-sheet'),
                onPressed: () => showApplyScheduleSheet(
                  context,
                  // validTo before validFrom → _seedRangeFromSchedule returns
                  // null, so the sheet opens with no range.
                  baseSchedule: _baseSchedule(id: 's1').copyWith(
                    validFrom: DateTime(2024, 5, 22),
                    validTo: DateTime(2024, 5, 21),
                  ),
                  today: _today,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: beauticaProviderRetry,
        overrides: <Object>[
          scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
          authProvider.overrideWith(_StubAuthNotifier.new),
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-apply-sheet')));
    await tester.pumpAndSettle();

    // The CTA exists but is wrapped in an inert IgnorePointer (disabled), AND a
    // visible placeholder explains the period must be chosen — never a silently
    // dead button.
    final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
    expect(find.byKey(const Key('btn-apply-schedule')), findsOneWidget);
    expect(find.text(l10n.applyScheduleRangePlaceholder), findsOneWidget);

    // The CLOSEST IgnorePointer ancestor (the CTA gate) is inert.
    final ignorePointer = tester
        .widgetList<IgnorePointer>(
          find.ancestor(
            of: find.byKey(const Key('btn-apply-schedule')),
            matching: find.byType(IgnorePointer),
          ),
        )
        .first;
    expect(ignorePointer.ignoring, isTrue);

    // Tapping the inert CTA does nothing: no upsert fires.
    await tester.tap(
      find.byKey(const Key('btn-apply-schedule')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    verifyNever(
      () => repo.upsertWeeklySchedule(
        any(),
        scheduleId: any(named: 'scheduleId'),
      ),
    );
  });

  // Phase 301 — with no range the apply CTA renders `Opacity(0.55)`. CI goldens
  // discard layer opacity (Phase 299), so the dim is probed through the real
  // compositor. The CTA paints the same face in both states, so the target is
  // the button's own rect cropped from the route's `RepaintBoundary` (the sheet
  // paints a `base` ground inside it). The sheet is bottom-anchored and nothing
  // sits under the CTA, so the extra day-count row the chosen range adds shifts
  // only the content ABOVE it — the CTA rect is identical (the probe fails
  // loudly if that ever stops being true).
  testWidgets('the apply CTA without a range composites to 0.55 of the enabled '
      'one', (tester) async {
    // validTo before validFrom -> the seed collapses to null: no range.
    final WeeklySchedule rangeless = _baseSchedule().copyWith(
      validFrom: DateTime(2024, 5, 22),
      validTo: DateTime(2024, 5, 21),
    );
    Future<void> pumpSheet() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpHost(tester, baseSchedule: rangeless);
      await openSheet(tester);
    }

    await expectRegionDimRatio(
      tester: tester,
      target: find.byKey(const Key('btn-apply-schedule')),
      pumpFull: () async {
        await pumpSheet();
        await tester.tap(find.byKey(const Key('preset-this-month')));
        await tester.pumpAndSettle();
      },
      pumpDimmed: pumpSheet,
      ground: BrandColors.base,
      expected: 0.55,
    );
  });

  // ── M6 — both modes return the chosen range UNCLAMPED (clamp lives in the
  //         editor's submit, not here — guards against a future double-clamp) ──
  //
  // The stale-`validFrom` fix moved the validFrom→today re-anchor/clamp to the
  // WEEKLY EDITOR's submit (`_save` / `_buildSchedule`). On a FIRST-CREATE the
  // Apply-schedule sheet must therefore STAGE the picked window verbatim — it
  // pops the chosen `StagedScheduleWindow` to the editor WITHOUT pulling `validFrom`
  // forward to today. If a well-meaning change re-introduced the editor's clamp
  // HERE too, a window picked to start in the future would come back clamped to
  // today (a double-clamp) and this test would fail: it pins the start returned
  // is exactly the picked future start, never `today`.
  for (final String? templateId in <String?>[null, 's1']) {
    testWidgets(
      'id=$templateId (${templateId == null ? 'first-create' : 'existing'}): '
      'applying a custom FUTURE window pops the chosen StagedScheduleWindow UNCLAMPED '
      '— start is the picked day, not today',
      (tester) async {
        StagedScheduleWindow? popped;
        bool resolved = false;
        final router = GoRouter(
          initialLocation: '/',
          routes: <RouteBase>[
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const Key('open-apply-sheet'),
                    onPressed: () async {
                      // Both modes: the sheet returns the chosen window as a
                      // draft rather than persisting it.
                      final Object? r = await showApplyScheduleSheet(
                        context,
                        baseSchedule: _baseSchedule(id: templateId),
                        today: _today,
                      );
                      resolved = true;
                      popped = r is StagedScheduleWindow ? r : null;
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: <Object>[
              scheduleRepositoryProvider.overrideWith((ref, scope) => repo),
              authProvider.overrideWith(_StubAuthNotifier.new),
            ].cast(),
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('open-apply-sheet')));
        await tester.pumpAndSettle();

        // Pick a custom FUTURE window 24→28 May 2024 (both after today 22 May, in
        // the first rendered month → no scrolling).
        await tester.tap(find.byKey(const Key('apply-schedule-date-well')));
        await tester.pumpAndSettle();
        await tester.tap(_dayCell(24).first);
        await tester.pumpAndSettle();
        await tester.tap(_dayCell(28).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn-range-picker-save')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn-apply-schedule')));
        await tester.pumpAndSettle();

        // The sheet popped the staged window …
        expect(resolved, isTrue);
        expect(popped, isNotNull);
        // … with the start UNCLAMPED — the picked future day (24 May), NOT today
        // (22 May). A double-clamp here would pull it back to today.
        expect(
          popped!.start,
          DateTime(2024, 5, 24),
          reason:
              'the sheet must return the picked start verbatim — the '
              'validFrom→today clamp lives in the editor submit, not here',
        );
        expect(popped!.end, DateTime(2024, 5, 28));
        expect(popped!.isOpenEnded, isFalse);

        // Staging never persists from the sheet.
        verifyNever(
          () => repo.upsertWeeklySchedule(
            any(),
            scheduleId: any(named: 'scheduleId'),
          ),
        );
      },
    );
  }

  // 2026-09-24 — the day-count readout used `DateTimeRange.duration.inDays`,
  // one LOW for any window crossing the Kyiv spring forward (23 h day).
  testWidgets('the day-count readout for «Наступні 3 місяці» from 2026-03-20 '
      '(across the spring forward) reads 93 days, not 92', (tester) async {
    await pumpHost(tester, today: DateTime(2026, 3, 20));
    await openSheet(tester);

    await tester.tap(find.byKey(const Key('preset-next-3-months')));
    await tester.pumpAndSettle();

    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('preset-next-3-months'))),
    );
    // 2026-03-20 .. 2026-06-20 inclusive = 12 + 30 + 31 + 20 = 93.
    expect(find.text(l10n.applyScheduleDayCount(93)), findsOneWidget);
    expect(find.text(l10n.applyScheduleDayCount(92)), findsNothing);
  });
  // ── M585 rev. 3 (SCH-65) — «Постійно» + the end-date warning ──────────────
  final Finder openEndedChip = find.byKey(const Key('preset-open-ended'));
  final Finder endWarning = find.byKey(const Key('apply-schedule-end-warning'));
  final Finder dayCount = find.byIcon(Icons.event_available_rounded);

  bool chipSelected(WidgetTester tester, Key key) =>
      tester
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byKey(key),
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .selected ??
      false;

  Text wellText(WidgetTester tester) => tester.widget<Text>(
    find.descendant(
      of: find.byKey(const Key('apply-schedule-date-well')),
      matching: find.byType(Text),
    ),
  );

  testWidgets('open-ended base: «Постійно» is selected, readout reads '
      '«З {from}, постійно», no day count, no end warning', (tester) async {
    await pumpHost(tester);
    await openSheet(tester);
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('btn-apply-schedule'))),
    );

    expect(chipSelected(tester, const Key('preset-open-ended')), isTrue);
    expect(chipSelected(tester, const Key('preset-whole-year')), isFalse);
    expect(
      wellText(tester).data,
      l10n.applySchedulePeriodOpenEnded(formatDay(_today)),
    );
    expect(dayCount, findsNothing);
    expect(endWarning, findsNothing);
  });

  testWidgets('first create (validTo null, id null): «Постійно» is '
      'pre-selected (D5)', (tester) async {
    await pumpHost(tester, baseSchedule: _baseSchedule(id: null));
    await openSheet(tester);

    expect(chipSelected(tester, const Key('preset-open-ended')), isTrue);
    expect(endWarning, findsNothing);
  });

  testWidgets('bounded base: «Постійно» is not selected and the warning shows '
      'the saved end as dd.MM.yyyy', (tester) async {
    await pumpHost(
      tester,
      baseSchedule: _baseSchedule().copyWith(validTo: DateTime(2024, 8, 31)),
    );
    await openSheet(tester);
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('btn-apply-schedule'))),
    );

    expect(chipSelected(tester, const Key('preset-open-ended')), isFalse);
    expect(endWarning, findsOneWidget);
    expect(
      tester.widget<Text>(endWarning).data,
      l10n.applyScheduleEndWarning('31.08.2024'),
    );
    expect(dayCount, findsOneWidget);
  });

  testWidgets('preset → «Постійно»: warning + day count hidden; Застосувати '
      'pops (start, end: null) and writes nothing', (tester) async {
    Object? result;
    await pumpHost(tester, onResult: (Object? r) => result = r);
    await openSheet(tester);

    await tester.tap(find.byKey(const Key('preset-this-month')));
    await tester.pumpAndSettle();
    expect(endWarning, findsOneWidget);
    await tester.tap(openEndedChip);
    await tester.pumpAndSettle();

    expect(endWarning, findsNothing);
    expect(dayCount, findsNothing);
    expect(chipSelected(tester, const Key('preset-open-ended')), isTrue);

    await tester.tap(find.byKey(const Key('btn-apply-schedule')));
    await tester.pumpAndSettle();

    expect(result, StagedScheduleWindow(start: DateTime(2024, 5, 22)));
    verifyNever(
      () => repo.upsertWeeklySchedule(
        any(),
        scheduleId: any(named: 'scheduleId'),
      ),
    );
    verifyNever(() => repo.putOverride(any()));
    verifyNever(() => repo.deleteWeeklySchedule(any()));
  });

  testWidgets('«Постійно» → preset: the warning shows the preset end; a future '
      'validFrom is kept by «Постійно»', (tester) async {
    Object? result;
    await pumpHost(
      tester,
      baseSchedule: _baseSchedule(validFrom: DateTime(2024, 6, 3)),
      onResult: (Object? r) => result = r,
    );
    await openSheet(tester);
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('btn-apply-schedule'))),
    );

    // Seeded open-ended from the future start.
    expect(
      wellText(tester).data,
      l10n.applySchedulePeriodOpenEnded(formatDay(DateTime(2024, 6, 3))),
    );
    await tester.tap(find.byKey(const Key('preset-this-month')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(endWarning).data,
      l10n.applyScheduleEndWarning('31.05.2024'),
    );

    // Back to «Постійно»: the start shown (22 May, from the preset) is kept.
    await tester.tap(openEndedChip);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-apply-schedule')));
    await tester.pumpAndSettle();
    expect(result, StagedScheduleWindow(start: DateTime(2024, 5, 22)));
  });

  testWidgets('future validFrom base: Застосувати with the seeded «Постійно» '
      'pops that start with no end', (tester) async {
    Object? result;
    await pumpHost(
      tester,
      baseSchedule: _baseSchedule(validFrom: DateTime(2024, 6, 3)),
      onResult: (Object? r) => result = r,
    );
    await openSheet(tester);
    await tester.tap(find.byKey(const Key('btn-apply-schedule')));
    await tester.pumpAndSettle();

    expect(result, StagedScheduleWindow(start: DateTime(2024, 6, 3)));
  });

  testWidgets('custom picker opened from an open-ended stage has no initial '
      'range (the empty hint shows)', (tester) async {
    await pumpHost(tester);
    await openSheet(tester);

    await tester.tap(find.byKey(const Key('apply-schedule-date-well')));
    await tester.pumpAndSettle();

    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('btn-range-picker-save'))),
    );
    expect(find.text(l10n.rangePickerEmptyHint), findsOneWidget);
  });
}

/// A tappable day cell in the [PeriodRangePicker] for the given [day] number.
/// Day cells are `GestureDetector`s wrapped in a button [Semantics] whose
/// `label` is the day-of-month string; matched by that label (M2 — keyed on the
/// int, not on a localised string).
Finder _dayCell(int day) => find.byWidgetPredicate(
  (Widget w) =>
      w is Semantics &&
      (w.properties.button ?? false) &&
      w.properties.label == '$day',
);
