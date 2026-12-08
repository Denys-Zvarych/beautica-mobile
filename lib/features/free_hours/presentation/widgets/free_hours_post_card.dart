// Phase 608 — the «Вільні години» picture: a 9:16 Story card with the headline,
// one block of time pills per picked day and the «Beautica» wordmark, on the website plate (phone removed).
//
// PORT of the approved preview's `_PostPreview` + `_TimePill`
// (`docs/signup-designs/FreeSlotsTodayEntry/lib/screens/
// free_slots_compose_screen.dart`). The card is laid out in a fixed 320×569
// design space and scaled uniformly, so the same widget draws the on-screen
// editing preview and the exported 1080×1920 PNG:
//
//   * `editing: true`  — rounded neumorphic frame, a «×» badge on every time;
//   * `editing: false` — the EXPORT: full-bleed, no badges, no frame.
//
// The picture carries no photo, city or link (GST-D16) — the link travels in
// the caption. Only a SALON card (phase 610, GST-D17) carries the master's name
// in one line under the title; the independent card has none. The time grid fit is the pure
// `FreeHoursCardFit`; only the width of «00:00» is measured here.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/api_date.dart';

import '../../domain/free_hours_card_fit.dart';

/// The card backdrop (the website plate without the phone, 1080×1920).
const String kFreeHoursBackgroundAsset = 'assets/share/free_hours_post_bg.jpg';

/// The backdrop as an [ImageProvider] — what the PNG renderer pre-caches.
const AssetImage kFreeHoursBackground = AssetImage(kFreeHoursBackgroundAsset);

/// One day on the card.
class FreeHoursCardDay {
  const FreeHoursCardDay({
    required this.day,
    required this.header,
    required this.times,
  });

  /// The Kyiv date token (keys the «×» badges).
  final DateTime day;

  /// «Сьогодні, 5 грудня».
  final String header;

  /// `HH:mm`, the times to draw (removed ones already taken out).
  final List<String> times;
}

/// Key of the «×» badge on [time] of [day].
Key freeHoursRemoveTimeKey(DateTime day, String time) =>
    Key('free-hours-remove-${toApiDate(day)}-$time');

/// Key of the salon master's name line on the card.
const Key freeHoursMasterNameKey = Key('free-hours-master-name');

class FreeHoursPostCard extends StatelessWidget {
  const FreeHoursPostCard({
    super.key,
    required this.days,
    this.editing = false,
    this.onRemoveTime,
    this.masterName,
  });

  final List<FreeHoursCardDay> days;

  /// Phase 610 — the salon master's name, one non-scaling ellipsised line under
  /// the title. `null` (the independent card) renders exactly as before.
  final String? masterName;

  /// `true` = the on-screen preview (frame + «×» badges when [onRemoveTime]
  /// is set); `false` = the exported picture.
  final bool editing;

  /// «×» on a time. `null` = no badges (always the case for the export).
  final void Function(DateTime day, String time)? onRemoveTime;

  static const Size _design = Size(
    kFreeHoursDesignWidth,
    kFreeHoursDesignHeight,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        double w = c.maxWidth;
        double h = w * 16 / 9;
        if (h > c.maxHeight) {
          h = c.maxHeight;
          w = h * 9 / 16;
        }
        // The on-screen preview decodes the backdrop at about its on-screen
        // pixel width; the export (editing:false) keeps the full-size image.
        final int? backdropPx = editing
            ? (w * MediaQuery.devicePixelRatioOf(context)).ceil()
            : null;
        final Widget scaled = FittedBox(
          child: SizedBox.fromSize(
            size: _design,
            // The card is a fixed-ratio picture: it ignores the system font
            // size so on-screen text matches the design and the export.
            child: MediaQuery.withNoTextScaling(
              child: Builder(
                builder: (BuildContext context) =>
                    _content(context, backdropPx),
              ),
            ),
          ),
        );
        return Center(
          child: SizedBox(
            width: w,
            height: h,
            child: editing
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: BrandColors.base,
                      borderRadius: BorderRadius.circular(VelvetRadii.card),
                      boxShadow: VelvetShadows.extrudedCard,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(VelvetRadii.card),
                      child: scaled,
                    ),
                  )
                : scaled,
          ),
        );
      },
    );
  }

  Widget _content(BuildContext context, int? backdropPx) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: RepaintBoundary(
            child: Image(
              image: backdropPx == null
                  ? kFreeHoursBackground
                  : ResizeImage(kFreeHoursBackground, width: backdropPx),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            kFreeHoursPadLeft,
            kFreeHoursPadTop,
            kFreeHoursPadRight,
            kFreeHoursPadBottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l10n.freeHoursTitle, style: VelvetText.freeHoursHeadline),
              if (masterName case final String name) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  name,
                  key: freeHoursMasterNameKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: TextScaler.noScaling,
                  style: VelvetText.freeHoursMasterName,
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: days.isEmpty
                    ? Center(
                        child: Text(
                          l10n.freeHoursPickDayHint,
                          style: VelvetText.freeHoursEmpty,
                        ),
                      )
                    : LayoutBuilder(builder: _times),
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  'Beautica', // raw-ui-string-ok: brand wordmark, not translated
                  style: VelvetText.freeHoursWordmark,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Width of the widest «00:00» at [font] plus the chip's side padding.
  static double _measure(double font) {
    final TextPainter tp = TextPainter(
      text: TextSpan(text: '00:00', style: VelvetText.freeHoursTime(font)),
      textDirection: TextDirection.ltr,
    )..layout();
    final double width = tp.width + 8;
    tp.dispose();
    return width;
  }

  Widget _times(BuildContext context, BoxConstraints c) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // The fit probes the same few font sizes repeatedly: measure each once
    // per build (never across builds — a late-loading font changes widths).
    final Map<double, double> measured = <double, double>{};
    final FreeHoursCardFit fit = FreeHoursCardFit.compute(
      <int>[for (final FreeHoursCardDay d in days) d.times.length],
      c.maxWidth,
      c.maxHeight,
      (double font) => measured.putIfAbsent(font, () => _measure(font)),
    );
    final double chipW = fit.chipWidth(c.maxWidth);
    final void Function(DateTime, String)? onRemove = onRemoveTime;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int k = 0; k < days.length; k++) ...<Widget>[
            if (k > 0) SizedBox(height: fit.dayGap),
            SizedBox(
              height: fit.headerH,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  days[k].header,
                  maxLines: 1,
                  style: VelvetText.freeHoursDayHeader(fit.headerFont),
                ),
              ),
            ),
            Builder(
              builder: (BuildContext context) {
                final FreeHoursDayTimes vis = fit.visibleTimes(
                  k,
                  days[k].times,
                );
                return Wrap(
                  spacing: fit.gap,
                  runSpacing: fit.gap,
                  children: <Widget>[
                    for (final String t in vis.shown)
                      _TimePill(
                        t,
                        width: chipW,
                        height: fit.chipH,
                        font: fit.font,
                        removeLabel: l10n.freeHoursRemoveTime(t),
                        removeKey: freeHoursRemoveTimeKey(days[k].day, t),
                        onRemove: editing && onRemove != null
                            ? () => onRemove(days[k].day, t)
                            : null,
                      ),
                    if (vis.hidden > 0)
                      _TimePill(
                        l10n.freeHoursMore(vis.hidden),
                        width: chipW,
                        height: fit.chipH,
                        font: fit.font,
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _TimePill extends StatelessWidget {
  const _TimePill(
    this.label, {
    required this.width,
    required this.height,
    required this.font,
    this.onRemove,
    this.removeLabel,
    this.removeKey,
  });

  final String label;
  final double width;
  final double height;
  final double font;

  /// `null` = no «×» (the export, or the «+ ще N» chip).
  final VoidCallback? onRemove;
  final String? removeLabel;
  final Key? removeKey;

  @override
  Widget build(BuildContext context) {
    final Widget pill = _pill();
    final VoidCallback? remove = onRemove;
    if (remove == null) return pill;
    // Small visual badge in the top-right corner; 24×24 touch target.
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        pill,
        Positioned(
          top: -9,
          right: -9,
          child: Semantics(
            button: true,
            label: removeLabel,
            child: GestureDetector(
              key: removeKey,
              behavior: HitTestBehavior.opaque,
              onTap: remove,
              child: SizedBox(
                width: 24,
                height: 24,
                child: Center(
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: BrandColors.accentDeep,
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 10,
                      color: BrandColors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pill() {
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: BrandColors.accent.withValues(alpha: 0.26),
        borderRadius: BorderRadius.circular(height * 0.32),
        border: Border.all(
          color: BrandColors.accent.withValues(alpha: 0.6),
          width: 1.2,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, maxLines: 1, style: VelvetText.freeHoursTime(font)),
      ),
    );
  }
}
