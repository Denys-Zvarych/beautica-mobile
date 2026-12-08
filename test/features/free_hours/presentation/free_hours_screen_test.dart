// Phase 608 — the «Вільні години» page: seed, chips, «Інший день», «×» on a
// time, «Повернути всі», and the share (caption + clipboard + A7 freshness).

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/share/share_service.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_day.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_source.dart';
import 'package:beautica_mobile/features/free_hours/presentation/free_hours_screen.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_day_chip.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_day_picker_sheet.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_post_card.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart'
    show
        CircularProgressIndicator,
        FittedBox,
        Key,
        Rect,
        Scrollable,
        Size,
        Text;
import 'package:flutter/widgets.dart'
    show
        ImageCache,
        ImageConfiguration,
        ImageStreamListener,
        PaintingBinding,
        SizedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import '../../../../integration_test/support/fake_share_service.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/velvet_snack_matchers.dart';
import '../support/free_hours_fakes.dart';

class _MockClipboard extends Mock implements ClipboardService {}

/// A share service whose sheet reports [ShareOutcome.failed] once [fail].
class _FailingShare extends FakeShareService {
  bool fail = false;
  bool called = false;

  @override
  Future<ShareOutcome> shareFiles(
    List<XFile> files, {
    String? text,
    String? subject,
  }) async {
    called = true;
    if (fail) return ShareOutcome.failed;
    return super.shareFiles(files, text: text, subject: subject);
  }
}

final DateTime _today = DateTime(2026, 12, 5);
final DateTime _tomorrow = DateTime(2026, 12, 6);
final DateTime _d8 = DateTime(2026, 12, 8);

FreeHoursCalendar _calendar({
  FreeHoursDayBlock today = FreeHoursDayBlock.none,
  FreeHoursDayBlock tomorrow = FreeHoursDayBlock.none,
}) => FreeHoursCalendar(
  today: _today,
  days: <DateTime, FreeHoursDayInfo>{
    for (int i = 0; i < kFreeHoursWindowDays; i++)
      DateTime(2026, 12, 5 + i): FreeHoursDayInfo(
        block: i == 0
            ? today
            : i == 1
            ? tomorrow
            : FreeHoursDayBlock.none,
      ),
  },
);

/// What the «Інший день» sheet reads (per month): every day from today on is
/// selectable, no booking digits.
List<Object> _monthOverrides({
  void Function()? onCountsRead,
  List<ScheduleScope?>? seenScopes,
}) => <Object>[
  ownScheduleScopeProvider.overrideWithValue(
    const ScheduleScope.own(masterId: 'm1'),
  ),
  freeHoursMonthProvider.overrideWith((
    Ref ref,
    (DateTime, {ScheduleScope? scope}) key,
  ) async {
    final DateTime month = key.$1;
    seenScopes?.add(key.scope);
    return <DateTime, FreeHoursDayInfo>{
      for (int n = 1; n <= DateTime(month.year, month.month + 1, 0).day; n++)
        DateTime(month.year, month.month, n): FreeHoursDayInfo(
          block: DateTime(month.year, month.month, n).isBefore(_today)
              ? FreeHoursDayBlock.past
              : FreeHoursDayBlock.none,
        ),
    };
  }),
  freeHoursMonthBookingCountsProvider.overrideWith((Ref ref, _) async {
    onCountsRead?.call();
    return const <DateTime, int>{};
  }),
];

void main() {
  late FakeFreeHoursRepository repo;
  late _FailingShare failing;
  late FakeShareService share;
  late _MockClipboard clipboard;
  late Directory scratch;
  late int countsReads;

  setUp(() {
    repo = FakeFreeHoursRepository(
      dayTimes: <DateTime, List<String>>{
        _today: <String>['16:00', '17:00'],
        _tomorrow: <String>['10:00', '10:30', '11:00'],
        _d8: <String>['12:00'],
        DateTime(2026, 12, 9): <String>['12:00'],
      },
    );
    failing = _FailingShare();
    share = failing;
    clipboard = _MockClipboard();
    countsReads = 0;
    scratch = Directory.systemTemp.createTempSync('free_hours_test');
    addTearDown(() => scratch.deleteSync(recursive: true));
    when(() => clipboard.copyText(any())).thenAnswer((_) async => true);
  });

  Future<void> pump(
    WidgetTester tester, {
    FreeHoursCalendar? calendar,
    double? height,
  }) async {
    await tester.pumpApp(
      const FreeHoursScreen(),
      width: 360,
      height: height,
      overrides: <Object>[
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 8)),
        freeHoursRepositoryProvider.overrideWithValue(repo),
        freeHoursSourceProvider.overrideWith(
          (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
        ),
        freeHoursCalendarProvider.overrideWith(
          (Ref ref, ScheduleScope? _) async => calendar ?? _calendar(),
        ),
        ..._monthOverrides(onCountsRead: () => countsReads++),
        freeHoursTempDirProvider.overrideWithValue(() async => scratch),
        clipboardServiceProvider.overrideWithValue(clipboard),
        shareServiceProvider.overrideWithValue(share),
      ],
    );
    await tester.pumpAndSettle();
  }

  AppLocalizations l10n(WidgetTester t) =>
      AppLocalizations.of(t.element(find.byType(FreeHoursScreen)));

  testWidgets('explainer + card; today seeded as the first selectable day', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(FreeHoursKeys.explainer), findsOneWidget);
    expect(find.byKey(FreeHoursKeys.card), findsOneWidget);
    expect(find.byKey(FreeHoursKeys.otherDay), findsOneWidget);
    expect(find.byKey(freeHoursRemoveTimeKey(_today, '16:00')), findsOneWidget);
  });

  testWidgets('9:16 card fits a 360×800 phone with explainer, chips and the '
      'share button — no overflow', (tester) async {
    await pump(tester, height: 800);
    expect(tester.takeException(), isNull);
    final Size card = tester.getSize(
      find
          .descendant(
            of: find.byKey(FreeHoursKeys.card),
            matching: find.byType(FittedBox),
          )
          .first,
    );
    expect(card.width / card.height, closeTo(9 / 16, 0.01));
    final Rect share = tester.getRect(find.byKey(FreeHoursKeys.share));
    expect(share.bottom, lessThanOrEqualTo(800));
    expect(
      tester.getRect(find.byKey(FreeHoursKeys.card)).bottom,
      lessThanOrEqualTo(share.top),
    );
  });

  testWidgets('CTA is disabled while no day is picked (nothing selectable)', (
    tester,
  ) async {
    await pump(
      tester,
      calendar: FreeHoursCalendar(
        today: _today,
        days: <DateTime, FreeHoursDayInfo>{
          for (int i = 0; i < kFreeHoursWindowDays; i++)
            DateTime(2026, 12, 5 + i): const FreeHoursDayInfo(
              block: FreeHoursDayBlock.full,
            ),
        },
      ),
    );
    await tester.tap(find.byKey(FreeHoursKeys.share));
    await tester.pump();
    expect(share.sharedFiles, isEmpty);
    verifyNever(() => clipboard.copyText(any()));
  });

  testWidgets('× on a time removes it and shows «Повернути всі»; the link '
      'puts it back', (tester) async {
    await pump(tester);
    expect(find.byKey(FreeHoursKeys.restoreAll), findsNothing);

    await tester.tap(find.byKey(freeHoursRemoveTimeKey(_today, '16:00')));
    await tester.pumpAndSettle();
    expect(find.byKey(freeHoursRemoveTimeKey(_today, '16:00')), findsNothing);
    expect(find.byKey(FreeHoursKeys.restoreAll), findsOneWidget);

    await tester.tap(find.byKey(FreeHoursKeys.restoreAll));
    await tester.pumpAndSettle();
    expect(find.byKey(freeHoursRemoveTimeKey(_today, '16:00')), findsOneWidget);
    expect(find.byKey(FreeHoursKeys.restoreAll), findsNothing);
  });

  testWidgets('chip toggles a day; a blocked chip shows its reason', (
    tester,
  ) async {
    await pump(tester, calendar: _calendar(today: FreeHoursDayBlock.ended));
    expect(find.text(l10n(tester).freeHoursDayEnded), findsOneWidget);

    // Today ended → the seed picked tomorrow (the first selectable day).
    expect(
      find.byKey(freeHoursRemoveTimeKey(_tomorrow, '10:00')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(FreeHoursKeys.chipTomorrow));
    await tester.pumpAndSettle();
    expect(
      find.byKey(freeHoursRemoveTimeKey(_tomorrow, '10:00')),
      findsNothing,
    );
    await tester.tap(find.byKey(FreeHoursKeys.chipTomorrow));
    await tester.pumpAndSettle();
    expect(
      find.byKey(freeHoursRemoveTimeKey(_tomorrow, '10:00')),
      findsOneWidget,
    );
  });

  testWidgets('booking counts are read lazily — only when the day sheet '
      'opens (its shown month + the prefetched next)', (tester) async {
    await pump(tester);
    expect(countsReads, 0);
    await tester.tap(find.byKey(FreeHoursKeys.otherDay));
    await tester.pumpAndSettle();
    expect(countsReads, 2);
  });

  testWidgets('«Інший день» stays pinned and opens the calendar sheet', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(FreeHoursKeys.otherDay));
    await tester.pumpAndSettle();
    expect(find.text(l10n(tester).freeHoursSheetTitle), findsOneWidget);
  });

  Future<void> pickInSheet(WidgetTester tester, int day) async {
    await tester.tap(find.byKey(FreeHoursKeys.otherDay));
    await tester.pumpAndSettle();
    await tester.tapCalendarDay(day);
    await tester.pump();
    await tester.tap(find.byKey(kFreeHoursSheetDoneKey));
    await tester.pumpAndSettle();
  }

  for (final double w in <double>[320, 360]) {
    testWidgets('GST-D15: the day row is exactly three equal buttons, fully '
        'on-screen, no scrolling ($w dp)', (tester) async {
      await tester.pumpApp(
        const FreeHoursScreen(),
        width: w,
        overrides: <Object>[
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 8)),
          freeHoursRepositoryProvider.overrideWithValue(repo),
          freeHoursSourceProvider.overrideWith(
            (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
          ),
          freeHoursCalendarProvider.overrideWith(
            (Ref ref, ScheduleScope? _) async => _calendar(),
          ),
          ..._monthOverrides(),
          freeHoursTempDirProvider.overrideWithValue(() async => scratch),
          clipboardServiceProvider.overrideWithValue(clipboard),
          shareServiceProvider.overrideWithValue(share),
        ],
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(FreeHoursKeys.chipRow),
          matching: find.byType(FreeHoursDayChip),
        ),
        findsNWidgets(3),
      );
      expect(
        find.descendant(
          of: find.byKey(FreeHoursKeys.chipRow),
          matching: find.byType(Scrollable),
        ),
        findsNothing,
      );
      final List<Rect> r = <Rect>[
        tester.getRect(find.byKey(FreeHoursKeys.chipToday)),
        tester.getRect(find.byKey(FreeHoursKeys.chipTomorrow)),
        tester.getRect(find.byKey(FreeHoursKeys.otherDay)),
      ];
      expect(r[1].width, moreOrLessEquals(r[0].width));
      expect(r[2].width, moreOrLessEquals(r[0].width));
      for (int i = 0; i < 3; i++) {
        expect(r[i].left, greaterThanOrEqualTo(0));
        expect(r[i].right, lessThanOrEqualTo(w));
        if (i > 0) {
          expect(r[i].left, greaterThanOrEqualTo(r[i - 1].right));
        }
      }
    });
  }

  testWidgets('GST-D15: «Інший день» is selected once an extra day is picked '
      'in the sheet; the card shows it; unticking removes it', (tester) async {
    // The sheet closes through go_router (`context.pop`), so route the page.
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpRoutedApp(
      GoRouter(
        routes: <RouteBase>[
          GoRoute(path: '/', builder: (_, _) => const FreeHoursScreen()),
        ],
      ),
      overrides: <Object>[
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 8)),
        freeHoursRepositoryProvider.overrideWithValue(repo),
        freeHoursSourceProvider.overrideWith(
          (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
        ),
        freeHoursCalendarProvider.overrideWith(
          (Ref ref, ScheduleScope? _) async => _calendar(),
        ),
        ..._monthOverrides(),
        freeHoursTempDirProvider.overrideWithValue(() async => scratch),
      ],
    );
    await tester.pumpAndSettle();
    bool selected() => tester
        .widget<FreeHoursDayChip>(find.byKey(FreeHoursKeys.otherDay))
        .selected;
    expect(selected(), isFalse);

    await pickInSheet(tester, 8);
    expect(selected(), isTrue);
    expect(find.byKey(freeHoursRemoveTimeKey(_d8, '12:00')), findsOneWidget);

    await pickInSheet(tester, 8); // untick
    expect(selected(), isFalse);
    expect(find.byKey(freeHoursRemoveTimeKey(_d8, '12:00')), findsNothing);
  });

  testWidgets('a newly picked day keeps the previous card while its times '
      'load (no spinner swap)', (tester) async {
    await pump(tester);
    final Completer<void> gate = Completer<void>();
    repo.timesGate = gate.future;
    await tester.tap(find.byKey(FreeHoursKeys.chipTomorrow));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(freeHoursRemoveTimeKey(_today, '16:00')), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(
      find.byKey(freeHoursRemoveTimeKey(_tomorrow, '10:00')),
      findsOneWidget,
    );
  });

  testWidgets('a re-picked day reuses its kept times (no second read)', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(FreeHoursKeys.chipTomorrow));
    await tester.pumpAndSettle();
    final int reads = repo.timesCalls.where((d) => d == _tomorrow).length;
    await tester.tap(find.byKey(FreeHoursKeys.chipTomorrow)); // off
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(FreeHoursKeys.chipTomorrow)); // on again
    await tester.pumpAndSettle();
    expect(repo.timesCalls.where((d) => d == _tomorrow).length, reads);
  });

  group('error states', () {
    testWidgets('calendar load failure → message + retry; retry reloads the '
        'page', (tester) async {
      bool failing = true;
      await tester.pumpApp(
        const FreeHoursScreen(),
        width: 360,
        overrides: <Object>[
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 8)),
          freeHoursRepositoryProvider.overrideWithValue(repo),
          freeHoursSourceProvider.overrideWith(
            (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
          ),
          freeHoursCalendarProvider.overrideWith((
            Ref ref,
            ScheduleScope? _,
          ) async {
            if (failing) throw const NetworkFailure();
            return _calendar();
          }),
          ..._monthOverrides(),
          freeHoursTempDirProvider.overrideWithValue(() async => scratch),
          clipboardServiceProvider.overrideWithValue(clipboard),
          shareServiceProvider.overrideWithValue(share),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n(tester).freeHoursLoadError), findsOneWidget);
      expect(find.byKey(FreeHoursKeys.card), findsNothing);
      expect(
        tester
            .widget<NeumorphicButton>(find.byKey(FreeHoursKeys.share))
            .onPressedAsync,
        isNull,
        reason: 'nothing to share while the page failed to load',
      );

      failing = false;
      await tester.tap(find.byKey(const Key('error_state_retry_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(FreeHoursKeys.card), findsOneWidget);
      expect(
        find.byKey(freeHoursRemoveTimeKey(_today, '16:00')),
        findsOneWidget,
      );
    });

    testWidgets('a day whose times fail to load → card error + retry', (
      tester,
    ) async {
      repo.failWith = const NetworkFailure();
      await pump(tester);
      expect(find.text(l10n(tester).freeHoursLoadError), findsOneWidget);
      expect(find.byKey(FreeHoursKeys.card), findsNothing);

      repo.failWith = null;
      await tester.tap(find.byKey(const Key('error_state_retry_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(freeHoursRemoveTimeKey(_today, '16:00')),
        findsOneWidget,
      );
    });
  });

  group('share', () {
    // The export renders off screen (real async) — drive it with runAsync.
    Future<void> tapShare(WidgetTester tester) async {
      await tester.tap(find.byKey(FreeHoursKeys.share));
      for (int i = 0; i < 100 && share.sharedFiles.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        // fixed-wait-ok: the off-screen PNG render is real async (runAsync); one frame step per poll
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('the full-size backdrop is evicted from the image cache after '
        'the share, and a never-shared page leaves none behind', (
      tester,
    ) async {
      final ImageCache cache = PaintingBinding.instance.imageCache;
      final Object key = (await tester.runAsync(
        () => kFreeHoursBackground.obtainKey(ImageConfiguration.empty),
      ))!;
      await pump(tester);
      await tapShare(tester);
      expect(share.sharedFiles, hasLength(1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(cache.containsKey(key), isFalse, reason: 'evicted after share');

      // Re-warm, then leave the page: dispose evicts it too.
      await tester.runAsync<void>(() async {
        kFreeHoursBackground
            .resolve(ImageConfiguration.empty)
            .addListener(ImageStreamListener((_, _) {}));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      expect(cache.containsKey(key), isTrue, reason: 'warmed (non-vacuous)');
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(cache.containsKey(key), isFalse, reason: 'evicted on dispose');
    });

    testWidgets('one picture + the caption with /book/{slug}?s=s; caption '
        'copied first', (tester) async {
      await pump(tester);
      await tapShare(tester);

      expect(share.sharedFiles, hasLength(1));
      final SharedFiles sent = share.sharedFiles.single;
      expect(sent.files, hasLength(1));
      expect(sent.files.single.mimeType, 'image/png');
      // One fixed file in <tmp>/free_hours — not share_plus's uuid folder.
      expect(
        sent.files.single.path,
        '${scratch.path}/free_hours/$kFreeHoursExportFileName',
      );
      final List<int>? bytes = await tester.runAsync(
        () => sent.files.single.readAsBytes(),
      );
      expect(bytes!.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
      // The Story picture: 1080×1920 (IHDR width, height).
      final ByteData ihdr = ByteData.sublistView(
        Uint8List.fromList(bytes),
        16,
        24,
      );
      expect(ihdr.getUint32(0), 1080, reason: 'PNG width');
      expect(ihdr.getUint32(4), 1920, reason: 'PNG height');
      expect(
        sent.text,
        contains('https://beautica.app/book/olena-koval-x7k2?s=s'),
      );
      expect(sent.text, contains('5 грудня'));
      final String copied =
          verify(() => clipboard.copyText(captureAny())).captured.single
              as String;
      expect(copied, sent.text);
      await pumpPastVelvetSnack(tester);

      // A second share overwrites the same file: still exactly one file in
      // the folder, no uuid folders left in the temp dir.
      share.sharedFiles.clear();
      await tapShare(tester);
      expect(share.sharedFiles, hasLength(1));
      expect(Directory('${scratch.path}/free_hours').listSync().length, 1);
      expect(scratch.listSync().length, 1);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('A7: a shown time vanished → nothing shared, snack shown', (
      tester,
    ) async {
      await pump(tester);
      repo.dayTimes[_today] = <String>['16:00']; // 17:00 got booked
      await tester.tap(find.byKey(FreeHoursKeys.share));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await pumpVelvetSnackIn(tester);

      expectVelvetSnack(l10n(tester).freeHoursChanged);
      expect(share.sharedFiles, isEmpty);
      verifyNever(() => clipboard.copyText(any()));
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('A7: the card shows the refreshed times and the NEXT tap '
        'shares them (GST-93)', (tester) async {
      await pump(tester);
      repo.dayTimes[_today] = <String>['16:00']; // 17:00 got booked
      await tester.tap(find.byKey(FreeHoursKeys.share));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await pumpVelvetSnackIn(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(freeHoursRemoveTimeKey(_today, '17:00')), findsNothing);
      expect(
        find.byKey(freeHoursRemoveTimeKey(_today, '16:00')),
        findsOneWidget,
      );
      expect(share.sharedFiles, isEmpty);
      await pumpPastVelvetSnack(tester);

      await tapShare(tester);
      expect(share.sharedFiles, hasLength(1));
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('A7: a day left with no time is dropped from the card; the '
        'other day stays; nothing shared', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(FreeHoursKeys.chipTomorrow));
      await tester.pumpAndSettle();
      repo.dayTimes[_today] = <String>[]; // today got fully booked
      await tester.tap(find.byKey(FreeHoursKeys.share));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await pumpVelvetSnackIn(tester);
      await tester.pumpAndSettle();

      expectVelvetSnack(l10n(tester).freeHoursChanged);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, '16:00')), findsNothing);
      expect(
        find.byKey(freeHoursRemoveTimeKey(_tomorrow, '10:00')),
        findsOneWidget,
      );
      expect(share.sharedFiles, isEmpty);
      verifyNever(() => clipboard.copyText(any()));
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('a share sheet that fails → error snack', (tester) async {
      failing.fail = true;
      await pump(tester);
      await tester.tap(find.byKey(FreeHoursKeys.share));
      for (int i = 0; i < 100 && !failing.called; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        // fixed-wait-ok: the off-screen PNG render is real async (runAsync); one frame step per poll
        await tester.pump(const Duration(milliseconds: 50));
      }
      await pumpVelvetSnackIn(tester);
      expectVelvetSnack(l10n(tester).freeHoursShareFailed);
      await pumpPastVelvetSnack(tester);
    });
  });

  // ── phase 610 — a salon master ───────────────────────────────────────────
  group('salon scope (phase 610)', () {
    const ScheduleScope anna = ScheduleScope.salonMaster(
      salonId: 'salon-1',
      masterId: 'master-anna',
    );
    const FreeHoursSource salonSource = FreeHoursSource(
      slug: 'studio-kyiv-ab12',
      url: 'https://beautica.app/book/s/studio-kyiv-ab12',
      serviceId: 'ms-anna-short',
      kind: FreeHoursSourceKind.salon,
      masterId: 'master-anna',
      masterName: 'Анна Мельник',
    );

    Future<void> pumpSalon(
      WidgetTester tester, {
      List<ScheduleScope?>? seen,
    }) async {
      repo.salonDayTimes = <DateTime, List<String>>{
        _today: <String>['16:00', '17:00'],
        _tomorrow: <String>['10:00'],
      };
      await tester.pumpApp(
        const FreeHoursScreen(scope: anna),
        width: 360,
        overrides: <Object>[
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 8)),
          freeHoursRepositoryProvider.overrideWithValue(repo),
          freeHoursSourceProvider.overrideWith((
            Ref ref,
            ScheduleScope? scope,
          ) async {
            expect(scope, anna);
            return salonSource;
          }),
          freeHoursCalendarProvider.overrideWith(
            (Ref ref, ScheduleScope? _) async => _calendar(),
          ),
          ..._monthOverrides(seenScopes: seen),
          freeHoursTempDirProvider.overrideWithValue(() async => scratch),
          clipboardServiceProvider.overrideWithValue(clipboard),
          shareServiceProvider.overrideWithValue(share),
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the card carries the master name and reads the SALON route '
        'with that master', (tester) async {
      await pumpSalon(tester);
      expect(
        tester.widget<Text>(find.byKey(freeHoursMasterNameKey)).data,
        'Анна Мельник',
      );
      expect(
        find.byKey(freeHoursRemoveTimeKey(_today, '16:00')),
        findsOneWidget,
      );
      expect(repo.salonTimesCalls.first.masterId, 'master-anna');
      expect(repo.salonTimesCalls.first.serviceId, 'ms-anna-short');
      expect(repo.timesCalls, isEmpty);
    });

    testWidgets('the day sheet reads its months for the salon scope', (
      tester,
    ) async {
      final List<ScheduleScope?> seen = <ScheduleScope?>[];
      await pumpSalon(tester, seen: seen);
      await tester.tap(find.byKey(FreeHoursKeys.otherDay));
      await tester.pumpAndSettle();
      expect(seen, isNotEmpty);
      expect(seen.every((ScheduleScope? s) => s == anna), isTrue);
    });

    testWidgets('share: the caption carries the plain salon link '
        '/book/s/{slug}?s=s, no master param', (tester) async {
      await pumpSalon(tester);
      await tester.tap(find.byKey(FreeHoursKeys.share));
      for (int i = 0; i < 100 && share.sharedFiles.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        // fixed-wait-ok: the off-screen PNG render is real async (runAsync); one frame step per poll
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(share.sharedFiles, hasLength(1));
      final String text = share.sharedFiles.single.text ?? '';
      expect(
        text,
        contains('https://beautica.app/book/s/studio-kyiv-ab12?s=s'),
      );
      expect(text, isNot(contains('master')));
      expect(text, isNot(contains('&m=')));
      // A7 re-read went through the salon route too.
      expect(repo.timesCalls, isEmpty);
      await pumpPastVelvetSnack(tester);
    });
  });
}
