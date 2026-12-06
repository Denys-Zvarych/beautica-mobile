// Phase 608 — the «Вільні години» page: seed, chips, «Інший день», «×» on a
// time, «Повернути всі», and the share (caption + clipboard + A7 freshness).

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/share/share_service.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_controller.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_day.dart';
import 'package:beautica_mobile/features/free_hours/presentation/free_hours_screen.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_post_card.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart'
    show AnimatedOpacity, CircularProgressIndicator, Key, Rect, Scrollable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

  Future<void> pump(WidgetTester tester, {FreeHoursCalendar? calendar}) async {
    await tester.pumpApp(
      const FreeHoursScreen(),
      width: 360,
      overrides: <Object>[
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 8)),
        freeHoursRepositoryProvider.overrideWithValue(repo),
        freeHoursSourceProvider.overrideWith(
          (Ref ref) async => kFreeHoursTestSource,
        ),
        freeHoursCalendarProvider.overrideWith(
          (Ref ref) async => calendar ?? _calendar(),
        ),
        freeHoursBookingCountsProvider.overrideWith((Ref ref) async {
          countsReads++;
          return const <DateTime, int>{};
        }),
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
      'opens', (tester) async {
    await pump(tester);
    expect(countsReads, 0);
    await tester.tap(find.byKey(FreeHoursKeys.otherDay));
    await tester.pumpAndSettle();
    expect(countsReads, 1);
  });

  testWidgets('«Інший день» stays pinned and opens the calendar sheet', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(FreeHoursKeys.otherDay));
    await tester.pumpAndSettle();
    expect(find.text(l10n(tester).freeHoursSheetTitle), findsOneWidget);
  });

  testWidgets('GST-D15: with 3+ days picked no day chip is painted under '
      '«Інший день» — the scroll viewport ends a gap before it', (
    tester,
  ) async {
    await pump(tester);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(FreeHoursScreen)),
    );
    container.read(freeHoursControllerProvider.notifier).setPicked(<DateTime>{
      _today,
      _tomorrow,
      _d8,
      DateTime(2026, 12, 9),
    });
    await tester.pumpAndSettle();

    final Rect button = tester.getRect(find.byKey(FreeHoursKeys.otherDay));
    final Rect viewport = tester.getRect(
      find.descendant(
        of: find.byKey(FreeHoursKeys.chipRow),
        matching: find.byType(Scrollable),
      ),
    );
    // The row really overflows, otherwise the test proves nothing.
    expect(
      tester.getRect(find.byKey(FreeHoursKeys.chipDay(_d8))).right,
      greaterThan(viewport.right),
    );
    // A clean gap (same as between chips) before the pinned button.
    expect(viewport.right, lessThanOrEqualTo(button.left - VelvetSpacing.sm));
    for (final Key k in <Key>[
      FreeHoursKeys.chipToday,
      FreeHoursKeys.chipTomorrow,
      FreeHoursKeys.chipDay(_d8),
      FreeHoursKeys.chipDay(DateTime(2026, 12, 9)),
    ]) {
      final Finder f = find.byKey(k);
      if (f.evaluate().isEmpty) continue;
      // Painted part = the chip clipped to the scroll viewport.
      final Rect painted = tester.getRect(f).intersect(viewport);
      if (painted.width <= 0) continue;
      expect(painted.right, lessThanOrEqualTo(button.left - VelvetSpacing.sm));
    }

    // A soft fade hides the clipped chip's edge while the row can still
    // scroll right, flush with the viewport's right edge.
    double fadeOpacity() => tester
        .widget<AnimatedOpacity>(
          find.descendant(
            of: find.byKey(FreeHoursKeys.chipRowFade),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(fadeOpacity(), 1);
    expect(
      tester.getRect(find.byKey(FreeHoursKeys.chipRowFade)).right,
      moreOrLessEquals(viewport.right),
    );

    await tester.drag(
      find.descendant(
        of: find.byKey(FreeHoursKeys.chipRow),
        matching: find.byType(Scrollable),
      ),
      const Offset(-2000, 0),
    );
    await tester.pumpAndSettle();
    expect(fadeOpacity(), 0);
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
            (Ref ref) async => kFreeHoursTestSource,
          ),
          freeHoursCalendarProvider.overrideWith((Ref ref) async {
            if (failing) throw const NetworkFailure();
            return _calendar();
          }),
          freeHoursBookingCountsProvider.overrideWith(
            (Ref ref) async => const <DateTime, int>{},
          ),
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
}
