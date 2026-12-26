// Building blocks for the settings hub menu and the account page.
//
// [SettingsRow]      — a tappable raised row: inset glyph well + label
//                      (+ optional trailing value) + chevron. The [destructive]
//                      variant (logout) drops the camel accent for the semantic
//                      error tone so it reads as a terminal action, set apart
//                      from the navigational rows — meaning carried by colour AND
//                      the distinct logout glyph, never hue alone.
// [SettingsToggleRow] — a row carrying an inline neumorphic switch instead of a
//                      chevron (e.g. notifications). Local state by default;
//                      pass [value] to drive it from outside (controlled).
//
// Design source: `docs/signup-designs/ProfileSettingsHub/lib/widgets/
// settings_widgets.dart` — ported 1:1, swapping VelvetColors → BrandColors and
// reusing the production [NeumorphicInset].

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/pressable_surface.dart';

/// A tappable raised settings row — the building block of the hub menu and the
/// account page.
class SettingsRow extends StatefulWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconWidget,
    this.value,
    this.showChevron = true,
    this.destructive = false,
    this.loading = false,
    this.enabled = true,
    this.ellipsizeValue = false,
    this.semanticsHint,
  });

  final IconData icon;

  /// Optional pre-built glyph widget (e.g. an [AppIcon] SVG) rendered inside the
  /// inset well in place of the Material [Icon] built from [icon]. Callers must
  /// size it to 19 px and tint it to match the row state (non-destructive:
  /// [BrandColors.accentDeep]). The [destructive] recolour only applies to the
  /// Material fallback, so SVG glyphs should not be used on destructive rows.
  final Widget? iconWidget;
  final String label;
  final VoidCallback onTap;

  /// Optional right-aligned value (e.g. "Українська" on the language row).
  final String? value;

  /// Whether a navigational chevron sits at the far right.
  final bool showChevron;

  /// Renders the terminal/destructive treatment (logout).
  final bool destructive;

  /// mobile-perf MEDIUM: true while an async action triggered by this row
  /// (e.g. the change-password row's OTP request) is in flight. Dims the row,
  /// swaps the trailing chevron for a small spinner (mirrors
  /// `NeumorphicButton(loading: ...)`), and absorbs taps so a slow-network
  /// double-tap is visibly — not silently — ignored. Defaults to `false` so
  /// every other [SettingsRow] usage is unaffected.
  final bool loading;

  /// Phase 21.6 — `false` renders the row as PRESENT BUT NOT YET AVAILABLE:
  /// the same dim as [loading], taps absorbed, and `Semantics(enabled:
  /// false)` so a screen reader announces it as unavailable rather than
  /// letting a tap fall silently on the floor. Geometry is untouched — the
  /// row occupies exactly the same box it does when enabled, so a disabled
  /// row never shifts its neighbours.
  ///
  /// It exists for «Перевести в майстри» on [StaffSettingsScreen], which the
  /// design places on the screen but which has NO backend endpoint (role
  /// conversion is unscoped) — the row must be visibly inert, never a fake
  /// success. Pair it with `value:` copy naming why (e.g. «незабаром»).
  ///
  /// Defaults to `true`, so every pre-existing [SettingsRow] call site
  /// renders and behaves EXACTLY as before this parameter existed.
  final bool enabled;

  /// ADDITIVE (PhoneFirstAuth, M515 port for M517): when `true` a long
  /// [value] (an email) shrinks and ellipsizes on one line. `false` (default)
  /// keeps the value at its intrinsic width, exactly as before.
  ///
  /// Fix 2026-11-19 (manual test): the label keeps its intrinsic width and the
  /// value takes the rest, END-aligned, so a short value («Додати») and the
  /// chevron sit at the far right exactly like every other row. Before, a
  /// loose `Flexible` value shared the free space with the `Expanded` label,
  /// leaving a gap after the chevron (trailing shifted left).
  ///
  /// Fix 2026-11-19 (perf audit): the label is width-bounded (see
  /// `_ellipsizeLabelMaxWidth`: what the value leaves free, floor 60 %) and
  /// wraps to at most 2 lines, so at textScaler 1.3 a long label («Email for
  /// notifications» at 360 dp) can no longer overflow the row or squeeze the
  /// value to a single glyph.
  final bool ellipsizeValue;

  /// ADDITIVE (M690): forwarded to [PressableSurface.semanticsHint].
  final String? semanticsHint;

  /// Minimum share of the free row width the label may always take in
  /// [ellipsizeValue] mode (it may take more when the value is short).
  static const double _ellipsizeLabelMinFraction = 0.6;

  @override
  State<SettingsRow> createState() => _SettingsRowState();
}

class _SettingsRowState extends State<SettingsRow> {
  static const BorderRadius _radius = BorderRadius.all(
    Radius.circular(VelvetRadii.field),
  );
  static const EdgeInsets _padding = EdgeInsets.all(VelvetSpacing.sm + 4);

  static final TextStyle _valueStyle = VelvetText.body14;

  /// [SettingsRow.ellipsizeValue] label cap: the label may take whatever the
  /// value's intrinsic width leaves free (so a short value such as «Додати»
  /// keeps the label on one line, as before), but never less than
  /// [SettingsRow._ellipsizeLabelMinFraction] of the row — beyond that a long
  /// value (an email) shrinks and ellipsizes, keeping at least the remaining
  /// share. Always <= `available - gap`, so the row can never overflow.
  static double _ellipsizeLabelMaxWidth(
    BuildContext context,
    String value,
    double available,
  ) {
    const double gap = VelvetSpacing.sm;
    final TextPainter painter = TextPainter(
      // Measure with the style the rendered `Text` actually uses: it merges
      // the ambient DefaultTextStyle (e.g. letterSpacing), so a bare
      // `_valueStyle` under-measures and «Додати» ellipsizes at the cap.
      text: TextSpan(
        text: value,
        style: DefaultTextStyle.of(context).style.merge(_valueStyle),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final double valueWidth = painter.width.ceilToDouble();
    painter.dispose();
    final double floor = available * SettingsRow._ellipsizeLabelMinFraction;
    final double room = available - valueWidth - gap;
    return math.max(0, math.min(available - gap, math.max(floor, room)));
  }

  /// M690 (D11) — the surface already announces the title
  /// (`semanticsLabel`): the visible one is silent, so it is read once.
  static Widget _title(Widget text) => ExcludeSemantics(child: text);

  @override
  Widget build(BuildContext context) {
    final bool loading = widget.loading;
    // A row is "inert" while an action is in flight (loading) OR while the
    // action it names does not exist yet (`enabled: false`). Both dim it and
    // both swallow taps; only `loading` also swaps the chevron for a spinner,
    // because only `loading` means something is actually happening.
    final bool inert = loading || !widget.enabled;
    final Color glyph = widget.destructive
        ? BrandColors.error
        : BrandColors.accentDeep;
    final Color labelColor = widget.destructive
        ? BrandColors.error
        : BrandColors.text;
    final String? value = widget.value;

    // 2026-09-14 (defect 6) — the press / dim / absorb shell moved to the
    // shared [PressableSurface]; its DEFAULTS are this row's pre-existing
    // constants verbatim (0.985 / 110 ms / 0.6), so nothing here renders
    // differently. `test/golden/settings_row_states_golden_test.dart`'s four
    // PNGs were the parity proof for that move; they have since been
    // regenerated (M690) and no longer show the pre-change render.
    return PressableSurface(
      semanticsLabel: widget.label,
      semanticsHint: widget.semanticsHint,
      // mobile-perf MEDIUM: while loading, absorb taps so a second tap on a
      // slow network is visibly ignored (spinner keeps spinning) rather than
      // silently swallowed by the `_requestingChangePasswordOtp` guard with
      // zero on-screen feedback. Phase 21.6 — `enabled: false` absorbs for
      // the same reason: an unbuilt action must be visibly inert, never a
      // tap that quietly does nothing.
      inert: inert,
      onTap: widget.onTap,
      color: BrandColors.base,
      borderRadius: _radius,
      shadow: VelvetShadows.extrudedSmall,
      padding: _padding,
      child: Row(
        children: <Widget>[
          NeumorphicGlyphWell(
            size: 42,
            child:
                widget.iconWidget ?? Icon(widget.icon, size: 19, color: glyph),
          ),
          const SizedBox(width: VelvetSpacing.md),
          if (value != null && widget.ellipsizeValue) ...<Widget>[
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints c) => Row(
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: _ellipsizeLabelMaxWidth(
                          context,
                          value,
                          c.maxWidth,
                        ),
                      ),
                      child: _title(
                        Text(
                          widget.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: VelvetText.bodyStrong().copyWith(
                            color: labelColor,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: VelvetSpacing.sm),
                    Expanded(
                      child: Text(
                        value,
                        style: _valueStyle,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: VelvetSpacing.sm),
          ] else if (value != null) ...<Widget>[
            // M690 (D11) — label and value share the line while both fit
            // whole; otherwise the value moves under the label, so the title
            // is never broken (a phone number at 360 dp, text scale 1.3).
            Expanded(
              child: OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                spacing: VelvetSpacing.sm,
                overflowSpacing: 2,
                children: <Widget>[
                  _title(
                    Text(
                      widget.label,
                      style: VelvetText.bodyStrong().copyWith(
                        color: labelColor,
                      ),
                    ),
                  ),
                  Text(value, style: _valueStyle),
                ],
              ),
            ),
            const SizedBox(width: VelvetSpacing.sm),
          ] else
            Expanded(
              child: _title(
                Text(
                  widget.label,
                  style: VelvetText.bodyStrong().copyWith(color: labelColor),
                ),
              ),
            ),
          if (loading)
            const ActionSpinner(key: ValueKey<String>('settings_row_loading'))
          else if (widget.showChevron)
            const Icon(Icons.chevron_right_rounded, color: BrandColors.faint),
        ],
      ),
    );
  }
}

/// A settings row carrying an inline toggle on the right instead of a chevron —
/// e.g. push notifications. The toggle is a self-contained neumorphic pill: an
/// inset track with a raised camel/grey thumb that slides + recolours on tap.
/// Local state only (placeholder until notification preferences ship).
class SettingsToggleRow extends StatefulWidget {
  const SettingsToggleRow({
    super.key,
    required this.icon,
    required this.label,
    this.initialValue = false,
    this.iconWidget,
    this.subtitle,
    this.switchKey,
    this.value,
    this.onChanged,
  });

  final IconData icon;

  /// Optional pre-built glyph widget (e.g. an [AppIcon] SVG) rendered inside the
  /// inset well in place of the Material [Icon] built from [icon]. Callers must
  /// size it to 19 px and tint it to [BrandColors.accentDeep] so it sits
  /// identically to the Material fallback and the sibling [SettingsRow] glyphs.
  final Widget? iconWidget;
  final String label;

  /// Seed for the local state (uncontrolled mode only; ignored when [value]
  /// is set).
  final bool initialValue;
  final String? subtitle;

  /// Optional key for the switch (used by widget tests).
  final Key? switchKey;

  /// Controlled mode. When non-null the switch SHOWS this value and a tap never
  /// flips it locally — it only calls [onChanged] with the requested value; the
  /// owner decides whether [value] changes. `null` (the default) keeps the
  /// local-state behaviour seeded by [initialValue].
  final bool? value;

  /// Called with the requested value on tap. In controlled mode a `null`
  /// [onChanged] makes the switch inert (and reported disabled to semantics).
  final ValueChanged<bool>? onChanged;

  @override
  State<SettingsToggleRow> createState() => _SettingsToggleRowState();
}

class _SettingsToggleRowState extends State<SettingsToggleRow> {
  late bool _on = widget.initialValue;

  static const BorderRadius _radius = BorderRadius.all(
    Radius.circular(VelvetRadii.field),
  );
  static const EdgeInsets _padding = EdgeInsets.all(VelvetSpacing.sm + 4);

  static final TextStyle _subtitleStyle = VelvetText.body12;

  void _handleTap(bool requested) {
    if (widget.value == null) setState(() => _on = requested);
    widget.onChanged?.call(requested);
  }

  @override
  Widget build(BuildContext context) {
    final String? subtitle = widget.subtitle;
    final bool on = widget.value ?? _on;
    final bool inert = widget.value != null && widget.onChanged == null;
    return Semantics(
      toggled: on,
      enabled: inert ? false : null,
      label: widget.label,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: BrandColors.base,
          borderRadius: _radius,
          boxShadow: VelvetShadows.extrudedSmall,
        ),
        child: Padding(
          padding: _padding,
          child: Row(
            children: <Widget>[
              NeumorphicGlyphWell(
                size: 42,
                child:
                    widget.iconWidget ??
                    Icon(widget.icon, size: 19, color: BrandColors.accentDeep),
              ),
              const SizedBox(width: VelvetSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(widget.label, style: VelvetText.bodyStrong()),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(subtitle, style: _subtitleStyle),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: VelvetSpacing.sm),
              _NeumorphicSwitch(
                switchKey: widget.switchKey,
                value: on,
                onChanged: _handleTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A soft-UI switch — an inset track with a raised thumb. On → camel thumb at
/// the right; off → muted thumb at the left. Animated slide + colour fade.
class _NeumorphicSwitch extends StatelessWidget {
  const _NeumorphicSwitch({
    required this.value,
    required this.onChanged,
    this.switchKey,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final Key? switchKey;

  static const double _w = 52;
  static const double _h = 30;
  static const double _thumb = 22;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        key: switchKey,
        onTap: () => onChanged(!value),
        child: SizedBox(
          height: _h,
          width: _w,
          child: NeumorphicInset(
            radius: VelvetRadii.pill,
            child: Stack(
              children: <Widget>[
                AnimatedAlign(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  alignment: value
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(VelvetSpacing.xs),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: _thumb,
                      width: _thumb,
                      decoration: BoxDecoration(
                        color: value ? BrandColors.accent : BrandColors.faint,
                        shape: BoxShape.circle,
                        boxShadow: VelvetShadows.extrudedSmall,
                      ),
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
