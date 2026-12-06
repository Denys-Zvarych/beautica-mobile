// Phase 608 — «Вільні години»: pick up to four days, optionally take single
// times off, and share a 1080×1350 picture + caption through the system
// share sheet. Beautica never posts anything itself.
//
// PORT of the approved preview's `FreeSlotsComposeScreen`
// (`docs/signup-designs/FreeSlotsTodayEntry/lib/screens/
// free_slots_compose_screen.dart`) onto Riverpod + go_router. Post-builder
// pattern: the RESULT (the card) comes first and updates live; below it one
// row of day chips with «Інший день» pinned at the right; one CTA.
//
// Composed from existing widgets: `VelvetTopBar`, `NeumorphicButton`,
// `GhostButton`, `ErrorState`, `LoadingSkeleton`, the velvet snacks.
//
// Share (A2/A4/A7): the picked days are re-read from the public link first
// (`refreshForShare`) — if anything changed nothing is shared; otherwise the
// export card is rendered off screen to a PNG, the caption is copied to the
// clipboard (Instagram drops shared text) and both go to the share sheet.
// The caption carries only app-built text (the dates line) and the validated
// canonical link + `?s=s` — no master-supplied text ever reaches it.

import 'dart:developer';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart' show XFile;

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/core/share/share_service.dart';
import 'package:beautica_mobile/core/share/widget_png_renderer.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link_url.dart';
import 'package:beautica_mobile/features/schedule/presentation/widgets/schedule_widgets.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/formatters/api_date.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/widgets/edge_fade.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/loading_skeleton.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';

import '../application/free_hours_controller.dart';
import '../application/free_hours_providers.dart';
import '../domain/free_hours_dates_line.dart';
import '../domain/free_hours_day.dart';
import '../domain/free_hours_selection.dart';
import '../domain/free_hours_source.dart';
import 'widgets/free_hours_day_chip.dart';
import 'widgets/free_hours_day_picker_sheet.dart';
import 'widgets/free_hours_post_card.dart';

const String _logName = 'feature.free_hours.screen';

/// The export card's logical size (4:5) — at pixel ratio 3 it is 1080×1350.
const Size kFreeHoursExportSize = Size(360, 450);

/// Pixel ratio of the export: 360×450 → 1080×1350.
const double kFreeHoursExportPixelRatio = 3;

/// File name of the shared picture.
const String kFreeHoursExportFileName = 'beautica-vilni-hodyny.png';

/// Test contract keys (rule C).
abstract final class FreeHoursKeys {
  static const Key back = Key('free-hours-back');
  static const Key explainer = Key('free-hours-explainer');
  static const Key card = Key('free-hours-card');
  static const Key share = Key('free-hours-share');
  static const Key otherDay = Key('free-hours-other-day');
  static const Key restoreAll = Key('free-hours-restore-all');
  static const Key chipRow = Key('free-hours-chip-row');
  static const Key chipRowFade = Key('free-hours-chip-row-fade');
  static const Key chipToday = Key('free-hours-chip-today');
  static const Key chipTomorrow = Key('free-hours-chip-tomorrow');
  static Key chipDay(DateTime day) => Key('free-hours-chip-${toApiDate(day)}');
}

class FreeHoursScreen extends ConsumerStatefulWidget {
  const FreeHoursScreen({super.key});

  @override
  ConsumerState<FreeHoursScreen> createState() => _FreeHoursScreenState();
}

class _FreeHoursScreenState extends ConsumerState<FreeHoursScreen> {
  ProviderSubscription<AsyncValue<FreeHoursCalendar>>? _seedSub;

  /// The booking counts are fetched while the page shows (the day sheet
  /// fills its digits from them); auto-disposed with the page.
  ProviderSubscription<AsyncValue<Map<DateTime, int>>>? _countsSub;

  /// Keeps every day's free times alive for the page's lifetime, so toggling a
  /// day off and on does not re-read the public link. Closed in [dispose].
  final Map<DateTime, ProviderSubscription<AsyncValue<List<String>>>>
  _timeSubs = <DateTime, ProviderSubscription<AsyncValue<List<String>>>>{};

  /// The last fully loaded card days — shown while a newly picked day's times
  /// load, instead of a spinner.
  List<FreeHoursCardDay>? _lastDays;

  @override
  void initState() {
    super.initState();
    // Seeding changes provider state, which must never happen while the widget
    // tree builds: listen for the calendar settling, and re-check once after
    // the first frame for a calendar that was already cached.
    _seedSub = ref.listenManual<AsyncValue<FreeHoursCalendar>>(
      freeHoursCalendarProvider,
      (_, AsyncValue<FreeHoursCalendar> next) => _seed(next.value),
    );
    // Keep each picked day's times alive for the page: subscribe from a
    // selection-change listener, never from build.
    ref.listenManual<FreeHoursSelection>(
      freeHoursControllerProvider,
      (_, FreeHoursSelection next) => _keepTimes(next.selected),
      fireImmediately: true,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _seed(ref.read(freeHoursCalendarProvider).value);
    });
  }

  void _keepTimes(List<DateTime> days) {
    for (final DateTime day in days) {
      _timeSubs.putIfAbsent(
        day,
        () => ref.listenManual<AsyncValue<List<String>>>(
          freeHoursDayTimesProvider(day),
          (_, _) {},
        ),
      );
    }
  }

  @override
  void dispose() {
    _chipRowFade.dispose();
    _seedSub?.close();
    _countsSub?.close();
    for (final ProviderSubscription<AsyncValue<List<String>>> sub
        in _timeSubs.values) {
      sub.close();
    }
    _timeSubs.clear();
    super.dispose();
  }

  void _seed(FreeHoursCalendar? calendar) {
    if (calendar == null || !mounted) return;
    ref.read(freeHoursControllerProvider.notifier).seed(calendar);
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RouteNames.masterSchedule);
    }
  }

  void _retry() {
    ref.invalidate(freeHoursShortestServiceProvider);
    ref.invalidate(freeHoursSourceProvider);
    ref.invalidate(freeHoursCalendarProvider);
  }

  // ── chips ──────────────────────────────────────────────────────────────

  String? _reason(AppLocalizations l10n, FreeHoursDayInfo info) =>
      switch (info.block) {
        FreeHoursDayBlock.none => null,
        FreeHoursDayBlock.dayOff => l10n.freeHoursDayOff,
        FreeHoursDayBlock.full => l10n.freeHoursNoFree,
        FreeHoursDayBlock.ended => l10n.freeHoursDayEnded,
        FreeHoursDayBlock.past => l10n.freeHoursNoFree,
      };

  void _toggle(AppLocalizations l10n, DateTime day, FreeHoursDayInfo info) {
    final FreeHoursToggle result = ref
        .read(freeHoursControllerProvider.notifier)
        .toggleQuickDay(day, selectable: info.selectable);
    if (result == FreeHoursToggle.full) {
      showWarningSnack(context, l10n.freeHoursMaxDaysHint);
    }
  }

  Future<void> _openCalendar(FreeHoursCalendar calendar) async {
    // The booking digits are decoration: read them only now (lazily), so they
    // never compete with the calendar's critical calls. The sheet fills them
    // in when they arrive; the read is kept for the rest of the page.
    _countsSub ??= ref.listenManual<AsyncValue<Map<DateTime, int>>>(
      freeHoursBookingCountsProvider,
      (_, _) {},
    );
    final Set<DateTime>? picked = await showModalBottomSheet<Set<DateTime>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: BrandColors.base,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(VelvetRadii.card),
        ),
      ),
      // The booking digits arrive after the calendar: the sheet is opened at
      // once and fills them in when the counts land.
      builder: (BuildContext context) => Consumer(
        builder: (BuildContext context, WidgetRef ref, _) {
          final Map<DateTime, int>? counts = ref
              .watch(freeHoursBookingCountsProvider)
              .value;
          return FreeHoursDayPickerSheet(
            calendar: counts == null
                ? calendar
                : calendar.withBookingCounts(counts),
            initial: <DateTime>{
              ...ref.read(freeHoursControllerProvider).selected,
            },
          );
        },
      ),
    );
    if (picked == null || !mounted) return;
    ref.read(freeHoursControllerProvider.notifier).setPicked(picked);
  }

  /// True while the day-chip row can still scroll to the right.
  final ValueNotifier<bool> _chipRowFade = ValueNotifier<bool>(false);

  bool _onChipRowScroll(ScrollNotification n) {
    if (n.metrics.axis == Axis.horizontal) {
      _chipRowFade.value = n.metrics.extentAfter > 0.5;
    }
    return false;
  }

  bool _onChipRowMetrics(ScrollMetricsNotification n) {
    if (n.metrics.axis == Axis.horizontal) {
      _chipRowFade.value = n.metrics.extentAfter > 0.5;
    }
    return false;
  }

  Widget _chipRow(
    AppLocalizations l10n,
    FreeHoursCalendar calendar,
    List<DateTime> selected,
  ) {
    final DateTime today = calendar.today;
    final DateTime tomorrow = kyivAddDays(today, 1);
    final FreeHoursDayInfo todayInfo = calendar.infoFor(today);
    final FreeHoursDayInfo tomorrowInfo = calendar.infoFor(tomorrow);
    final bool reasons = !todayInfo.selectable || !tomorrowInfo.selectable;
    final List<DateTime> extra = <DateTime>[
      for (final DateTime d in selected)
        if (d != today && d != tomorrow) d,
    ];
    // Day chips scroll; «Інший день» stays pinned at the right.
    return SizedBox(
      key: FreeHoursKeys.chipRow,
      height: reasons ? 78 : 50,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Stack(
              children: <Widget>[
                NotificationListener<ScrollNotification>(
                  onNotification: _onChipRowScroll,
                  child: NotificationListener<ScrollMetricsNotification>(
                    onNotification: _onChipRowMetrics,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(left: VelvetSpacing.md),
                      children: <Widget>[
                        FreeHoursDayChip(
                          key: FreeHoursKeys.chipToday,
                          label: l10n.relativeDateToday,
                          selected: selected.contains(today),
                          reason: _reason(l10n, todayInfo),
                          onTap: () => _toggle(l10n, today, todayInfo),
                        ),
                        const SizedBox(width: VelvetSpacing.sm),
                        FreeHoursDayChip(
                          key: FreeHoursKeys.chipTomorrow,
                          label: l10n.freeHoursTomorrow,
                          selected: selected.contains(tomorrow),
                          reason: _reason(l10n, tomorrowInfo),
                          onTap: () => _toggle(l10n, tomorrow, tomorrowInfo),
                        ),
                        const SizedBox(width: VelvetSpacing.sm),
                        for (final DateTime d in extra) ...<Widget>[
                          FreeHoursDayChip(
                            key: FreeHoursKeys.chipDay(d),
                            label: freeHoursShortLabel(d),
                            selected: true,
                            removable: true,
                            onTap: () => ref
                                .read(freeHoursControllerProvider.notifier)
                                .removeDay(d),
                          ),
                          const SizedBox(width: VelvetSpacing.sm),
                        ],
                      ],
                    ),
                  ),
                ),
                // Soft fade so a half-clipped next chip never shows a hard
                // sliver at the viewport end (GST-D15); only while the row can
                // still scroll right.
                Positioned.fill(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _chipRowFade,
                    builder: (BuildContext context, bool visible, _) => Stack(
                      children: <Widget>[
                        EdgeFade(
                          key: FreeHoursKeys.chipRowFade,
                          alignment: Alignment.centerRight,
                          visible: visible,
                          extent: VelvetSpacing.xl,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // The left padding is the scroll viewport's end gap (GST-D15): the
          // list clips there, so a half-scrolled chip never touches the
          // button — same spacing as between chips.
          Padding(
            padding: const EdgeInsets.only(
              left: VelvetSpacing.sm,
              right: VelvetSpacing.md,
            ),
            child: GhostButton(
              key: FreeHoursKeys.otherDay,
              label: l10n.freeHoursOtherDay,
              icon: Icons.calendar_month_outlined,
              dense: false,
              onPressed: () => _openCalendar(calendar),
            ),
          ),
        ],
      ),
    );
  }

  // ── card data ──────────────────────────────────────────────────────────

  /// The card's days with their times, or `null` while a day's times load.
  /// Throws the first error so the page can show the retry state.
  List<FreeHoursCardDay>? _cardDays(
    WidgetRef watcher,
    AppLocalizations l10n,
    FreeHoursCalendar calendar,
    FreeHoursSelection sel,
  ) {
    final List<FreeHoursCardDay> out = <FreeHoursCardDay>[];
    for (final DateTime day in sel.selected) {
      final AsyncValue<List<String>> times = watcher.watch(
        freeHoursDayTimesProvider(day),
      );
      final Object? error = times.error;
      if (error != null && !times.hasValue) throw error;
      final List<String>? all = times.value;
      if (all == null) return null;
      out.add(
        FreeHoursCardDay(
          day: day,
          header: freeHoursDayHeader(
            day,
            calendar.today,
            todayLabel: l10n.relativeDateToday,
            tomorrowLabel: l10n.freeHoursTomorrow,
          ),
          times: sel.shownTimes(day, all),
        ),
      );
    }
    return out;
  }

  // ── share ──────────────────────────────────────────────────────────────

  Future<void> _share(FreeHoursCalendar calendar) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final FreeHoursController controller = ref.read(
      freeHoursControllerProvider.notifier,
    );
    try {
      // A7 / GST-93: every exported time is one the link offers right now.
      final bool changed = await controller.refreshForShare();
      if (!mounted) return;
      if (changed) {
        showWarningSnack(context, l10n.freeHoursChanged);
        return;
      }

      final FreeHoursSelection sel = ref.read(freeHoursControllerProvider);
      final FreeHoursSource source = await ref.read(
        freeHoursSourceProvider.future,
      );
      final List<FreeHoursCardDay> days = <FreeHoursCardDay>[];
      for (final DateTime day in sel.selected) {
        final List<String> all = await ref.read(
          freeHoursDayTimesProvider(day).future,
        );
        days.add(
          FreeHoursCardDay(
            day: day,
            header: freeHoursDayHeader(
              day,
              calendar.today,
              todayLabel: l10n.relativeDateToday,
              tomorrowLabel: l10n.freeHoursTomorrow,
            ),
            times: sel.shownTimes(day, all),
          ),
        );
      }
      if (!mounted) return;
      if (days.isEmpty) return;

      final String datesLine = freeHoursDatesLine(sel.selected);
      final String url = BookingLinkUrl.forSharing(
        source.url,
        origin: AppConfig.publicWebOrigin,
        channel: BookingLinkChannel.share,
      );
      final String caption = l10n.freeHoursCaption(datesLine, url);

      final Uint8List png = await renderWidgetToPng(
        FreeHoursPostCard(days: days, datesLine: datesLine),
        logicalSize: kFreeHoursExportSize,
        pixelRatio: kFreeHoursExportPixelRatio,
        context: context,
        precache: const <ImageProvider>[kFreeHoursBackground],
      );
      if (!mounted) return;

      // Instagram drops shared text, so the caption is on the clipboard too.
      final bool copied = await ref
          .read(clipboardServiceProvider)
          .copyText(caption);
      if (!mounted) return;
      if (copied) showInfoSnack(context, l10n.freeHoursCaptionCopied);

      // One fixed file in the temp dir, overwritten on every share — never a
      // new uuid folder per share (what `XFile.fromData` would leave behind).
      final Directory tmp = await ref.read(freeHoursTempDirProvider)();
      final Directory dir = Directory(p.join(tmp.path, 'free_hours'));
      await dir.create(recursive: true);
      final File file = File(p.join(dir.path, kFreeHoursExportFileName));
      if (await file.exists()) await file.delete();
      await file.writeAsBytes(png, flush: true);
      if (!mounted) return;

      final ShareOutcome outcome = await ref
          .read(shareServiceProvider)
          .shareFiles(<XFile>[
            XFile(file.path, mimeType: 'image/png'),
          ], text: caption);
      log('share outcome: ${outcome.name}', name: _logName, level: 800);
      if (!mounted) return;
      if (outcome == ShareOutcome.failed) {
        showErrorSnack(context, l10n.freeHoursShareFailed);
      }
    } on Failure catch (e) {
      if (!mounted) return;
      showErrorSnack(context, e.userMessage(context));
    } on ArgumentError {
      // The link failed the canonical-url check — never share it.
      if (!mounted) return;
      showErrorSnack(context, l10n.freeHoursShareFailed);
    } on Object catch (e, st) {
      log(
        'share failed: ${e.runtimeType}',
        name: _logName,
        level: 1000,
        stackTrace: st,
      );
      if (!mounted) return;
      showErrorSnack(context, l10n.freeHoursShareFailed);
    }
  }

  // ── build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<FreeHoursCalendar> calendarAsync = ref.watch(
      freeHoursCalendarProvider,
    );
    final FreeHoursCalendar? calendar = calendarAsync.value;

    return Scaffold(
      backgroundColor: BrandColors.base,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            VelvetSpacing.md,
            VelvetSpacing.sm,
            VelvetSpacing.md,
            VelvetSpacing.md,
          ),
          // Only the CTA rebuilds when «a day is picked» flips.
          child: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) {
              final bool nothingPicked = ref.watch(
                freeHoursControllerProvider.select(
                  (FreeHoursSelection s) => s.selected.isEmpty,
                ),
              );
              return NeumorphicButton(
                key: FreeHoursKeys.share,
                label: l10n.freeHoursShare,
                icon: Icons.ios_share_rounded,
                onPressed: null,
                onPressedAsync: calendar == null || nothingPicked
                    ? null
                    : () => _share(calendar),
              );
            },
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            VelvetTopBar(
              title: l10n.freeHoursTitle,
              backKey: FreeHoursKeys.back,
              onBack: _back,
              backSemanticLabel: l10n.registerBackStep,
              fitWholeTitle: true,
            ),
            Expanded(
              child: calendarAsync.when(
                loading: () => const LoadingSkeleton.card(),
                error: (Object e, StackTrace st) => ErrorState(
                  failure: e is Failure ? e : UnknownFailure(cause: e),
                  message: l10n.freeHoursLoadError,
                  onRetry: _retry,
                ),
                data: (FreeHoursCalendar c) => _body(l10n, c),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(AppLocalizations l10n, FreeHoursCalendar calendar) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            VelvetSpacing.md + VelvetSpacing.xs,
            VelvetSpacing.sm,
            VelvetSpacing.md + VelvetSpacing.xs,
            VelvetSpacing.md,
          ),
          child: Text(
            l10n.freeHoursExplainer,
            key: FreeHoursKeys.explainer,
            style: VelvetText.body(),
          ),
        ),
        // Each section watches only what it draws: a «×» on a time rebuilds
        // the card (and the «Повернути всі» link), never the chip row or CTA.
        Expanded(child: _cardSection(l10n, calendar)),
        Consumer(
          builder: (BuildContext context, WidgetRef ref, _) {
            final bool anyRemoved = ref.watch(
              freeHoursControllerProvider.select(
                (FreeHoursSelection s) => s.anyRemoved,
              ),
            );
            if (!anyRemoved) return const SizedBox(height: VelvetSpacing.md);
            return Center(
              child: TextButton.icon(
                key: FreeHoursKeys.restoreAll,
                onPressed: () =>
                    ref.read(freeHoursControllerProvider.notifier).restoreAll(),
                icon: const Icon(
                  Icons.undo_rounded,
                  size: 16,
                  color: BrandColors.accentDeep,
                ),
                label: Text(l10n.freeHoursRestoreAll, style: VelvetText.link()),
              ),
            );
          },
        ),
        Consumer(
          builder: (BuildContext context, WidgetRef ref, _) => _chipRow(
            l10n,
            calendar,
            ref.watch(
              freeHoursControllerProvider.select(
                (FreeHoursSelection s) => s.selected,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _cardSection(AppLocalizations l10n, FreeHoursCalendar calendar) {
    return Consumer(
      builder: (BuildContext context, WidgetRef ref, _) {
        final FreeHoursSelection sel = ref.watch(freeHoursControllerProvider);
        final List<FreeHoursCardDay>? loaded;
        try {
          loaded = _cardDays(ref, l10n, calendar, sel);
        } on Object catch (e) {
          return ErrorState(
            failure: e is Failure ? e : UnknownFailure(cause: e),
            message: l10n.freeHoursLoadError,
            onRetry: () {
              for (final DateTime d in sel.selected) {
                ref.invalidate(freeHoursDayTimesProvider(d));
              }
            },
          );
        }
        // A newly picked day's times still loading: keep the previous card
        // on screen (a spinner only on the very first load).
        final List<FreeHoursCardDay>? days = loaded ?? _lastDays;
        if (loaded != null) _lastDays = loaded;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
          child: days == null
              ? const Center(child: CircularProgressIndicator())
              : FreeHoursPostCard(
                  key: FreeHoursKeys.card,
                  editing: true,
                  days: days,
                  datesLine: freeHoursDatesLine(<DateTime>[
                    for (final FreeHoursCardDay d in days) d.day,
                  ]),
                  onRemoveTime: (DateTime day, String time) => ref
                      .read(freeHoursControllerProvider.notifier)
                      .removeTime(day, time),
                ),
        );
      },
    );
  }
}
