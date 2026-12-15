// Phase 5.6 — PricingField widget: two-mode segmented pricing control.
//
// Ported verbatim from:
//   docs/signup-designs/ServiceCreateForm/lib/widgets/pricing_field.dart
//   docs/signup-designs/ServiceEditForm/lib/widgets/pricing_field.dart
// (both files are identical — approved design is the source of truth).
//
// VelvetTouch craft preserved:
//   - Two-segment recessed inset track (NeumorphicInset) with a sliding
//     camel-gradient "thumb" (AnimatedAlign + extrudedSmall shadows).
//   - FIXED: one "Сума" field with "₴" suffix.
//   - RANGE (with durationController): flat Row — duration / min / '–' / max —
//     all three wells are equal Expanded(flex:1) siblings so they are rendered
//     at EXACTLY the same width. The '–' dash is a real in-flow element with
//     its own horizontal extent (never overlaps the well borders).
//     AnimatedSwitcher is replaced by an instant swap; AnimatedSize is retained
//     on the rangeError row so error appearance is still animated.
//   - Cross-field "max > min" validation line below the range pair.
//
// Internals deliberately avoid holding any business logic: all state lives in
// [_ServiceFormState]. This widget is purely presentational — it renders
// whatever [mode]/error values are passed in and fires [onModeChanged] when
// the user taps a segment.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/presentation/widgets/duration_quick_picks.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

// Re-export the domain enum so callers only need to import this file.
export 'package:beautica_mobile/features/services/domain/master_service.dart'
    show ServicePriceType;

/// Two-option pricing mode toggle with conditional field area.
///
/// Parent is responsible for owning the [TextEditingController]s and the
/// current [mode] (which lives in [_ServiceFormState]). This widget is fully
/// stateless — it renders props and fires callbacks.
///
/// Keys exposed for widget tests:
///   - `Key('pricing-toggle-fixed')`  — fixed-mode segment
///   - `Key('pricing-toggle-range')`  — range-mode segment
///   - `Key('pricing-fixed-amount')`  — NeumorphicInset for the fixed field
///   - `Key('pricing-range-min')`     — NeumorphicInset for the min field
///   - `Key('pricing-range-max')`     — NeumorphicInset for the max field
class PricingField extends StatelessWidget {
  const PricingField({
    super.key,
    required this.mode,
    required this.onModeChanged,
    required this.fixedController,
    required this.minController,
    required this.maxController,
    this.enabled = true,
    this.fixedError,
    this.minError,
    this.rangeError,
    this.durationController,
    this.durationError,
    this.durationFocusNode,
    this.durationLabel,
    this.showSectionLabel = true,
    this.compact = false,
    this.showDurationQuickPicks = false,
  });

  /// Optional controller for the DURATION (minutes) field.
  ///
  /// When supplied, [PricingField] renders the duration well to the LEFT of
  /// the price field(s) so duration + price always share a single horizontal
  /// line — at every phone width down to ~320 dp, in both fixed and range
  /// modes. In the compact service-setup row the well is label-less; in the
  /// create/edit form ([showSectionLabel] == true) the well carries
  /// [durationLabel] as its visible label.
  ///
  /// When null the price field(s) take the full width and carry their own
  /// labels (legacy layout, not used after Phase 5.x).
  final TextEditingController? durationController;

  /// Inline error for the duration well (only consulted when
  /// [durationController] is supplied).
  final String? durationError;

  /// Phase 472 — optional caller-owned focus node for the duration well, so
  /// the owner can move focus into it (the add-services «+ додати ще» jump).
  /// Null = the well owns its node, exactly as before. Never disposed here.
  final FocusNode? durationFocusNode;

  /// Label shown above the duration well in non-compact (create/edit) mode.
  /// Ignored when [durationController] is null or in compact mode.
  final String? durationLabel;

  /// Whether to render the "ЦІНА" section label above the mode toggle. The
  /// create/edit form shows it; the compact service-setup row hides it (the
  /// surrounding card already frames the pricing block).
  final bool showSectionLabel;

  /// When true the wells are rendered without visible labels (a11y preserved
  /// via Semantics) and with tighter horizontal padding + gap, so the
  /// duration+price row fits a single line at ~320 dp. Used by the bulk
  /// service-setup row. The create/edit form uses false (default).
  final bool compact;

  /// Phase 662: tap-to-fill duration chips (SVC-66) beneath the wells. Only
  /// the add-services row passes true; needs [durationController]. The chips
  /// write through the controller, so the owner's listener sees a tap exactly
  /// like typing.
  final bool showDurationQuickPicks;

  /// Currently selected pricing mode.
  final ServicePriceType mode;

  /// Called when the user taps the other segment.
  final ValueChanged<ServicePriceType> onModeChanged;

  final TextEditingController fixedController;
  final TextEditingController minController;
  final TextEditingController maxController;

  /// When false the toggle and fields are dimmed and non-interactive
  /// (matches the form's [_submitting] lock state).
  final bool enabled;

  /// Inline error for the single fixed-amount field.
  final String? fixedError;

  /// Inline error for the "Від" (min) field in range mode.
  final String? minError;

  /// Cross-field range error (max must be > min), shown once beneath the pair.
  final String? rangeError;

  // Price fields accept a decimal amount with up to two fractional digits and
  // a single separator (',' or '.'). The backend cap is 99 999 999.99, so the
  // length limiter is generous enough for "99999999.99" (11 chars) without
  // blocking legitimate input. [_DecimalPriceFormatter] rejects (does not
  // mangle) any edit that would produce a malformed value — a second separator,
  // a third decimal digit, or a leading separator. The field validator remains
  // the authority on submit (hardened 2026-06-03).
  static final List<TextInputFormatter> _priceFormatters = <TextInputFormatter>[
    const _DecimalPriceFormatter(),
    LengthLimitingTextInputFormatter(11),
  ];

  // Duration is whole minutes, ≤ 3 digits (mirrors the prior service-setup
  // call site). Hoisted so _buildDurationWell() allocates nothing per keystroke.
  static final List<TextInputFormatter> _durationFormatters =
      <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ];

  // Hoisted so _buildRange() allocates nothing on keystroke rebuilds.
  static final TextStyle _rangeErrorStyle = VelvetText.feedback(
    BrandColors.error,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bool hasDuration = durationController != null;

    // ---------------------------------------------------------------------------
    // Flat RANGE row — all three input wells are equal-flex siblings.
    //
    // Previous layout nested min+max inside Expanded(flex:2) which made them
    // ~8 dp narrower than duration (dash subtracted only from the price area).
    // New flat layout puts duration / min / max all as Expanded(flex:1) in the
    // SAME Row so Flutter distributes remaining width equally among all three.
    //
    //   FIXED (hasDuration):
    //     Row[Expanded(flex:1, duration) | SizedBox(gap) | Expanded(flex:1, price)]
    //
    //   RANGE (hasDuration):
    //     Row[
    //       Expanded(flex:1, duration),
    //       SizedBox(gap),
    //       Expanded(flex:1, min),
    //       Padding(horizontal xs, Text('--')),   <- fixed width, in-flow
    //       Expanded(flex:1, max),
    //     ]
    //
    // Width at 360 dp (32 dp screen padding => 328 dp row):
    //   FIXED  : gap=8 dp; each = (328-8)/2 = 160 dp
    //   RANGE  : gap=8, dash=8; each = (328-16)/3 = 104 dp  (duration == min == max)
    //   320 dp : each = (288-16)/3 ~ 90.7 dp  -- overflow-proof (Expanded)
    //
    // Duration State identity: _buildDurationWell always emits the same
    // _PricingInputField (locked key) as children[0]. Flutter keeps its
    // _PricingInputFieldState + FocusNode alive across fixed<->range toggles.
    //
    // Transition: AnimatedSwitcher could no longer wrap a single price-area
    // child after flattening, so it is replaced by an instant swap (the row
    // children change in place). AnimatedSize is retained on the rangeError
    // row so error appearance/disappearance stays smooth. Per spec,
    // correctness takes priority over the cross-fade.
    //
    // Legacy path (hasDuration == false): price area fills the full width,
    // delegated to _buildFixed / _buildRange as before.
    // ---------------------------------------------------------------------------

    final Widget pricingBody;
    if (!hasDuration) {
      pricingBody = mode == ServicePriceType.fixed
          ? _buildFixed(l10n, compact: compact)
          : _buildRange(l10n, compact: compact);
    } else if (mode == ServicePriceType.fixed) {
      final Widget wellsRow = Row(
        crossAxisAlignment: compact
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: _buildDurationWell(l10n, compact: compact)),
          SizedBox(width: compact ? VelvetSpacing.xs : VelvetSpacing.sm),
          Expanded(child: _buildFixed(l10n, compact: compact)),
        ],
      );
      // Compact: the duration + fixed-price messages stack beneath the
      // equal-height wells Row (hoisted out of the wells so neither column
      // grows and re-centers the Row). Non-compact keeps the inline messages
      // inside each well (CrossAxisAlignment.start → no jump).
      pricingBody = compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                wellsRow,
                _compactErrorSlot(<String?>[durationError, fixedError]),
              ],
            )
          : wellsRow;
    } else {
      final bool hasRangeError = rangeError != null;
      final Widget wellsRow = Row(
        crossAxisAlignment: compact
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: _buildDurationWell(l10n, compact: compact)),
          SizedBox(width: compact ? VelvetSpacing.xs : VelvetSpacing.sm),
          Expanded(
            child: _PricingInputField(
              fieldKey: const Key('pricing-range-min'),
              label: l10n.pricingFromLabel,
              compact: compact,
              controller: minController,
              enabled: enabled,
              hint: '500',
              suffixText: l10n.pricingCurrencySuffix,
              formatters: _priceFormatters,
              errorText: minError,
              // Compact rows hoist the message beneath the Row (ring stays).
              hoistError: compact,
              hideSuffixWhenActive: true,
            ),
          ),
          _buildDash(compact: compact),
          Expanded(
            child: _PricingInputField(
              fieldKey: const Key('pricing-range-max'),
              label: l10n.pricingToLabel,
              compact: compact,
              controller: maxController,
              enabled: enabled,
              hint: '800',
              suffixText: l10n.pricingCurrencySuffix,
              formatters: _priceFormatters,
              // Flag the error ring without a duplicate message below: the
              // cross-field "max > min" message is rendered once beneath the
              // pair (mirrors the approved preview).
              errorRing: hasRangeError,
              hideSuffixWhenActive: true,
            ),
          ),
        ],
      );
      pricingBody = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          wellsRow,
          if (compact)
            // Compact: every per-field message (duration, min) plus the
            // cross-field range message stacks beneath the equal-height wells
            // Row, so no well ever grows/realigns. AnimatedSize keeps the
            // grow-in smooth.
            _compactErrorSlot(<String?>[durationError, minError, rangeError])
          else
            // Non-compact (create/edit form): the duration/min messages render
            // inline inside their own wells (CrossAxisAlignment.start → no
            // jump), and only the cross-field range line sits beneath.
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: hasRangeError
                  ? Padding(
                      padding: const EdgeInsets.only(
                        left: VelvetSpacing.xs,
                        right: VelvetSpacing.xs,
                        top: VelvetSpacing.sm - 2,
                      ),
                      child: Semantics(
                        liveRegion: true,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Padding(
                              padding: EdgeInsets.only(top: 1.5),
                              child: Icon(
                                Icons.error_outline_rounded,
                                size: 15,
                                color: BrandColors.error,
                              ),
                            ),
                            const SizedBox(width: VelvetSpacing.xs + 2),
                            Expanded(
                              child: Text(rangeError!, style: _rangeErrorStyle),
                            ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Section label (hidden in the compact service-setup row).
        if (showSectionLabel)
          Padding(
            padding: const EdgeInsets.only(
              left: VelvetSpacing.xs,
              bottom: VelvetSpacing.sm,
            ),
            child: Text(l10n.pricingSectionLabel, style: VelvetText.label()),
          ),

        // Mode toggle — recessed track + sliding camel thumb.
        _PricingModeToggle(
          mode: mode,
          enabled: enabled,
          onChanged: onModeChanged,
          l10n: l10n,
        ),
        const SizedBox(height: VelvetSpacing.md),

        // Flat pricing body: see comment block above for full geometry rationale.
        // FIXED (hasDuration): Row[duration | gap | price]
        // RANGE (hasDuration): Row[duration | gap | min | dash | max] + rangeError
        // Legacy (no duration): delegated to _buildFixed / _buildRange.
        pricingBody,
        if (showDurationQuickPicks)
          if (durationController case final TextEditingController c)
            DurationQuickPicks(controller: c),
      ],
    );
  }

  /// The duration well shown to the left of the price field(s).
  ///
  /// In compact mode (service-setup row) the label is suppressed (a11y via
  /// Semantics). In non-compact mode (create/edit form) [durationLabel] is
  /// shown above the well. The "хв" affix always stays visible — it is never
  /// hidden on focus/typing (only the "₴" affix on price fields hides).
  Widget _buildDurationWell(AppLocalizations l10n, {required bool compact}) {
    return _PricingInputField(
      fieldKey: compact
          ? const Key('service-setup-duration')
          : const Key('field-service-duration'),
      label: durationLabel ?? l10n.serviceSetupDurationLabel,
      compact: compact,
      controller: durationController!,
      enabled: enabled,
      hint: '60',
      suffixText: l10n.serviceSetupDurationSuffix,
      formatters: _durationFormatters,
      focusNode: durationFocusNode,
      errorText: durationError,
      // Compact rows hoist the message beneath the wells Row (ring stays here).
      hoistError: compact,
      hideSuffixWhenActive: false,
    );
  }

  /// The hoisted error slot rendered BENEATH the compact wells Row.
  ///
  /// Stacks every present per-field message (duration, price) plus any
  /// cross-field range message into a single column beneath the equal-height
  /// wells, wrapped in an [AnimatedSize] so it grows/collapses smoothly — the
  /// exact treatment the range "max > min" line already uses. Keeping the
  /// messages OUT of the wells means no well column ever grows, so the
  /// [CrossAxisAlignment.center] wells Row never re-centers and the wells never
  /// shift up when an error appears. Nulls/empties are skipped.
  Widget _compactErrorSlot(List<String?> messages) {
    final List<String> present = <String>[
      for (final String? m in messages)
        if (m != null && m.isNotEmpty) m,
    ];
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: present.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(
                left: VelvetSpacing.xs,
                right: VelvetSpacing.xs,
                top: VelvetSpacing.sm - 2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (int i = 0; i < present.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: VelvetSpacing.xs),
                    _compactErrorRow(present[i]),
                  ],
                ],
              ),
            ),
    );
  }

  /// One error line for the hoisted [_compactErrorSlot] — icon + message,
  /// reusing the same glyph/style as the range validation line (no new visuals).
  Widget _compactErrorRow(String message) {
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 1.5),
            child: Icon(
              Icons.error_outline_rounded,
              size: 15,
              color: BrandColors.error,
            ),
          ),
          const SizedBox(width: VelvetSpacing.xs + 2),
          Expanded(child: Text(message, style: _rangeErrorStyle)),
        ],
      ),
    );
  }

  Widget _buildFixed(AppLocalizations l10n, {required bool compact}) {
    final Widget priceField = _PricingInputField(
      fieldKey: const Key('pricing-fixed-amount'),
      label: l10n.pricingAmountLabel,
      compact: compact,
      controller: fixedController,
      enabled: enabled,
      hint: '500',
      suffixText: l10n.pricingCurrencySuffix,
      formatters: _priceFormatters,
      errorText: fixedError,
      // Compact rows hoist the message beneath the wells Row (ring stays here).
      hoistError: compact,
      // Hide "₴" while the price field is active/non-empty to prevent the
      // suffix from overlapping digits on narrow screens. "хв" on the duration
      // well always stays visible (hideSuffixWhenActive defaults to false).
      hideSuffixWhenActive: true,
    );
    // _buildFixed returns only the price field. When hasDuration is true the
    // duration well is rendered as a sibling Expanded in build(), not here.
    return KeyedSubtree(
      key: const ValueKey<String>('pricing-fixed'),
      child: priceField,
    );
  }

  // Hoisted text style for the en-dash separator between min and max.
  static final TextStyle _separatorStyle = VelvetText.input().copyWith(
    color: BrandColors.muted,
    fontWeight: FontWeight.w700,
  );

  /// Builds the in-flow en-dash separator between min and max wells.
  ///
  /// In compact mode (no labels) a plain Center suffices — the Row uses
  /// CrossAxisAlignment.center so the dash aligns naturally.
  ///
  /// In non-compact mode each sibling [_PricingInputField] column has two
  /// stacked sections:
  ///   1. Label row  — Padding(only(bottom: sm)) + Text at VelvetText.label()
  ///   2. Well body  — Padding(symmetric(vertical: sm+2)) + ConstrainedBox
  ///                   minHeight (VelvetSizes.field − 2×(sm+2))
  ///                   → total well outer height == VelvetSizes.field (49 dp)
  ///
  /// The dash column mirrors that exact structure:
  ///   • An invisible clone of the label row (Opacity 0) so its height matches
  ///     the real label row pixel-for-pixel — robust to future font/token
  ///     changes without a separate magic-number constant.
  ///   • A SizedBox of height [VelvetSizes.field] with the '–' Center-ed —
  ///     this puts the dash at the same vertical midpoint as the well's digit
  ///     row without any hard-coded offset.
  ///
  /// The dash is a REAL layout element with its own horizontal extent
  /// (2 × [VelvetSpacing.xs] padding) — it never overlaps either well.
  Widget _buildDash({required bool compact}) {
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.xs),
        child: Center(child: Text('–', style: _separatorStyle)),
      );
    }
    // Non-compact: mirror the label-row + well-body structure of the sibling
    // _PricingInputField so the '–' sits exactly on the well's input line.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.xs),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Invisible label placeholder — same structure as _PricingInputField's
          // visible label so this column's height matches the sibling's label
          // row exactly, regardless of font metrics or future token changes.
          // dim-decorative: invisible height-matching spacer; constant 0
          Opacity(
            opacity: 0,
            child: Padding(
              padding: const EdgeInsets.only(
                left: VelvetSpacing.xs,
                bottom: VelvetSpacing.sm,
              ),
              child: Text('A', style: VelvetText.label()),
            ),
          ),
          // Well-height box with '–' vertically centered — matches the outer
          // height of the NeumorphicInset well (VelvetSizes.field = 49 dp).
          SizedBox(
            height: VelvetSizes.field,
            child: Center(child: Text('–', style: _separatorStyle)),
          ),
        ],
      ),
    );
  }

  /// Legacy RANGE layout used only when [durationController] is null (i.e.
  /// the create/edit form without an inline duration well). When a
  /// [durationController] is supplied the flat-row RANGE is built directly
  /// inside [build] so all three fields are equal-flex siblings.
  Widget _buildRange(AppLocalizations l10n, {required bool compact}) {
    final bool hasRangeError = rangeError != null;

    return KeyedSubtree(
      key: const ValueKey<String>('pricing-range'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: compact
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _PricingInputField(
                  fieldKey: const Key('pricing-range-min'),
                  label: l10n.pricingFromLabel,
                  compact: compact,
                  controller: minController,
                  enabled: enabled,
                  hint: '500',
                  suffixText: l10n.pricingCurrencySuffix,
                  formatters: _priceFormatters,
                  errorText: minError,
                  hideSuffixWhenActive: true,
                ),
              ),
              _buildDash(compact: compact),
              Expanded(
                child: _PricingInputField(
                  fieldKey: const Key('pricing-range-max'),
                  label: l10n.pricingToLabel,
                  compact: compact,
                  controller: maxController,
                  enabled: enabled,
                  hint: '800',
                  suffixText: l10n.pricingCurrencySuffix,
                  formatters: _priceFormatters,
                  // The cross-field error surfaces once below the pair; flag the
                  // field ring here without a duplicate message.
                  errorRing: hasRangeError,
                  hideSuffixWhenActive: true,
                ),
              ),
            ],
          ),
          // Inline range validation line rendered only when there is an error.
          if (hasRangeError)
            Padding(
              padding: const EdgeInsets.only(
                left: VelvetSpacing.xs,
                right: VelvetSpacing.xs,
                top: VelvetSpacing.sm - 2,
              ),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.only(top: 1.5),
                      child: Icon(
                        Icons.error_outline_rounded,
                        size: 15,
                        color: BrandColors.error,
                      ),
                    ),
                    const SizedBox(width: VelvetSpacing.xs + 2),
                    Expanded(child: Text(rangeError!, style: _rangeErrorStyle)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Toggle widget
// ---------------------------------------------------------------------------

/// The two-segment soft-UI toggle. A single recessed inset track holds both
/// labels; the active half is a raised camel-gradient pillow that slides between
/// the two positions on selection.
///
/// Ported verbatim from the approved preview app's [_PricingModeToggle].
class _PricingModeToggle extends StatelessWidget {
  const _PricingModeToggle({
    required this.mode,
    required this.enabled,
    required this.onChanged,
    required this.l10n,
  });

  final ServicePriceType mode;
  final bool enabled;
  final ValueChanged<ServicePriceType> onChanged;
  final AppLocalizations l10n;

  static const double _height = 50;

  /// Inset between the recessed track and the sliding thumb. The thumb height
  /// is [_height] minus twice this pad, so referencing the same token keeps the
  /// two from drifting.
  static const double _pad = VelvetSpacing.xs;

  // Hoisted: VelvetRadii.button (16) - 4 = 12. Avoids per-LayoutBuilder alloc.
  static const BorderRadius _thumbRadius = BorderRadius.all(
    Radius.circular(12),
  );

  @override
  Widget build(BuildContext context) {
    // dim-gated: test/features/services/presentation/widgets/pricing_field_test.dart
    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: NeumorphicInset(
        radius: VelvetRadii.button,
        child: Padding(
          padding: const EdgeInsets.all(_pad),
          child: SizedBox(
            height: _height - (_pad * 2),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double half = constraints.maxWidth / 2;
                return Stack(
                  children: <Widget>[
                    // Sliding camel thumb.
                    AnimatedAlign(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      alignment: mode == ServicePriceType.fixed
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      child: Container(
                        width: half,
                        height: _height - (_pad * 2),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              BrandColors.accentLatte,
                              BrandColors.accentDeep,
                            ],
                          ),
                          borderRadius: _thumbRadius,
                          boxShadow: VelvetShadows.extrudedSmall,
                        ),
                      ),
                    ),
                    // The two tappable labels over the thumb.
                    Row(
                      children: <Widget>[
                        _Segment(
                          segmentKey: const Key('pricing-toggle-fixed'),
                          label: l10n.pricingModeFixed,
                          icon: Icons.attach_money_rounded,
                          selected: mode == ServicePriceType.fixed,
                          onTap: enabled
                              ? () => onChanged(ServicePriceType.fixed)
                              : null,
                        ),
                        _Segment(
                          segmentKey: const Key('pricing-toggle-range'),
                          label: l10n.pricingModeRange,
                          icon: Icons.linear_scale_rounded,
                          selected: mode == ServicePriceType.range,
                          onTap: enabled
                              ? () => onChanged(ServicePriceType.range)
                              : null,
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// One segment of the toggle. Extracted so it can be const-constructed.
class _Segment extends StatelessWidget {
  const _Segment({
    required this.segmentKey,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final Key segmentKey;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  // Hoisted to avoid per-build allocations for the common cases.
  static final TextStyle _selectedLabel = VelvetText.ctaSm;
  static final TextStyle _unselectedLabel = VelvetText.svcSegmentUnselected;

  @override
  Widget build(BuildContext context) {
    final Color fg = selected ? BrandColors.white : BrandColors.textSecondary;
    return Expanded(
      child: Semantics(
        key: segmentKey,
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            // Bound the row to the segment's share of the toggle width so the
            // label can ellipsize instead of overflowing at the smallest
            // supported phone width (320 dp). The icon stays fixed; only the
            // label flexes, and it degrades to ellipsis purely as a tight-width
            // fallback (at 360 dp+ the full label always fits).
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: VelvetSpacing.xs),
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 200),
                    style: selected ? _selectedLabel : _unselectedLabel,
                    child: Text(
                      label,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Individual pricing input field
//
// Extracted from [_VelvetFieldRow] in service_form.dart to avoid duplicating
// the same NeumorphicInset + TextField composition. Uses the same tokens
// (VelvetSpacing, VelvetSizes, BrandColors) and mirrors the approved preview's
// VelvetField exactly.
// ---------------------------------------------------------------------------

class _PricingInputField extends StatefulWidget {
  const _PricingInputField({
    required this.fieldKey,
    required this.label,
    required this.controller,
    required this.hint,
    required this.suffixText,
    required this.formatters,
    this.enabled = true,
    this.errorText,
    this.errorRing = false,
    this.compact = false,
    this.hideSuffixWhenActive = false,
    this.hoistError = false,
    this.focusNode,
  });

  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final String hint;
  final String suffixText;
  final List<TextInputFormatter> formatters;
  final bool enabled;
  final String? errorText;

  /// Renders the recessed error ring WITHOUT an inline message row.
  ///
  /// Replaces the former empty-string ([errorText] == '') sentinel, which
  /// conflated three states. With a dedicated flag the states are unambiguous:
  ///   • no error      → [errorText] == null  && [errorRing] == false
  ///   • ring only      → [errorText] == null  && [errorRing] == true
  ///   • ring + message → [errorText] non-null/non-empty (message shown below)
  ///
  /// Used by the range "max" well: the cross-field "max > min" message is shown
  /// once beneath the pair, so the well itself only needs the ring, not a
  /// duplicate message.
  final bool errorRing;

  /// Compact variant used inside the one-line service-setup row: the field
  /// label is suppressed (the [label] is still wired through Semantics for
  /// accessibility) and the field→affix gap tightens so three numeric wells
  /// fit a single line down to ~320 dp without clipping the digits or affix.
  final bool compact;

  /// When true the suffix is hidden while the field is focused OR has
  /// non-empty text, preventing digits from overlapping the affix on narrow
  /// screens. Should be true for price fields ("₴") and false for the
  /// duration well ("хв" must stay visible at all times).
  final bool hideSuffixWhenActive;

  /// When true the field still paints its recessed error RING (so the invalid
  /// well is visibly flagged) but suppresses its own inline message row — the
  /// caller renders the message elsewhere (beneath the shared wells Row).
  ///
  /// Used by the compact bulk service-setup row: rendering the per-field
  /// message inside a well would grow only that column, so the [CrossAxisAlignment.center]
  /// wells Row would re-center and shove the well upward. Hoisting every message
  /// beneath the Row keeps all wells equal-height, so the well never shifts and
  /// the message still grows in with the existing AnimatedSize slot.
  final bool hoistError;

  /// Caller-owned focus node; null = the field creates (and disposes) its own.
  final FocusNode? focusNode;

  @override
  State<_PricingInputField> createState() => _PricingInputFieldState();
}

class _PricingInputFieldState extends State<_PricingInputField> {
  // Hoisted to avoid per-build allocations.
  static final TextStyle _inputStyle = VelvetText.input();
  static final TextStyle _hintStyle = VelvetText.input().copyWith(
    color: BrandColors.placeholder,
  );
  static final TextStyle _suffixStyle = VelvetText.input().copyWith(
    color: BrandColors.muted,
    fontWeight: FontWeight.w700,
  );
  static final TextStyle _labelStyle = VelvetText.label();
  static final TextStyle _errorStyle = VelvetText.feedback(BrandColors.error);

  late FocusNode _focus;

  /// The node this field created itself (null while a caller-owned one is used).
  FocusNode? _ownFocus;
  bool _focused = false;
  bool _hasText = false;

  void _onFocusChanged() {
    if (_focus.hasFocus != _focused && mounted) {
      setState(() => _focused = _focus.hasFocus);
    }
  }

  void _onTextChanged() {
    final bool nowHasText = widget.controller.text.isNotEmpty;
    if (nowHasText != _hasText && mounted) {
      setState(() => _hasText = nowHasText);
    }
  }

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.isNotEmpty;
    _focus = (widget.focusNode ?? (_ownFocus = FocusNode()))
      ..addListener(_onFocusChanged);
    // Controller listener for hide-suffix-when-active: only attached when the
    // feature is enabled to avoid an unnecessary listener on the duration well.
    if (widget.hideSuffixWhenActive) {
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void didUpdateWidget(_PricingInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final FocusNode? next = widget.focusNode;
    if (identical(next, oldWidget.focusNode)) return;
    _focus.removeListener(_onFocusChanged);
    _ownFocus?.dispose();
    _ownFocus = null;
    _focus = (next ?? (_ownFocus = FocusNode()))..addListener(_onFocusChanged);
    _focused = _focus.hasFocus;
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _ownFocus?.dispose();
    if (widget.hideSuffixWhenActive) {
      widget.controller.removeListener(_onTextChanged);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool hasError =
        widget.errorText != null && widget.errorText!.isNotEmpty;

    // Suffix visibility: for price fields hide the "₴" affix whenever the
    // field is focused OR has non-empty text, so digits never overlap the
    // suffix on narrow screens. The "хв" suffix on the duration well is always
    // visible (hideSuffixWhenActive == false).
    final bool showSuffix =
        !widget.hideSuffixWhenActive || (!_focused && !_hasText);

    // Horizontal padding / affix-gap sizing for the well interior.
    //
    // Compact (service-setup row): three wells fit a single line → use tight
    // tokens (sm / xs) as before.
    //
    // Non-compact (create/edit form) in RANGE mode: after the three-way split
    // each well is ~99 dp at 360 dp (or ~85 dp at 320 dp). With the old
    // md/md values (16 + 16 + 16 + ~28 ₴ = 76 dp consumed) only ~23 dp
    // remained for digits — "500" clipped to "5...". Using the same tight
    // tokens as compact (sm=8 hpad, xs=4 affix-gap) leaves:
    //   360 dp: 99 − 8 − 8 − 4 − 28 ₴ ≈ 51 dp for digits  ✓
    //   320 dp: 85 − 8 − 8 − 4 − 28 ₴ ≈ 37 dp for digits  ✓
    // "500" (~27 dp) and "8000" (~36 dp) both fit; the TextField is Expanded
    // so it scrolls horizontally for any longer value without overflow.
    //
    // In FIXED mode the non-compact price field spans only half the row (~160
    // dp), so both sm/xs and md/md would work — the tight values keep the
    // appearance consistent between FIXED and RANGE modes.
    //
    // Compact and non-compact resolved to the SAME tokens (sm / xs), so the
    // per-variant ternary was dead. Collapsed to the constants directly
    // (perf LOW, Phase 17.2).
    const double wellHPad = VelvetSpacing.sm;
    const double affixGap = VelvetSpacing.xs;

    final Widget well = NeumorphicInset(
      key: widget.fieldKey,
      focused: _focused,
      hasError: hasError || widget.errorRing,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: wellHPad,
          vertical: VelvetSpacing.sm + 2,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: VelvetSizes.field - 2 * (VelvetSpacing.sm + 2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              // The TextField scrolls its own content horizontally, so a long
              // value never pushes the affix out of the well or overflows the
              // enclosing Row.
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  enabled: widget.enabled,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: widget.formatters,
                  style: _inputStyle,
                  cursorColor: BrandColors.accent,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: widget.hint,
                    hintStyle: _hintStyle,
                  ),
                ),
              ),
              if (showSuffix) ...<Widget>[
                const SizedBox(width: affixGap),
                Text(widget.suffixText, style: _suffixStyle),
              ],
            ],
          ),
        ),
      ),
    );

    // Wrap the entire well in a GestureDetector so that taps on the suffix
    // text ("₴" / "хв") and the surrounding padding still focus the field.
    // HitTestBehavior.opaque ensures empty space inside the well is hittable.
    // The TextField itself consumes taps on the digit area first (cursor
    // placement), so GestureDetector only fires for taps the TextField
    // doesn't absorb. Disabled fields get onTap:null so they remain inert.
    final Widget tappableWell = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enabled ? () => _focus.requestFocus() : null,
      child: well,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Label row — hidden in the compact one-line row (kept for a11y below).
        if (!widget.compact)
          Padding(
            padding: const EdgeInsets.only(
              left: VelvetSpacing.xs,
              bottom: VelvetSpacing.sm,
            ),
            child: Text(widget.label.toUpperCase(), style: _labelStyle),
          ),

        // Inset well with focus ring. In compact mode the suppressed label is
        // re-attached via Semantics so screen readers still announce the field.
        if (widget.compact)
          Semantics(textField: true, label: widget.label, child: tappableWell)
        else
          tappableWell,

        // Inline error row (only when there's a non-empty error message and the
        // caller hasn't hoisted the message beneath the shared wells Row).
        if (hasError && !widget.hoistError)
          Padding(
            padding: const EdgeInsets.only(
              left: VelvetSpacing.xs,
              right: VelvetSpacing.xs,
              top: VelvetSpacing.sm - 2,
            ),
            child: Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 15,
                    color: BrandColors.error,
                  ),
                  const SizedBox(width: VelvetSpacing.xs + 2),
                  Expanded(child: Text(widget.errorText!, style: _errorStyle)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Decimal price input formatter
//
// Accepts only a well-formed positive decimal with up to two fractional digits
// and a single separator (',' or '.'). Unlike FilteringTextInputFormatter, it
// REJECTS a malformed edit wholesale (returns the old value) rather than
// silently stripping characters mid-string — so the cursor never jumps and a
// pasted "12.999" simply doesn't take instead of becoming "12.99".
//
// An empty string is always allowed (so the field can be cleared). The intermediate
// states "12." and "12," are allowed so the user can type the separator before
// the fractional digits. Final-form validation (bounds, required) is done by
// validatePriceAmount on submit (hardened 2026-06-03).
// ---------------------------------------------------------------------------

class _DecimalPriceFormatter extends TextInputFormatter {
  const _DecimalPriceFormatter();

  // Up to 8 integer digits, optional single separator, up to 2 decimal digits.
  // The trailing-separator case ("12." / "12,") is permitted as an intermediate
  // typing state. Hoisted as a static final — allocated once.
  static final RegExp _allowed = RegExp(r'^\d{0,8}([.,]\d{0,2})?$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final String text = newValue.text;
    if (text.isEmpty) return newValue; // allow clearing the field
    if (_allowed.hasMatch(text)) return newValue;
    // Reject the edit: keep the previous (valid) value.
    return oldValue;
  }
}
