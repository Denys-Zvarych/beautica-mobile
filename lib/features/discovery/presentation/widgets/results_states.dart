// Phase 13.4 — Discovery results async-state widgets.
//
// The non-data states for the results screen:
//   • [ResultsSkeleton]       — a 6-card shimmerless neumorphic placeholder list
//     shown while the first page loads,
//   • [ResultsEmpty]          — «Нічого не знайдено» + a «Змінити фільтри»
//     action,
//   • [ResultsError]          — the failure message + a retry button.
//
// There is deliberately no "query too short" state here. The search box lives
// on the FILTERS screen only, and its «Показати майстрів» CTA is disabled while
// the box holds 1–2 characters, so a below-minimum term can never reach this
// screen: `SearchFilters.query` is null or wire-ready by invariant.
//
// All of them live inside the same padded list region as the real cards so the
// layout never jumps between states.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/shared/widgets/success_secondary_button.dart';

import 'result_card_layout.dart';

/// Padding shared by the results list + all of its states.
const EdgeInsets kResultsListPadding = EdgeInsets.fromLTRB(
  VelvetSpacing.lg,
  VelvetSpacing.sm,
  VelvetSpacing.lg,
  VelvetSpacing.xl,
);

/// First-page loading placeholder — six muted card-shaped wells.
class ResultsSkeleton extends StatelessWidget {
  const ResultsSkeleton({super.key});

  static const int _count = 6;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      key: const Key('results_skeleton'),
      padding: kResultsListPadding,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _count,
      separatorBuilder: (_, _) => const SizedBox(height: VelvetSpacing.md),
      itemBuilder: (_, _) => const _SkeletonCard(),
    );
  }
}

/// The tree of [ResultCardLayout] with a photo row, in muted blocks (phase 760,
/// D9). A real card without photos is shorter.
class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  static final Color _fill = BrandColors.faint.withValues(alpha: 0.3);

  static final BoxDecoration _block = BoxDecoration(
    color: _fill,
    borderRadius: BorderRadius.circular(VelvetRadii.field),
  );

  static final BoxDecoration _tile = BoxDecoration(
    color: _fill,
    borderRadius: BorderRadius.circular(VelvetRadii.snackIcon),
  );

  static const double _pad = ResultCardLayout.pad;

  @override
  Widget build(BuildContext context) {
    return NeumorphicCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              _pad,
              _pad,
              _pad,
              ResultCardLayout.photoRowTopGap,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      key: const Key('results_skeleton_avatar'),
                      height: ResultCardLayout.avatarSize,
                      width: ResultCardLayout.avatarSize,
                      decoration: _block,
                    ),
                    const SizedBox(width: _pad),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(height: 16, width: 140, decoration: _block),
                        const SizedBox(height: VelvetSpacing.sm),
                        Container(height: 12, width: 100, decoration: _block),
                        const SizedBox(height: VelvetSpacing.sm),
                        Container(height: 12, width: 70, decoration: _block),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: ResultCardLayout.addressTopGap),
                Container(height: 12, width: 180, decoration: _block),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: _pad),
            child: LayoutBuilder(
              builder: (BuildContext _, BoxConstraints c) {
                final double side = PortfolioRail.tileSide(
                  c.maxWidth,
                  gutter: _pad,
                  peek: ResultCardLayout.photoPeek,
                );
                return SizedBox(
                  key: const Key('results_skeleton_photos'),
                  height: side,
                  // Clips the 4th square at the card edge, as the real row does.
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(left: _pad),
                    itemCount: PortfolioRail.visibleTiles + 1,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: PortfolioRail.gap),
                    itemBuilder: (_, _) =>
                        Container(width: side, decoration: _tile),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// «Нічого не знайдено» empty state with a «Змінити фільтри» action.
class ResultsEmpty extends StatelessWidget {
  const ResultsEmpty({
    super.key,
    required this.onEditFilters,
    this.message,
    this.actionLabel,
    this.onAction,
  }) : assert((actionLabel == null) == (onAction == null));

  /// Invoked by the «Змінити фільтри» button (re-opens the filter controls).
  final VoidCallback onEditFilters;

  /// ADDITIVE (phase 762): a reason under the title; null = none.
  final String? message;

  /// ADDITIVE (phase 762): a main button above «Змінити фільтри», which then
  /// takes the secondary look. Null = the one button.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      key: const Key('results_empty'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.all(VelvetSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.search_off_rounded,
                size: 48,
                color: BrandColors.accent,
              ),
              const SizedBox(height: VelvetSpacing.md),
              Text(
                l10n.searchResultsEmptyTitle,
                textAlign: TextAlign.center,
                style: VelvetText.subheading(),
              ),
              if (message case final String text) ...<Widget>[
                const SizedBox(height: VelvetSpacing.sm),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: VelvetText.body(),
                ),
              ],
              const SizedBox(height: VelvetSpacing.lg),
              if (actionLabel case final String label) ...<Widget>[
                SizedBox(
                  width: double.infinity,
                  child: NeumorphicButton(
                    key: const Key('results_empty_action'),
                    label: label,
                    onPressed: onAction,
                  ),
                ),
                const SizedBox(height: VelvetSpacing.md),
              ],
              SizedBox(
                width: double.infinity,
                child: actionLabel == null
                    ? NeumorphicButton(
                        key: const Key('results_empty_edit_filters'),
                        label: l10n.searchResultsEditFilters,
                        icon: Icons.tune_rounded,
                        onPressed: onEditFilters,
                      )
                    : SuccessSecondaryButton(
                        buttonKey: const Key('results_empty_edit_filters'),
                        label: l10n.searchResultsEditFilters,
                        icon: Icons.tune_rounded,
                        onPressed: onEditFilters,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Error state — the failure message + a retry button.
class ResultsError extends StatelessWidget {
  const ResultsError({super.key, required this.error, required this.onRetry});

  /// The thrown error (a [Failure] resolves to a localized message).
  final Object error;

  /// Re-runs the search.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final String message = error is Failure
        ? (error as Failure).userMessage(context)
        : l10n.errUnknown;

    return Center(
      key: const Key('results_error'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.all(VelvetSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.cloud_off_rounded,
                size: 48,
                color: BrandColors.muted,
              ),
              const SizedBox(height: VelvetSpacing.md),
              Text(
                message,
                textAlign: TextAlign.center,
                style: VelvetText.body(),
              ),
              const SizedBox(height: VelvetSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: NeumorphicButton(
                  key: const Key('results_error_retry'),
                  label: l10n.retryLabel,
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
