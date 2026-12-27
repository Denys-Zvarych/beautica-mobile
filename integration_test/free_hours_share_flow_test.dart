// Phase 608 — «Вільні години» end to end (headless: `-d flutter-tester`).
//
// Real screens + providers + HttpFreeHoursRepository + generated client + Dio
// against the FakeBackend public link (`/book/{slug}/info|bookable-days|
// availability`) and `GET /booking-links/mine`; fake share / clipboard
// services (no platform channel) and a scratch temp dir.
//
//   • INDEPENDENT_MASTER with an active, bookable link: «Графік роботи» shows
//     the share icon → tap → «Вільні години» → today is preselected and the
//     card shows its times → «Завтра» on → «Інший день» → pick a day →
//     «Готово» (3 days) → «×» takes one time off, «Повернути всі» puts it back
//     → «Поділитися»: ONE 1080×1920 PNG + a caption carrying the link with
//     `?s=s`, the same caption on the clipboard (GST-91/92/94/95).
//   • A7 / GST-93: a time that vanished from the link before the tap → the
//     card refreshes, nothing is shared, nothing is copied.
//   • No active link (default / revoked / not bookable) → no share icon.
//
// Clock: fixture and app share ONE pinned clock (`kFixedNow`, M15); the days
// are derived from it. Copy is read from `AppLocalizationsUk`, never retyped.
// KEY POLICY: taps/finders are key-based.

import 'dart:io';
import 'dart:typed_data';

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/core/share/share_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_dates_line.dart';
import 'package:beautica_mobile/features/free_hours/presentation/free_hours_screen.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_day_picker_sheet.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_post_card.dart';
import 'package:beautica_mobile/features/schedule/presentation/master_schedule_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/formatters/api_date.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers/pump_app.dart' show TapCalendarDay;
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';
import 'support/fake_backend.dart' show kFakePublicBookSlug;
import 'support/fake_clipboard_service.dart';
import 'support/fake_share_service.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();

// `kFixedNow` is 12:00Z: Kyiv is 14:00–15:00 the SAME calendar day.
final DateTime _today = DateTime(
  kFixedNow.year,
  kFixedNow.month,
  kFixedNow.day,
);

/// The card's day header of [day] (today = `_today`).
String _dayHeader(DateTime day) => freeHoursDayHeader(
  day,
  _today,
  todayLabel: _l10n.relativeDateToday,
  tomorrowLabel: _l10n.freeHoursTomorrow,
);

final DateTime _tomorrow = DateTime(_today.year, _today.month, _today.day + 1);
final DateTime _picked = DateTime(_today.year, _today.month, _today.day + 6);

/// 10 February 2027: far past the 60-day web limit.
final DateTime _farDay = DateTime(_today.year, _today.month + 8, 10);

const String _t1 = '10:00';
const String _t2 = '10:30';

String get _link => '${AppConfig.publicWebOrigin}/book/$kFakePublicBookSlug';

Map<String, dynamic> _masterLink({
  String status = 'ACTIVE',
  bool bookable = true,
}) => <String, dynamic>{
  'kind': 'MASTER',
  // A revoked link carries no slug / url on the wire (415 D5).
  'slug': status == 'REVOKED' ? null : kFakePublicBookSlug,
  'url': status == 'REVOKED' ? null : _link,
  'displayName': 'Олена Коваль',
  'salonId': null,
  'bookable': bookable,
  'status': status,
};

FakeBackend _backend(List<Map<String, dynamic>> links) => FakeBackend()
  ..bookingLinksMine = <String, dynamic>{'shareEnabled': true, 'links': links};

Future<GoRouter> _boot(
  WidgetTester tester,
  FakeBackend fb, {
  FakeClipboardService? clipboard,
  FakeShareService? share,
  Directory? tmp,
}) async {
  fb.currentRole = UserRole.independentMaster;
  final GoRouter router = await AppHarness.boot(
    tester,
    fb,
    extraOverrides: <Object>[
      clipboardServiceProvider.overrideWithValue(
        clipboard ?? FakeClipboardService(),
      ),
      shareServiceProvider.overrideWithValue(share ?? FakeShareService()),
      if (tmp != null)
        freeHoursTempDirProvider.overrideWithValue(() async => tmp),
    ],
  );
  await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
  await AppHarness.settle(tester);
  router.go(RouteNames.masterSchedule);
  await AppHarness.settle(tester);
  return router;
}

Future<void> _openFreeHours(WidgetTester tester, GoRouter router) async {
  await AppHarness.tapVisible(
    tester,
    find.byKey(MasterScheduleScreen.freeHoursKey),
  );
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.scheduleFreeHours);
  expect(find.byType(FreeHoursScreen), findsOneWidget);
}

/// Pages the «Інший день» sheet forward to [day]'s month (settled end states
/// only — one fling per month).
Future<void> _sheetToMonthOf(
  WidgetTester tester,
  DateTime day, {
  required DateTime from,
}) async {
  final int months = (day.year - from.year) * 12 + day.month - from.month;
  for (int i = 0; i < months; i++) {
    // A drag past half a page (not a fling): the settled page is what counts,
    // whatever the device's clock does to a fling's velocity.
    await tester.drag(
      find.byKey(kFreeHoursSheetPagerKey),
      const Offset(-500, 0),
    );
    await AppHarness.settle(tester);
  }
}

/// The off-screen PNG render is real async: poll it with `runAsync`.
Future<void> _tapShareAndWait(
  WidgetTester tester,
  FakeShareService share,
) async {
  await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.share));
  for (int i = 0; i < 200 && share.sharedFiles.isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    // fixed-wait-ok: the off-screen PNG render is real async (runAsync); one frame step per poll
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('INDEPENDENT_MASTER: icon → pick days → × / restore → share '
      'one PNG + caption (?s=s), caption on the clipboard', (tester) async {
    await mockNetworkImagesFor(() async {
      final Directory tmp = Directory.systemTemp.createTempSync('fh_flow');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final FakeBackend fb = _backend(<Map<String, dynamic>>[_masterLink()]);
      final FakeClipboardService clipboard = FakeClipboardService();
      final FakeShareService share = FakeShareService();
      final GoRouter router = await _boot(
        tester,
        fb,
        clipboard: clipboard,
        share: share,
        tmp: tmp,
      );

      await _openFreeHours(tester, router);

      // Today is preselected; its times (the link's, Kyiv HH:mm) are on the card.
      expect(find.byKey(FreeHoursKeys.card), findsOneWidget);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t1)), findsOneWidget);
      expect(find.byKey(freeHoursRemoveTimeKey(_tomorrow, _t1)), findsNothing);
      // The times are read for the SHORTEST service of the link (A3).
      expect(fb.publicAvailabilityServiceIds, everyElement('svc-short'));

      // «Завтра» adds a second day.
      await AppHarness.tapVisible(
        tester,
        find.byKey(FreeHoursKeys.chipTomorrow),
      );
      await AppHarness.settle(tester);
      expect(
        find.byKey(freeHoursRemoveTimeKey(_tomorrow, _t1)),
        findsOneWidget,
      );

      // «Інший день» → pick a day → «Готово».
      await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.otherDay));
      await AppHarness.settle(tester);
      expect(find.byType(FreeHoursDayPickerSheet), findsOneWidget);
      expect(find.text(_l10n.freeHoursSheetTitle), findsOneWidget);
      // `kFixedNow` is pinned (2026-06-14), so the picked day (+6 = the 20th)
      // always sits inside the visible month. `tapCalendarDay` reveals the
      // cell only when a tap would not land on it, so the month pager is not
      // paged away.
      await tester.tapCalendarDay(_picked.day);
      await tester.pump();
      await AppHarness.tapVisible(tester, find.byKey(kFreeHoursSheetDoneKey));
      await AppHarness.settle(tester);
      expect(find.byType(FreeHoursDayPickerSheet), findsNothing);
      // The picked day lives on the card only; «Інший день» wears the
      // selected face (GST-D15) — no per-day chip on the page.
      expect(find.byKey(freeHoursRemoveTimeKey(_picked, _t1)), findsOneWidget);

      // «×» takes one time off; «Повернути всі» puts it back.
      expect(find.byKey(FreeHoursKeys.restoreAll), findsNothing);
      await AppHarness.tapVisible(
        tester,
        find.byKey(freeHoursRemoveTimeKey(_today, _t2)),
      );
      await AppHarness.settle(tester);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t2)), findsNothing);
      expect(find.byKey(FreeHoursKeys.restoreAll), findsOneWidget);
      expect(find.text(_l10n.freeHoursRestoreAll), findsOneWidget);
      await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.restoreAll));
      await AppHarness.settle(tester);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t2)), findsOneWidget);
      expect(find.byKey(FreeHoursKeys.restoreAll), findsNothing);

      // «Поділитися» → one PNG + the caption; the caption is copied too.
      await _tapShareAndWait(tester, share);

      expect(share.sharedFiles, hasLength(1));
      final SharedFiles sent = share.sharedFiles.single;
      expect(sent.files, hasLength(1));
      expect(sent.files.single.mimeType, 'image/png');
      final String expectedCaption = _l10n.freeHoursCaption(
        freeHoursDatesLine(<DateTime>[_today, _tomorrow, _picked]),
        '$_link?s=s',
      );
      expect(sent.text, expectedCaption);
      expect(sent.text, endsWith('$kFakePublicBookSlug?s=s'));
      expect(clipboard.copied, <String>[expectedCaption]);

      final Uint8List? png = await tester.runAsync(
        () => sent.files.single.readAsBytes(),
      );
      expect(png!.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
      final ByteData ihdr = ByteData.sublistView(png, 16, 24);
      expect(ihdr.getUint32(0), 1080, reason: 'PNG width');
      expect(ihdr.getUint32(4), 1920, reason: 'PNG height');

      await pumpPastVelvetSnack(tester);
    });
  });

  testWidgets('«Інший день» has no month limit: a day past today + 60 '
      'and one in Feb 2027 both go on the card', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = _backend(<Map<String, dynamic>>[_masterLink()])
        // «Графік» data: every day works (the template covers Feb 2027 too).
        ..seedWeeklyTemplateEveryDay('09:00:00', '18:00:00')
        ..deriveEffectiveScheduleFromWeekly = true;
      final Directory tmp = Directory.systemTemp.createTempSync('fh_far');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final GoRouter router = await _boot(tester, fb, tmp: tmp);
      await _openFreeHours(tester, router);

      // today + 100 and 2027-02-10: both far past the 60-day web limit, both
      // on the card with no error (a 400 «too far» from an older backend is
      // covered by the providers test).
      final DateTime near = DateTime(
        _today.year,
        _today.month,
        _today.day + 100,
      );
      final DateTime far = _farDay;

      await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.otherDay));
      await AppHarness.settle(tester);
      await _sheetToMonthOf(tester, near, from: _today);
      await tester.tapCalendarDay(near.day);
      await _sheetToMonthOf(tester, far, from: near);
      await tester.pump();
      await tester.tapCalendarDay(far.day);
      await tester.pump();
      await AppHarness.tapVisible(tester, find.byKey(kFreeHoursSheetDoneKey));
      await AppHarness.settle(tester);

      expect(find.byType(FreeHoursDayPickerSheet), findsNothing);
      // The near day shows its times; the far day is on the card (its own
      // day header) and the card is not in the error state.
      expect(find.byKey(freeHoursRemoveTimeKey(near, _t1)), findsOneWidget);
      expect(find.text(_dayHeader(far)), findsOneWidget);
      expect(find.text(_l10n.freeHoursLoadError), findsNothing);
    });
  });

  testWidgets('real-phone bug: the link refuses past today + 60 (400) → '
      'Feb 2027 shows working days, a pick lands on the card with no times '
      'and no error; «Сьогодні» still works from there', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = _backend(<Map<String, dynamic>>[_masterLink()])
        ..seedWeeklyTemplateEveryDay('09:00:00', '18:00:00')
        ..deriveEffectiveScheduleFromWeekly = true
        ..publicMaxAheadDays = 60;
      final Directory tmp = Directory.systemTemp.createTempSync('fh_toofar');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final GoRouter router = await _boot(tester, fb, tmp: tmp);
      await _openFreeHours(tester, router);
      final DateTime far = _farDay;

      await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.otherDay));
      await AppHarness.settle(tester);
      await _sheetToMonthOf(tester, far, from: _today);
      // Working days (from «Графік»), not days off, and no month spinner.
      expect(find.byKey(kFreeHoursSheetMonthLoadingKey), findsNothing);
      await tester.tapCalendarDay(far.day);
      await tester.pump();
      await AppHarness.tapVisible(tester, find.byKey(kFreeHoursSheetDoneKey));
      await AppHarness.settle(tester);

      expect(find.byType(FreeHoursDayPickerSheet), findsNothing);
      // On the card (own day header), no times, no error; today keeps its
      // times.
      expect(find.text(_dayHeader(far)), findsOneWidget);
      expect(find.byKey(freeHoursRemoveTimeKey(far, _t1)), findsNothing);
      expect(find.text(_l10n.freeHoursLoadError), findsNothing);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t1)), findsOneWidget);

      // «Сьогодні» off and back on with the far day picked.
      await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.chipToday));
      await AppHarness.settle(tester);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t1)), findsNothing);
      await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.chipToday));
      await AppHarness.settle(tester);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t1)), findsOneWidget);
      expect(find.text(_l10n.freeHoursLoadError), findsNothing);
    });
  });

  testWidgets('sheet «Сьогодні» from 3 months ahead: back on the current '
      'month with today picked again', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = _backend(<Map<String, dynamic>>[_masterLink()])
        ..seedWeeklyTemplateEveryDay('09:00:00', '18:00:00')
        ..deriveEffectiveScheduleFromWeekly = true;
      final Directory tmp = Directory.systemTemp.createTempSync('fh_today');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final GoRouter router = await _boot(tester, fb, tmp: tmp);
      await _openFreeHours(tester, router);
      final String thisMonth =
          '${monthNominative(_today.month)} ${_today.year}';
      final DateTime ahead = DateTime(_today.year, _today.month + 3);
      final String aheadMonth = '${monthNominative(ahead.month)} ${ahead.year}';

      await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.otherDay));
      await AppHarness.settle(tester);
      // Today starts picked: swap it for another day, so «Сьогодні» has
      // something to put back.
      await tester.tapCalendarDay(_picked.day);
      await tester.pump();
      await tester.tapCalendarDay(_today.day);
      await tester.pump();
      await _sheetToMonthOf(tester, ahead, from: _today);
      expect(find.text(aheadMonth), findsOneWidget);
      expect(find.text(thisMonth), findsNothing);

      await tester.tap(find.byKey(const Key('master-bookings-today')));
      await AppHarness.settle(tester);
      expect(find.text(thisMonth), findsOneWidget);
      expect(find.text(aheadMonth), findsNothing);

      await AppHarness.tapVisible(tester, find.byKey(kFreeHoursSheetDoneKey));
      await AppHarness.settle(tester);
      // Today is picked again (it works every day in this fixture).
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t1)), findsOneWidget);
      expect(find.byKey(freeHoursRemoveTimeKey(_picked, _t1)), findsOneWidget);
    });
  });

  testWidgets('A7: a time vanished from the link → card refreshes, nothing is '
      'shared or copied', (tester) async {
    await mockNetworkImagesFor(() async {
      final Directory tmp = Directory.systemTemp.createTempSync('fh_flow');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final FakeBackend fb = _backend(<Map<String, dynamic>>[_masterLink()]);
      final FakeClipboardService clipboard = FakeClipboardService();
      final FakeShareService share = FakeShareService();
      final GoRouter router = await _boot(
        tester,
        fb,
        clipboard: clipboard,
        share: share,
        tmp: tmp,
      );
      await _openFreeHours(tester, router);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t2)), findsOneWidget);

      // The 10:30 start gets booked by someone else before the tap.
      fb.publicFreeTimes[toApiDate(_today)] = <String>[_t1, '11:00'];
      await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.share));
      await AppHarness.pumpUntilFound(tester, find.byType(VelvetSnack));
      await pumpVelvetSnackIn(tester);
      expectVelvetSnack(_l10n.freeHoursChanged);
      await AppHarness.settle(tester);

      expect(share.sharedFiles, isEmpty);
      expect(clipboard.copied, isEmpty);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t2)), findsNothing);
      expect(find.byKey(freeHoursRemoveTimeKey(_today, _t1)), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });
  });

  group('no active link → no share icon', () {
    Future<void> expectNoIcon(WidgetTester tester, FakeBackend fb) async {
      await mockNetworkImagesFor(() async {
        await _boot(tester, fb);
        expect(find.byType(MasterScheduleScreen), findsOneWidget);
        expect(find.byKey(MasterScheduleScreen.freeHoursKey), findsNothing);
      });
    }

    testWidgets('master has no link at all', (tester) async {
      await expectNoIcon(tester, _backend(<Map<String, dynamic>>[]));
    });

    testWidgets('link revoked', (tester) async {
      await expectNoIcon(
        tester,
        _backend(<Map<String, dynamic>>[_masterLink(status: 'REVOKED')]),
      );
    });

    testWidgets('link not bookable yet', (tester) async {
      await expectNoIcon(
        tester,
        _backend(<Map<String, dynamic>>[_masterLink(bookable: false)]),
      );
    });
  });
}
