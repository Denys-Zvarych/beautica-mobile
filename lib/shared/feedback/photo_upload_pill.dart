// Phase 617 (MED-49) — the background photo-upload pill: a small, non-modal
// chip at the TOP of the app («Завантаження 6 з 18…»), then the batch summary,
// then gone. Top (not bottom) because the snack host owns the bottom (keyboard,
// the nav bars of three shells), and a top pill never covers a nav tab or FAB.
//
// REUSE-FIRST: the surface speaks `VelvetSnack`'s language — base fill,
// hairline in the variant accent, the non-offset `snackLift` halo (Impeller
// safe), the variant's accent + glyph, `VelvetText.snackMessage`. Nothing of
// `VelvetSnack` is forked: it is a 40 dp one-line chip, a different shape.
//
// Two widgets: [PhotoUploadPill] is pure (a golden lays it out statically);
// [PhotoUploadPillHost] mounts once in `main.dart`'s `builder:`, owns the
// dismiss timer and the placement.

import 'dart:async';

import 'package:beautica_mobile/core/app_version/update_gate_provider.dart';
import 'package:beautica_mobile/core/media/portfolio/photo_upload_progress.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart'
    show VelvetSnackVariant;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

/// Dwell of a success result before the pill leaves (D7).
const Duration kPhotoUploadPillSuccessDwell = Duration(seconds: 3);

/// Dwell of a warning / error result (the user needs longer to read it).
const Duration kPhotoUploadPillProblemDwell = Duration(seconds: 5);

const Duration _kFade = Duration(milliseconds: 200);

/// The pill itself. [onTap] is only honoured on a RESULT (a tap during
/// progress does nothing — the user asked for no interruption).
class PhotoUploadPill extends StatelessWidget {
  const PhotoUploadPill({super.key, required this.progress, this.onTap});

  final PhotoUploadProgress progress;
  final VoidCallback? onTap;

  static const Key pillKey = Key('photo-upload-pill');
  static const Key barKey = Key('photo-upload-pill-bar');
  static const Key tapKey = Key('photo-upload-pill-tap');

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final _PillFrame view = _view(l10n);
    final bool isResult = progress.result != null;
    final Color accent = view.variant.accent;

    final Widget surface = DecoratedBox(
      key: pillKey,
      decoration: BoxDecoration(
        color: BrandColors.base,
        borderRadius: BorderRadius.circular(VelvetRadii.pill),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
        boxShadow: VelvetShadows.snackLift,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(VelvetRadii.pill),
        // Min (not fixed) height: a RESULT such as the portfolio-limit message
        // wraps to 2+ lines and the chip grows with it.
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: VelvetSizes.photoUploadPill,
          ),
          child: Stack(
            // Centre the content row: a Stack's default `topStart` pins the
            // (content-height) row to the top of the fixed-height pill.
            alignment: Alignment.center,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: VelvetSpacing.sm + VelvetSpacing.xs,
                  vertical: VelvetSpacing.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(view.icon, size: 18, color: accent),
                    const SizedBox(width: VelvetSpacing.sm),
                    Flexible(
                      child: ExcludeSemantics(
                        child: Text(
                          view.text,
                          style: VelvetText.snackMessage(),
                          // Progress stays one line; a result wraps in full.
                          maxLines: isResult ? null : 1,
                          overflow: isResult
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!isResult)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ExcludeSemantics(
                    child: SizedBox(
                      key: barKey,
                      height: VelvetSizes.snackCountdownBar,
                      child: ColoredBox(
                        color: accent.withValues(alpha: 0.14),
                        child: FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: progress.fraction,
                          child: ColoredBox(color: accent),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    // The label/value are announced at the START (done == 0) and at the
    // RESULT only, so 18 photos do not produce 18 announcements.
    final Widget semantic = Semantics(
      container: true,
      liveRegion: isResult || progress.done == 0,
      label: isResult
          ? '${view.variant.semanticPrefix(l10n)}. ${view.text}'
          : l10n.photoUploadPillSemantics,
      value: isResult ? null : view.text,
      child: surface,
    );

    final VoidCallback? tap = isResult ? onTap : null;
    // Swallows taps on its own rect (a tap during progress is a no-op); a
    // result is tappable with a >= 48 dp target around the 40 dp chip.
    return GestureDetector(
      key: tapKey,
      behavior: HitTestBehavior.opaque,
      onTap: tap ?? () {},
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: tap == null ? 0 : 48),
        child: Center(widthFactor: 1, child: semantic),
      ),
    );
  }

  _PillFrame _view(AppLocalizations l10n) {
    final result = progress.result;
    if (result != null) {
      return _PillFrame(
        variant: result.variant,
        icon: result.variant.icon,
        text: result.text(l10n),
      );
    }
    return _PillFrame(
      variant: VelvetSnackVariant.info,
      icon: Symbols.cloud_upload_rounded,
      text: l10n.photoUploadPillProgress(progress.current, progress.total),
    );
  }
}

/// What one frame of the pill shows.
class _PillFrame {
  const _PillFrame({
    required this.variant,
    required this.icon,
    required this.text,
  });

  final VelvetSnackVariant variant;
  final IconData icon;
  final String text;
}

/// Mounted once in `main.dart`'s `builder:`. Non-modal: only the pill's own
/// rect hit-tests. Hidden while the forced-update gate is up.
class PhotoUploadPillHost extends ConsumerStatefulWidget {
  const PhotoUploadPillHost({super.key});

  static const Key hostKey = Key('photo-upload-pill-host');

  @override
  ConsumerState<PhotoUploadPillHost> createState() =>
      _PhotoUploadPillHostState();
}

class _PhotoUploadPillHostState extends ConsumerState<PhotoUploadPillHost> {
  Timer? _dismiss;

  @override
  void dispose() {
    _dismiss?.cancel();
    super.dispose();
  }

  void _onProgress(PhotoUploadProgress? prev, PhotoUploadProgress next) {
    final result = next.result;
    if (result == null) {
      _dismiss?.cancel();
      _dismiss = null;
      return;
    }
    if (prev?.result == result) return;
    _dismiss?.cancel();
    _dismiss = Timer(
      result.variant == VelvetSnackVariant.success
          ? kPhotoUploadPillSuccessDwell
          : kPhotoUploadPillProblemDwell,
      _dismissNow,
    );
  }

  void _dismissNow() {
    _dismiss?.cancel();
    _dismiss = null;
    ref.read(photoUploadProgressProvider.notifier).dismissResult();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<PhotoUploadProgress>(photoUploadProgressProvider, _onProgress);
    final PhotoUploadProgress progress = ref.watch(photoUploadProgressProvider);
    final bool gated = ref.watch(
      updateGateProvider.select((g) => g is UpdateGateRequired),
    );
    final bool reduce = MediaQuery.disableAnimationsOf(context);
    final double topInset = MediaQuery.viewPaddingOf(context).top;

    final Widget? pill = gated || progress.isIdle
        ? null
        : RepaintBoundary(
            key: ValueKey<bool>(progress.result != null),
            child: PhotoUploadPill(progress: progress, onTap: _dismissNow),
          );

    // The host sits in `MaterialApp.builder`, ABOVE the Navigator / Scaffold,
    // so no Material ancestor gives the text a DefaultTextStyle and Flutter
    // falls back to the yellow double underline. A transparent Material
    // restores the theme's default text style.
    return Positioned(
      key: PhotoUploadPillHost.hostKey,
      top: topInset + VelvetSpacing.sm,
      left: VelvetSpacing.lg,
      right: VelvetSpacing.lg,
      child: Material(
        type: MaterialType.transparency,
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: 1,
          child: AnimatedSwitcher(
            duration: reduce ? Duration.zero : _kFade,
            transitionBuilder: (Widget child, Animation<double> animation) {
              if (reduce) return child;
              // dim-decorative: entrance / exit fade of the chip; 1 at rest and
              // no reduced-motion path leaves it dimmed (`reduce` returns early).
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, -0.2),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
              alignment: Alignment.topCenter,
              children: <Widget>[...previous, ?current],
            ),
            child: pill ?? const SizedBox.shrink(key: ValueKey<String>('none')),
          ),
        ),
      ),
    );
  }
}
